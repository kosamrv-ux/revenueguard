# frozen_string_literal: true

# MrrSnapshotJob runs on the first of each month and persists the previous
# month's final MRR figures to ClickHouse for long-term trend analytics.
class MrrSnapshotJob < ApplicationJob
  queue_as :analytics
  sidekiq_options retry: 2

  def perform
    period_start = Date.current.prev_month.beginning_of_month
    period_end   = Date.current.prev_month.end_of_month

    Organization.find_each do |org|
      result = MrrCalculator.call(
        organization: org,
        period: period_start..period_end
      )

      # Write to ClickHouse mrr_snapshots table
      ClickhouseRecord.connection.insert(
        "mrr_snapshots",
        [
          {
            organization_id: org.id,
            period_month:    period_start.iso8601,
            mrr:             result[:mrr],
            new_mrr:         result[:new_mrr],
            expansion_mrr:   result[:expansion_mrr],
            contraction_mrr: result[:contraction_mrr],
            churned_mrr:     result[:churned_mrr],
            net_mrr_change:  result[:net_mrr_change],
            snapshot_at:     Time.current
          }
        ]
      )

      Rails.logger.info(
        event: "mrr_snapshot_persisted",
        organization_id: org.id,
        period: period_start.iso8601,
        mrr: result[:mrr]
      )
    end
  end
end
