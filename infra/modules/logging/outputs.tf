output "kms_key_arn" {
  value = aws_kms_key.logs.arn
}

output "bucket_id" {
  value = aws_s3_bucket.logs.id
}

output "bucket_arn" {
  value = aws_s3_bucket.logs.arn
}

output "log_group_names" {
  value = { for k, v in aws_cloudwatch_log_group.tier : k => v.name }
}

output "log_group_arns" {
  value = { for k, v in aws_cloudwatch_log_group.tier : k => v.arn }
}
