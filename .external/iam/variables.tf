variable "users" {
  description = "Identity Center users; group_membership entries must be keys of sso_groups in module.aws-iam-identity-center (sso.tf)."

  type = map(object({
    user_name        = string
    email            = string
    given_name       = string
    family_name      = string
    display_name     = string
    group_membership = set(string)
  }))

  default = {
    ssmith = {
      user_name        = "ssmith"
      email            = "sage@limitlessinteractive.com"
      given_name       = "Sage"
      family_name      = "Smith"
      display_name     = "ssmith"
      group_membership = ["LeadEngineer"]
    }
  }
}


variable "aws_accounts" {
  type = map(string)
}


variable "github_repo" {
  description = "owner/name allowed to assume CI roles."
  type        = string
  default     = "mkdir-foo@*/*"
}


variable "state_bucket_name" {
  description = "Terraform state bucket the CI plan/apply roles may use."
  type        = string
  default     = "limitless-tf-state-133652389253-us-east-1-an"
}

variable "codeartifact_domain_arn" {
  description = "CodeArtifact domain the deploy role publishes to."
  type        = string
}

variable "codeartifact_repository_arn" {
  description = "CodeArtifact repository the deploy role publishes to."
  type        = string
}
