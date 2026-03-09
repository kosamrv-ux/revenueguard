locals {
  name_prefix = "revenueguard-${var.environment}"
  azs         = slice(data.aws_availability_zones.available.names, 0, 3)
}

data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_caller_identity" "current" {}

# -----------------------------------------------
# Networking
# -----------------------------------------------

module "networking" {
  source = "./modules/networking"

  name_prefix          = local.name_prefix
  vpc_cidr             = var.vpc_cidr
  azs                  = local.azs
  private_subnet_cidrs = var.private_subnet_cidrs
  public_subnet_cidrs  = var.public_subnet_cidrs
}

# -----------------------------------------------
# ECS (API + Sidekiq workers)
# -----------------------------------------------

module "ecs" {
  source = "./modules/ecs"

  name_prefix              = local.name_prefix
  environment              = var.environment
  vpc_id                   = module.networking.vpc_id
  public_subnet_ids        = module.networking.public_subnet_ids
  private_subnet_ids       = module.networking.private_subnet_ids
  aws_region               = var.aws_region
  aws_account_id           = data.aws_caller_identity.current.account_id

  api_image_tag            = var.api_image_tag
  sidekiq_image_tag        = var.sidekiq_image_tag
  api_desired_count        = var.api_desired_count
  api_min_count            = var.api_min_count
  api_max_count            = var.api_max_count
  sidekiq_desired_count    = var.sidekiq_desired_count

  # Secrets injected via Secrets Manager — never in environment variables as plaintext
  db_password_secret_arn    = var.db_password_secret_arn
  jwt_secret_arn            = var.jwt_secret_arn
  stripe_webhook_secret_arn = var.stripe_webhook_secret_arn

  # Connection strings passed as secrets so they carry host:port without password
  redis_url_secret_arn     = aws_secretsmanager_secret.redis_url.arn
  database_url_secret_arn  = aws_secretsmanager_secret.database_url.arn

  depends_on = [module.rds, module.elasticache]
}

# -----------------------------------------------
# RDS PostgreSQL 15
# -----------------------------------------------

module "rds" {
  source = "./modules/rds"

  name_prefix          = local.name_prefix
  environment          = var.environment
  vpc_id               = module.networking.vpc_id
  private_subnet_ids   = module.networking.private_subnet_ids
  ecs_security_group_id = module.ecs.tasks_security_group_id

  instance_class          = var.rds_instance_class
  storage_gb              = var.rds_storage_gb
  multi_az                = var.rds_multi_az
  postgres_version        = var.rds_postgres_version
  backup_retention_days   = var.rds_backup_retention_days
  db_password_secret_arn  = var.db_password_secret_arn

  # Performance Insights enabled for production query analysis
  performance_insights_enabled = var.environment == "production"
}

# -----------------------------------------------
# ElastiCache Redis 7 (cluster mode disabled — single shard with read replicas)
# -----------------------------------------------

module "elasticache" {
  source = "./modules/elasticache"

  name_prefix              = local.name_prefix
  environment              = var.environment
  vpc_id                   = module.networking.vpc_id
  private_subnet_ids       = module.networking.private_subnet_ids
  ecs_security_group_id    = module.ecs.tasks_security_group_id

  node_type                = var.redis_node_type
  num_cache_clusters       = var.redis_num_cache_clusters

  # at-rest and in-transit encryption required for PCI compliance
  at_rest_encryption_enabled  = true
  transit_encryption_enabled  = true
}

# -----------------------------------------------
# MSK Kafka 3.6
# -----------------------------------------------

module "kafka" {
  source = "./modules/kafka"

  name_prefix                  = local.name_prefix
  environment                  = var.environment
  vpc_id                       = module.networking.vpc_id
  private_subnet_ids           = module.networking.private_subnet_ids
  ecs_security_group_id        = module.ecs.tasks_security_group_id

  broker_instance_type         = var.kafka_broker_instance_type
  number_of_broker_nodes       = var.kafka_number_of_broker_nodes
  volume_size_gb               = var.kafka_volume_size_gb

  # Topic retention: billing events retained 7 days for replay
  # Longer retention is in S3 via MSK Connect S3 sink connector
  default_retention_ms         = 604800000   # 7 days
}

# -----------------------------------------------
# Secrets Manager: derived connection strings
# (host:port assembled from module outputs, written by Terraform)
# -----------------------------------------------

resource "aws_secretsmanager_secret" "database_url" {
  name        = "${local.name_prefix}/database-url"
  description = "Full DATABASE_URL for the Rails API (postgres://user:pass@host:5432/db)"
  kms_key_id  = "alias/revenueguard-secrets"

  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret" "redis_url" {
  name        = "${local.name_prefix}/redis-url"
  description = "Full REDIS_URL for Rails cache and Sidekiq"
  kms_key_id  = "alias/revenueguard-secrets"

  recovery_window_in_days = 7
}
