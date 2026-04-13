# Load Test Results — April 2026

**Test date**: April 2026  
**Environment**: AWS staging (us-east-1, 3 API tasks × 1 vCPU/2 GB, 2 Sidekiq tasks × 2 vCPU/4 GB)  
**Tool**: k6 v0.51.0  
**Test scripts**: `tests/load/revenue_dashboard_load_test.js`, `billing_ingestion_spike_test.js`

---

## Executive Summary

All SLOs met after the March–April performance and caching improvements.
Dashboard p95 improved from **1,840ms (pre-optimization) to 74ms (post-optimization)**,
a 24.9× improvement driven primarily by the QueryCache layer.

---

## Revenue Dashboard Load Test

### Scenario: 100 VU steady state (10 min) + 500 VU spike (1 min)

| Metric | Pre-optimization | Post-optimization | SLO | Status |
|---|---|---|---|---|
| `http_req_duration p(50)` | 480ms | 18ms | — | |
| `http_req_duration p(95)` | 1,840ms | 74ms | < 500ms | PASS |
| `http_req_duration p(99)` | 4,200ms | 210ms | < 2,000ms | PASS |
| `dashboard_latency_ms p(95)` | 2,100ms | 68ms | < 400ms | PASS |
| `mrr_latency_ms p(95)` | 1,240ms | 31ms | < 300ms | PASS |
| `anomaly_list_latency_ms p(95)` | 890ms | 142ms | — | |
| `error_rate` | 0.3% | 0.02% | < 1% | PASS |
| `throttle_429_count` | 0 | 0 | < 50 | PASS |
| `cache_hit_rate` (steady) | N/A | 96.3% | — | |
| `cache_hit_rate` (spike start) | N/A | 41.2% | — | (cold start) |

### Observations

- Cache hit rate drops to ~40% at spike start (cold cache for new VUs) before recovering to 96% within 90 seconds.  This is expected — the WarmAnalyticsCacheJob cannot pre-warm for random test users.
- During spike (500 VU), 3 API ECS tasks CPU averaged 58% — within the 65% auto-scaling target.  No scale-out was triggered during the 1-minute spike window (scale-out cooldown is 60s; spike was brief enough to absorb without scaling).
- Cursor-based pagination performs consistently regardless of result set size.  Offset pagination shows p95 degradation as page number increases (observed on page 5+, anomaly list with 50k records per org).

---

## Billing Ingestion Spike Test

### Scenario: 200 VU webhook burst (5 min) — simulates month-end Stripe batch

| Metric | Value | SLO | Status |
|---|---|---|---|
| `http_req_duration p(95)` | 87ms | < 200ms | PASS |
| `http_req_duration p(99)` | 194ms | < 1,000ms | PASS |
| `webhook_error_rate` | 0.006% | < 0.1% | PASS |
| `webhook_accepted` (total) | 47,312 | > 1,000 | PASS |
| Avg throughput | 157 webhooks/sec | — | |
| Peak throughput | 312 webhooks/sec | — | |

### Observations

- 3 webhook errors observed (all HTTP 500 from a transient ElastiCache connection timeout during QueryCache.invalidate!).  Non-fatal — the billing record was persisted successfully; only cache invalidation failed.
- At 312 req/sec peak, Redis CPU on ElastiCache reached 34% — well within capacity.
- Sidekiq billing_ingestion queue depth peaked at 2,847 jobs (at 200 VU sustained).  With 2 Sidekiq tasks × 30 threads each, drain rate was ~200 jobs/sec, keeping lag < 15 seconds.

---

## Failure Mode Testing

### Redis unavailability (simulated by blocking ElastiCache SG for 30s)

- All API requests returned valid data (cache miss → DB fallback)
- Dashboard p95 degraded to 1,100ms during Redis outage (acceptable: still < 2s)
- Rack::Attack rate limits became non-functional during outage (Redis-backed counters unavailable)
- Recovery: cache fully warm within 90 seconds after Redis restored

### Database connection pool exhaustion (300 VU, 5 min)

- ActiveRecord connection pool size: 10 (development) / 25 (production)
- At 300 VU, connection wait errors began at 180s (pool exhausted)
- **Recommendation**: Evaluate PgBouncer sidecar for connection multiplexing on Sidekiq tasks (tracked: #infra-582)

---

## Recommendations (Backlog)

| Priority | Recommendation | Issue |
|---|---|---|
| P1 | PgBouncer sidecar on Sidekiq tasks (connection pool exhaustion at 300 VU) | #infra-582 |
| P2 | Pre-warm cache after ECS task start (cold-start cache miss burst) | #perf-201 |
| P2 | Implement cursor pagination in BillingRecordsController (offset p(95) degrades past page 5) | #api-103 |
| P3 | Evaluate Redis Cluster mode as key-space approaches 50 GB | #infra-571 |
