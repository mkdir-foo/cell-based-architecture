variable "name" {
  type = string
}

variable "monthly_budget_usd" {
  description = "Monthly cost budget; alerts at 80% forecast and 100% actual."
  type        = number
  default     = 100
  nullable    = false
}

variable "sns_topic_arn" {
  description = "Alerts topic receiving budget notices."
  type        = string
}

variable "cost_allocation_tag" {
  description = "Tag that attributes spend to this cell (key must be activated as a cost-allocation tag in the payer account)."
  type = object({
    key   = string
    value = string
  })
}

variable "tags" {
  type    = map(string)
  default = {}
}
