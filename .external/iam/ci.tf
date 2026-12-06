
locals {
  oidc_host = "token.actions.githubusercontent.com"
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://${local.oidc_host}"
}

locals {
  oidc_arn = aws_iam_openid_connect_provider.github.arn
}

data "aws_iam_policy_document" "gha_assume" {
  for_each = {
    plan   = ["repo:${var.github_repo}:pull_request", "repo:${var.github_repo}:ref:refs/heads/*"]
    deploy = ["repo:${var.github_repo}:ref:refs/heads/main"]
    apply  = ["repo:${var.github_repo}:environment:production"]
  }

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.oidc_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "${local.oidc_host}:sub"
      values   = each.value
    }
  }
}

resource "aws_iam_role" "gha" {
  for_each = data.aws_iam_policy_document.gha_assume

  name                 = "gha-${replace(var.github_repo, "/@.*$/", "")}-${each.key}"
  assume_role_policy   = each.value.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "state_access" {
  statement {
    actions   = ["s3:ListBucket"]
    resources = ["arn:${data.aws_partition.current.partition}:s3:::${var.state_bucket_name}"]
  }
  statement {
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:${data.aws_partition.current.partition}:s3:::${var.state_bucket_name}/*"]
  }
}

resource "aws_iam_role_policy" "plan_state" {
  name   = "terraform-state"
  role   = aws_iam_role.gha["plan"].id
  policy = data.aws_iam_policy_document.state_access.json
}

resource "aws_iam_role_policy" "apply_state" {
  name   = "terraform-state"
  role   = aws_iam_role.gha["apply"].id
  policy = data.aws_iam_policy_document.state_access.json
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.gha["plan"].name
  policy_arn = "${local.aws_policy}/ReadOnlyAccess"
}

# Terraform manages IAM, so apply needs broad rights. Gated by the GitHub
# `production` environment (required reviewers). Tighten with a permissions
# boundary once the resource set settles.
resource "aws_iam_role_policy_attachment" "apply_admin" {
  role       = aws_iam_role.gha["apply"].name
  policy_arn = "${local.aws_policy}/AdministratorAccess"
}

# Deploy role: publish the site tarball to CodeArtifact, then trigger the SSM
# django-site-deploy document on the target instance. Used by the per-site
# deploy.yml workflow.
data "aws_iam_policy_document" "deploy" {
  statement {
    sid = "CodeArtifactPublish"
    actions = [
      "codeartifact:DescribePackageVersion",
      "codeartifact:PublishPackageVersion",
      "codeartifact:PutPackageMetadata",
      "codeartifact:ReadFromRepository",
      "codeartifact:GetRepositoryEndpoint",
      "codeartifact:GetPackageVersionAsset",
      "codeartifact:ListPackageVersions",
    ]
    resources = [
      var.codeartifact_domain_arn,
      var.codeartifact_repository_arn,
      "${replace(var.codeartifact_repository_arn, ":repository/", ":package/")}/generic/django/*",
    ]
  }

  statement {
    sid       = "CodeArtifactAuthToken"
    actions   = ["codeartifact:GetAuthorizationToken"]
    resources = [var.codeartifact_domain_arn]
  }

  statement {
    sid       = "CodeArtifactBearer"
    actions   = ["sts:GetServiceBearerToken"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "sts:AWSServiceName"
      values   = ["codeartifact.amazonaws.com"]
    }
  }

  statement {
    sid = "SsmDeploy"
    actions = [
      "ssm:SendCommand",
      "ssm:GetCommandInvocation",
      "ssm:ListCommands",
      "ssm:ListCommandInvocations",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "SsmTargetLookup"
    actions   = ["ssm:DescribeInstanceInformation", "ec2:DescribeInstances"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "deploy" {
  name   = "deploy"
  role   = aws_iam_role.gha["deploy"].id
  policy = data.aws_iam_policy_document.deploy.json
}
