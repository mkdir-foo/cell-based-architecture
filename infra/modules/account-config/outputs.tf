output "cloudtrail_arn" {
  value = aws_cloudtrail.this.arn
}

output "cloudtrail_log_group_name" {
  value = aws_cloudwatch_log_group.cloudtrail.name
}

output "ssm_session_log_group_arn" {
  value = aws_cloudwatch_log_group.ssm_sessions.arn
}

output "bucket_arn" {
  value = aws_s3_bucket.trail.arn
}

output "bucket_id" {
  description = "Account archive bucket (CloudTrail, AWS Config delivery)."
  value       = aws_s3_bucket.trail.id
}
