variable "github_repo" {
  description = "owner/name allowed to assume CI roles."
  type        = string
  default     = "mkdir-foo@315348116/toptal-screen@1481755547"
}

variable "ecs_service_arns" {
  description = "ECS services the deploy role may update."
  type        = list(string)
  default     = []
}

variable "pass_role_arns" {
  description = "Task and execution roles the deploy role may pass to ECS."
  type        = list(string)
  default     = []
}

variable "state_bucket_name" {
  description = "Terraform state bucket (in this account) the CI plan/apply roles may use."
  type        = string
  default     = "sandbox-tf-state-575528165388-us-east-1-an"
}

variable "ecr_repository_arns" {
  description = "ECR repositories the deploy role may push to."
  type        = list(string)
}
