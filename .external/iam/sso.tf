# Workforce RBAC through IAM Identity Center. Humans never get IAM users or
# long-lived keys. Access = group membership -> permission sets -> this account.

data "aws_ssoadmin_instances" "this" {}
data "aws_partition" "current" {}

locals {
  sso_arn           = tolist(data.aws_ssoadmin_instances.this.arns)[0]
  identity_store_id = tolist(data.aws_ssoadmin_instances.this.identity_store_ids)[0]
  aws_policy        = "arn:${data.aws_partition.current.partition}:iam::aws:policy"
}


# --- Policy documents for custom permission sets ------------------------------------
#
# IAM policy variables (e.g. ${aws:PrincipalAccount}) are not allowed in the account or
# region fields of an ARN, so those fields are "*". Cross-account scoping is left to
# resource policies (ECR repository policies; EC2 has none, so it is account-local).

data "aws_iam_policy_document" "read_logs" {
  statement {
    sid = "ReadLogsAndMetrics"
    actions = [
      "logs:Get*", "logs:Describe*", "logs:List*", "logs:FilterLogEvents",
      "logs:StartQuery", "logs:StopQuery", "logs:GetQueryResults",
      "cloudwatch:Get*", "cloudwatch:List*", "cloudwatch:Describe*",
    ]
    resources = ["*"]
  }
}

data "aws_iam_policy_document" "app_developer" {
  source_policy_documents = [data.aws_iam_policy_document.read_logs.json]

  statement {
    sid       = "EcrAuth"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPushPull"
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage",
    ]
    resources = ["arn:${data.aws_partition.current.partition}:ecr:*:*:repository/*"]
  }

  statement {
    sid       = "SessionToRuntimeNodes"
    actions   = ["ssm:StartSession"]
    resources = ["arn:${data.aws_partition.current.partition}:ec2:*:*:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "ssm:resourceTag/Role"
      values   = ["runtime"]
    }
  }

  statement {
    sid       = "ManageOwnSessions"
    actions   = ["ssm:TerminateSession", "ssm:ResumeSession"]
    resources = ["arn:${data.aws_partition.current.partition}:ssm:*:*:session/*"]
    condition {
      test     = "StringLike"
      variable = "ssm:resourceTag/aws:ssmmessages:session-id"
      values   = ["$${aws:userid}"]
    }
  }
}

data "aws_iam_policy_document" "platform_operator" {
  source_policy_documents = [data.aws_iam_policy_document.read_logs.json]

  statement {
    sid = "OperateInstances"
    actions = [
      "ec2:StartInstances", "ec2:StopInstances", "ec2:RebootInstances",
      "ec2:CreateSnapshot", "ec2:CreateTags",
    ]
    resources = ["arn:${data.aws_partition.current.partition}:ec2:*:*:*"]
  }

  statement {
    sid       = "SessionsAndCommands"
    actions   = ["ssm:StartSession", "ssm:TerminateSession", "ssm:ResumeSession", "ssm:SendCommand", "ssm:GetCommandInvocation"]
    resources = ["*"]
  }

  statement {
    sid       = "Backups"
    actions   = ["backup:StartBackupJob", "backup:StartRestoreJob", "backup:DescribeRestoreJob", "backup:ListRecoveryPoints*"]
    resources = ["*"]
  }

  statement {
    sid       = "Registries"
    actions   = ["ecr:*"]
    resources = ["arn:${data.aws_partition.current.partition}:ecr:*:*:repository/*"]
  }

  statement {
    sid       = "EcrAuth"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid       = "AlarmsAndAlerts"
    actions   = ["cloudwatch:PutMetricAlarm", "cloudwatch:DeleteAlarms", "cloudwatch:SetAlarmState"]
    resources = ["*"]
  }
}

# --- Account password policy (CIS; covers any break-glass IAM user) -----------------------

resource "aws_iam_account_password_policy" "this" {
  minimum_password_length        = 14
  require_lowercase_characters   = true
  require_uppercase_characters   = true
  require_numbers                = true
  require_symbols                = true
  allow_users_to_change_password = true
  max_password_age               = 90
  password_reuse_prevention      = 24
}

# --- IAM Identity Center installer ------------------------------------------------------

module "aws-iam-identity-center" {
  source = "aws-ia/iam-identity-center/aws"

  sso_groups = {
    LeadEngineer : {
      group_name        = "LeadEngineer"
      group_description = "Team leads: full administration (break-glass-grade, short sessions)."
    },
    SeniorEngineer : {
      group_name        = "SeniorEngineer"
      group_description = "Senior engineers: build/run everything except IAM writes."
    },
    PlatformEngineer : {
      group_name        = "PlatformEngineer"
      group_description = "Platform team: operate hosts, backups, alarms, registries."
    },
    Engineer : {
      group_name        = "Engineer"
      group_description = "Application team: ship images, read logs, shell into runtime nodes."
    },
    Junior : {
      group_name        = "Junior"
      group_description = "Junior engineers and observers: view-only, logs included."
    },
    SecurityAuditor : {
      group_name        = "SecurityAuditor"
      group_description = "Security/compliance review: read configuration and findings."
    },
    Billing : {
      group_name        = "Billing"
      group_description = "Finance: cost and billing consoles."
    },
    LeadEngineerSandbox : {
      group_name        = "LeadEngineerSandbox"
      group_description = "[SANDBOX] Team leads: full administration (break-glass-grade, short sessions)."
    },
    JuniorSandbox : {
      group_name        = "JuniorSandbox"
      group_description = "[SANDBOX] Junior engineers and observers: view-only, logs included."
    },
  }

  sso_users = var.users

  permission_sets = {
    SuperAdmin = {
      description          = "Provides full access to AWS services and resources."
      session_duration     = "PT2H" // how long until session expires - this means 2 hours. max is 12 hours
      aws_managed_policies = ["${local.aws_policy}/AdministratorAccess"]
      tags                 = { ManagedBy = "Terraform" }
    },
    PowerDeveloper = {
      description          = "Everything except IAM/Organizations writes."
      session_duration     = "PT4H"
      aws_managed_policies = ["${local.aws_policy}/PowerUserAccess", "${local.aws_policy}/IAMReadOnlyAccess", "${local.aws_policy}/AWSOrganizationsReadOnlyAccess"]
      tags                 = { ManagedBy = "Terraform" }
    },
    PlatformOperator = {
      description          = "Operate EC2/SSM/Backup/ECR; read everything else."
      session_duration     = "PT8H"
      aws_managed_policies = ["${local.aws_policy}/ReadOnlyAccess"]
      inline_policy        = data.aws_iam_policy_document.platform_operator.json
      tags                 = { ManagedBy = "Terraform" }
    },
    AppDeveloper = {
      description          = "Push images, read logs/metrics, session into runtime nodes."
      session_duration     = "PT8H"
      aws_managed_policies = ["${local.aws_policy}/job-function/ViewOnlyAccess"]
      inline_policy        = data.aws_iam_policy_document.app_developer.json
      tags                 = { ManagedBy = "Terraform" }
    },
    ReadOnly = {
      description          = "View resources and read logs."
      session_duration     = "PT8H"
      aws_managed_policies = ["${local.aws_policy}/job-function/ViewOnlyAccess"]
      inline_policy        = data.aws_iam_policy_document.read_logs.json
      tags                 = { ManagedBy = "Terraform" }
    },
    SecurityAudit = {
      description          = "Security configuration and findings review."
      session_duration     = "PT4H"
      aws_managed_policies = ["${local.aws_policy}/SecurityAudit", "${local.aws_policy}/job-function/ViewOnlyAccess"]
      tags                 = { ManagedBy = "Terraform" }
    },
    Billing = {
      description          = "Billing and cost management."
      session_duration     = "PT4H"
      aws_managed_policies = ["${local.aws_policy}/job-function/Billing"]
      tags                 = { ManagedBy = "Terraform" }
    }
  }

  account_assignments = {
    LeadEngineer : {
      principal_name  = "LeadEngineer"
      principal_type  = "GROUP"
      principal_idp   = "INTERNAL"
      permission_sets = ["SuperAdmin", "PowerDeveloper"]
      account_ids     = [var.aws_accounts.limitless, var.aws_accounts.sandbox]
    },
    SeniorEngineer : {
      principal_name  = "SeniorEngineer"
      principal_type  = "GROUP"
      principal_idp   = "INTERNAL"
      permission_sets = ["PowerDeveloper"]
      account_ids     = [var.aws_accounts.limitless, var.aws_accounts.sandbox]
    },
    PlatformEngineer : {
      principal_name  = "PlatformEngineer"
      principal_type  = "GROUP"
      principal_idp   = "INTERNAL"
      permission_sets = ["PlatformOperator"]
      account_ids     = [var.aws_accounts.limitless, var.aws_accounts.sandbox]
    },
    Engineer : {
      principal_name  = "Engineer"
      principal_type  = "GROUP"
      principal_idp   = "INTERNAL"
      permission_sets = ["AppDeveloper"]
      account_ids     = [var.aws_accounts.limitless, var.aws_accounts.sandbox]
    },
    Junior : {
      principal_name  = "Junior"
      principal_type  = "GROUP"
      principal_idp   = "INTERNAL"
      permission_sets = ["ReadOnly"]
      account_ids     = [var.aws_accounts.limitless, var.aws_accounts.sandbox]
    },
    SecurityAuditor : {
      principal_name  = "SecurityAuditor"
      principal_type  = "GROUP"
      principal_idp   = "INTERNAL"
      permission_sets = ["SecurityAudit"]
      account_ids     = [var.aws_accounts.limitless, var.aws_accounts.sandbox]
    },
    Billing : {
      principal_name  = "Billing"
      principal_type  = "GROUP"
      principal_idp   = "INTERNAL"
      permission_sets = ["Billing"]
      account_ids     = [var.aws_accounts.limitless, var.aws_accounts.sandbox]
    },
    LeadEngineerSandbox : {
      principal_name  = "LeadEngineerSandbox"
      principal_type  = "GROUP"
      principal_idp   = "INTERNAL"
      permission_sets = ["SuperAdmin", "PowerDeveloper"]
      account_ids     = [var.aws_accounts.sandbox]
    },
    JuniorSandbox : {
      principal_name  = "JuniorSandbox"
      principal_type  = "GROUP"
      principal_idp   = "INTERNAL"
      permission_sets = ["ReadOnly"]
      account_ids     = [var.aws_accounts.sandbox]
    },
  }
}
