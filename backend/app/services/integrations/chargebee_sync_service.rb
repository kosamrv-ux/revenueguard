# frozen_string_literal: true

module Integrations
  # ChargebeeSyncService — maps Chargebee invoice and payment events to
  # BillingRecord rows in RevenueGuard.
  #
  # Chargebee uses a different data model from Stripe:
  #   * Invoices reference a subscription and possibly a credit_note.
  #   * Amounts in Chargebee are in the smallest currency unit (same as Stripe).
  #   * customer_id is the primary link between Chargebee and an Organization.
  class ChargebeeSyncService
    SOURCE = "chargebee"

    Result = Struct.new(:created, :updated, :skipped, :errors, keyword_init: true)

    def initialize(organization)
      @organization = organization
      @results = Result.new(created: 0, updated: 0, skipped: 0, errors: [])
    end

    def sync_event(event_type, payload)
      content = payload["content"] || {}

      case event_type
      when "invoice_generated", "invoice_updated"
        sync_invoice(content["invoice"])
      when "payment_succeeded"
        sync_payment(content["transaction"], success: true)
      when "payment_failed"
        sync_payment(content["transaction"], success: false)
      when "payment_refunded"
        sync_refund(content["transaction"])
      when "credit_note_created"
        sync_credit_note(content["credit_note"])
      when "subscription_created", "subscription_renewed"
        sync_subscription(content["subscription"], content["invoice"])
      when "subscription_cancelled"
        cancel_stream(content["subscription"])
      end

      @results
    end

    private

    def sync_invoice(invoice)
      return if invoice.blank?

      upsert_billing_record(
        external_id:         invoice["id"],
        customer_id:         invoice["customer_id"],
        amount_cents:        invoice["amount_paid"] || invoice["amount_due"] || 0,
        currency:            invoice["currency_code"] || "USD",
        billing_period_start: parse_ts(invoice["term_starts"]),
        billing_period_end:   parse_ts(invoice["term_ends"]),
        flagged:             invoice["status"] == "payment_due",
        metadata:            invoice.slice("subscription_id", "status", "invoice_number")
      )
    end

    def sync_payment(transaction, success:)
      return if transaction.blank?

      upsert_billing_record(
        external_id:         "txn_#{transaction['id']}",
        customer_id:         transaction["customer_id"],
        amount_cents:        transaction["amount"],
        currency:            transaction["currency_code"] || "USD",
        billing_period_start: parse_ts(transaction["date"]),
        billing_period_end:   parse_ts(transaction["date"]),
        flagged:             !success,
        discrepancy_reason:  success ? nil : transaction["error_text"],
        metadata:            transaction.slice("payment_method", "type", "invoice_id")
      )
    end

    def sync_refund(transaction)
      return if transaction.blank?

      upsert_billing_record(
        external_id:         "refund_#{transaction['id']}",
        customer_id:         transaction["customer_id"],
        amount_cents:        -(transaction["amount"].abs),
        currency:            transaction["currency_code"] || "USD",
        billing_period_start: parse_ts(transaction["date"]),
        billing_period_end:   parse_ts(transaction["date"]),
        flagged:             false,
        metadata:            transaction.slice("reference_number", "type")
      )
    end

    def sync_credit_note(credit_note)
      return if credit_note.blank?

      upsert_billing_record(
        external_id:         "cn_#{credit_note['id']}",
        customer_id:         credit_note["customer_id"],
        amount_cents:        -(credit_note["amount_allocated"].to_i),
        currency:            credit_note["currency_code"] || "USD",
        billing_period_start: parse_ts(credit_note["date"]),
        billing_period_end:   parse_ts(credit_note["date"]),
        flagged:             false,
        metadata:            credit_note.slice("type", "subscription_id", "reason_code")
      )
    end

    def sync_subscription(subscription, invoice)
      # Link or create a RevenueStream for this subscription
      stream = RevenueStream.unscoped.find_or_initialize_by(
        organization: @organization,
        chargebee_subscription_id: subscription["id"]
      )
      stream.update!(
        name:        subscription["plan_id"] || subscription["id"],
        status:      subscription["status"] == "active" ? "active" : "inactive",
        stream_type: "subscription"
      )

      sync_invoice(invoice) if invoice.present?
    end

    def cancel_stream(subscription)
      stream = RevenueStream.unscoped.find_by(
        organization: @organization,
        chargebee_subscription_id: subscription["id"]
      )
      stream&.update!(status: "churned")
    end

    def upsert_billing_record(external_id:, **attrs)
      existing = BillingRecord.unscoped.find_by(
        organization: @organization,
        source: SOURCE,
        external_id:
      )

      full_attrs = attrs.merge(
        organization: @organization,
        source:       SOURCE,
        external_id:,
        discrepancy:  attrs[:discrepancy_reason].present?,
        metadata:     attrs[:metadata].to_json
      )

      if existing
        existing.update!(full_attrs.except(:organization, :source, :external_id))
        @results.updated += 1
      else
        BillingRecord.create!(full_attrs)
        @results.created += 1
      end
    rescue ActiveRecord::RecordInvalid => e
      @results.errors << { id: external_id, error: e.message }
    end

    def parse_ts(epoch)
      return nil unless epoch.present?

      Time.zone.at(epoch.to_i)
    end
  end
end
