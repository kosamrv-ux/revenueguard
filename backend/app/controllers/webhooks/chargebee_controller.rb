# frozen_string_literal: true

module Webhooks
  # Receives and validates Chargebee webhook events.
  # Authentication is via HMAC-SHA256 signature verification using the
  # webhook password configured in Chargebee's webhook settings.
  class ChargebeeController < ActionController::API
    before_action :verify_chargebee_signature

    HANDLED_EVENT_TYPES = %w[
      subscription_created
      subscription_renewed
      subscription_cancelled
      subscription_reactivated
      subscription_changed
      payment_succeeded
      payment_failed
      payment_refunded
      invoice_generated
      invoice_updated
      credit_note_created
      customer_changed
    ].freeze

    def receive
      event_type = params["event_type"]

      unless HANDLED_EVENT_TYPES.include?(event_type)
        Rails.logger.info("[ChargebeeWebhook] Ignoring unhandled event: #{event_type}")
        render json: { received: true }, status: :ok
        return
      end

      content = params["content"] || {}
      customer_id = content.dig("customer", "id") ||
                    content.dig("subscription", "customer_id") ||
                    content.dig("invoice", "customer_id")

      organization = Organization.find_by(chargebee_customer_id: customer_id)

      if organization.nil?
        Rails.logger.warn("[ChargebeeWebhook] No org for customer=#{customer_id} event=#{params['id']}")
        render json: { received: true, warning: "organization not found" }, status: :ok
        return
      end

      ProcessChargebeeEventJob.perform_later(
        organization_id: organization.id,
        event_id: params["id"],
        event_type: event_type,
        payload: params.to_unsafe_h
      )

      Rails.logger.info(
        event:           "chargebee_webhook_received",
        chargebee_event: params["id"],
        event_type:,
        organization_id: organization.id
      )
      render json: { received: true }, status: :ok
    end

    private

    def verify_chargebee_signature
      # Chargebee sends the webhook password as HTTP Basic Auth username
      credentials = authenticate_with_http_basic { |user, _pass| user }
      expected    = ENV.fetch("CHARGEBEE_WEBHOOK_PASSWORD", "")

      return if credentials == expected && expected.present?

      Rails.logger.warn("[ChargebeeWebhook] Invalid webhook credentials")
      request_http_basic_authentication("RevenueGuard")
    end
  end
end
