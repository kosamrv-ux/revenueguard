# ECS module — provisions the cluster, ALB, API service, and Sidekiq worker service.
# Auto-scaling on the API service responds to CPU and SQS/Sidekiq queue depth via
# custom CloudWatch metrics published by the MetricsCollector service.

locals {
  ecr_base = "${var.aws_account_id}.dkr.ecr.${var.aws_region}.amazonaws.com/revenueguard"
}

# -----------------------------------------------
# ECS Cluster
# -----------------------------------------------

resource "aws_ecs_cluster" "main" {
  name = var.name_prefix

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_ecs_cluster_capacity_providers" "main" {
  cluster_name       = aws_ecs_cluster.main.name
  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    base              = 2          # Always keep 2 FARGATE tasks for API (not SPOT)
    weight            = 60
    capacity_provider = "FARGATE"
  }

  default_capacity_provider_strategy {
    weight            = 40
    capacity_provider = "FARGATE_SPOT"
  }
}

# -----------------------------------------------
# Application Load Balancer
# -----------------------------------------------

resource "aws_lb" "main" {
  name               = "${var.name_prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.public_subnet_ids

  enable_deletion_protection = var.environment == "production"

  access_logs {
    bucket  = aws_s3_bucket.alb_logs.bucket
    prefix  = "alb"
    enabled = true
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.main.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = data.aws_acm_certificate.api.arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
}

resource "aws_lb_listener" "http_redirect" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_target_group" "api" {
  name        = "${var.name_prefix}-api"
  port        = 3000
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"

  health_check {
    enabled             = true
    path                = "/health"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200"
  }

  deregistration_delay = 30
}

# -----------------------------------------------
# API ECS Service
# -----------------------------------------------

resource "aws_ecs_task_definition" "api" {
  family                   = "${var.name_prefix}-api"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "1024"   # 1 vCPU
  memory                   = "2048"   # 2 GB
  execution_role_arn       = aws_iam_role.task_execution.arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([
    {
      name      = "api"
      image     = "${local.ecr_base}/api:${var.api_image_tag}"
      essential = true

      portMappings = [{ containerPort = 3000, protocol = "tcp" }]

      environment = [
        { name = "RAILS_ENV",   value = var.environment == "production" ? "production" : "staging" },
        { name = "RAILS_LOG_TO_STDOUT", value = "true" },
        { name = "PORT",        value = "3000" }
      ]

      secrets = [
        { name = "DATABASE_URL",            valueFrom = var.database_url_secret_arn },
        { name = "REDIS_URL",               valueFrom = var.redis_url_secret_arn },
        { name = "JWT_SECRET",              valueFrom = var.jwt_secret_arn },
        { name = "STRIPE_WEBHOOK_SECRET",   valueFrom = var.stripe_webhook_secret_arn }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.api.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "api"
        }
      }

      healthCheck = {
        command     = ["CMD-SHELL", "curl -sf http://localhost:3000/health || exit 1"]
        interval    = 15
        timeout     = 5
        retries     = 3
        startPeriod = 30
      }
    }
  ])
}

resource "aws_ecs_service" "api" {
  name            = "${var.name_prefix}-api"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.api.arn
  desired_count   = var.api_desired_count

  capacity_provider_strategy {
    capacity_provider = "FARGATE"
    base              = var.api_min_count
    weight            = 60
  }

  capacity_provider_strategy {
    capacity_provider = "FARGATE_SPOT"
    weight            = 40
  }

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.tasks.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.api.arn
    container_name   = "api"
    container_port   = 3000
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  deployment_controller {
    type = "ECS"
  }

  lifecycle {
    ignore_changes = [desired_count]  # Managed by auto-scaling
  }
}

# -----------------------------------------------
# Sidekiq ECS Service
# -----------------------------------------------

resource "aws_ecs_task_definition" "sidekiq" {
  family                   = "${var.name_prefix}-sidekiq"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "2048"   # 2 vCPU (CPU-bound: anomaly detection, ML scoring)
  memory                   = "4096"   # 4 GB
  execution_role_arn       = aws_iam_role.task_execution.arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([
    {
      name      = "sidekiq"
      image     = "${local.ecr_base}/api:${var.sidekiq_image_tag}"
      essential = true
      command   = ["bundle", "exec", "sidekiq", "-C", "config/sidekiq.yml"]

      environment = [
        { name = "RAILS_ENV",           value = var.environment == "production" ? "production" : "staging" },
        { name = "RAILS_LOG_TO_STDOUT", value = "true" }
      ]

      secrets = [
        { name = "DATABASE_URL",          valueFrom = var.database_url_secret_arn },
        { name = "REDIS_URL",             valueFrom = var.redis_url_secret_arn },
        { name = "JWT_SECRET",            valueFrom = var.jwt_secret_arn }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.sidekiq.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "sidekiq"
        }
      }
    }
  ])

  # Graceful shutdown: give Sidekiq 60s to finish current jobs before SIGKILL
  stop_timeout = 60
}

resource "aws_ecs_service" "sidekiq" {
  name            = "${var.name_prefix}-sidekiq"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.sidekiq.arn
  desired_count   = var.sidekiq_desired_count

  capacity_provider_strategy {
    capacity_provider = "FARGATE"
    weight            = 100   # Sidekiq on stable FARGATE only — no SPOT interruptions
  }

  network_configuration {
    subnets         = var.private_subnet_ids
    security_groups = [aws_security_group.tasks.id]
    assign_public_ip = false
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
}

# -----------------------------------------------
# Auto-scaling: API service
# -----------------------------------------------

resource "aws_appautoscaling_target" "api" {
  max_capacity       = var.api_max_count
  min_capacity       = var.api_min_count
  resource_id        = "service/${aws_ecs_cluster.main.name}/${aws_ecs_service.api.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "api_cpu" {
  name               = "${var.name_prefix}-api-cpu-scaling"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.api.resource_id
  scalable_dimension = aws_appautoscaling_target.api.scalable_dimension
  service_namespace  = aws_appautoscaling_target.api.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value       = 65.0
    scale_in_cooldown  = 120
    scale_out_cooldown = 60
  }
}

# -----------------------------------------------
# CloudWatch Log Groups
# -----------------------------------------------

resource "aws_cloudwatch_log_group" "api" {
  name              = "/ecs/${var.name_prefix}/api"
  retention_in_days = 30
}

resource "aws_cloudwatch_log_group" "sidekiq" {
  name              = "/ecs/${var.name_prefix}/sidekiq"
  retention_in_days = 30
}

# -----------------------------------------------
# Security Groups
# -----------------------------------------------

resource "aws_security_group" "alb" {
  name        = "${var.name_prefix}-alb"
  description = "ALB: allow 80/443 inbound from internet"
  vpc_id      = var.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "tasks" {
  name        = "${var.name_prefix}-tasks"
  description = "ECS tasks: allow inbound from ALB only"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 3000
    to_port         = 3000
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# -----------------------------------------------
# ALB Access Logs S3 Bucket
# -----------------------------------------------

resource "aws_s3_bucket" "alb_logs" {
  bucket = "${var.name_prefix}-alb-logs-${var.aws_account_id}"
}

resource "aws_s3_bucket_lifecycle_configuration" "alb_logs" {
  bucket = aws_s3_bucket.alb_logs.id

  rule {
    id     = "expire-old-logs"
    status = "Enabled"

    expiration {
      days = 90
    }
  }
}

# -----------------------------------------------
# Data sources
# -----------------------------------------------

data "aws_acm_certificate" "api" {
  domain      = "api.revenueguard.io"
  statuses    = ["ISSUED"]
  most_recent = true
}
