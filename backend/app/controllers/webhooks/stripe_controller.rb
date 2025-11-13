# frozen_string_literal: true

module Webhooks
  # Receives and validates Stripe webhook events.
  # Authentication is via HMAC-SHA256 signature (Stripe-Signature header),
  # NOT via JWT — this endpoint is publicly reachable by Stripe.
  class StripeController < ActionController::API
    before_action :verify_stripe_signature

    HANDLED_EVENT_TYPES = %w[
      invoice.paid
      invoice.payment_failed
      invoice.created
      customer.subscription.created
      customer.subscription.updated
      customer.subscription.deleted
      charge.succeeded
      charge.failed
      charge.refunded
    ].freeze

    def receive
      event_type = stripe_event["type"]

      unless HANDLED_EVENT_TYPES.include?(event_type)
        Rails.logger.info("[StripeWebhook] Ignoring unhandled event type: #{event_type}")
        render json: { received: true }, status: :ok
        return
      end

      # Find the organization by Stripe customer ID
      customer_id = stripe_event.dig("data", "object", "customer")
      organization = Organization.find_by(stripe_customer_id: customer_id)

      if organization.nil?
        Rails.logger.warn("[StripeWebhook] No org found for customer_id=#{customer_id}, event=#{stripe_event['id']}")
        # Still return 200 — Stripe retries on non-2xx responses
        render json: { received: true, warning: "organization not found" }, status: :ok
        return
      end

      # Enqueue async processing — we must return quickly to Stripe
      ProcessStripeEventJob.perform_later(
        organization_id: organization.id,
        event_id: stripe_event["id"],
        event_type: event_type,
        payload: stripe_event.to_h
      )

      Rails.logger.info("[StripeWebhook] Enqueued event=#{stripe_event['id']} type=#{event_type} org=#{organization.id}")
      render json: { received: true }, status: :ok
    end

    private

    def verify_stripe_signature
      payload    = request.body.read
      sig_header = request.headers["HTTP_STRIPE_SIGNATURE"]
      secret     = ENV.fetch("STRIPE_WEBHOOK_SECRET")

      begin
        @stripe_event = Stripe::Webhook.construct_event(payload, sig_header, secret)
      rescue Stripe::SignatureVerificationError => e
        Rails.logger.warn("[StripeWebhook] Signature verification failed: #{e.message}")
        render json: { error: { code: "UNAUTHORIZED", message: "Invalid Stripe signature" } },
          status: :unauthorized
        nil
      rescue JSON::ParserError => e
        Rails.logger.error("[StripeWebhook] JSON parse error: #{e.message}")
        render json: { error: { code: "BAD_REQUEST", message: "Invalid JSON payload" } },
          status: :bad_request
        nil
      end
    end

    def stripe_event
      @stripe_event
    end
  end
end
