# One cell per project/workload, keyed by cell name (also the resource name
# prefix and project slug). Settings group by module; attribute names match the
# module's variable names. Anything left unset falls through to the module default.
variable "cells" {
  description = "Cells keyed by name. Per-cell overrides for each module; unset = module default."
  type = map(object({
    alerts = optional(object({
      email = optional(string)
    }), {})
    billing = optional(object({
      monthly_budget_usd = optional(number)
    }), {})
    logging = optional(object({
      retention_days = optional(number)
      log_groups     = optional(map(string))
    }), {})
    network = object({
      vpc_cidr           = string # required; must not overlap another cell
      az_count           = optional(number)
      single_nat_gateway = optional(bool)
    })
    runtime = optional(object({
      repositories       = optional(set(string))
      desired_count      = optional(number)
      max_count          = optional(number)
      cpu_target_percent = optional(number)
      cpu                = optional(number)
      memory             = optional(number)
      image_tag          = optional(string)
    }), {})
    database = optional(object({
      instance_type         = optional(string)
      data_volume_gb        = optional(number)
      db_name               = optional(string)
      backup_retention_days = optional(number)
    }), {})
  }))

  default = {
    node-3tier = {
      alerts  = { email = "sage@limitlessinteractive.com" }
      billing = { monthly_budget_usd = 100 }
      network = { vpc_cidr = "10.20.0.0/16" }
    }
  }

  # Each cell's VPC as {cell, lo, hi} (IPv4 as integer); every pair of distinct
  # cells must be disjoint. The one-element `for` just binds the list to `vpcs`.
  validation {
    condition = [
      for vpcs in [[
        for k, c in var.cells : {
          cell = k
          lo   = sum([for i, o in split(".", cidrhost(c.network.vpc_cidr, 0)) : tonumber(o) * pow(256, 3 - i)])
          hi   = sum([for i, o in split(".", cidrhost(c.network.vpc_cidr, -1)) : tonumber(o) * pow(256, 3 - i)])
        }
      ]] : alltrue([for p in setproduct(vpcs, vpcs) : p[0].cell == p[1].cell || p[0].hi < p[1].lo || p[1].hi < p[0].lo])
    ][0]
    error_message = "Cell network.vpc_cidr ranges must not overlap."
  }
}

variable "environment" {
  description = "Environment name (dev/stage/prod)."
  type        = string
  default     = "prod"
}

variable "region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

# # --- Account-wide (singletons) ------------------------------------------------

variable "platform_alert_email" {
  description = "Email subscribed to the platform alerts topic (account-wide events). Empty skips the subscription."
  type        = string
  default     = "sage@limitlessinteractive.com"
}

variable "account_log_retention_days" {
  description = "CloudWatch Logs retention for account-wide log groups (CloudTrail, SSM sessions)."
  type        = number
  default     = 365
}

variable "enable_guardduty" {
  description = "Enable GuardDuty (skip if the account already has a detector)."
  type        = bool
  default     = true
}

variable "enable_config" {
  description = "Enable the AWS Config recorder (skip if the account already records)."
  type        = bool
  default     = true
}

variable "enable_securityhub" {
  description = "Enable Security Hub with AWS Foundational + CIS standards."
  type        = bool
  default     = true
}
