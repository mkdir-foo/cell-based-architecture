variable "name" {
  type = string
}

variable "enable_guardduty" {
  type = bool
}

variable "enable_config" {
  type = bool
}

variable "enable_securityhub" {
  type = bool
}

variable "log_bucket_id" {
  description = "Archive bucket for Config snapshots."
  type        = string
}

variable "config_retention_days" {
  type    = number
  default = 365
}
