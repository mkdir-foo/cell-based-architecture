variable "name" {
  description = "Name prefix."
  type        = string
}

variable "retention_days" {
  description = "CloudWatch Logs retention."
  type        = number
  default     = 365
  nullable    = false
}

variable "archive_expiration_days" {
  description = "Days before archived logs in S3 expire."
  type        = number
  default     = 400
}

variable "log_groups" {
  description = "Application/host log groups to create (suffix => description)."
  type        = map(string)
  default = {
    api      = "API tier application logs"
    web      = "Web tier application logs"
    db       = "Postgres server and host logs"
    platform = "Runtime-platform forwarded logs"
  }
  nullable = false
}

variable "tags" {
  description = "Tags applied to every taggable resource (e.g. the cell's cost-allocation tag)."
  type        = map(string)
  default     = {}
  nullable    = false
}
