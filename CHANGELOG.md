# Changelog

All notable changes to RevenueGuard are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).
Semantic versions are used from v0.1 onward.

---

## [1.0.0] - 2026-06-14

### Added
- **API v2** with consistent response envelope (`data`/`meta`/`links`), structured
  error objects, and per-resource improvements (amount-as-cents, timezone-aware
  periods, nested revenue_stream in anomaly responses)
- **OpenAPI 3.1 specification** at `docs/api/openapi.yaml` covering all v2 endpoints
- **Multi-tenancy (row-level isolation)**: OrgScoped concern gates all AR queries
  on `Current.organization`; Workspace model for sub-org environment segmentation
- **API Key management**: create, list, revoke, and rotate machine-to-machine keys
  (SHA-256 digest storage, single-display raw token)
- **SAML 2.0 SSO**: Okta / Google Workspace via `ruby-saml`, JIT user provisioning
- **Outbound webhooks**: register HTTPS endpoints per event type with HMAC-SHA256
  signing, retry logic, auto-disable after 3 consecutive failures
- **Audit log viewer** API endpoint for enterprise customers with cursor pagination
  and multi-field filtering
- **Organization Settings** frontend page extended with API Keys, Webhooks, and
  Security tabs
- **Stripe sync service**: invoice, charge, refund → BillingRecord reconciliation
- **Chargebee sync service**: invoice, payment, credit-note, subscription events
- **Slack notifier**: Block Kit anomaly and alert messages via Incoming Webhook
- **ErrorBudgetTracker**: Redis-backed 7-day rolling error rate per integration
  provider; alerts on budget exhaustion to prevent retry storms
- `docs/CONTRIBUTING.md`: contribution guide with branch naming, commit conventions,
  PR checklist, and review SLAs
- `docs/adrs/ADR-006.md`: final architecture decision for the Enterprise & Ship phase

### Changed
- Anomaly list filters now persist to URL search params (survive navigation/refresh)
- `DateRangePicker` component validates inverted ranges client-side with inline errors
- Chargebee webhook now handles `payment_refunded`, `credit_note_created`,
  `invoice_updated`, `customer_changed` events

### Fixed
- List endpoints now distinguish `no_data` vs `filtered_empty` in response meta
  (prevents wrong empty-state message in UI during customer onboarding)
- Timezone parameter sanitization prevents 500 on `tz=CST`/`EST-5`/`UTC+0`
- Latin-1 encoded strings from Chargebee no longer cause `PG::InvalidByteSequence`
- Anomaly list filters lost on page refresh (now URL-persisted)
- `DateRangePicker` allowed `from > to` without feedback (now validated)

### Performance
- Phase 3 indexes: webhook attempt consecutive-failure detection, audit log
  org+action+date range, conditional API key active-only index, anomaly trend
  partial index excluding false positives
- `QueryOptimizer` service centralises N+1-free dashboard queries with correct
  covering index usage

---

## [0.5.0] - 2026-04-01

### Added
- Churn risk scoring model (`ChurnRiskScore`) with Sidekiq-Cron daily job
- Audit report generation with PDF/CSV export (async via `GenerateAuditReportJob`)
- Executive dashboard: revenue waterfall, anomaly summary, cohort retention heatmap
- Forecast page backed by linear regression model in Python ML service
- ClickHouse analytics endpoints: monthly_revenue, anomaly_rate, top_streams,
  payment_failure_heatmap
- Kafka consumers for real-time billing event ingestion
- Load test results confirming all SLOs met (P95 API < 200ms, P99 < 500ms)
- `AuditLog` and `ChurnRiskScore` model classes with full validations
- Pagination: cursor-based and offset modes via `PaginationHelpers` concern
- Covering/partial indexes from load test query analysis

### Changed
- `WarmAnalyticsCacheJob` migrated from `AnalyticsCache` to `QueryCache`
- Sidekiq initializer expanded with full cron schedule, Redis pool sizing, SSL
- Anomaly detector `MIN_SAMPLE_SIZE` raised from 5 to 14 for reduced false positives
- `ChurnRisksController` rewritten to read from persisted `churn_risk_scores`

### Infrastructure
- MSK Kafka 3.6 Terraform module with TLS-only listeners and KMS at rest
- ECS Fargate task definitions with auto-scaling
- Grafana dashboards and Prometheus alert rules shipped as code

---

## [0.1.0] - 2025-12-01

### Added
- Initial Rails 8 API application with Devise JWT authentication
- `Organization`, `User`, `Membership` models with role-based access
- `RevenueStream` and `BillingRecord` core models
- `AnomalyDetection` model with IQR-based detection (Python ML service)
- `Alert` model with severity levels and resolution workflow
- Stripe and Chargebee webhook handlers (HMAC-verified)
- Background job infrastructure: Sidekiq + Redis
- PostgreSQL schema with initial migrations
- ClickHouse integration for analytics queries
- React 18 + TypeScript + Vite frontend with dark theme
- Pages: Login, Dashboard, Anomalies, Billing Records, Revenue Streams,
  Alerts, Audit Reports, Forecast, Cohort Retention, Executive Dashboard
- Docker Compose for local development
- RSpec + FactoryBot test suite foundation
- Brakeman security scanner in CI
- Structured JSON logging with request correlation IDs
- Prometheus metrics endpoint
- Sentry error tracking integration

---

## [Unreleased]

### In Progress
- Client SDK libraries (`revenueguard-ruby`, `revenueguard-node`) for v2 API
- OpenTelemetry distributed tracing (deferred from v0.5, scheduled post-v1.0)
- Stripe billing portal for self-serve plan changes

---

## [2025.12.w4] - 2025-12-22

### Added
- Cohort retention heatmap dashboard (backend endpoint + React page)
- ECS Fargate task definitions for `api`, `sidekiq`, `consumer` services
- IQR detector test suite (`ml/tests/test_iqr_detector.py`)

### Fixed
- `PurgeRawPayloadsJob` — batch count was off by one on the final page

---

## [2025.12.w3] - 2025-12-16

### Added
- IQR (Interquartile Range) anomaly detector (`ml/detectors/iqr_detector.py`)
  complementing Z-Score for volatile early-stage baselines
- Raw payload purge job with dry-run mode and retention tracking migration
- Performance indexes migration from `EXPLAIN ANALYZE` findings

### Changed
- Alert dispatch now escalates severity when both Z-Score and IQR agree

---

## [2025.12.w2] - 2025-12-10

### Added
- ML Kafka consumer with Lambda `lambda_handler` entrypoint for batch mode
- Z-Score detector with Redis-backed rolling stats (90-day TTL)
- Full ML test suite covering org isolation, payload structure, severity thresholds

---

## [2025.12.w1] - 2025-12-06

### Added
- Audit reports page (frontend): create form, status icons, PDF download link
- `AuditReportsPage` wired into React Router
- `useAnomalyStats` hook for unacknowledged badge polling
- `usePagination` hook shared across tables

---

## [2025.11.w4] - 2025-11-29

### Added
- Frontend test harness: Vitest + MSW + `@testing-library/react`
- `MetricCard` and `SeverityBadge` component tests
- `BillingRecordsPage` with provider/event-type filters and customer ID search
- `AnomaliesPage` with acknowledge + false-positive mutations

---

## [2025.11.w3] - 2025-11-22

### Added
- Executive dashboard page with period selector, area chart, revenue waterfall
- `RevenueWaterfallChart` Recharts component with Tukey bar coloring
- Zustand auth store (`useAuthStore`) with `signIn`/`signOut`/`setActiveOrg`
- `LoginPage` with loading state and error display
- API client with JWT interceptor and silent refresh via cookie

---

## [2025.11.w2] - 2025-11-15

### Added
- Full backend request specs for billing records and anomaly endpoints
- `TriggerAnomalyCheckJob` with Z-Score computation and severity tiers
- `AlertDispatchJob` with per-channel routing and retry logic
- `DispatchSingleAlertJob` — Email (ActionMailer), Slack (HTTP POST), PagerDuty
- `GenerateAuditReportJob` with BillingAccuracy / MrrReconciliation / ChurnAttribution analyzers
- Karafka consumers: billing persistence, anomaly alert ingestion, audit request

---

## [2025.11.w1] - 2025-11-08

### Added
- Repository scaffold: `.gitignore`, `.editorconfig`, `.gitattributes`
- `docker-compose.yml` — PostgreSQL 15, Redis, ClickHouse 24, Zookeeper, Kafka, Kafdrop
- `Makefile` with `dev`, `test`, `lint`, `migrate`, `seed`, `create-topics` targets
- CI pipeline (GitHub Actions): RuboCop, RSpec, ESLint, Vitest, Vite build, security audit
- Architecture ADRs (Rails 8, ClickHouse, Kafka) and RFC-001/RFC-002
- PostgreSQL schema migrations for all core tables
- ClickHouse schema: `billing_events` MergeTree + materialized views
- All Rails models, controllers, services, jobs (ProcessStripeEvent, ProcessChargebeeEvent)
- Webhook controllers for Stripe (HMAC) and Chargebee (Basic Auth)
- Rack::Attack rate limiting; Pundit authorization; Devise + JWT with JTI revocation
- Frontend scaffold: React 18, TypeScript 5.3, Vite 5, TanStack Query v5, Recharts 2, Tailwind
- Seed data: 2 orgs, 3 users, 90 days of billing history, injected anomalies

---

[Unreleased]: https://github.com/kosamrv-ux/revenueguard/compare/2025.12.w4...HEAD
[2025.12.w4]: https://github.com/kosamrv-ux/revenueguard/compare/2025.12.w3...2025.12.w4
[2025.12.w3]: https://github.com/kosamrv-ux/revenueguard/compare/2025.12.w2...2025.12.w3
[2025.12.w2]: https://github.com/kosamrv-ux/revenueguard/compare/2025.12.w1...2025.12.w2
[2025.12.w1]: https://github.com/kosamrv-ux/revenueguard/compare/2025.11.w4...2025.12.w1
[2025.11.w4]: https://github.com/kosamrv-ux/revenueguard/compare/2025.11.w3...2025.11.w4
[2025.11.w3]: https://github.com/kosamrv-ux/revenueguard/compare/2025.11.w2...2025.11.w3
[2025.11.w2]: https://github.com/kosamrv-ux/revenueguard/compare/2025.11.w1...2025.11.w2
[2025.11.w1]: https://github.com/kosamrv-ux/revenueguard/releases/tag/2025.11.w1
