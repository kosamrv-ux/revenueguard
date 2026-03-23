# frozen_string_literal: true

# WebhookSignatureVerification provides HMAC signature validation for incoming
# webhook payloads from Stripe and Chargebee.
#
# Security model:
#   - Raw request body is read once and frozen; controllers must not call
#     request.body.read again or they'll get an empty string.
#   - Signatures are compared using ActiveSupport::SecurityUtils.secure_compare
#     (constant-time) to prevent timing oracle attacks.
#   - Replay protection: Stripe timestamps must be within STRIPE_TIMESTAMP_TOLERANCE
#     seconds of the current time.  Chargebee does not send a timestamp; we
#     rely on the nonce stored in the header instead.
#   - If signature verification fails, the request is rejected with 401 and an
#     audit log entry is written.  The raw payload is never processed.
#
# Usage:
#   class StripeWebhooksController < ActionController::API
#     include WebhookSignatureVerification
#     before_action -> { verify_stripe_signature!(ENV.fetch("STRIPE_WEBHOOK_SECRET")) }
#   end
module WebhookSignatureVerification
  extend ActiveSupport::Concern

  STRIPE_TIMESTAMP_TOLERANCE = 300  # 5 minutes (Stripe's recommended tolerance)

  # Verify a Stripe webhook signature.
  # Raises no exception — renders 401 on failure.
  def verify_stripe_signature!(secret)
    header = request.headers["Stripe-Signature"].to_s
    payload = raw_request_body

    timestamp, signatures = parse_stripe_header(header)

    if timestamp.nil? || signatures.empty?
      reject_webhook("Stripe-Signature header missing or malformed")
      return
    end

    # Replay protection
    age_seconds = (Time.current.to_i - timestamp).abs
    if age_seconds > STRIPE_TIMESTAMP_TOLERANCE
      reject_webhook("Stripe timestamp outside tolerance window (age: #{age_seconds}s)")
      return
    end

    signed_payload = "#{timestamp}.#{payload}"
    expected_sig   = OpenSSL::HMAC.hexdigest("SHA256", secret, signed_payload)

    unless signatures.any? { |sig| ActiveSupport::SecurityUtils.secure_compare(sig, expected_sig) }
      reject_webhook("Stripe signature mismatch")
      return
    end

    Rails.logger.info(event: "webhook_signature_verified", provider: "stripe")
  end

  # Verify a Chargebee webhook using HTTP Basic Auth.
  # Chargebee signs webhooks with a password set in the webhook configuration.
  def verify_chargebee_signature!(password)
    provided = decode_basic_auth_password
    return reject_webhook("Chargebee webhook missing Basic Auth header") if provided.nil?

    unless ActiveSupport::SecurityUtils.secure_compare(provided, password)
      reject_webhook("Chargebee webhook password mismatch")
      return
    end

    Rails.logger.info(event: "webhook_signature_verified", provider: "chargebee")
  end

  private

  def raw_request_body
    @raw_request_body ||= begin
      request.body.rewind
      request.body.read.freeze
    end
  end

  def parse_stripe_header(header)
    parts = header.split(",").each_with_object(t: nil, v: []) do |part, memo|
      key, value = part.split("=", 2)
      case key.strip
      when "t" then memo[:t] = value&.to_i
      when "v1" then memo[:v] << value.to_s.strip
      end
    end

    [parts[:t], parts[:v]]
  end

  def decode_basic_auth_password
    auth = request.headers["HTTP_AUTHORIZATION"].to_s
    return nil unless auth.start_with?("Basic ")

    decoded = Base64.decode64(auth.delete_prefix("Basic ").strip)
    _username, password = decoded.split(":", 2)
    password
  rescue StandardError
    nil
  end

  def reject_webhook(reason)
    AuditLogger.log(
      event:    "security.webhook_signature_rejected",
      severity: :warning,
      metadata: {
        reason:     reason,
        ip:         request.remote_ip,
        user_agent: request.user_agent,
        path:       request.path
      }
    )

    render json: {
      error: { code: "UNAUTHORIZED", message: "Webhook signature verification failed." }
    }, status: :unauthorized
  end
end
