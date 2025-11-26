# frozen_string_literal: true

class ProcessChargebeeEventJob < ApplicationJob
  queue_as :billing_ingestion
  sidekiq_options retry: 5, dead: true

  def perform(organization_id:, event_id:, event_type:, payload:)
    organization = Organization.find(organization_id)

    payload_obj = BillingEventNormalizer.normalize(
      provider: "chargebee",
      payload: payload
    )

    revenue_stream = find_matching_revenue_stream(organization, payload_obj)

    organization.billing_records.create_or_find_by!(
      external_event_id: payload_obj.external_event_id,
      provider: payload_obj.provider
    ) do |record|
      record.revenue_stream       = revenue_stream
      record.event_type           = payload_obj.event_type
      record.amount_cents         = payload_obj.amount_cents
      record.currency             = payload_obj.currency
      record.customer_id          = payload_obj.customer_id
      record.subscription_id      = payload_obj.subscription_id
      record.invoice_id           = payload_obj.invoice_id
      record.product_id           = payload_obj.product_id
      record.plan_id              = payload_obj.plan_id
      record.billing_period_start = payload_obj.billing_period_start
      record.billing_period_end   = payload_obj.billing_period_end
      record.event_occurred_at    = payload_obj.event_occurred_at
      record.received_at          = Time.current
      record.metadata             = payload_obj.metadata
    end

    Rails.logger.info("[ProcessChargebeeEventJob] event=#{event_id} type=#{event_type} org=#{organization_id}")
  rescue BillingEventNormalizer::NormalizationError => e
    Rails.logger.error("[ProcessChargebeeEventJob] Normalization failed #{event_id}: #{e.message}")
    raise
  rescue ActiveRecord::RecordNotUnique
    Rails.logger.info("[ProcessChargebeeEventJob] Duplicate event ignored: #{event_id}")
  end

  private

  def find_matching_revenue_stream(organization, payload_obj)
    organization.revenue_streams.active.for_provider("chargebee").first ||
      organization.revenue_streams.active.primary.first
  end
end
