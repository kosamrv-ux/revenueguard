# Disaster Recovery Runbook — RevenueGuard

**Owner**: Platform Engineering  
**Last Updated**: March 2026  
**RTO Target**: 4 hours (Tier 1 outage)  
**RPO Target**: 15 minutes (last committed transaction)

---

## Tier Classification

| Tier | Description | RTO | RPO |
|---|---|---|---|
| Tier 1 | Complete platform unavailability | 4h | 15 min |
| Tier 2 | Partial degradation (one service down) | 8h | 1h |
| Tier 3 | Non-critical feature failure | 24h | 4h |

---

## Architecture Overview

```
                    ┌─────────────────────────────────────────┐
                    │              AWS us-east-1               │
                    │                                          │
Internet ──── ALB ──┤── ECS Fargate (API, Sidekiq, Consumer)  │
                    │           │         │                    │
                    │        RDS PG15   MSK Kafka              │
                    │       (Multi-AZ)   (3 brokers)          │
                    │           │                              │
                    │      ElastiCache                         │
                    │         Redis 7                          │
                    └─────────────────────────────────────────┘
                              │ replication
                    ┌─────────────────────────────────────────┐
                    │         AWS us-west-2 (DR region)        │
                    │    RDS Read Replica (promote if needed)  │
                    │    S3 cross-region replication (exports) │
                    └─────────────────────────────────────────┘
```

---

## Scenario 1: Database (RDS) Failure

### Detection
- CloudWatch alarm: `RDSInstanceStatus != available`
- Application errors: `PG::ConnectionBad` in Sentry

### Multi-AZ automatic failover (most common case)
RDS Multi-AZ provides automatic failover with 60–120 second downtime.
No manual intervention needed.  DNS endpoint automatically routes to standby.

**Verify recovery:**
```bash
# Check RDS instance status
aws rds describe-db-instances \
  --db-instance-identifier revenueguard-production \
  --query 'DBInstances[0].DBInstanceStatus'

# Verify ECS tasks are reconnecting
aws ecs describe-services \
  --cluster revenueguard-production \
  --services revenueguard-production-api \
  --query 'services[0].runningCount'
```

### Single-AZ failure or extended RDS outage
1. Promote the `us-west-2` read replica:
```bash
aws rds promote-read-replica \
  --db-instance-identifier revenueguard-production-replica-west
```
2. Update `DATABASE_URL` in Secrets Manager to point to the promoted instance
3. Trigger ECS rolling deploy to pick up new secret
4. Estimated downtime: 10–15 minutes for promotion + deploy

### Point-in-time restore (data corruption)
```bash
# Identify last clean backup
aws rds describe-db-snapshots \
  --db-instance-identifier revenueguard-production \
  --query 'sort_by(DBSnapshots, &SnapshotCreateTime)[-1]'

# Restore to a new instance
aws rds restore-db-instance-to-point-in-time \
  --source-db-instance-identifier revenueguard-production \
  --target-db-instance-identifier revenueguard-production-restored \
  --restore-time 2026-03-15T14:00:00Z

# After validation, update DATABASE_URL and deploy
```

---

## Scenario 2: Redis (ElastiCache) Failure

### Detection
- `Redis::ConnectionError` in Sentry
- Rack::Attack throttle state lost (rate limits reset to zero)

### Automatic failover
ElastiCache Multi-AZ with automatic failover promotes a read replica within 1–2 minutes.
SNS notification sent to ops channel.

**Verify:**
```bash
aws elasticache describe-replication-groups \
  --replication-group-id revenueguard-production \
  --query 'ReplicationGroups[0].MemberClusters'
```

### Redis-down degraded mode
The application continues to function without Redis with the following degradation:
- Cache miss on all QueryCache requests (higher DB load, slower responses)
- Rack::Attack rate limiting non-functional (Redis-backed counters unavailable)
- Sidekiq cannot connect → background jobs queue up (jobs are persisted in Redis; data loss possible if Redis is lost before Sidekiq drains)

**Mitigation**: Enable CloudFront-based rate limiting as a fallback if Rack::Attack is non-functional for > 30 minutes.

---

## Scenario 3: Kafka (MSK) Broker Failure

### Detection
- Consumer lag alarm: `consumer_lag > 10,000` for > 5 minutes
- Sentry: `Rdkafka::RdkafkaError` in consumers

### MSK multi-broker failover
MSK with 3 brokers tolerates 1 broker failure without downtime.
Kafka rebalances automatically.

### Full MSK cluster loss
Billing events are durably written to PostgreSQL via webhook ingestion path first.
Kafka is used for async fan-out (anomaly detection pipeline).
Events can be replayed from the `billing_records` table:

```bash
# Enqueue replay job for all unprocessed billing records in the last 24h
bundle exec rails runner '
  BillingRecord.unprocessed.where("created_at > ?", 24.hours.ago)
    .find_each { |r| TriggerAnomalyCheckJob.perform_later(r.id) }
'
```

---

## Scenario 4: ECS Service Failure

### API service down (all tasks crashed)
```bash
# Force new deployment (pulls fresh image, recycles tasks)
aws ecs update-service \
  --cluster revenueguard-production \
  --service revenueguard-production-api \
  --force-new-deployment

# If crash-looping, roll back to previous task definition
PREV=$(aws ecs describe-services \
  --cluster revenueguard-production \
  --services revenueguard-production-api \
  --query 'services[0].deployments[1].taskDefinition' \
  --output text)

aws ecs update-service \
  --cluster revenueguard-production \
  --service revenueguard-production-api \
  --task-definition $PREV
```

### Sidekiq dead letter backlog
After resolving the underlying issue, drain the dead letter set:
```bash
# Via Sidekiq Web UI — accessible on VPN at http://[sidekiq-task-ip]:3000/sidekiq
# Bulk retry: Sidekiq Web → Dead → Retry All

# Or programmatically
bundle exec rails runner 'Sidekiq::DeadSet.new.each(&:retry)'
```

---

## Backup Verification Schedule

| Backup Type | Frequency | Verification |
|---|---|---|
| RDS automated snapshot | Daily | Monthly restore test to isolated VPC |
| RDS transaction logs | Continuous (15 min RPO) | Quarterly point-in-time restore test |
| ClickHouse S3 backup | Daily | Quarterly restore test |
| Terraform state (S3) | On every `terraform apply` | Quarterly `terraform plan` against backup |

---

## Communication During an Outage

1. **Internal**: Post status in `#incidents` Slack channel every 15 minutes
2. **Status page**: Update https://status.revenueguard.io (Statuspage.io)
3. **Customer notification** (Tier 1 only): Email via SES template `INCIDENT_NOTIFICATION`
4. **Post-mortem**: Required within 5 business days for all Tier 1 incidents

---

## Recovery Checklist

- [ ] Root cause identified
- [ ] Service restored and health checks passing
- [ ] Background job queues draining normally
- [ ] Billing webhook ingestion verified (Stripe dashboard → recent events)
- [ ] Anomaly detection pipeline running (check consumer lag)
- [ ] Cache warmed for top 50 orgs: `rails runner 'Organization.active.limit(50).each { |o| WarmAnalyticsCacheJob.perform_later(o.id) }'`
- [ ] Alerts reviewed and acknowledged
- [ ] Post-mortem scheduled
