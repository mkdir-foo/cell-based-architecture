variable "name" {
  type = string
}

variable "email" {
  description = "Email endpoint for the topic. Empty = no subscription."
  type        = string
  default     = ""
  nullable    = false
}

variable "tags" {
  description = "Tags applied to every taggable resource (e.g. the cell's cost-allocation tag)."
  type        = map(string)
  default     = {}
  nullable    = false
}
