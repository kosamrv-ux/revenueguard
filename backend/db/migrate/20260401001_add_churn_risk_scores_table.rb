# frozen_string_literal: true

# Creates the churn_risk_scores table to persist per-customer risk scores
# computed by ChurnRiskCalculator.
#
# Previously, churn risk was computed on demand and never persisted — every
# API request to /churn_risks re-ran the full scoring algorithm.  With 200+
# active organizations and 5,000+ customers each at peak, this caused severe
# database load during nightly batch runs.
#
# The new flow:
#   1. ComputeChurnRiskAllOrgsJob (nightly) upserts scores for all orgs
#   2. API reads from churn_risk_scores (fast index lookup)
#   3. Scores are evicted and recomputed when a new billing event arrives
#      for the organization (via TriggerAnomalyCheckJob → QueryCache.invalidate!)
#
# Design decisions:
#   - Composite unique index on (organization_id, customer_id) for upsert_all
#   - No foreign key on customer_id: customer identifiers are opaque strings
#     from Stripe/Chargebee; no local customer table exists
#   - computed_at tracked for staleness detection (scores > 24h old flagged in UI)
class AddChurnRiskScoresTable < ActiveRecord::Migration[8.0]
  def change
    create_table :churn_risk_scores do |t|
      t.references :organization, null: false, foreign_key: true, index: false
      t.string     :customer_id,           null: false
      t.decimal    :score,                 null: false, precision: 5, scale: 4
      t.string     :risk_tier,             null: false, default: "low"
      t.decimal    :payment_failure_rate,  precision: 5, scale: 4
      t.decimal    :days_since_payment,    precision: 8, scale: 1
      t.boolean    :had_recent_downgrade,  null: false, default: false
      t.decimal    :revenue_slope,         precision: 15, scale: 6
      t.datetime   :computed_at,           null: false

      t.timestamps
    end

    # Primary lookup: all customers for an org sorted by risk (most at-risk first)
    add_index :churn_risk_scores, %i[organization_id score],
      name:  "idx_churn_risk_scores_org_score",
      order: { score: :desc }

    # Unique constraint enabling upsert_all with unique_by: %i[organization_id customer_id]
    add_index :churn_risk_scores, %i[organization_id customer_id],
      unique: true,
      name:   "idx_churn_risk_scores_org_customer_unique"

    # Filter by risk tier (high-risk customers view in dashboard)
    add_index :churn_risk_scores, %i[organization_id risk_tier],
      name:  "idx_churn_risk_scores_org_tier"

    # Staleness check: find scores not computed in last 24h
    add_index :churn_risk_scores, :computed_at,
      name:  "idx_churn_risk_scores_computed_at"
  end
end
