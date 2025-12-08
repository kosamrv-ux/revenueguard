# frozen_string_literal: true

# Performance optimization migration: adds missing indexes based on query analysis
# from the first weeks of development. These indexes were identified by reviewing
# EXPLAIN ANALYZE output on staging with production-scale seed data.
class AddIndexesForPerformance < ActiveRecord::Migration[8.0]
  def change
    # billing_records: frequently filtered by event_occurred_at + provider in dashboard queries
    add_index :billing_records, %i[organization_id provider event_occurred_at],
      name: "idx_billing_records_org_provider_occurred",
      order: { event_occurred_at: :desc }

    # billing_records: plan_id grouping for audit report analyzer
    add_index :billing_records, %i[organization_id plan_id],
      name: "idx_billing_records_org_plan"

    # anomaly_detections: common dashboard query — recent unacknowledged critical/high
    add_index :anomaly_detections, %i[organization_id severity detected_at],
      name: "idx_anomaly_detections_org_severity_detected",
      order: { detected_at: :desc }

    # alerts: pending alerts by channel for retry jobs
    add_index :alerts, %i[status channel retry_count],
      where: "status IN ('pending', 'failed')",
      name: "idx_alerts_retryable"

    # audit_reports: by period for overlap checks
    add_index :audit_reports, %i[organization_id period_start period_end],
      name: "idx_audit_reports_period"
  end
end
