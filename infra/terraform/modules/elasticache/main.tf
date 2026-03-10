# ElastiCache module — Redis 7 replication group for Rails cache + Sidekiq.
# Cluster mode disabled (single shard) — sufficient for current 200 GB data budget.
# Re-evaluate cluster mode if key-space exceeds 50 GB (tracked in infra/adrs/ADR-005).

resource "aws_elasticache_subnet_group" "main" {
  name        = var.name_prefix
  subnet_ids  = var.private_subnet_ids
  description = "RevenueGuard ElastiCache subnet group"
}

resource "aws_security_group" "redis" {
  name        = "${var.name_prefix}-redis"
  description = "ElastiCache Redis: allow inbound from ECS tasks only"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 6379
    to_port         = 6379
    protocol        = "tcp"
    security_groups = [var.ecs_security_group_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_elasticache_parameter_group" "main" {
  name   = "${var.name_prefix}-redis7"
  family = "redis7"

  parameter {
    name  = "maxmemory-policy"
    value = "allkeys-lru"   # Cache-safe: evict LRU keys under memory pressure
  }

  parameter {
    name  = "activerehashing"
    value = "yes"
  }

  parameter {
    name  = "hz"
    value = "20"            # More frequent background tasks for tighter TTL enforcement
  }

  # Slow log for Redis commands taking > 100 ms
  parameter {
    name  = "slowlog-log-slower-than"
    value = "100000"        # microseconds
  }

  parameter {
    name  = "slowlog-max-len"
    value = "512"
  }
}

resource "aws_elasticache_replication_group" "main" {
  replication_group_id = var.name_prefix
  description          = "RevenueGuard Redis — Rails cache and Sidekiq queue store"

  node_type            = var.node_type
  num_cache_clusters   = var.num_cache_clusters
  parameter_group_name = aws_elasticache_parameter_group.main.name

  engine_version       = "7.1"
  port                 = 6379

  subnet_group_name    = aws_elasticache_subnet_group.main.name
  security_group_ids   = [aws_security_group.redis.id]

  at_rest_encryption_enabled  = var.at_rest_encryption_enabled
  transit_encryption_enabled  = var.transit_encryption_enabled

  # Automatic failover: promotes read replica to primary if primary fails
  automatic_failover_enabled = var.num_cache_clusters > 1

  # Maintenance window chosen to avoid peak-traffic hours (US East business hours)
  maintenance_window         = "sat:06:00-sat:07:00"
  snapshot_window            = "04:00-05:00"
  snapshot_retention_limit   = 3

  # Notify on failover events so on-call can verify Sidekiq reconnects cleanly
  notification_topic_arn = aws_sns_topic.elasticache_events.arn

  apply_immediately = var.environment != "production"

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [num_cache_clusters]  # Managed manually for now
  }
}

resource "aws_sns_topic" "elasticache_events" {
  name = "${var.name_prefix}-elasticache-events"
}
