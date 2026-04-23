# frozen_string_literal: true

# WebhookDeliveryJob — delivers a single event payload to a WebhookEndpoint.
#
# Retry strategy:
#   * Up to 5 attempts with exponential back-off (Sidekiq default).
#   * On permanent failure the delivery attempt record is marked failed.
#   * After 3 consecutive failures for the same endpoint, the endpoint is
#     auto-disabled and the org is notified via email.
#
# Security:
#   * Payload is signed with HMAC-SHA256; signature is in X-RevenuGuard-Signature.
#   * Delivery timeout: 10 s.
class WebhookDeliveryJob < ApplicationJob
  queue_as :webhooks
  sidekiq_options retry: 5, backtrace: true

  DELIVERY_TIMEOUT = 10 # seconds
  MAX_CONSECUTIVE_FAILURES = 3

  def perform(endpoint_id, event_type, payload_json)
    endpoint = WebhookEndpoint.find(endpoint_id)
    return unless endpoint.reload.disabled_at.nil?

    signature = endpoint.sign(payload_json)

    response = HTTParty.post(
      endpoint.url,
      headers: {
        "Content-Type"                => "application/json",
        "X-RevenueGuard-Event"        => event_type,
        "X-RevenueGuard-Signature"    => "sha256=#{signature}",
        "X-RevenueGuard-Delivery-Id"  => SecureRandom.uuid,
        "User-Agent"                  => "RevenueGuard-Webhooks/1.0"
      },
      body:    payload_json,
      timeout: DELIVERY_TIMEOUT
    )

    record_attempt(endpoint:, event_type:, success: response.success?, http_status: response.code)

    unless response.success?
      check_and_disable_endpoint(endpoint)
      raise "Webhook delivery failed: HTTP #{response.code} from #{endpoint.url}"
    end
  rescue HTTParty::Error, Net::OpenTimeout, Net::ReadTimeout => e
    record_attempt(endpoint: WebhookEndpoint.find_by(id: endpoint_id),
                   event_type:, success: false, http_status: nil, error: e.message)
    raise
  end

  private

  def record_attempt(endpoint:, event_type:, success:, http_status:, error: nil)
    return unless endpoint

    endpoint.webhook_delivery_attempts.create!(
      event_type:,
      success:,
      http_status:,
      error_message: error,
      attempted_at:  Time.current
    )
  end

  def check_and_disable_endpoint(endpoint)
    recent_failures = endpoint.webhook_delivery_attempts
                               .where(success: false)
                               .order(attempted_at: :desc)
                               .limit(MAX_CONSECUTIVE_FAILURES)
                               .count

    return unless recent_failures >= MAX_CONSECUTIVE_FAILURES

    endpoint.disable!
    WebhookEndpointMailer.auto_disabled(endpoint).deliver_later
  end
end
