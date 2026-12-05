# Single EC2 instance running Postgres 16 (Amazon Linux 2023, Graviton).
#
# - Private data subnet, no public IP, no SSH key: access is Session Manager.
# - Only the runtime node security group may reach 5432, over TLS + SCRAM.
# - Root + dedicated data volume are encrypted with a dedicated CMK.
# - Terraform writes the initial app password into Secrets Manager. The host
#   reads it on first boot. State is encrypted; ignore_changes keeps a later edit.
# - Recovery: CloudWatch auto-recover alarm + daily AWS Backup + nightly
#   pg_dump to S3 (see backup.tf, monitoring.tf).
#
# Pattern sources: limitless/modules/django-db (host + userdata shape),
# maxstack/modules/systemsmanager (SSM + CloudWatch agent profile).

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

data "aws_ssm_parameter" "al2023_arm64" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64"
}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region
  partition  = data.aws_partition.current.partition
  data_mount = "/var/lib/pgsql"
}

# --- KMS ----------------------------------------------------------------------------

data "aws_iam_policy_document" "kms" {
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }

  statement {
    sid       = "InstanceUse"
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt", "kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.db.arn]
    }
  }
}

resource "aws_kms_key" "db" {
  description         = "${var.name} database (EBS, backups, secret)"
  enable_key_rotation = true
  policy              = data.aws_iam_policy_document.kms.json

  tags = var.tags
}

resource "aws_kms_alias" "db" {
  name          = "alias/${var.name}-db"
  target_key_id = aws_kms_key.db.key_id
}

# --- Network ---------------------------------------------------------------------------

resource "aws_security_group" "db" {
  name        = "${var.name}-postgres"
  description = "Postgres host: 5432 from the api task security group"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "${var.name}-postgres" })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "postgres" {
  for_each = toset(var.client_security_group_ids)

  security_group_id            = aws_security_group.db.id
  description                  = "Postgres from runtime"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = each.value

  tags = var.tags
}

# HTTPS for SSM, Secrets Manager, S3, CloudWatch, package repos. DNS for the resolver.
resource "aws_vpc_security_group_egress_rule" "https" {
  security_group_id = aws_security_group.db.id
  description       = "HTTPS to AWS APIs and package repos"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"

  tags = var.tags
}

resource "aws_vpc_security_group_egress_rule" "dns_udp" {
  security_group_id = aws_security_group.db.id
  description       = "DNS to the VPC resolver"
  ip_protocol       = "udp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = var.vpc_cidr

  tags = var.tags
}

resource "aws_vpc_security_group_egress_rule" "dns_tcp" {
  security_group_id = aws_security_group.db.id
  description       = "DNS to the VPC resolver"
  ip_protocol       = "tcp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = var.vpc_cidr

  tags = var.tags
}

# --- Instance role ------------------------------------------------------------------------

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "db" {
  name               = "${var.name}-postgres"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "db" {
  for_each = {
    ssm        = "AmazonSSMManagedInstanceCore"
    cloudwatch = "CloudWatchAgentServerPolicy"
  }

  role       = aws_iam_role.db.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/${each.value}"
}

data "aws_iam_policy_document" "db" {
  statement {
    sid = "ReadOwnSecret"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret",
    ]
    resources = [aws_secretsmanager_secret.app.arn]
  }

  statement {
    sid       = "UploadDumps"
    actions   = ["s3:PutObject", "s3:AbortMultipartUpload"]
    resources = ["${aws_s3_bucket.dumps.arn}/pg_dump/*"]
  }

  # infra/scripts/restore-db.sh pulls a dump back onto the host.
  statement {
    sid       = "ReadDumps"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.dumps.arn}/pg_dump/*"]
  }

  statement {
    sid       = "ListDumps"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.dumps.arn]
  }
}

resource "aws_iam_role_policy" "db" {
  name   = "postgres-host"
  role   = aws_iam_role.db.id
  policy = data.aws_iam_policy_document.db.json
}

resource "aws_iam_instance_profile" "db" {
  name = "${var.name}-postgres"
  role = aws_iam_role.db.name

  tags = var.tags
}

# --- Secret (initial value from Terraform; the host reads it on first boot) ------------------

resource "random_password" "app" {
  length  = 32
  special = false
}

resource "aws_secretsmanager_secret" "app" {
  name                    = "${var.project}/db/${var.db_user}"
  description             = "Postgres credentials for ${var.db_user}"
  kms_key_id              = aws_kms_key.db.arn
  recovery_window_in_days = 7

  tags = var.tags
}

resource "aws_secretsmanager_secret_version" "app" {
  secret_id = aws_secretsmanager_secret.app.id
  secret_string = jsonencode({
    username = var.db_user
    password = random_password.app.result
    dbname   = var.db_name
    host     = "db.${var.private_zone_name}"
    port     = 5432
    sslmode  = "require"
  })

  lifecycle {
    ignore_changes = [secret_string]
  }
}

# --- CloudWatch agent config (fetched by the host from SSM Parameter Store) -------------------

resource "aws_ssm_parameter" "cw_agent" {
  name = "/${var.project}/db/amazon-cloudwatch-agent"
  type = "String"
  value = templatefile("${path.module}/files/cw-agent.json.tftpl", {
    log_group = var.log_group_name
    data_path = local.data_mount
  })

  tags = var.tags
}

# --- Volumes + instance --------------------------------------------------------------------------

resource "aws_ebs_volume" "data" {
  availability_zone = data.aws_subnet.this.availability_zone
  size              = var.data_volume_gb
  type              = "gp3"
  encrypted         = true
  kms_key_id        = aws_kms_key.db.arn

  tags = merge(var.tags, { Name = "${var.name}-postgres-data", Backup = "${var.name}-daily" })

  lifecycle {
    prevent_destroy = true
  }
}

data "aws_subnet" "this" {
  id = var.subnet_id
}

resource "aws_instance" "db" {
  ami                    = data.aws_ssm_parameter.al2023_arm64.value
  instance_type          = var.instance_type
  subnet_id              = var.subnet_id
  vpc_security_group_ids = [aws_security_group.db.id]
  iam_instance_profile   = aws_iam_instance_profile.db.name

  associate_public_ip_address = false
  monitoring                  = true
  ebs_optimized               = true
  disable_api_termination     = true

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.root_volume_gb
    encrypted   = true
    kms_key_id  = aws_kms_key.db.arn

    tags = merge(var.tags, { Name = "${var.name}-postgres-root", Backup = "${var.name}-daily" })
  }

  user_data = templatefile("${path.module}/files/userdata.sh.tftpl", {
    env = {
      AWS_REGION      = local.region
      DATA_VOLUME_ID  = aws_ebs_volume.data.id
      DATA_MOUNT      = local.data_mount
      SECRET_ID       = aws_secretsmanager_secret.app.name
      DB_NAME         = var.db_name
      DB_USER         = var.db_user
      VPC_CIDR        = var.vpc_cidr
      CW_CONFIG_PARAM = aws_ssm_parameter.cw_agent.name
      BACKUP_BUCKET   = aws_s3_bucket.dumps.id
      BACKUP_KMS_KEY  = aws_kms_key.db.arn
      PRIVATE_ZONE    = var.private_zone_name
    }
    bootstrap = file("${path.module}/files/bootstrap.sh")
    backup    = file("${path.module}/files/pg-backup.sh")
  })
  user_data_replace_on_change = false

  tags = merge(var.tags, {
    Name   = "${var.name}-postgres"
    Role   = "database"
    Backup = "${var.name}-daily"
  })

  lifecycle {
    # A newer AMI must not replace the database host; patch in place via SSM.
    ignore_changes = [ami, user_data]
  }

  depends_on = [
    aws_iam_role_policy.db,
    aws_iam_role_policy_attachment.db,
    aws_secretsmanager_secret_version.app,
  ]
}

resource "aws_volume_attachment" "data" {
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.data.id
  instance_id = aws_instance.db.id
}

# --- Stable internal name ---------------------------------------------------------------------------

resource "aws_route53_zone" "private" {
  name = var.private_zone_name

  vpc {
    vpc_id = var.vpc_id
  }

  tags = var.tags
}

resource "aws_route53_record" "db" {
  zone_id = aws_route53_zone.private.zone_id
  name    = "db.${var.private_zone_name}"
  type    = "A"
  ttl     = 60
  records = [aws_instance.db.private_ip]
}
