# frozen_string_literal: true

# Processes a Stripe webhook event that was received and validated by the webhooks controller.
# This job:
#   1. Normalizes the raw Stripe payload into a canonical BillingEventPayload
#   2. Upserts a BillingRecord in PostgreSQL (idempotent via external_event_id uniqueness)
#   3. Publishes the event to Kafka for downstream consumers (ClickHouse, ML detector)
class ProcessStripeEventJob < ApplicationJob
  queue_as :billing_ingestion
  sidekiq_options retry: 5, dead: true

  def perform(organization_id:, event_id:, event_type:, payload:)
    organization = Organization.find(organization_id)

    payload_obj = BillingEventNormalizer.normalize(
      provider: "stripe",
      payload: payload
    )

    # Upsert BillingRecord — idempotent
    record = upsert_billing_record(organization, payload_obj)

    # Produce to Kafka (fire-and-forget with error handling)
    produce_to_kafka(record, payload_obj, payload)

    Rails.logger.info(
      "[ProcessStripeEventJob] Processed event_id=#{event_id} " \
      "type=#{event_type} org=#{organization_id} record_id=#{record.id}"
    )
  rescue BillingEventNormalizer::NormalizationError => e
    Rails.logger.error("[ProcessStripeEventJob] Normalization failed for #{event_id}: #{e.message}")
    raise  # Re-raise so Sidekiq can retry/dead-letter
  rescue ActiveRecord::RecordNotUnique
    # Duplicate delivery — idempotency handled at DB level
    Rails.logger.info("[ProcessStripeEventJob] Duplicate event ignored: #{event_id}")
  end

  private

  def upsert_billing_record(organization, payload_obj)
    revenue_stream = find_matching_revenue_stream(organization, payload_obj)

    organization.billing_records.create_or_find_by(
      external_event_id: payload_obj.external_event_id,
      provider: payload_obj.provider
    ) do |record|
      record.revenue_stream     = revenue_stream
      record.event_type         = payload_obj.event_type
      record.amount_cents       = payload_obj.amount_cents
      record.currency           = payload_obj.currency
      record.customer_id        = payload_obj.customer_id
      record.subscription_id    = payload_obj.subscription_id
      record.invoice_id         = payload_obj.invoice_id
      record.product_id         = payload_obj.product_id
      record.plan_id            = payload_obj.plan_id
      record.billing_period_start = payload_obj.billing_period_start
      record.billing_period_end   = payload_obj.billing_period_end
      record.event_occurred_at  = payload_obj.event_occurred_at
      record.received_at        = Time.current
      record.metadata           = payload_obj.metadata
    end
  end

  def find_matching_revenue_stream(organization, payload_obj)
    organization.revenue_streams.active.for_provider("stripe").find do |stream|
      stream.matches_product?(payload_obj.product_id.to_s)
    end || organization.revenue_streams.active.primary.first
  end

  def produce_to_kafka(record, payload_obj, raw_payload)
    Karafka.producer.produce_async(
      topic: ENV.fetch("KAFKA_TOPIC_BILLING_EVENTS", "billing.events.v1"),
      key: record.subscription_id.to_s.presence || record.organization_id.to_s,
      payload: {
        billing_record_id: record.id,
        organization_id: record.organization_id,
        revenue_stream_id: record.revenue_stream_id,
        external_event_id: payload_obj.external_event_id,
        provider: payload_obj.provider,
        event_type: payload_obj.event_type,
        amount_cents: payload_obj.amount_cents,
        currency: payload_obj.currency,
        customer_id: payload_obj.customer_id,
        subscription_id: payload_obj.subscription_id,
        event_occurred_at: payload_obj.event_occurred_at.iso8601,
        received_at: Time.current.iso8601
      }.to_json
    )
  rescue WaterDrop::Errors::ProduceError => e
    # Log Kafka produce failure but don't fail the job — the record is already in PG
    Rails.logger.error("[ProcessStripeEventJob] Kafka produce failed: #{e.message}")
    Sentry.capture_exception(e) if defined?(Sentry)
  end
end
