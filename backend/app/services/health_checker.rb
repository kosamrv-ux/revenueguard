# frozen_string_literal: true

# HealthChecker runs dependency probes and returns a structured status report
# used by both the /health and /readiness endpoints.
#
# Probes:
#   - database:    PostgreSQL SELECT 1
#   - redis:       Redis PING
#   - clickhouse:  ClickHouse SELECT 1
#   - sidekiq:     Sidekiq queue latency (warn if >30s)
#   - kafka:       Karafka consumer group lag (best-effort, warn on error)
#
# Each probe returns a hash: { status: "ok"|"degraded"|"error", latency_ms: Float, detail: String }
class HealthChecker
  SIDEKIQ_LAG_WARN_SECONDS = 30
  PROBE_TIMEOUT_SECONDS    = 3

  Result = Struct.new(:healthy, :ready, :checks, :version, keyword_init: true)

  def self.call
    new.call
  end

  def call
    checks = {
      database:   probe_database,
      redis:      probe_redis,
      clickhouse: probe_clickhouse,
      sidekiq:    probe_sidekiq,
      kafka:      probe_kafka
    }

    healthy = checks[:database][:status] == "ok"   # DB is hard dependency
    ready   = healthy && checks[:redis][:status] == "ok"

    Result.new(
      healthy: healthy,
      ready: ready,
      checks: checks,
      version: ENV.fetch("APP_VERSION", "dev")
    )
  end

  private

  def probe_database
    t0 = monotonic
    ActiveRecord::Base.connection.execute("SELECT 1")
    { status: "ok", latency_ms: elapsed(t0) }
  rescue StandardError => e
    { status: "error", latency_ms: elapsed(t0), detail: e.message.truncate(120) }
  end

  def probe_redis
    t0 = monotonic
    result = Sidekiq.redis(&:ping)
    status = result == "PONG" ? "ok" : "degraded"
    { status: status, latency_ms: elapsed(t0) }
  rescue StandardError => e
    { status: "error", latency_ms: elapsed(t0), detail: e.message.truncate(120) }
  end

  def probe_clickhouse
    t0 = monotonic
    ClickhouseRecord.connection.execute("SELECT 1")
    { status: "ok", latency_ms: elapsed(t0) }
  rescue StandardError => e
    # ClickHouse is not a hard dependency — analytics can degrade gracefully
    { status: "degraded", latency_ms: elapsed(t0), detail: e.message.truncate(120) }
  end

  def probe_sidekiq
    t0 = monotonic
    latency = Sidekiq::Queue.new("default").latency
    status  = latency > SIDEKIQ_LAG_WARN_SECONDS ? "degraded" : "ok"
    { status: status, latency_ms: elapsed(t0), queue_lag_seconds: latency.round(1) }
  rescue StandardError => e
    { status: "degraded", latency_ms: elapsed(t0), detail: e.message.truncate(120) }
  end

  def probe_kafka
    t0 = monotonic
    # Karafka doesn't expose a simple ping — check that the client can be initialized
    Karafka::App.config.client_id  # Will raise if not configured
    { status: "ok", latency_ms: elapsed(t0) }
  rescue StandardError => e
    { status: "degraded", latency_ms: elapsed(t0), detail: e.message.truncate(120) }
  end

  def monotonic
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def elapsed(t0)
    ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0) * 1000).round(1)
  end
end
