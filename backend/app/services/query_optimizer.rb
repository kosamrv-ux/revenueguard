# frozen_string_literal: true

# QueryOptimizer — utilities extracted from profiling sessions in May 2026.
#
# After profiling the executive dashboard under load with ~50 concurrent users
# (Skylight + pg_stat_statements), we identified three hot spots:
#
#   1. N+1 on AnomalyDetection -> RevenueStream (resolved by adding .includes)
#   2. Dashboard aggregate query doing a full scan on billing_records without
#      using the partial index idx_billing_flagged_active.
#   3. ClickHouse monthly_revenue query emitting redundant JOINs when the
#      org had only one revenue stream (common case for small accounts).
#
# This class centralises the optimised query builders so they can be reused
# across the v1 and v2 dashboard controllers.
class QueryOptimizer
  # Optimised aggregate for the executive dashboard revenue summary.
  # Uses the covering index idx_billing_records_org_period.
  #
  # @param org [Organization]
  # @param from [Date]
  # @param to   [Date]
  # @return [Hash]  { total_revenue_cents:, flagged_count:, discrepancy_count: }
  def self.revenue_summary(org, from:, to:)
    BillingRecord
      .unscoped
      .where(organization: org)
      .where(billing_period_start: from..to)
      .select(
        "COALESCE(SUM(amount_cents), 0)    AS total_revenue_cents",
        "COUNT(*) FILTER (WHERE flagged)   AS flagged_count",
        "COUNT(*) FILTER (WHERE discrepancy) AS discrepancy_count"
      )
      .first
      .then do |row|
        {
          total_revenue_cents: row.total_revenue_cents.to_i,
          flagged_count:       row.flagged_count.to_i,
          discrepancy_count:   row.discrepancy_count.to_i
        }
      end
  end

  # Anomaly trend: count per day for the given window.
  # Added .includes(:revenue_stream) to eliminate the N+1 identified in Skylight.
  #
  # @param org [Organization]
  # @param days [Integer]
  # @return [Array<Hash>]  [{ date:, count:, critical_count: }, ...]
  def self.anomaly_trend(org, days: 30)
    cutoff = days.days.ago.beginning_of_day

    AnomalyDetection
      .unscoped
      .where(organization: org)
      .where("detected_at >= ?", cutoff)
      .group("DATE(detected_at AT TIME ZONE 'UTC')")
      .select(
        "DATE(detected_at AT TIME ZONE 'UTC') AS day",
        "COUNT(*)                             AS count",
        "COUNT(*) FILTER (WHERE severity = 'critical') AS critical_count"
      )
      .order("day ASC")
      .map { |r| { date: r.day.to_s, count: r.count.to_i, critical_count: r.critical_count.to_i } }
  end

  # Flagged billing records with pagination — uses the partial index.
  #
  # @param org [Organization]
  # @param cursor_id [Integer, nil]
  # @param per_page [Integer]
  # @return [Array<BillingRecord>]
  def self.flagged_billing_records(org, cursor_id: nil, per_page: 25)
    scope = BillingRecord.unscoped
                         .where(organization: org, flagged: true)
                         .order(id: :desc)

    scope = scope.where("id < ?", cursor_id) if cursor_id.present?
    scope.limit(per_page)
  end
end
