variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment (production, staging)"
  type        = string
  validation {
    condition     = contains(["production", "staging"], var.environment)
    error_message = "environment must be 'production' or 'staging'."
  }
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets (one per AZ)"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets (one per AZ)"
  type        = list(string)
  default     = ["10.0.101.0/24", "10.0.102.0/24", "10.0.103.0/24"]
}

# -----------------------------------------------
# ECS
# -----------------------------------------------

variable "api_image_tag" {
  description = "Docker image tag to deploy for the API service"
  type        = string
}

variable "sidekiq_image_tag" {
  description = "Docker image tag to deploy for the Sidekiq worker service"
  type        = string
}

variable "api_desired_count" {
  description = "Desired number of API ECS tasks"
  type        = number
  default     = 3
}

variable "api_min_count" {
  description = "Minimum number of API ECS tasks (auto-scaling floor)"
  type        = number
  default     = 2
}

variable "api_max_count" {
  description = "Maximum number of API ECS tasks (auto-scaling ceiling)"
  type        = number
  default     = 20
}

variable "sidekiq_desired_count" {
  description = "Desired number of Sidekiq ECS tasks"
  type        = number
  default     = 2
}

# -----------------------------------------------
# RDS PostgreSQL
# -----------------------------------------------

variable "rds_instance_class" {
  description = "RDS instance type"
  type        = string
  default     = "db.r7g.large"
}

variable "rds_storage_gb" {
  description = "Allocated storage in GB (auto-scaling enabled up to 500 GB)"
  type        = number
  default     = 100
}

variable "rds_multi_az" {
  description = "Enable Multi-AZ deployment for RDS"
  type        = bool
  default     = true
}

variable "rds_postgres_version" {
  description = "PostgreSQL major version"
  type        = string
  default     = "15"
}

variable "rds_backup_retention_days" {
  description = "Number of days to retain automated backups"
  type        = number
  default     = 14
}

# -----------------------------------------------
# ElastiCache Redis
# -----------------------------------------------

variable "redis_node_type" {
  description = "ElastiCache Redis node type"
  type        = string
  default     = "cache.r7g.large"
}

variable "redis_num_cache_clusters" {
  description = "Number of cache clusters in the replication group"
  type        = number
  default     = 2
}

# -----------------------------------------------
# MSK Kafka
# -----------------------------------------------

variable "kafka_broker_instance_type" {
  description = "MSK broker instance type"
  type        = string
  default     = "kafka.m5.xlarge"
}

variable "kafka_number_of_broker_nodes" {
  description = "Number of Kafka broker nodes (must be a multiple of AZ count)"
  type        = number
  default     = 3
}

variable "kafka_volume_size_gb" {
  description = "EBS volume size per Kafka broker in GB"
  type        = number
  default     = 1000
}

# -----------------------------------------------
# Secrets (referenced from AWS Secrets Manager)
# -----------------------------------------------

variable "db_password_secret_arn" {
  description = "ARN of the Secrets Manager secret containing the RDS master password"
  type        = string
  sensitive   = true
}

variable "jwt_secret_arn" {
  description = "ARN of the Secrets Manager secret containing the JWT signing key"
  type        = string
  sensitive   = true
}

variable "stripe_webhook_secret_arn" {
  description = "ARN of the Secrets Manager secret for Stripe webhook signing secret"
  type        = string
  sensitive   = true
}
