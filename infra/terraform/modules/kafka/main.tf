# Kafka module — AWS MSK 3.6 cluster with TLS-only broker listeners.
# 3 brokers across 3 AZs for high availability.
# Topic configuration is managed via the MSK API (not Terraform) to avoid
# state drift during manual tuning of retention and partition counts.

resource "aws_msk_configuration" "main" {
  name              = var.name_prefix
  kafka_versions    = ["3.6.0"]
  server_properties = <<-PROPS
    auto.create.topics.enable=false
    default.replication.factor=3
    min.insync.replicas=2
    num.partitions=12
    log.retention.ms=${var.default_retention_ms}
    log.retention.bytes=107374182400
    compression.type=lz4
    socket.request.max.bytes=104857600
    replica.lag.time.max.ms=30000
  PROPS
}

resource "aws_security_group" "kafka" {
  name        = "${var.name_prefix}-kafka"
  description = "MSK Kafka: allow TLS inbound from ECS tasks only"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 9094   # TLS broker listener
    to_port         = 9094
    protocol        = "tcp"
    security_groups = [var.ecs_security_group_id]
    description     = "TLS Kafka from ECS tasks"
  }

  ingress {
    from_port       = 2181   # ZooKeeper (internal MSK use only)
    to_port         = 2181
    protocol        = "tcp"
    security_groups = [aws_security_group.kafka.id]
    description     = "ZooKeeper internal"
    self            = true
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_msk_cluster" "main" {
  cluster_name           = var.name_prefix
  kafka_version          = "3.6.0"
  number_of_broker_nodes = var.number_of_broker_nodes

  broker_node_group_info {
    instance_type   = var.broker_instance_type
    client_subnets  = slice(var.private_subnet_ids, 0, var.number_of_broker_nodes)
    security_groups = [aws_security_group.kafka.id]

    storage_info {
      ebs_storage_info {
        volume_size = var.volume_size_gb
        provisioned_throughput {
          enabled           = true
          volume_throughput = 250   # MiB/s
        }
      }
    }
  }

  configuration_info {
    arn      = aws_msk_configuration.main.arn
    revision = aws_msk_configuration.main.latest_revision
  }

  # TLS-only authentication (no plaintext)
  client_authentication {
    tls {
      certificate_authority_arns = []   # mTLS disabled; TLS encryption only
    }
    unauthenticated = false
  }

  encryption_info {
    encryption_in_transit {
      client_broker = "TLS"
      in_cluster    = true
    }
    encryption_at_rest {
      data_volume_kms_key_id = "alias/revenueguard-kafka"
    }
  }

  # Logging to CloudWatch for broker metrics and consumer group lag
  logging_info {
    broker_logs {
      cloudwatch_logs {
        enabled   = true
        log_group = aws_cloudwatch_log_group.kafka.name
      }
    }
  }

  open_monitoring {
    prometheus {
      jmx_exporter  { enabled_in_broker = true }
      node_exporter { enabled_in_broker = true }
    }
  }

  # Topics:
  #   billing-events          — raw Stripe/Chargebee webhook events (retention: 7d)
  #   anomaly-detections      — detected anomalies for ML pipeline (retention: 30d)
  #   billing-events-dlq      — failed events after 3 consumer retries (retention: 14d)
  # Topic creation is intentionally manual (auto.create.topics.enable=false)
  # to prevent accidental topic proliferation from misconfigured consumers.

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [broker_node_group_info[0].storage_info]   # Allow manual storage expansion
  }
}

resource "aws_cloudwatch_log_group" "kafka" {
  name              = "/msk/${var.name_prefix}"
  retention_in_days = 30
}
