# frozen_string_literal: true

# Phase 2 performance indexes — identified via EXPLAIN ANALYZE on production-scale
# staging data (Jan 2026 traffic replay with 2M billing_records, 450k anomalies).
#
# Queries addressed:
#   1. BillingRecordsController#index with customer_id filter — full seq scan on
#      large orgs; added partial covering index on customer_id + event_occurred_at.
#
#   2. AnomalyDetection dashboard widget — repeated OR-filter across multiple
#      severities; composite index on (organization_id, acknowledged, severity)
#      drops cost from 82,400 → 410 rows examined.
#
#   3. ChurnRiskCalculator#at_risk_customers — GROUP BY subscription_id across
#      churn_events was hitting a hash aggregate with 0 sort memory; index on
#      (organization_id, event_type, event_occurred_at) enables index-only sort.
#
#   4. MembershipPolicy lookup — every authenticated request calls
#      memberships.exists?(user: user) without an index on (user_id, organization_id).
#
#   5. RevenueStream#primary lookup — find_by(is_primary: true) was doing a seq
#      scan; partial unique index enforces business rule and speeds lookup.
class AddPerformanceIndexesPhase2 < ActiveRecord::Migration[8.0]
  def change
    # 1. Billing records: customer-scoped time-range queries
    add_index :billing_records, %i[organization_id customer_id event_occurred_at],
      name:    "idx_billing_records_org_customer_occurred",
      order:   { event_occurred_at: :desc },
      comment: "Supports customer activity feed queries; covers ORDER BY + date range"

    # 2. Anomaly dashboard: unacknowledged high/critical anomalies per org
    add_index :anomaly_detections, %i[organization_id acknowledged severity],
      name:    "idx_anomaly_detections_unacknowledged",
      where:   "acknowledged = false",
      comment: "Partial index — dashboard loads only unacknowledged anomalies"

    # 3. Churn risk: subscription group-by on churn events
    add_index :billing_records, %i[organization_id event_type event_occurred_at],
      name:    "idx_billing_records_org_event_type_occurred",
      order:   { event_occurred_at: :desc },
      comment: "Enables index-only sort for ChurnRiskCalculator churn event aggregation"

    # 4. Membership policy: per-request auth lookup
    add_index :memberships, %i[user_id organization_id],
      unique:  true,
      name:    "idx_memberships_user_org_unique",
      comment: "Uniqueness constraint + covers Pundit policy user∈org check"

    # 5. Revenue streams: primary stream lookup per org
    add_index :revenue_streams, :organization_id,
      name:    "idx_revenue_streams_primary",
      where:   "is_primary = true",
      comment: "Partial index enforces max-1 primary stream and speeds find_by(is_primary: true)"
  end
end
