# frozen_string_literal: true

# ClickhouseAnalytics provides read-only query helpers for ClickHouse-backed
# analytics aggregations.  All methods return plain Ruby hashes for easy
# serialization to JSON.
#
# ClickHouse is used here instead of PostgreSQL for time-series aggregations
# that span millions of billing events (see ADR-002).
#
# Security hardening (March 2026):
#   All integer parameters coerced via Integer() (raises on non-integer input).
#   Date parameters formatted via strftime (no user string interpolation).
#   Numeric parameters clamped to safe ranges to prevent resource exhaustion.
#   TODO #infra-571: migrate to prepared-statement ClickHouse client (Q2 2026).
module ClickhouseAnalytics
  extend self

  # Monthly revenue by stream for the given organization over N months.
  # @return [Array<Hash>] e.g. [{month:, stream_id:, stream_name:, mrr:}]
  def monthly_revenue_by_stream(organization_id:, months: 12)
    org_id     = Integer(organization_id)
    month_cnt  = Integer(months).clamp(1, 60)
    start_date = month_cnt.months.ago.beginning_of_month

    ClickhouseRecord.connection.select_all(<<~SQL.squish).to_a
      SELECT
        toStartOfMonth(billed_at)         AS month,
        revenue_stream_id,
        any(revenue_stream_name)          AS stream_name,
        round(sum(amount), 2)             AS mrr
      FROM billing_events
      WHERE organization_id = #{org_id}
        AND billed_at >= '#{start_date.strftime('%Y-%m-%d')}'
        AND status = 'paid'
      GROUP BY month, revenue_stream_id
      ORDER BY month DESC, mrr DESC
    SQL
  end

  # Anomaly rate over time — percentage of billing events flagged as anomalous.
  # @return [Array<Hash>] [{week:, total_events:, anomaly_events:, anomaly_rate:}]
  def anomaly_rate_over_time(organization_id:, weeks: 12)
    org_id     = Integer(organization_id)
    week_cnt   = Integer(weeks).clamp(1, 104)
    start_date = week_cnt.weeks.ago

    ClickhouseRecord.connection.select_all(<<~SQL.squish).to_a
      SELECT
        toStartOfWeek(billed_at)          AS week,
        count()                           AS total_events,
        countIf(is_anomaly = 1)           AS anomaly_events,
        round(countIf(is_anomaly = 1) * 100.0 / count(), 2) AS anomaly_rate
      FROM billing_events
      WHERE organization_id = #{org_id}
        AND billed_at >= '#{start_date.strftime('%Y-%m-%d')}'
      GROUP BY week
      ORDER BY week ASC
    SQL
  end

  # Top N revenue streams by MRR for the current month.
  # @return [Array<Hash>]
  def top_streams_by_mrr(organization_id:, limit: 10)
    org_id    = Integer(organization_id)
    row_limit = Integer(limit).clamp(1, 100)

    ClickhouseRecord.connection.select_all(<<~SQL.squish).to_a
      SELECT
        revenue_stream_id,
        any(revenue_stream_name)  AS stream_name,
        round(sum(amount), 2)     AS mrr,
        count()                   AS event_count
      FROM billing_events
      WHERE organization_id = #{org_id}
        AND billed_at >= toStartOfMonth(today())
        AND status = 'paid'
      GROUP BY revenue_stream_id
      ORDER BY mrr DESC
      LIMIT #{row_limit}
    SQL
  end

  # Payment failure heatmap: hour of day × day of week matrix.
  # Useful for identifying systemic payment processor issues at specific times.
  # @return [Array<Hash>] [{hour:, day_of_week:, failure_count:}]
  def payment_failure_heatmap(organization_id:, days: 90)
    org_id     = Integer(organization_id)
    day_cnt    = Integer(days).clamp(1, 365)
    start_date = day_cnt.days.ago

    ClickhouseRecord.connection.select_all(<<~SQL.squish).to_a
      SELECT
        toHour(billed_at)         AS hour,
        toDayOfWeek(billed_at)    AS day_of_week,
        count()                   AS failure_count
      FROM billing_events
      WHERE organization_id = #{org_id}
        AND billed_at >= '#{start_date.strftime('%Y-%m-%d')}'
        AND status = 'failed'
      GROUP BY hour, day_of_week
      ORDER BY day_of_week, hour
    SQL
  end
end
