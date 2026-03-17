# frozen_string_literal: true

# Security headers middleware configuration.
#
# Applied via Rack middleware (before Rails routing) so headers are set on
# every response including 404s, 422s, and Rack::Attack throttle responses.
#
# Headers configured:
#   Content-Security-Policy:   Strict policy for API (no HTML content served)
#   Strict-Transport-Security: HSTS with 1-year max-age and preload
#   X-Content-Type-Options:    Prevent MIME sniffing
#   X-Frame-Options:           Deny framing (API, not embeddable)
#   X-XSS-Protection:          Disable XSS auditor (deprecated; use CSP instead)
#   Referrer-Policy:           Strict origin to prevent leaking API paths
#   Permissions-Policy:        Disable all browser feature APIs (API server)
#   Cache-Control:             Private by default; controllers may override
#
# Environment overrides:
#   Development:  HSTS and CSP upgrade-insecure-requests disabled (HTTP dev server)
#   Staging:      Full headers but HSTS preload not enabled
#   Production:   All headers at maximum strictness

Rails.application.config.middleware.insert_before 0, Rack::Builder do
  use(Class.new do
    SECURITY_HEADERS = {
      # CSP for a JSON API: default-src none prevents any resource loading.
      # If we ever serve an admin HTML page, this must be reviewed.
      "Content-Security-Policy" =>
        "default-src 'none'; frame-ancestors 'none'; form-action 'none'",

      "X-Content-Type-Options"  => "nosniff",
      "X-Frame-Options"         => "DENY",

      # XSS auditor is deprecated and can cause false positives.
      # Modern browsers rely on CSP instead.
      "X-XSS-Protection"        => "0",

      "Referrer-Policy"         => "strict-origin-when-cross-origin",

      # Disable all powerful browser features — this is an API server,
      # none of these are needed.
      "Permissions-Policy" =>
        "accelerometer=(), ambient-light-sensor=(), camera=(), " \
        "display-capture=(), geolocation=(), gyroscope=(), " \
        "magnetometer=(), microphone=(), payment=(), usb=()",

      # Default cache headers: do not cache API responses.
      # Individual controllers may override (e.g. public asset endpoints).
      "Cache-Control" => "no-store"
    }.freeze

    HSTS_HEADER = if Rails.env.production?
      # 1 year max-age, include subdomains, preload-ready
      "max-age=31536000; includeSubDomains; preload"
    elsif Rails.env.staging? rescue nil
      "max-age=86400; includeSubDomains"
    end

    def initialize(app)
      @app = app
    end

    def call(env)
      status, headers, body = @app.call(env)

      SECURITY_HEADERS.each do |name, value|
        headers[name] ||= value
      end

      # HSTS only over HTTPS
      if HSTS_HEADER && env["HTTPS"] == "on" || env["HTTP_X_FORWARDED_PROTO"] == "https"
        headers["Strict-Transport-Security"] ||= HSTS_HEADER
      end

      [status, headers, body]
    end
  end)
end
