output "cluster_name" {
  value = aws_ecs_cluster.this.name
}

output "cluster_arn" {
  value = aws_ecs_cluster.this.arn
}

output "service_names" {
  value = {
    web = aws_ecs_service.web.name
    api = aws_ecs_service.api.name
  }
}

output "service_arns" {
  value = {
    web = aws_ecs_service.web.id
    api = aws_ecs_service.api.id
  }
}

output "ecr_repository_urls" {
  value = { for k, v in aws_ecr_repository.this : k => v.repository_url }
}

output "ecr_repository_arns" {
  value = [for v in aws_ecr_repository.this : v.arn]
}

output "execution_role_arn" {
  value = aws_iam_role.execution.arn
}

output "task_role_arn" {
  value = aws_iam_role.task.arn
}

output "api_security_group_id" {
  value = aws_security_group.api.id
}

output "alb_dns_name" {
  value = aws_lb.this.dns_name
}

output "cloudfront_domain_name" {
  # value = aws_cloudfront_distribution.this.domain_name
  value = null
}
