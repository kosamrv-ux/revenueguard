# Changelog

All notable changes to RevenueGuard are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).
Versions are tagged as `YYYY.MM.wN` (year.month.week).

---

## [Unreleased]

### In Progress
- Terraform module for VPC, RDS, ElastiCache, MSK, ECS cluster
- Stripe billing portal integration for self-serve plan changes
- Weekly digest email (Sidekiq-Cron scheduled job)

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
