variable "name" {
  type = string
}

variable "project" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "vpc_cidr" {
  type = string
}

variable "subnet_id" {
  description = "Data-tier subnet for the instance."
  type        = string
}

variable "client_security_group_ids" {
  description = "Security groups allowed to connect to Postgres (5432)."
  type        = list(string)
}

variable "instance_type" {
  description = "Postgres EC2 instance type (arm64 Graviton)."
  type        = string
  default     = "t4g.small"
  nullable    = false
}

variable "data_volume_gb" {
  description = "Size of the dedicated Postgres data volume."
  type        = number
  default     = 20
  nullable    = false
}

variable "root_volume_gb" {
  type    = number
  default = 20
}

variable "db_name" {
  type     = string
  default  = "app"
  nullable = false
}

variable "db_user" {
  type    = string
  default = "app"
}

variable "log_group_name" {
  description = "CloudWatch log group for Postgres + bootstrap logs."
  type        = string
}

variable "alert_topic_arn" {
  type = string
}

variable "backup_retention_days" {
  description = "Retention for daily AWS Backup recovery points."
  type        = number
  default     = 35
  nullable    = false
}

variable "private_zone_name" {
  description = "Private Route53 zone for stable internal names (db.<zone>)."
  type        = string
}

variable "tags" {
  description = "Tags applied to every taggable resource (e.g. the cell's cost-allocation tag)."
  type        = map(string)
  default     = {}
  nullable    = false
}
