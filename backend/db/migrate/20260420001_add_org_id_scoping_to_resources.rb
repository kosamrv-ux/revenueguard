# frozen_string_literal: true

class AddOrgIdScopingToResources < ActiveRecord::Migration[8.0]
  def change
    # Ensure all tenant-scoped tables carry a non-null org_id with FK
    tables = %i[
      revenue_streams
      billing_records
      anomaly_detections
      alerts
      audit_reports
      churn_risk_scores
      audit_logs
    ]

    tables.each do |table|
      next if column_exists?(table, :org_id)

      add_reference table, :organization, foreign_key: true, null: false,
                    index: { name: "idx_#{table}_org_id" }
    end

    # Composite indexes for common tenant-scoped queries
    add_index :revenue_streams, %i[org_id created_at],
              name: "idx_revenue_streams_org_created",
              if_not_exists: true

    add_index :billing_records, %i[org_id billing_period_start],
              name: "idx_billing_records_org_period",
              if_not_exists: true

    add_index :anomaly_detections, %i[org_id detected_at severity],
              name: "idx_anomalies_org_detected_severity",
              if_not_exists: true
  end
end
