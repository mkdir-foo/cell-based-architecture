output "gha_role_arns" {
  description = "CI role ARNs keyed by role (plan, apply)."
  value       = { for k, r in aws_iam_role.gha : k => r.arn }
}
