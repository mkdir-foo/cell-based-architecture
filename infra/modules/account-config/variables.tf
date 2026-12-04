variable "name" {
  description = "Name prefix for account-level resources (not cell-scoped)."
  type        = string
}

variable "retention_days" {
  description = "CloudWatch Logs retention for the CloudTrail and SSM session log groups."
  type        = number
  default     = 365
}

variable "archive_expiration_days" {
  description = "Days before CloudTrail archive objects expire."
  type        = number
  default     = 400
}

variable "alert_topic_arn" {
  description = "Platform alerts SNS topic receiving account-wide events and anomaly notices."
  type        = string
}
