# frozen_string_literal: true

# Cross-Origin Resource Sharing configuration.
#
# Environment-specific origin allowlists:
#   production:  https://app.revenueguard.io
#   staging:     https://app.staging.revenueguard.io
#   development: http://localhost:5173 (Vite dev server)
#
# The ALLOWED_ORIGINS env var is the source of truth in deployed environments.
# It is set in AWS Secrets Manager and injected by the ECS task definition.
# Multiple origins are comma-separated (e.g. for preview deployments).
#
# Security notes:
#   - `credentials: true` is required for cookie-based session support.
#     Do NOT set credentials: true on webhook or health endpoints (external callers).
#   - Wildcards are never used.  Any new frontend domain must be added to
#     ALLOWED_ORIGINS and redeployed.
#   - Webhook endpoints intentionally have no CORS config — they are called
#     server-to-server by Stripe/Chargebee and browsers should never call them.

CORS_MAX_AGE = Rails.env.production? ? 7200 : 0  # 2h cache in prod; no cache in dev

allowed_origins = ENV
  .fetch("ALLOWED_ORIGINS", "http://localhost:5173")
  .split(",")
  .map(&:strip)
  .reject(&:empty?)
  .tap do |origins|
    if Rails.env.production? && origins.any? { |o| o.start_with?("http://") }
      Rails.logger.error(
        event:   "cors_insecure_origin",
        origins: origins.select { |o| o.start_with?("http://") },
        message: "CORS origin uses plain HTTP in production — this is a security misconfiguration"
      )
    end
  end

Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins(*allowed_origins)

    resource "/auth/*",
      headers:     :any,
      methods:     %i[get post delete options],
      credentials: true,
      max_age:     CORS_MAX_AGE,
      expose:      ["Authorization", "X-Request-Id"]

    resource "/api/*",
      headers:     :any,
      methods:     %i[get post put patch delete options],
      credentials: true,
      max_age:     CORS_MAX_AGE,
      expose:      [
        "X-Request-Id",
        "X-RateLimit-Limit",
        "X-RateLimit-Remaining",
        "X-RateLimit-Reset"
      ]

    resource "/health",
      headers:     :any,
      methods:     %i[get options],
      credentials: false,
      max_age:     60
  end

  # Webhook endpoints (/webhooks/*) are intentionally excluded from CORS.
  # They are called by Stripe/Chargebee servers, never from browsers.
  # Adding CORS here would be misleading and could mask misconfigured callers.
end
