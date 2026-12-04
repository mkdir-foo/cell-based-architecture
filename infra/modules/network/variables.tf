variable "name" {
  description = "Name prefix."
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR block. No default: each cell needs its own, non-overlapping range."
  type        = string
}

variable "az_count" {
  description = "Number of AZs to span (min 2; the DB subnet group and ALB-style services need 2)."
  type        = number
  default     = 2
  nullable    = false

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be 2 or 3."
  }
}

variable "single_nat_gateway" {
  description = "One NAT gateway for all AZs (cheap) instead of one per AZ (HA)."
  type        = bool
  default     = true
  nullable    = false
}

variable "flow_log_bucket_arn" {
  description = "S3 bucket ARN receiving VPC flow logs."
  type        = string
}

variable "tags" {
  description = "Tags applied to every taggable resource (e.g. the cell's cost-allocation tag)."
  type        = map(string)
  default     = {}
  nullable    = false
}
