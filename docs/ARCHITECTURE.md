# RevenueGuard — System Architecture

**Version:** 1.0
**Last updated:** 2025-11-07
**Authors:** Engineering Team

---

## 1. Overview

RevenueGuard is designed as an event-driven, multi-database platform optimized for two distinct workloads:

1. **Transactional** — CRUD for organizations, users, alerts, and audit reports (PostgreSQL)
2. **Analytical** — sub-second aggregation over billions of billing events (ClickHouse)

The system ingests billing events from external providers (Stripe, Chargebee) through a Kafka message bus, enabling decoupled, at-least-once processing with full replay capability.

---

## 2. System Diagram

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                          EXTERNAL BOUNDARY                                   │
│                                                                              │
│    ┌──────────────────┐              ┌──────────────────┐                   │
│    │  Stripe Webhooks │              │Chargebee Webhooks│                   │
│    │  (invoice.paid,  │              │(subscription_    │                   │
│    │  charge.failed,  │              │ renewed, mrr_    │                   │
│    │  subscription.   │              │ updated, etc.)   │                   │
│    │  deleted, etc.)  │              │                  │                   │
│    └────────┬─────────┘              └────────┬─────────┘                   │
└─────────────┼───────────────────────────────── ┼───────────────────────────┘
              │  HTTPS POST                       │  HTTPS POST
              ▼                                   ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                         INGESTION LAYER (ECS Fargate)                        │
│                                                                              │
│   ┌──────────────────────────────────────────────────────────────────────┐  │
│   │                    Rails 8 API (api-service)                          │  │
│   │                                                                       │  │
│   │  POST /webhooks/stripe       POST /webhooks/chargebee                │  │
│   │       │ validate HMAC sig         │ validate API key sig             │  │
│   │       └──────────┬───────────────┘                                   │  │
│   │                  │ normalize → BillingEventPayload                   │  │
│   │                  ▼                                                    │  │
│   │         Kafka.produce(topic: "billing.events.v1")                    │  │
│   │                                                                       │  │
│   │  REST API (/api/v1/*) ←→ JWT auth ←→ PostgreSQL                     │  │
│   └──────────────────────────────────────────────────────────────────────┘  │
└─────────────────────────────┬───────────────────────────────────────────────┘
                              │
              ┌───────────────▼────────────────┐
              │     Apache Kafka (AWS MSK)      │
              │                                 │
              │  billing.events.v1  (retention: │
              │    7 days, 12 partitions)        │
              │  anomaly.alerts.v1  (retention: │
              │    3 days, 6 partitions)         │
              │  audit.requests.v1              │
              └──┬──────────────────────────┬───┘
                 │                          │
   ┌─────────────▼──────────┐   ┌──────────▼──────────────────────┐
   │  Karafka Consumer       │   │  ML Anomaly Service              │
   │  (ECS Fargate task)     │   │  (Python 3.11, AWS Lambda)       │
   │                         │   │                                  │
   │  • Deserializes events  │   │  • Consumes billing.events.v1   │
   │  • Writes BillingRecord │   │  • Maintains rolling statistics  │
   │    to PostgreSQL        │   │    per org per revenue stream    │
   │  • Writes raw event to  │   │  • Z-score anomaly scoring       │
   │    ClickHouse           │   │  • IQR outlier detection         │
   │  • Sidekiq jobs for     │   │  • Publishes to anomaly.alerts  │
   │    downstream           │   │  • Triggered by EventBridge      │
   └─────────────┬───────────┘   │    on schedule for batch jobs   │
                 │               └─────────────────────────────────┘
       ┌─────────┴──────────────────────────┐
       │                                    │
┌──────▼─────────────┐          ┌───────────▼──────────────────────┐
│  PostgreSQL 15      │          │  ClickHouse 24                    │
│  (AWS RDS Multi-AZ) │          │  (EC2, 3-shard cluster)          │
│                     │          │                                   │
│  Tables:            │          │  Tables (MergeTree):             │
│  • organizations    │          │  • billing_events                 │
│  • users            │          │  • revenue_snapshots              │
│  • revenue_streams  │          │  • anomaly_scores                 │
│  • billing_records  │          │                                   │
│  • anomaly_         │          │  Materialized Views:             │
│    detections       │          │  • mv_mrr_by_org_day             │
│  • alerts           │          │  • mv_churn_by_cohort            │
│  • audit_reports    │          │  • mv_revenue_waterfall          │
│  • executive_       │          │                                   │
│    dashboards       │          │  Replicated via ReplicatedMerge- │
└─────────────────────┘          │  Tree across 3 shards            │
                                 └───────────────────────────────────┘
                                              │
                               ┌──────────────▼────────────────────┐
                               │   React 18 Frontend                │
                               │   (S3 + CloudFront)                │
                               │                                    │
                               │   • Executive Dashboard            │
                               │   • Revenue Waterfall Chart        │
                               │   • Anomaly Alerts Feed            │
                               │   • Billing Audit Reports          │
                               │   • Cohort Retention View          │
                               │                                    │
                               │   TanStack Query → Rails API       │
                               │   Recharts → ClickHouse (proxied) │
                               └────────────────────────────────────┘
```

---

## 3. Data Flow

### 3.1 Billing Event Ingestion

1. External provider (Stripe/Chargebee) sends webhook `POST /webhooks/{provider}`
2. Rails validates HMAC signature using provider-specific secret
3. Validated payload is normalized into a `BillingEventPayload` struct
4. Rails produces a Kafka message to `billing.events.v1` with Avro schema
5. HTTP 200 is returned immediately — further processing is async

### 3.2 Event Persistence

1. Karafka consumer group `billing-persistence` reads from `billing.events.v1`
2. Each message is deserialized and upserted as a `BillingRecord` in PostgreSQL
3. The raw event is also batch-inserted into ClickHouse `billing_events` table
4. A Sidekiq job `TriggerAnomalyCheckJob` is enqueued for ML scoring

### 3.3 Anomaly Detection

1. The Python ML service consumes `billing.events.v1` (consumer group: `anomaly-detector`)
2. For each event it updates rolling statistics (mean, stddev) per `(org_id, revenue_stream_id)` window
3. Z-score is computed: `z = (value - mean) / stddev`
4. If `|z| > ANOMALY_THRESHOLD_ZSCORE (default: 2.5)`, an alert is produced to `anomaly.alerts.v1`
5. Karafka consumer reads `anomaly.alerts.v1`, creates an `AnomalyDetection` record in PostgreSQL, and triggers `AlertDispatchJob`

### 3.4 Alert Dispatch

1. `AlertDispatchJob` (Sidekiq) reads the organization's alert policy
2. Dispatches to configured channels: SES email, Slack webhook, PagerDuty
3. Creates `Alert` record with `dispatched_at` timestamp and correlation ID

### 3.5 Dashboard Queries

1. Frontend TanStack Query fetches from `GET /api/v1/organizations/:id/dashboards/executive`
2. Rails controller queries ClickHouse via `clickhouse-activerecord` for time-series metrics
3. PostgreSQL is queried for recent anomalies and alerts
4. Response is merged and serialized as JSON for the frontend

---

## 4. Component Responsibilities

### 4.1 Rails API

- Authentication (Devise + JWT)
- Webhook ingestion and signature validation
- REST API for all frontend and external consumers
- Kafka producer (Karafka producer API)
- Sidekiq job orchestration
- Business logic: audit report generation, alert policy evaluation

### 4.2 Karafka Consumer

- Runs as a separate ECS task alongside the API
- Consumer group management and offset tracking
- Transactional writes to PostgreSQL
- Batch inserts to ClickHouse
- Idempotency via `external_event_id` deduplication

### 4.3 ML Service (Python)

- Stateless Lambda function invoked by EventBridge (every 5 minutes for batch jobs)
- Also runs as a Kafka consumer for real-time scoring
- Maintains per-stream statistical state in Redis (rolling window)
- Models: Z-score, IQR, Isolation Forest (for complex multivariate anomalies)

### 4.4 ClickHouse

- Primary store for all billing event history
- Materialized views recomputed on insert for dashboard queries
- MergeTree engine for efficient time-range scans
- ReplicatedMergeTree in production for HA

### 4.5 Frontend

- Single-page application hosted on S3 + CloudFront
- All API calls through TanStack Query with stale-while-revalidate strategy
- Recharts for all data visualizations
- React Router v6 for navigation

---

## 5. Security Model

- **Authentication:** JWT access tokens (15 min TTL) + refresh tokens (30 day TTL) stored in httpOnly cookies
- **Authorization:** Organization-scoped roles (owner, analyst, viewer) enforced at controller level via Pundit policies
- **Webhook validation:** HMAC-SHA256 for Stripe, HMAC-SHA256 for Chargebee — invalid signatures return 401 and are logged
- **Data isolation:** All queries include `WHERE organization_id = ?` — enforced by `ApplicationRecord` scoping helper
- **Secrets:** AWS Secrets Manager for production, `.env` for local development
- **Network:** API and consumer run in private VPC subnets; only ALB is public-facing

---

## 6. Scaling Notes

| Component | Scaling strategy |
|-----------|----------------|
| Rails API | Horizontal via ECS task count; stateless |
| Karafka consumer | One task per Kafka partition (up to 12 for `billing.events.v1`) |
| PostgreSQL | Read replicas for dashboard queries; connection pooling via PgBouncer |
| ClickHouse | Horizontal sharding; add shards to increase write throughput |
| Kafka | Increase partition count to scale consumer parallelism |
| ML service | Lambda concurrency auto-scales; for low-latency use provisioned concurrency |

### Expected throughput

- Webhook ingestion: 10,000 events/min sustained, 50,000/min burst
- ClickHouse insert throughput: 500,000 rows/sec per shard
- Dashboard query P99: < 200ms (via materialized views)
- Anomaly detection latency: < 10 seconds end-to-end from webhook receipt

---

## 7. Observability

- **Metrics:** CloudWatch for infrastructure; Prometheus + Grafana for application metrics
- **Tracing:** OpenTelemetry → AWS X-Ray
- **Logging:** Structured JSON logs → CloudWatch Logs → Loki
- **Alerts:** PagerDuty for P1/P2; Slack for P3/P4
- **SLOs:**
  - Webhook processing: 99.9% within 30 seconds
  - Dashboard load: P95 < 500ms
  - Anomaly detection: P95 < 15 seconds

---

## 8. Disaster Recovery

- PostgreSQL: Automated backups (35-day retention), point-in-time recovery, cross-region snapshot replication
- ClickHouse: S3 backup via `clickhouse-backup` tool, daily full + hourly incremental
- Kafka: MSK with cross-AZ replication; 7-day message retention enables full replay
- RTO target: 1 hour | RPO target: 5 minutes
