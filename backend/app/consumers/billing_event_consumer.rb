# frozen_string_literal: true

module Consumers
  # Consumes billing events from the billing.events.v1 Kafka topic.
  # Responsibilities:
  #   - Update billing_records.processed = true
  #   - Batch insert raw events into ClickHouse for analytics
  #   - Trigger downstream processing via Sidekiq
  class BillingEventConsumer < ApplicationConsumer
    CLICKHOUSE_BATCH_SIZE = 500

    def consume
      billing_record_ids = messages.map { |msg| msg.payload["billing_record_id"] }.compact

      Rails.logger.info(
        "[BillingEventConsumer] Processing #{messages.count} events, " \
        "billing_record_ids: #{billing_record_ids.first(5).inspect}..."
      )

      # Mark billing records as processed in PostgreSQL
      mark_records_processed(billing_record_ids)

      # Batch insert into ClickHouse for analytics
      insert_into_clickhouse(messages)

      Rails.logger.info("[BillingEventConsumer] Committed #{messages.count} events")
    rescue StandardError => e
      Rails.logger.error("[BillingEventConsumer] Error processing batch: #{e.class} — #{e.message}")
      raise  # Karafka will pause and retry with exponential backoff
    end

    private

    def mark_records_processed(billing_record_ids)
      return if billing_record_ids.empty?

      BillingRecord.where(id: billing_record_ids).update_all(processed: true)
    end

    def insert_into_clickhouse(messages)
      rows = messages.map { |msg| build_clickhouse_row(msg.payload) }.compact

      rows.each_slice(CLICKHOUSE_BATCH_SIZE) do |batch|
        ClickhouseRecord.connection.insert(
          "INSERT INTO billing_events " \
          "(event_id, org_id, revenue_stream_id, provider, event_type, amount_cents, currency, " \
          "customer_id, subscription_id, plan_id, event_occurred_at, received_at) VALUES",
          batch
        )
      end
    rescue Clickhouse::Error => e
      # Log but don't fail the consumer — PG is the authoritative store
      Rails.logger.error("[BillingEventConsumer] ClickHouse insert failed: #{e.message}")
      Sentry.capture_exception(e) if defined?(Sentry)
    end

    def build_clickhouse_row(payload)
      return nil if payload["external_event_id"].blank?

      {
        event_id:         payload["external_event_id"],
        org_id:           payload["organization_id"].to_i,
        revenue_stream_id: payload["revenue_stream_id"].to_i,
        provider:         payload["provider"],
        event_type:       payload["event_type"],
        amount_cents:     payload["amount_cents"].to_i,
        currency:         payload["currency"] || "USD",
        customer_id:      payload["customer_id"].to_s,
        subscription_id:  payload["subscription_id"].to_s,
        plan_id:          payload["plan_id"].to_s,
        event_occurred_at: payload["event_occurred_at"],
        received_at:      payload["received_at"] || Time.current.iso8601
      }
    end
  end
end
