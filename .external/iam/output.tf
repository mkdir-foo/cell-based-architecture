# Note: These keys have superadmin access! Protect them well.
# To see the secret key, use:

# terraform console
# nonsensitive(module.iam.AWS_ACCESS_KEY_ID)
# nonsensitive(module.iam.AWS_SECRET_ACCESS_KEY)
# aws configure

output "AWS_ACCESS_KEY_ID" {
  value       = aws_iam_access_key.superadmin.id
  description = "Access Key for Superuser"
}

output "AWS_SECRET_ACCESS_KEY" {
  value       = aws_iam_access_key.superadmin.secret
  sensitive   = true
  description = "Secret Access Key for Superuser"
}

output "ci_role_arns" {
  value = { for k, v in aws_iam_role.gha : k => v.arn }
}
