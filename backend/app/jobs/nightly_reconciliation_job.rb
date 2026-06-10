# frozen_string_literal: true

# NightlyReconciliationJob — runs a full billing reconciliation for every
# active organization once per day, typically at 02:00 UTC.
#
# Scheduled via Sidekiq-Cron. Each org is processed in a separate child job
# (ReconcileOrgJob) so a single org failure does not block others.
#
# Added in June 2026 after a customer discovered a 72-hour gap in their
# ClickHouse analytics caused by a missed Chargebee webhook delivery window.
# Nightly full-sweep ensures analytics are consistent even when real-time
# webhooks fail.
class NightlyReconciliationJob < ApplicationJob
  queue_as :low_priority
  sidekiq_options retry: 2

  # Lookback window: re-process the last N days to catch webhook gaps
  LOOKBACK_DAYS = 3

  def perform
    active_orgs = Organization.where(plan: %w[growth enterprise])
                               .where("nightly_reconciliation_enabled = true OR plan = 'enterprise'")

    Rails.logger.info(
      event:   "nightly_reconciliation_started",
      org_count: active_orgs.count,
      lookback_days: LOOKBACK_DAYS
    )

    active_orgs.find_each do |org|
      ReconcileOrgJob.perform_later(
        org_id:       org.id,
        from_date:    LOOKBACK_DAYS.days.ago.to_date.iso8601,
        to_date:      Date.current.iso8601,
        triggered_by: "nightly_cron"
      )
    end
  end
end
