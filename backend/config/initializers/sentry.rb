# frozen_string_literal: true

# Sentry error tracking initialization for RevenueGuard.
# The SDK is loaded via the `sentry-rails` gem (see Gemfile).
# Only active when SENTRY_DSN is configured — safe to omit in development.

return unless ENV["SENTRY_DSN"].present?

Sentry.init do |config|
  config.dsn = ENV["SENTRY_DSN"]
  config.environment = Rails.env.to_s

  # Traces a sample of requests for performance monitoring.
  # Production: 0.1 (10%) to balance cost vs. coverage.
  # Staging:    1.0 (100%) for full visibility during QA.
  config.traces_sample_rate = ENV.fetch("SENTRY_TRACES_SAMPLE_RATE", Rails.env.production? ? "0.1" : "1.0").to_f

  # Profiles the sampled transactions (subset of traces)
  config.profiles_sample_rate = 0.05

  # Attach request body to exceptions — helps debug billing webhook parsing errors.
  # Limited to 4096 bytes to avoid PII leakage.
  config.send_default_pii = false
  config.max_value_length = 4096

  # Breadcrumb buffer: keep last 50 log lines per exception for context.
  config.breadcrumbs_logger = [:active_support_logger, :http_logger]
  config.max_breadcrumbs = 50

  # Release tracking — enables blame annotations in Sentry UI.
  config.release = ENV.fetch("APP_VERSION", nil)

  # Exclude common non-actionable errors.
  config.excluded_exceptions += [
    "ActiveRecord::RecordNotFound",
    "ActionController::RoutingError",
    "ActionController::BadRequest",
    "Rack::Attack::Throttle"
  ]

  # Attach organization_id, user_id, and request_id to every event.
  config.before_send = lambda do |event, _hint|
    if defined?(Current)
      event.user = {
        id: Current.user&.id,
        email: Current.user&.email
      }.compact

      event.tags = event.tags.merge({
        organization_id: Current.organization&.id,
        request_id: Current.request_id
      }.compact)
    end

    event
  end
end

Rails.logger.info("[Sentry] Error tracking initialized for environment=#{Rails.env}")
