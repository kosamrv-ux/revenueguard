# frozen_string_literal: true

# Health check endpoints — used by ECS/ALB and uptime monitors.
# These endpoints skip authentication.
class HealthController < ActionController::API
  def show
    render json: { status: "ok", version: ENV.fetch("APP_VERSION", "dev") }
  end

  def ready
    checks = {
      database: database_healthy?,
      redis: redis_healthy?,
      clickhouse: clickhouse_healthy?
    }

    all_healthy = checks.values.all?

    render json: {
      status: all_healthy ? "ready" : "not_ready",
      checks: checks
    }, status: all_healthy ? :ok : :service_unavailable
  end

  private

  def database_healthy?
    ActiveRecord::Base.connection.execute("SELECT 1")
    true
  rescue StandardError
    false
  end

  def redis_healthy?
    Sidekiq.redis(&:ping) == "PONG"
  rescue StandardError
    false
  end

  def clickhouse_healthy?
    ClickhouseRecord.connection.execute("SELECT 1")
    true
  rescue StandardError
    false
  end
end
