# RevenueGuard

![CI](https://github.com/kosamrv-ux/revenueguard/workflows/CI/badge.svg)
![Ruby](https://img.shields.io/badge/Ruby-3.3-red?logo=ruby)
![Rails](https://img.shields.io/badge/Rails-8.0-red?logo=rubyonrails)
![React](https://img.shields.io/badge/React-18-blue?logo=react)
![TypeScript](https://img.shields.io/badge/TypeScript-5.3-blue?logo=typescript)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-15-blue?logo=postgresql)
![ClickHouse](https://img.shields.io/badge/ClickHouse-24-yellow?logo=clickhouse)
![License](https://img.shields.io/badge/license-MIT-green)

**RevenueGuard** is a B2B revenue anomaly detection and billing intelligence platform. It ingests billing events from Stripe and Chargebee in real time via Kafka, runs statistical anomaly detection over high-cardinality time-series billing data, and surfaces actionable insights through executive dashboards and automated alerts.

---

## Features

- **Real-time anomaly detection** — statistical models flag revenue dips, surge events, unexpected churn spikes, and billing failures within seconds of the triggering event
- **Billing audit engine** — compares billed amounts against contracted terms, surfaces discrepancies, and generates exportable audit reports
- **Executive dashboards** — cohort MRR charts, retention curves, expansion/contraction waterfall, and net revenue retention over rolling windows
- **Multi-provider ingestion** — native connectors for Stripe webhooks and Chargebee webhooks; Kafka-backed fan-in ensures no event is lost
- **Alert routing** — configurable alert policies per organization, dispatched via email (SES), Slack, and PagerDuty
- **Role-based access control** — organization-scoped permissions with owner, analyst, and viewer roles
- **ClickHouse analytics backend** — sub-second aggregation across billions of billing events with materialized views for common dashboard queries

---

## Architecture

```
                         ┌──────────────────────────────────────────┐
                         │              External Providers            │
                         │   Stripe Webhooks   Chargebee Webhooks    │
                         └──────────┬───────────────────┬────────────┘
                                    │                   │
                                    ▼                   ▼
                         ┌──────────────────────────────────────────┐
                         │           API Layer (Rails 8)             │
                         │  /webhooks/stripe  /webhooks/chargebee   │
                         │  Validates → enqueues to Kafka topic      │
                         └──────────────────┬───────────────────────┘
                                            │
                              ┌─────────────▼─────────────┐
                              │   Apache Kafka (AWS MSK)   │
                              │  topic: billing.events.v1  │
                              │  topic: anomaly.alerts.v1  │
                              └──┬─────────────────────┬───┘
                                 │                     │
              ┌──────────────────▼──┐       ┌──────────▼──────────────┐
              │  Karafka Consumer   │       │  ML Anomaly Service      │
              │  (Ruby, ECS task)   │       │  (Python 3.11, Lambda)   │
              │  Writes to PG +     │       │  Z-score / IQR models    │
              │  ClickHouse         │       │  Publishes alerts back   │
              └────────┬────────────┘       └─────────────────────────┘
                       │
          ┌────────────┴──────────────┐
          │                           │
┌─────────▼──────────┐   ┌───────────▼──────────────┐
│  PostgreSQL 15      │   │  ClickHouse 24             │
│  (AWS RDS)         │   │  (EC2, 3-shard cluster)    │
│  Transactional:    │   │  Analytics:                │
│  orgs, users,      │   │  billing_events,           │
│  alerts, reports   │   │  revenue_snapshots,        │
│                    │   │  anomaly_scores            │
└────────────────────┘   └───────────────────────────┘
                                    │
                         ┌──────────▼──────────────────┐
                         │   React 18 Frontend (S3/CF) │
                         │   TanStack Query + Recharts  │
                         │   Executive Dashboards       │
                         │   Alert Management UI        │
                         └─────────────────────────────┘
```

---

## Tech Stack

| Layer | Technology |
|-------|-----------|
| API | Ruby 3.3, Rails 8 (API mode) |
| Stream consumer | Karafka 2.4 (Ruby) |
| Frontend | React 18, TypeScript 5.3, Vite 5, TanStack Query v5 |
| Charts | Recharts 2 |
| Transactional DB | PostgreSQL 15 (AWS RDS Multi-AZ) |
| Analytics DB | ClickHouse 24 (EC2, MergeTree) |
| Message bus | Apache Kafka 3.6 (AWS MSK) |
| ML / anomaly | Python 3.11, scikit-learn, pandas, numpy |
| Background jobs | Sidekiq 7 (Redis) |
| Auth | Devise + JWT (devise-jwt) |
| Billing integrations | stripe-ruby, chargebee-ruby |
| Infrastructure | AWS ECS Fargate, RDS, MSK, Lambda, EventBridge, SES |
| IaC | Terraform |
| CI | GitHub Actions |

---

## Local Development Setup

### Prerequisites

- Docker Desktop 4.x
- Docker Compose v2.x
- Git
- `make` (available via Xcode CLI tools on macOS, WSL on Windows)

### Clone and configure

```bash
git clone https://github.com/kosamrv-ux/revenueguard.git
cd revenueguard
cp .env.example .env
# Edit .env and fill in required values (Stripe test keys, etc.)
```

### Start the full dev stack

```bash
make dev
```

This spins up PostgreSQL, ClickHouse, Kafka + Zookeeper, Redis, the Rails API, the Karafka consumer, and the React frontend — all in Docker.

### Run database migrations and seed data

```bash
make migrate
make seed
```

### Individual commands

```bash
make test        # Run full test suite (Rails RSpec + frontend Vitest)
make lint        # Run RuboCop + ESLint + Prettier
make build       # Production build for all services
make logs        # Tail all container logs
make shell-api   # Open Rails console inside API container
make shell-db    # psql shell into PostgreSQL
```

---

## Docker Compose Services

| Service | Port | Description |
|---------|------|-------------|
| `api` | 3000 | Rails 8 API |
| `consumer` | — | Karafka billing event consumer |
| `frontend` | 5173 | Vite dev server |
| `db` | 5432 | PostgreSQL 15 |
| `clickhouse` | 8123, 9000 | ClickHouse analytics |
| `kafka` | 9092 | Apache Kafka broker |
| `zookeeper` | 2181 | ZooKeeper (Kafka coordinator) |
| `redis` | 6379 | Redis (Sidekiq + caching) |
| `kafdrop` | 9000 | Kafka UI (dev only) |

---

## Environment Variables

See `.env.example` for the full list with documentation. Key variables:

| Variable | Description |
|----------|-------------|
| `DATABASE_URL` | PostgreSQL connection string |
| `CLICKHOUSE_URL` | ClickHouse HTTP endpoint |
| `KAFKA_BROKERS` | Comma-separated broker list |
| `STRIPE_SECRET_KEY` | Stripe API key (use `sk_test_` in dev) |
| `STRIPE_WEBHOOK_SECRET` | Webhook signing secret for validation |
| `CHARGEBEE_API_KEY` | Chargebee API key |
| `CHARGEBEE_SITE` | Chargebee site subdomain |
| `JWT_SECRET` | Secret for signing JWT access tokens |
| `REDIS_URL` | Redis connection URL |
| `SENDGRID_API_KEY` | Email delivery (dev can use mailhog) |
| `ANOMALY_THRESHOLD_ZSCORE` | Z-score threshold for anomaly flagging (default: 2.5) |

---

## API Overview

Full OpenAPI 3.1 specification: [`docs/api/openapi.yaml`](docs/api/openapi.yaml)  
v1 → v2 migration guide: [`docs/api/v1-to-v2-migration.md`](docs/api/v1-to-v2-migration.md)

Authentication: `Authorization: Bearer <jwt_token>` (user session) or
`Authorization: Bearer rg_live_<key>` (API key) — except `/auth/*`, `/webhooks/*`,
and `/health`.

**Current stable API: v2.** v1 is deprecated and will be removed 2027-01-01.

```
# Auth
POST   /auth/sign_in
DELETE /auth/sign_out
POST   /auth/refresh

# SAML SSO (enterprise)
GET    /auth/saml/:org/init
POST   /auth/saml/:org/callback

# v2 endpoints (recommended)
GET    /api/v2/organizations/:org_id/anomalies
GET    /api/v2/organizations/:org_id/anomalies/:id
PATCH  /api/v2/organizations/:org_id/anomalies/:id/acknowledge
GET    /api/v2/organizations/:org_id/billing_records
GET    /api/v2/organizations/:org_id/billing_records/:id

# Enterprise (v1 + v2)
GET    /api/v1/organizations/:org_id/api_keys
POST   /api/v1/organizations/:org_id/api_keys
POST   /api/v1/organizations/:org_id/api_keys/:id/rotate
DELETE /api/v1/organizations/:org_id/api_keys/:id
GET    /api/v1/organizations/:org_id/webhook_endpoints
POST   /api/v1/organizations/:org_id/webhook_endpoints
GET    /api/v1/organizations/:org_id/audit_logs

# Webhooks (inbound)
POST   /webhooks/stripe
POST   /webhooks/chargebee
```

---

## Production Deployment

### Infrastructure overview

RevenueGuard runs on AWS. Core services:

| Component | AWS service |
|-----------|------------|
| API / Sidekiq / Consumer | ECS Fargate |
| PostgreSQL 15 | RDS Multi-AZ (db.r7g.xlarge) |
| ClickHouse 24 | EC2 (c6i.2xlarge, 3-node cluster) |
| Kafka 3.6 | MSK (kafka.m5.large, 3 brokers) |
| Redis 7 | ElastiCache (r7g.large, 2 nodes) |
| Frontend | S3 + CloudFront |
| Container registry | ECR |
| Secrets | AWS Secrets Manager |

### Deploying a new version

```bash
# Build and push Docker images
make build-prod

# Apply any pending DB migrations (runs inside ECS task)
make migrate-prod

# Deploy to ECS (rolling update)
make deploy ENV=production
```

### Required environment variables (production)

```bash
DATABASE_URL              # RDS PostgreSQL connection string
CLICKHOUSE_URL            # ClickHouse HTTP endpoint
KAFKA_BROKERS             # MSK broker list
REDIS_URL                 # ElastiCache Redis (Sidekiq + cache)
REDIS_RATE_LIMIT_URL      # Separate Redis for rate limiting
STRIPE_SECRET_KEY         # Live Stripe key (sk_live_...)
STRIPE_WEBHOOK_SECRET     # Stripe webhook signing secret
CHARGEBEE_API_KEY         # Chargebee live API key
CHARGEBEE_SITE            # Chargebee site subdomain
CHARGEBEE_WEBHOOK_PASSWORD # Chargebee webhook basic-auth password
JWT_SECRET                # HS256 signing secret (256-bit minimum)
SENTRY_DSN                # Sentry error tracking DSN
APP_HOST                  # Public API hostname (e.g. https://api.revenueguard.io)
SLACK_WEBHOOK_URL         # (Optional) Default Slack alert channel
```

### Health checks

```bash
GET /health        # Returns 200 OK when API is healthy
GET /health/ready  # Returns 200 when DB + Redis connections are ready
```

ALB targets `/health/ready`. ECS task health check uses `/health`.

### Database migrations

Migrations are run as a separate ECS task before the rolling API deployment.
This prevents "migration then deploy" race conditions where old API tasks
encounter new schema columns.

```bash
# Run from CI/CD pipeline
aws ecs run-task --task-definition revenueguard-migrate --cluster production
```

---

## Project Structure

```
revenueguard/
├── backend/                 # Rails 8 API + Karafka consumer
│   ├── app/
│   │   ├── controllers/
│   │   ├── models/
│   │   ├── jobs/
│   │   ├── services/
│   │   └── serializers/
│   ├── config/
│   ├── db/
│   │   └── migrate/
│   ├── karafka.rb
│   └── spec/
├── frontend/                # React 18 + TypeScript + Vite
│   ├── src/
│   │   ├── api/
│   │   ├── components/
│   │   ├── pages/
│   │   ├── hooks/
│   │   └── types/
│   └── public/
├── ml/                      # Python anomaly detection service
│   ├── detectors/
│   ├── models/
│   └── tests/
├── docs/
│   ├── ARCHITECTURE.md
│   ├── adrs/
│   └── rfcs/
├── infra/                   # Terraform (AWS)
├── scripts/
├── .github/
│   └── workflows/
├── docker-compose.yml
├── Makefile
└── .env.example
```

---

## Contributing

See [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) for the full contribution guide,
including branch naming, commit conventions, PR checklist, testing requirements,
and review SLAs.

Quick start:

```bash
git checkout -b feat/<your-feature>
# ... make changes ...
bundle exec rspec && npm test
bundle exec rubocop && bundle exec brakeman -q
# open PR against main
```

---

## License

MIT License — see [LICENSE](LICENSE) for details.
