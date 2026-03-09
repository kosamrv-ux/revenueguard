output "vpc_id" {
  description = "VPC ID"
  value       = module.networking.vpc_id
}

output "alb_dns_name" {
  description = "Application Load Balancer DNS name (point CNAME records here)"
  value       = module.ecs.alb_dns_name
}

output "api_ecs_cluster_arn" {
  description = "ECS cluster ARN for API and Sidekiq services"
  value       = module.ecs.cluster_arn
}

output "api_ecs_service_name" {
  description = "ECS service name for the API"
  value       = module.ecs.api_service_name
}

output "sidekiq_ecs_service_name" {
  description = "ECS service name for Sidekiq workers"
  value       = module.ecs.sidekiq_service_name
}

output "rds_endpoint" {
  description = "RDS writer endpoint (do not expose publicly)"
  value       = module.rds.writer_endpoint
  sensitive   = true
}

output "rds_reader_endpoint" {
  description = "RDS reader endpoint for read replicas"
  value       = module.rds.reader_endpoint
  sensitive   = true
}

output "redis_primary_endpoint" {
  description = "ElastiCache Redis primary endpoint"
  value       = module.elasticache.primary_endpoint
  sensitive   = true
}

output "kafka_bootstrap_brokers_tls" {
  description = "MSK Kafka bootstrap broker string (TLS)"
  value       = module.kafka.bootstrap_brokers_tls
  sensitive   = true
}

output "ecs_task_execution_role_arn" {
  description = "IAM role ARN for ECS task execution (ECR pull, Secrets Manager)"
  value       = module.ecs.task_execution_role_arn
}

output "ecs_task_role_arn" {
  description = "IAM role ARN for ECS task runtime (S3, SES, CloudWatch)"
  value       = module.ecs.task_role_arn
}
