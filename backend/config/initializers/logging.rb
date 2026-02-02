# frozen_string_literal: true

# Structured JSON logging for RevenueGuard.
# Replaces Rails' default Tagged Logging with a JSON formatter that:
#   - Emits one JSON object per log line (compatible with CloudWatch Logs Insights)
#   - Propagates request_id and organization_id through the Current attributes
#   - Includes Rails log level, timestamp, and caller location for services
#
# In development the formatter falls back to human-readable output.

module RevenueGuard
  class JsonLogFormatter < ::Logger::Formatter
    SEVERITY_MAP = {
      "DEBUG"   => "debug",
      "INFO"    => "info",
      "WARN"    => "warn",
      "ERROR"   => "error",
      "FATAL"   => "fatal",
      "UNKNOWN" => "unknown"
    }.freeze

    def call(severity, timestamp, _progname, msg)
      payload = build_payload(severity, timestamp, msg)
      "#{payload.to_json}\n"
    end

    private

    def build_payload(severity, timestamp, msg)
      base = {
        level:      SEVERITY_MAP.fetch(severity, severity.downcase),
        timestamp:  timestamp.utc.iso8601(3),
        service:    "revenueguard-api",
        version:    ENV.fetch("APP_VERSION", "dev")
      }

      # Merge Current attributes when available (inside request context)
      if defined?(Current)
        base[:request_id]      = Current.request_id if Current.try(:request_id)
        base[:organization_id] = Current.organization&.id if Current.try(:organization)
        base[:user_id]         = Current.user&.id if Current.try(:user)
      end

      # Accept pre-structured hashes from application code
      if msg.is_a?(Hash)
        base.merge(msg)
      else
        base.merge(message: msg.to_s.strip)
      end
    end
  end
end

# Apply only in production/staging; keep colorized output locally
if Rails.env.production? || ENV["JSON_LOGS"] == "true"
  logger = ActiveSupport::Logger.new($stdout)
  logger.formatter = RevenueGuard::JsonLogFormatter.new
  Rails.logger = ActiveSupport::TaggedLogging.new(logger)
end
