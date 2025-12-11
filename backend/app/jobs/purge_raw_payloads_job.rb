# frozen_string_literal: true

# Scheduled job to purge raw_payload from billing_records older than 90 days.
# raw_payload stores the original webhook JSON for debugging purposes but
# is not needed for long-term storage (PII concerns, storage cost).
#
# Schedule: Daily at 03:00 UTC (configured in config/sidekiq.yml under scheduler)
class PurgeRawPayloadsJob < ApplicationJob
  queue_as :default
  sidekiq_options retry: 1

  RETENTION_DAYS = 90

  def perform(dry_run: false)
    cutoff = RETENTION_DAYS.days.ago

    scope = BillingRecord.where("received_at < ?", cutoff).where.not(raw_payload: nil)
    count = scope.count

    Rails.logger.info("[PurgeRawPayloadsJob] #{dry_run ? '[DRY RUN] ' : ''}#{count} records to purge (older than #{cutoff.to_date})")

    return if dry_run

    purged = 0
    scope.in_batches(of: 1000) do |batch|
      batch.update_all(raw_payload: nil)
      purged += batch.count
      Rails.logger.debug("[PurgeRawPayloadsJob] Purged #{purged}/#{count}")
    end

    Rails.logger.info("[PurgeRawPayloadsJob] Purge complete: #{purged} records cleared")
    purged
  end
end
