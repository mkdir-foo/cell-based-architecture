variable "name" {
  type = string
}

variable "project" {
  description = "ECR repository prefix and private DNS label."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "vpc_cidr" {
  type = string
}

variable "public_subnet_ids" {
  description = "Public subnets for the ALB. Two or more AZs."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) >= 2
    error_message = "The ALB needs subnets in at least two AZs."
  }
}

variable "private_subnet_ids" {
  description = "Private subnets for Fargate tasks. Two or more AZs."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "Tasks need subnets in at least two AZs."
  }
}

variable "log_group_web" {
  type = string
}

variable "log_group_api" {
  type = string
}

variable "alert_topic_arn" {
  type = string
}

variable "db_secret_arn" {
  description = "Secrets Manager secret holding the app DB password (JSON key password)."
  type        = string
}

variable "db_kms_key_arn" {
  description = "CMK that encrypts db_secret_arn."
  type        = string
}

variable "db_host" {
  description = "Private DNS name of Postgres."
  type        = string
}

variable "db_name" {
  type     = string
  default  = "app"
  nullable = false
}

variable "db_user" {
  type     = string
  default  = "app"
  nullable = false
}

variable "db_instance_id" {
  description = "Postgres EC2 instance, for the runtime dashboard."
  type        = string
}

variable "repositories" {
  description = "ECR repositories (suffix) to create under <project>/."
  type        = set(string)
  default     = ["api", "web"]
  nullable    = false

  validation {
    condition     = contains(var.repositories, "web") && contains(var.repositories, "api")
    error_message = "repositories must include web and api."
  }
}

variable "image_tag" {
  description = "Tag Terraform puts on the first task definition. CI registers later tags."
  type        = string
  default     = "bootstrap"
  nullable    = false
}

variable "image_retention_count" {
  type    = number
  default = 30
}

variable "desired_count" {
  description = "Tasks per service. Two so one AZ can die."
  type        = number
  default     = 2
  nullable    = false

  validation {
    condition     = var.desired_count >= 2
    error_message = "desired_count must be at least 2. Use infra/scripts/stop.sh to scale to zero."
  }
}

variable "max_count" {
  description = "Autoscaling ceiling, tasks per service."
  type        = number
  default     = 6
  nullable    = false

  validation {
    condition     = var.max_count >= var.desired_count
    error_message = "max_count must be at least desired_count."
  }
}

variable "cpu_target_percent" {
  description = "Average service CPU that target tracking holds."
  type        = number
  default     = 60
  nullable    = false
}

variable "cpu" {
  description = "Fargate CPU units for each task."
  type        = number
  default     = 256
  nullable    = false
}

variable "memory" {
  description = "Fargate memory (MiB) for each task."
  type        = number
  default     = 512
  nullable    = false
}

variable "tags" {
  description = "Tags applied to every taggable resource (e.g. the cell's cost-allocation tag)."
  type        = map(string)
  default     = {}
  nullable    = false
}
