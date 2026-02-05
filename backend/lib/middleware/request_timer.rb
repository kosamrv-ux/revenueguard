# frozen_string_literal: true

module Middleware
  # RequestTimer measures the wall-clock duration of each HTTP request and:
  #   1. Appends an X-Response-Time header (milliseconds) to every response.
  #   2. Emits a structured log line with method, path, status, and duration.
  #   3. Records the duration to MetricsCollector for Prometheus histogram.
  #
  # Inserted into the Rack stack near the top so it covers the entire
  # request lifecycle including routing and middleware overhead.
  class RequestTimer
    def initialize(app)
      @app = app
    end

    def call(env)
      t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      status, headers, body = @app.call(env)

      duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0) * 1000).round(1)
      duration_s  = (duration_ms / 1000.0).round(4)

      headers["X-Response-Time"] = "#{duration_ms}ms"

      log_request(env, status, duration_ms)
      record_metrics(env, status, duration_s)

      [status, headers, body]
    rescue StandardError => e
      # Ensure timing is recorded even on unhandled errors
      duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0) * 1000).round(1)
      log_error(env, e, duration_ms)
      raise
    end

    private

    def log_request(env, status, duration_ms)
      method = env["REQUEST_METHOD"]
      path   = env["PATH_INFO"]

      return if path == "/health" # Suppress health probe noise

      Rails.logger.info(
        event:       "http_request",
        method:      method,
        path:        path,
        status:      status,
        duration_ms: duration_ms,
        remote_ip:   env["REMOTE_ADDR"],
        user_agent:  env["HTTP_USER_AGENT"]&.truncate(120)
      )
    end

    def record_metrics(env, status, duration_s)
      MetricsCollector.record_request_duration(
        path:             sanitize_path(env["PATH_INFO"]),
        method:           env["REQUEST_METHOD"],
        status:           status.to_s,
        duration_seconds: duration_s
      )
    rescue StandardError
      nil  # Never let metrics collection break the response
    end

    def log_error(env, error, duration_ms)
      Rails.logger.error(
        event:       "http_request_error",
        method:      env["REQUEST_METHOD"],
        path:        env["PATH_INFO"],
        duration_ms: duration_ms,
        error_class: error.class.name,
        error_message: error.message.truncate(200)
      )
    end

    # Replace organization IDs and other resource IDs in paths with :id placeholder
    # to prevent high-cardinality metric labels.
    def sanitize_path(path)
      path.gsub(%r{/\d+}, "/:id")
          .gsub(%r{/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}}, "/:uuid")
    end
  end
end
