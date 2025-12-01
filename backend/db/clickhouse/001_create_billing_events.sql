-- =============================================================================
-- ClickHouse Analytics Schema — RevenueGuard
-- Run via: clickhouse-client --database revenueguard_dev < db/clickhouse/001_create_billing_events.sql
-- =============================================================================

-- Main billing events table (single-shard dev config; production uses ReplicatedMergeTree)
CREATE TABLE IF NOT EXISTS billing_events (
  event_id            String,
  org_id              UInt64,
  revenue_stream_id   UInt64,
  provider            LowCardinality(String),
  event_type          LowCardinality(String),
  amount_cents        Int64,
  currency            FixedString(3),
  customer_id         String,
  subscription_id     String,
  plan_id             LowCardinality(String),
  billing_period_start DateTime DEFAULT toDateTime(0),
  billing_period_end   DateTime DEFAULT toDateTime(0),
  event_occurred_at   DateTime,
  received_at         DateTime DEFAULT now()
) ENGINE = MergeTree()
PARTITION BY toYYYYMM(event_occurred_at)
ORDER BY (org_id, revenue_stream_id, event_occurred_at)
TTL event_occurred_at + INTERVAL 3 YEAR
SETTINGS index_granularity = 8192;

-- ===========================================================================
-- Materialized View: MRR by org and day
-- Updated automatically on INSERT into billing_events
-- ===========================================================================
CREATE MATERIALIZED VIEW IF NOT EXISTS mv_mrr_by_org_day
ENGINE = SummingMergeTree()
PARTITION BY toYYYYMM(day)
ORDER BY (org_id, revenue_stream_id, day, currency)
AS
SELECT
  org_id,
  revenue_stream_id,
  toDate(event_occurred_at)                                         AS day,
  currency,
  sumIf(amount_cents, event_type IN ('invoice.paid', 'customer.subscription.renewed', 'charge.succeeded'))   AS revenue_cents,
  countIf(event_type IN ('customer.subscription.deleted', 'customer.subscription.cancelled'))                AS churned_subscriptions,
  countIf(event_type IN ('customer.subscription.created'))                                                   AS new_subscriptions,
  countIf(event_type IN ('invoice.payment_failed', 'charge.failed'))                                        AS failed_payments
FROM billing_events
GROUP BY
  org_id,
  revenue_stream_id,
  day,
  currency;

-- ===========================================================================
-- Materialized View: Revenue waterfall (new, expansion, contraction, churn)
-- ===========================================================================
CREATE MATERIALIZED VIEW IF NOT EXISTS mv_revenue_waterfall
ENGINE = SummingMergeTree()
PARTITION BY toYYYYMM(month)
ORDER BY (org_id, revenue_stream_id, month, currency)
AS
SELECT
  org_id,
  revenue_stream_id,
  toStartOfMonth(event_occurred_at)                                AS month,
  currency,
  sumIf(amount_cents, event_type = 'customer.subscription.created') AS new_mrr_cents,
  sumIf(amount_cents, event_type = 'invoice.paid')                  AS total_revenue_cents,
  count()                                                           AS event_count
FROM billing_events
GROUP BY
  org_id,
  revenue_stream_id,
  month,
  currency;

-- ===========================================================================
-- Anomaly scores table
-- Written by the ML Python service
-- ===========================================================================
CREATE TABLE IF NOT EXISTS anomaly_scores (
  org_id              UInt64,
  revenue_stream_id   UInt64,
  detection_window    LowCardinality(String),
  anomaly_type        LowCardinality(String),
  z_score             Float64,
  iqr_score           Float64,
  expected_value      Float64,
  observed_value      Float64,
  detector_version    LowCardinality(String),
  scored_at           DateTime DEFAULT now()
) ENGINE = MergeTree()
PARTITION BY toYYYYMM(scored_at)
ORDER BY (org_id, revenue_stream_id, scored_at)
TTL scored_at + INTERVAL 1 YEAR;
