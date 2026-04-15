# frozen_string_literal: true

# Sidekiq server and client configuration.
# Middleware stack, error handling, Redis connection, and cron schedule.

require "sidekiq"
require "sidekiq-cron"

redis_config = {
  url:                ENV.fetch("REDIS_URL", "redis://localhost:6379/1"),
  # Pool sized to concurrency + 5 buffer connections
  size:               (ENV.fetch("SIDEKIQ_CONCURRENCY", 10).to_i + 5),
  connect_timeout:    2,
  read_timeout:       5,
  write_timeout:      5,
  reconnect_attempts: 3,
  ssl:                ENV.fetch("REDIS_SSL", "false") == "true",
  ssl_params:         { verify_mode: OpenSSL::SSL::VERIFY_PEER }
}

Sidekiq.configure_server do |config|
  config.redis = redis_config

  # -----------------------------------------------
  # Scheduled jobs (sidekiq-cron)
  # -----------------------------------------------

  Sidekiq::Cron::Job.load_from_hash(
    "nightly_cache_warm" => {
      "cron"  => "0 2 * * *",
      "class" => "WarmAnalyticsCacheJob",
      "queue" => "cache_warming",
      "description" => "Warm QueryCache for all active organizations"
    },
    "nightly_churn_risk" => {
      "cron"  => "0 3 * * *",
      "class" => "ComputeChurnRiskAllOrgsJob",
      "queue" => "cache_warming",
      "description" => "Compute churn risk scores for all active organizations"
    },
    "weekly_reconciliation" => {
      "cron"  => "0 6 * * 1",
      "class" => "WeeklyReconciliationJob",
      "queue" => "report_generation",
      "description" => "Weekly billing reconciliation"
    },
    "daily_mrr_snapshot" => {
      "cron"  => "5 0 * * *",
      "class" => "MrrSnapshotJob",
      "queue" => "report_generation",
      "description" => "Daily MRR snapshot for trend tracking"
    },
    "daily_purge_payloads" => {
      "cron"  => "0 4 * * *",
      "class" => "PurgeRawPayloadsJob",
      "queue" => "default",
      "description" => "Purge raw_payload column from billing records > 90 days"
    }
  )

  # -----------------------------------------------
  # Error handlers
  # -----------------------------------------------

  config.error_handlers << proc do |ex, context|
    Sentry.capture_exception(ex, extra: { sidekiq_context: context })
  end

  # -----------------------------------------------
  # Lifecycle hooks
  # -----------------------------------------------

  config.on(:startup) do
    Rails.logger.info(event: "sidekiq_started", concurrency: config.concurrency)
  end

  config.on(:quiet)    { Rails.logger.info(event: "sidekiq_quieted") }
  config.on(:shutdown) { Rails.logger.info(event: "sidekiq_shutdown") }
end

Sidekiq.configure_client do |config|
  config.redis = redis_config
end
