# Deployment Runbook — RevenueGuard

**Owner**: Platform Engineering  
**Last Updated**: June 2026  
**Environment targets**: staging, production

> See also: [README.md production deployment section](../README.md#production-deployment)
> for the AWS infrastructure overview and required environment variables.

---

## Overview

RevenueGuard runs on AWS ECS Fargate with separate task families for the Rails API,
Sidekiq background workers, and the Kafka consumer.  Deployments are managed by the
`.github/workflows/deploy.yml` pipeline.

```
[GitHub Actions] → [ECR] → [ECS: API + Sidekiq rolling update] → [Smoke Test]
```

---

## Normal Deployment (automated)

### Staging
Push to `main` branch.  The CI pipeline builds, runs migrations, and deploys automatically.

### Production
Push to `production` branch (via PR merge from `main` after staging validation).

### Manual trigger
Use the **Deploy** workflow dispatch in GitHub Actions UI, selecting environment and optional image tag.

---

## Pre-deployment Checklist

- [ ] All tests passing on `main`
- [ ] No open Sentry P0/P1 issues in production
- [ ] Staging smoke test green for at least 30 minutes
- [ ] No active DB migrations with table locks (`select * from pg_locks`)
- [ ] Notify `#eng-deployments` Slack channel

---

## Running Database Migrations

Migrations run automatically as part of the deploy pipeline via `ECS Run Task`.
For manual migration (emergency or hotfix):

```bash
# Find the task definition
aws ecs list-task-definitions --family-prefix revenueguard-production-api \
  --sort DESC --query 'taskDefinitionArns[0]'

# Run migration task
aws ecs run-task \
  --cluster revenueguard-production \
  --task-definition revenueguard-production-api \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[subnet-xxx],securityGroups=[sg-xxx],assignPublicIp=DISABLED}" \
  --overrides '{"containerOverrides":[{"name":"api","command":["bundle","exec","rails","db:migrate"]}]}'
```

**Important**: Always run `db:migrate` *before* deploying new code.
Zero-downtime migrations follow the expand-contract pattern:
1. Deploy migration that adds columns/tables (backward-compatible)
2. Deploy code that reads/writes new columns
3. Deploy migration that drops old columns

---

## Rollback Procedure

### Fast rollback (< 2 minutes)

```bash
ENV=production
CLUSTER=revenueguard-${ENV}

# Find the previous task definition revision
PREV_TASK_DEF=$(aws ecs describe-services \
  --cluster ${CLUSTER} \
  --services revenueguard-${ENV}-api \
  --query 'services[0].deployments[1].taskDefinition' \
  --output text)

# Force ECS to roll back to the previous task definition
aws ecs update-service \
  --cluster ${CLUSTER} \
  --service revenueguard-${ENV}-api \
  --task-definition ${PREV_TASK_DEF} \
  --force-new-deployment

aws ecs wait services-stable --cluster ${CLUSTER} --services revenueguard-${ENV}-api
```

### Database rollback

If a migration must be rolled back:

```bash
# Identify the migration version to roll back to
bundle exec rails db:rollback STEP=1
```

Destructive rollbacks (dropping columns) require a maintenance window.

---

## Scaling

### Manual scale-out (traffic spike)

```bash
ENV=production
aws ecs update-service \
  --cluster revenueguard-${ENV} \
  --service revenueguard-${ENV}-api \
  --desired-count 15
```

Auto-scaling resumes control after the cooldown period (120s scale-in, 60s scale-out).

### Sidekiq scaling

Sidekiq does not auto-scale.  Scale manually if billing_ingestion queue depth exceeds 2,000:

```bash
aws ecs update-service \
  --cluster revenueguard-production \
  --service revenueguard-production-sidekiq \
  --desired-count 6
```

Monitor queue depth via the Sidekiq dashboard at `/sidekiq` (VPN required in production).

---

## Secrets Rotation

All secrets live in AWS Secrets Manager.  Rotation schedule:

| Secret | Rotation | Method |
|---|---|---|
| `DATABASE_URL` | 90 days | Lambda rotation function |
| `JWT_SECRET` | 180 days | Manual (requires reissuing all tokens) |
| `STRIPE_WEBHOOK_SECRET` | On compromise | Stripe dashboard → new signing secret |
| `CHARGEBEE_API_KEY` | 90 days | Chargebee admin → regenerate |
| `SLACK_OPS_WEBHOOK_URL` | 365 days | Slack app settings |

After rotating `JWT_SECRET`, all active sessions will be invalidated.
Coordinate with customer-facing teams before rotation.

---

## Health Endpoints

| Endpoint | Description |
|---|---|
| `GET /health` | Liveness check (returns 200 if process running) |
| `GET /health/ready` | Readiness check (DB + Redis + Kafka connectivity) |
| `GET /metrics` | Prometheus metrics (internal only, port 9090) |

---

## Emergency Contacts

| Role | Contact |
|---|---|
| On-call engineer | PagerDuty: revenueguard-oncall |
| Platform lead | #eng-platform (Slack) |
| AWS account | ops@revenueguard.io |

---

## v1.0.0 Post-launch checklist (June 2026)

- [ ] Verify all 43 enterprise commits deployed cleanly to production
- [ ] Confirm SAML SSO metadata URL registered in Okta for first enterprise customer
- [ ] Test API key rotation flow end-to-end on production
- [ ] Confirm webhook delivery retrying correctly with HMAC signatures
- [ ] Validate ClickHouse anomaly_feedback table receiving feedback events
- [ ] Check NightlyReconciliationJob scheduled in Sidekiq cron (`make verify-cron ENV=production`)
- [ ] Validate rate limiting headers present on v2 responses
- [ ] Confirm X-API-Deprecation header absent from v2 responses (only on v1)
- [ ] Review ErrorBudgetTracker Redis keys exist for stripe/chargebee
- [ ] Update status page: v1.0.0 Generally Available
