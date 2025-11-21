# frozen_string_literal: true

# Cross-Origin Resource Sharing configuration.
# In production, ALLOWED_ORIGINS is set to the frontend domain.
# In development, the Vite dev server runs on localhost:5173.

allowed_origins = ENV.fetch("ALLOWED_ORIGINS", "http://localhost:5173").split(",").map(&:strip)

Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins(*allowed_origins)

    resource "/auth/*",
      headers: :any,
      methods: %i[get post delete options],
      credentials: true,
      expose: ["Authorization"]

    resource "/api/*",
      headers: :any,
      methods: %i[get post put patch delete options],
      credentials: true,
      expose: ["X-Request-Id", "X-RateLimit-Limit", "X-RateLimit-Remaining", "X-RateLimit-Reset"]

    resource "/health*",
      headers: :any,
      methods: %i[get options],
      credentials: false
  end

  # Webhook endpoints are not CORS-restricted — they are called by external providers
end
