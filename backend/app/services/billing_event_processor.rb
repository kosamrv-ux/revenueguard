# frozen_string_literal: true

# BillingEventProcessor handles the full lifecycle of an inbound billing event:
# normalization, deduplication, persistence, and downstream fan-out.
#
# Extracted from the webhook controllers (ProcessStripeEventJob and
# ProcessChargebeeEventJob) in April 2026 to eliminate ~200 lines of duplicated
# logic between the two job classes.
#
# Responsibilities:
#   1. Normalize raw provider payload to a canonical BillingRecord attribute hash
#      (delegated to BillingEventNormalizer)
#   2. Idempotency check: return existing record if external_event_id already processed
#   3. Persist BillingRecord within a transaction
#   4. Invalidate the org's QueryCache so the next dashboard request gets fresh data
#   5. Emit a Kafka event for async downstream consumers (ML pipeline, ClickHouse sync)
#   6. Structured audit log for billing events touching large amounts (> $10k)
#
# Error handling:
#   - ActiveRecord::RecordInvalid: validation failure → logged and re-raised
#     (job retries with backoff; duplicate events are caught by idempotency check)
#   - Kafka publish failures: non-fatal, logged as warning; event is not lost
#     (ClickHouse sync has a fallback CDC path via PostgreSQL WAL)
#
# Usage:
#   result = BillingEventProcessor.call(
#     provider: "stripe",
#     organization: org,
#     raw_payload: event_hash
#   )
#   result.record      # => BillingRecord
#   result.duplicate?  # => true if event was already processed
class BillingEventProcessor
  Result = Struct.new(:record, :duplicate, keyword_init: true) do
    def duplicate? = duplicate
    def persisted? = !duplicate
  end

  LARGE_AMOUNT_THRESHOLD_CENTS = 1_000_000   # $10,000 — trigger audit log

  def self.call(provider:, organization:, raw_payload:)
    new(provider: provider, organization: organization, raw_payload: raw_payload).call
  end

  def initialize(provider:, organization:, raw_payload:)
    @provider     = provider
    @organization = organization
    @raw_payload  = raw_payload
  end

  def call
    attrs = normalize_payload
    return Result.new(record: existing_record(attrs), duplicate: true) if duplicate?(attrs)

    record = persist!(attrs)
    fan_out(record)

    Result.new(record: record, duplicate: false)
  end

  private

  def normalize_payload
    BillingEventNormalizer.new(@provider, @raw_payload).normalize
  end

  def existing_record(attrs)
    @organization.billing_records.find_by(
      external_event_id: attrs[:external_event_id],
      provider:          @provider
    )
  end

  def duplicate?(attrs)
    @organization.billing_records.exists?(
      external_event_id: attrs[:external_event_id],
      provider:          @provider
    )
  end

  def persist!(attrs)
    @organization.billing_records.create!(attrs.merge(
      organization_id: @organization.id,
      provider:        @provider,
      raw_payload:     @raw_payload
    ))
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error(
      event:    "billing_event_persist_failed",
      org_id:   @organization.id,
      provider: @provider,
      error:    e.message,
      attrs:    attrs.except(:raw_payload).inspect
    )
    raise
  end

  def fan_out(record)
    # 1. Invalidate QueryCache for this org (next dashboard request gets fresh MRR)
    QueryCache.invalidate!(org_id: @organization.id, namespace: :mrr)
    QueryCache.invalidate!(org_id: @organization.id, namespace: :dashboard)

    # 2. Publish to Kafka for async downstream consumers
    publish_to_kafka(record)

    # 3. Audit log for large transactions
    if record.amount_cents.abs >= LARGE_AMOUNT_THRESHOLD_CENTS
      AuditLogger.log(
        event:    "billing.large_transaction",
        org:      @organization,
        resource: record,
        severity: :info,
        metadata: {
          amount_cents:      record.amount_cents,
          event_type:        record.event_type,
          external_event_id: record.external_event_id,
          provider:          @provider
        }
      )
    end
  end

  def publish_to_kafka(record)
    KafkaProducer.publish(
      topic:   "billing-events",
      key:     @organization.id.to_s,
      payload: {
        event_id:        record.id,
        org_id:          @organization.id,
        external_id:     record.external_event_id,
        provider:        record.provider,
        event_type:      record.event_type,
        amount_cents:    record.amount_cents,
        currency:        record.currency,
        occurred_at:     record.event_occurred_at.iso8601
      }
    )
  rescue StandardError => e
    Rails.logger.warn(
      event:    "kafka_publish_failed",
      org_id:   @organization.id,
      record_id: record.id,
      error:    e.message
    )
    # Non-fatal: ClickHouse has CDC fallback via PostgreSQL WAL + Debezium
  end
end
