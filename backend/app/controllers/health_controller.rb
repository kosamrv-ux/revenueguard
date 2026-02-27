# frozen_string_literal: true

# Health check endpoints — used by ECS/ALB, Kubernetes probes, and uptime monitors.
# These endpoints skip authentication.
#
# GET /health       — liveness probe: returns 200 if process is running
# GET /health/ready — readiness probe: returns 200 only when all dependencies OK
#
# Refactored in Phase 2 to use HealthChecker service, which provides per-dependency
# latency metrics and a consistent status model (ok/degraded/error).
class HealthController < ActionController::API
  # Liveness: ECS replaces the container if this returns non-200.
  # Only the process being alive matters here — skip dependency checks.
  def show
    render json: {
      status: "ok",
      version: ENV.fetch("APP_VERSION", "dev"),
      timestamp: Time.current.iso8601
    }
  end

  # Readiness: ECS stops routing traffic if this returns non-200.
  # Uses HealthChecker for comprehensive dependency probing with latency data.
  def ready
    result = HealthChecker.call

    log_health_result(result)

    render json: {
      status: result.ready ? "ready" : "not_ready",
      version: result.version,
      checks: result.checks,
      timestamp: Time.current.iso8601
    }, status: result.ready ? :ok : :service_unavailable
  end

  private

  def log_health_result(result)
    level = result.ready ? :info : :warn
    Rails.logger.public_send(level,
      event: "health_check",
      status: result.ready ? "ready" : "not_ready",
      checks: result.checks.transform_values { |c| c[:status] }
    )
  end
end
