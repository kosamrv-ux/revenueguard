# frozen_string_literal: true

module Integrations
  # StripeSyncService — reconciles Stripe invoice/charge data against
  # RevenueGuard's BillingRecord table.
  #
  # Called by ProcessStripeEventJob after a webhook is received. Also
  # invokable manually or on a nightly cron for catch-up reconciliation.
  #
  # Mapping:
  #   Stripe Invoice  → BillingRecord (source: "stripe", external_id: invoice.id)
  #   Stripe Charge   → BillingRecord (source: "stripe", external_id: charge.id)
  #   Stripe Customer → Organization (stripe_customer_id FK)
  class StripeSyncService
    STRIPE_SOURCE = "stripe"

    Result = Struct.new(:created, :updated, :skipped, :errors, keyword_init: true)

    def initialize(organization)
      @organization = organization
      @results = Result.new(created: 0, updated: 0, skipped: 0, errors: [])
    end

    # Sync a single Stripe event payload into BillingRecord
    def sync_event(event_type, payload)
      case event_type
      when "invoice.paid", "invoice.created"
        sync_invoice(payload.dig("data", "object"))
      when "invoice.payment_failed"
        sync_invoice(payload.dig("data", "object"), failed: true)
      when "charge.succeeded"
        sync_charge(payload.dig("data", "object"))
      when "charge.refunded"
        sync_refund(payload.dig("data", "object"))
      when "customer.subscription.updated", "customer.subscription.deleted"
        sync_subscription(payload.dig("data", "object"))
      end

      @results
    end

    # Full backfill: pull last N invoices from Stripe API for the org
    def backfill_invoices(limit: 100)
      Stripe::Invoice.list(
        { customer: @organization.stripe_customer_id, limit: },
        { api_key: ENV.fetch("STRIPE_SECRET_KEY") }
      ).auto_paging_each do |invoice|
        sync_invoice(invoice.to_hash)
      end

      @results
    end

    private

    def sync_invoice(invoice, failed: false)
      return unless invoice.present? && invoice["id"].present?

      existing = BillingRecord.unscoped.find_by(
        organization: @organization,
        source: STRIPE_SOURCE,
        external_id: invoice["id"]
      )

      attrs = {
        organization:        @organization,
        source:              STRIPE_SOURCE,
        external_id:         invoice["id"],
        customer_id:         invoice["customer"],
        amount_cents:        invoice["amount_paid"] || invoice["amount_due"] || 0,
        currency:            (invoice["currency"] || "usd").upcase,
        billing_period_start: Time.zone.at(invoice["period_start"]),
        billing_period_end:   Time.zone.at(invoice["period_end"]),
        flagged:             failed,
        discrepancy:         false,
        metadata:            invoice.slice("subscription", "number", "status").to_json
      }

      if existing
        existing.update!(attrs.except(:organization, :source, :external_id))
        @results.updated += 1
      else
        BillingRecord.create!(attrs)
        @results.created += 1
      end
    rescue ActiveRecord::RecordInvalid => e
      @results.errors << { id: invoice["id"], error: e.message }
    end

    def sync_charge(charge)
      return unless charge.present? && charge["invoice"].nil?  # standalone charges only

      existing = BillingRecord.unscoped.find_by(
        organization: @organization,
        source: STRIPE_SOURCE,
        external_id: charge["id"]
      )

      return @results.skipped += 1 if existing

      BillingRecord.create!(
        organization:        @organization,
        source:              STRIPE_SOURCE,
        external_id:         charge["id"],
        customer_id:         charge["customer"],
        amount_cents:        charge["amount"],
        currency:            charge["currency"].upcase,
        billing_period_start: Time.zone.at(charge["created"]),
        billing_period_end:   Time.zone.at(charge["created"]),
        flagged:             false,
        discrepancy:         false,
        metadata:            charge.slice("payment_method_details", "description").to_json
      )
      @results.created += 1
    rescue ActiveRecord::RecordInvalid => e
      @results.errors << { id: charge["id"], error: e.message }
    end

    def sync_refund(charge)
      refund = charge.dig("refunds", "data", 0)
      return unless refund.present?

      BillingRecord.create!(
        organization:        @organization,
        source:              STRIPE_SOURCE,
        external_id:         "refund_#{refund['id']}",
        customer_id:         charge["customer"],
        amount_cents:        -refund["amount"].abs,  # negative for refunds
        currency:            refund["currency"].upcase,
        billing_period_start: Time.zone.at(refund["created"]),
        billing_period_end:   Time.zone.at(refund["created"]),
        flagged:             false,
        discrepancy:         false,
        metadata:            { refund_reason: refund["reason"], charge_id: charge["id"] }.to_json
      )
      @results.created += 1
    rescue ActiveRecord::RecordInvalid => e
      @results.errors << { id: refund&.dig("id"), error: e.message }
    end

    def sync_subscription(subscription)
      # Update the RevenueStream status when a subscription changes state
      stream = RevenueStream.unscoped.find_by(
        organization: @organization,
        stripe_subscription_id: subscription["id"]
      )
      return unless stream

      new_status = subscription["status"] == "canceled" ? "churned" : "active"
      stream.update!(status: new_status) if stream.status != new_status
    end
  end
end
