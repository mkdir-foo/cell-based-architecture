# Per-cell outputs, keyed by cell name.

output "alerts_topic_arns" {
  description = "Subscribe the incident-response tool here."
  value       = { for k, m in module.alerts : k => m.topic_arn }
}

output "platform_alerts_topic_arn" {
  description = "Account-wide events land here."
  value       = module.platform_alerts.topic_arn
}

output "log_groups" {
  value = { for k, m in module.logging : k => m.log_group_names }
}

output "vpc_ids" {
  value = { for k, m in module.network : k => m.vpc_id }
}

output "public_subnet_ids" {
  description = "Place the runtime here."
  value       = { for k, m in module.network : k => m.public_subnet_ids }
}

output "ecr_repository_urls" {
  value = { for k, m in module.runtime : k => m.ecr_repository_urls }
}

output "cloudfront_domains" {
  value = { for k, m in module.runtime : k => m.cloudfront_domain_name }
}

output "alb_dns_names" {
  value = { for k, m in module.runtime : k => m.alb_dns_name }
}

output "ecs_clusters" {
  value = { for k, m in module.runtime : k => m.cluster_name }
}

output "db_hostnames" {
  description = "Internal DNS name of Postgres."
  value       = { for k, m in module.database : k => m.hostname }
}

output "db_secret_arns" {
  description = "Secrets Manager secret holding the app DB credentials."
  value       = { for k, m in module.database : k => m.secret_arn }
}

output "db_instance_ids" {
  description = "Connect with: aws ssm start-session --target <id>"
  value       = { for k, m in module.database : k => m.instance_id }
}
