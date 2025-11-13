# frozen_string_literal: true

# Normalizes provider-specific webhook payloads into a canonical BillingEventPayload.
# This service is the single place where provider schema differences are resolved.
class BillingEventNormalizer
  BillingEventPayload = Struct.new(
    :external_event_id,
    :provider,
    :event_type,
    :amount_cents,
    :currency,
    :customer_id,
    :subscription_id,
    :invoice_id,
    :product_id,
    :plan_id,
    :billing_period_start,
    :billing_period_end,
    :event_occurred_at,
    :metadata,
    keyword_init: true
  )

  class UnsupportedProviderError < StandardError; end
  class NormalizationError < StandardError; end

  def self.normalize(provider:, payload:)
    new(provider, payload).normalize
  end

  def initialize(provider, payload)
    @provider = provider.to_s
    @payload  = payload.deep_stringify_keys
  end

  def normalize
    case @provider
    when "stripe"    then normalize_stripe
    when "chargebee" then normalize_chargebee
    else
      raise UnsupportedProviderError, "Unknown provider: #{@provider}"
    end
  end

  private

  # ---------------------------------------------------------------
  # Stripe normalization
  # ---------------------------------------------------------------
  def normalize_stripe
    obj = @payload.dig("data", "object") || {}

    # Amount: Stripe stores amounts in the smallest currency unit already
    amount_cents = extract_stripe_amount(obj)

    BillingEventPayload.new(
      external_event_id:   @payload.fetch("id"),
      provider:            "stripe",
      event_type:          @payload.fetch("type"),
      amount_cents:        amount_cents,
      currency:            (obj["currency"] || "usd").upcase,
      customer_id:         obj["customer"],
      subscription_id:     obj["subscription"],
      invoice_id:          obj["id"].start_with?("in_") ? obj["id"] : obj["invoice"],
      product_id:          extract_stripe_product_id(obj),
      plan_id:             extract_stripe_plan_id(obj),
      billing_period_start: safe_parse_time(obj.dig("period", "start") || obj["current_period_start"]),
      billing_period_end:   safe_parse_time(obj.dig("period", "end") || obj["current_period_end"]),
      event_occurred_at:   Time.at(@payload.fetch("created")).utc,
      metadata:            obj.fetch("metadata", {})
    )
  rescue KeyError => e
    raise NormalizationError, "Missing required Stripe field: #{e.message}"
  end

  def extract_stripe_amount(obj)
    # Invoices have `amount_paid`, charges have `amount`, subscriptions don't have an amount
    obj["amount_paid"] || obj["amount"] || obj["amount_due"] || 0
  end

  def extract_stripe_product_id(obj)
    # Could be on the plan, or nested in lines.data[0].plan
    obj.dig("plan", "product") ||
      obj.dig("lines", "data", 0, "plan", "product") ||
      obj["product"]
  end

  def extract_stripe_plan_id(obj)
    obj.dig("plan", "id") ||
      obj.dig("lines", "data", 0, "plan", "id") ||
      obj["plan"]
  end

  # ---------------------------------------------------------------
  # Chargebee normalization
  # ---------------------------------------------------------------
  def normalize_chargebee
    content = @payload.fetch("content", {})
    event_type = @payload.fetch("event_type")

    # Chargebee event types use underscores: subscription_renewed, payment_succeeded
    normalized_type = chargebee_to_canonical_event_type(event_type)

    # Extract the relevant object based on event type
    obj = content["invoice"] || content["subscription"] || content["payment"] || {}

    amount_cents = ((obj["amount_paid"] || obj["total"] || 0) * 100).round

    BillingEventPayload.new(
      external_event_id:   @payload.fetch("id"),
      provider:            "chargebee",
      event_type:          normalized_type,
      amount_cents:        amount_cents,
      currency:            (obj["currency_code"] || "USD").upcase,
      customer_id:         obj["customer_id"] || content.dig("customer", "id"),
      subscription_id:     obj["subscription_id"] || content.dig("subscription", "id"),
      invoice_id:          obj["id"].to_s.start_with?("inv_") ? obj["id"] : nil,
      product_id:          extract_chargebee_product_id(content),
      plan_id:             content.dig("subscription", "plan_id"),
      billing_period_start: safe_parse_time(obj["billing_period_start"] || content.dig("subscription", "current_term_start")),
      billing_period_end:   safe_parse_time(obj["billing_period_end"] || content.dig("subscription", "current_term_end")),
      event_occurred_at:   Time.at(@payload.fetch("occurred_at")).utc,
      metadata:            obj.fetch("meta_data", {})
    )
  rescue KeyError => e
    raise NormalizationError, "Missing required Chargebee field: #{e.message}"
  end

  def chargebee_to_canonical_event_type(chargebee_type)
    mapping = {
      "subscription_created"    => "customer.subscription.created",
      "subscription_renewed"    => "invoice.paid",
      "subscription_cancelled"  => "customer.subscription.deleted",
      "payment_succeeded"       => "charge.succeeded",
      "payment_failed"          => "charge.failed",
      "invoice_generated"       => "invoice.created"
    }
    mapping.fetch(chargebee_type, chargebee_type)
  end

  def extract_chargebee_product_id(content)
    content.dig("subscription", "addons", 0, "id") ||
      content.dig("subscription", "plan_id")
  end

  def safe_parse_time(value)
    return nil if value.nil?

    value.is_a?(Integer) ? Time.at(value).utc : Time.zone.parse(value.to_s)
  rescue ArgumentError, TypeError
    nil
  end
end
