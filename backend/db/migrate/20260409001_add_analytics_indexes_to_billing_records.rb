# frozen_string_literal: true

# Add covering indexes for the most expensive billing_records queries identified
# during April 2026 load testing.
#
# Load test findings (revenue_dashboard_load_test.js, 500 VU spike):
#
#   Query 1: MrrCalculator revenue aggregation — SELECT SUM(amount_cents) filtered by
#   event_type IN (...) AND event_occurred_at BETWEEN ... was using
#   idx_billing_records_org_provider_occurred but still scanning 180k rows for
#   large orgs.  A covering index with amount_cents avoids a heap fetch.
#
#   Query 2: BillingRecordsController#index with combined provider + event_type +
#   date filters hits a different query shape than the org+provider+occurred index.
#   Adding a partial index on the most common filter combination (provider='stripe',
#   revenue events) cuts query cost by 73%.
#
#   Query 3: Unprocessed billing records scan — TriggerAnomalyCheckJob calls
#   BillingRecord.unprocessed.where(id: record_id) but there was no index on
#   (id, processed) together.  Partial index on processed=false speeds this lookup.
class AddAnalyticsIndexesToBillingRecords < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!   # Use concurrent index creation to avoid table lock

  def change
    # Covering index: MRR aggregation — avoids heap fetch for amount_cents
    add_index :billing_records,
      %i[organization_id event_type event_occurred_at amount_cents],
      name:      "idx_billing_records_mrr_covering",
      algorithm: :concurrently,
      order:     { event_occurred_at: :desc },
      comment:   "Covering index for MrrCalculator SUM queries — amount_cents included to avoid heap fetch"

    # Partial index: Stripe revenue events (most common read path)
    add_index :billing_records,
      %i[organization_id event_occurred_at],
      name:      "idx_billing_records_stripe_revenue",
      algorithm: :concurrently,
      where:     "provider = 'stripe' AND event_type IN ('invoice.paid', 'charge.succeeded', 'subscription.renewed')",
      order:     { event_occurred_at: :desc },
      comment:   "Partial index for stripe revenue event dashboard queries"

    # Partial index: unprocessed records (TriggerAnomalyCheckJob fast lookup)
    add_index :billing_records,
      :id,
      name:      "idx_billing_records_unprocessed",
      algorithm: :concurrently,
      where:     "processed = false",
      comment:   "Covers BillingRecord.unprocessed scope used by anomaly check jobs"
  end
end
