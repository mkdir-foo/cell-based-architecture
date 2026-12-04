output "instance_id" {
  value = aws_instance.db.id
}

output "private_ip" {
  value = aws_instance.db.private_ip
}

output "hostname" {
  value = aws_route53_record.db.fqdn
}

output "security_group_id" {
  value = aws_security_group.db.id
}

output "secret_arn" {
  value      = aws_secretsmanager_secret.app.arn
  depends_on = [aws_secretsmanager_secret_version.app]
}

output "kms_key_arn" {
  value = aws_kms_key.db.arn
}

output "dump_bucket" {
  value = aws_s3_bucket.dumps.id
}
