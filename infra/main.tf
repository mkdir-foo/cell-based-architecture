locals {
  # Every per-cell resource carries this tag; per-cell budgets filter on it.
  # Activate it as a cost-allocation tag in the payer account (not this one).
  cell_tag_key = "Cell"
  cell_tags    = { for k in keys(var.cells) : k => { (local.cell_tag_key) = k } }
}

# Platform alerts topic: account-wide events (GuardDuty, root login, Health,
# cost anomalies). Cell topics carry only that cell's own alarms.
module "platform_alerts" {
  source = "./modules/alerts"

  name  = "account-${var.environment}"
  email = var.platform_alert_email
}

# Account-wide singletons: CloudTrail, account archive bucket (CloudTrail +
# Config), SSM session preferences, the account SERVICE anomaly monitor, and
# EventBridge rules for account-wide events (targeting the platform topic).
module "account_config" {
  source = "./modules/account-config"

  name            = "account-${var.environment}"
  retention_days  = var.account_log_retention_days
  alert_topic_arn = module.platform_alerts.topic_arn
}

# Off-host logging foundation per cell: KMS, archive bucket, log groups.
module "logging" {
  source   = "./modules/logging"
  for_each = var.cells

  name           = "${each.key}-${var.environment}"
  retention_days = each.value.logging.retention_days
  log_groups     = each.value.logging.log_groups
  tags           = local.cell_tags[each.key]
}

# Alert fan-in (SNS) per cell. Incident tooling is TBD and subscribes to this
# topic. Event rules targeting it live in account_config.
module "alerts" {
  source   = "./modules/alerts"
  for_each = var.cells

  name  = "${each.key}-${var.environment}"
  email = each.value.alerts.email
  tags  = local.cell_tags[each.key]
}

module "billing" {
  source   = "./modules/billing"
  for_each = var.cells

  name               = "${each.key}-${var.environment}"
  monthly_budget_usd = each.value.billing.monthly_budget_usd
  sns_topic_arn      = module.alerts[each.key].topic_arn
  cost_allocation_tag = {
    key   = local.cell_tag_key
    value = each.key
  }
  tags = local.cell_tags[each.key]
}

# Account-level detective controls (singleton). Config delivers to the
# account archive bucket.
module "security" {
  source = "./modules/security"

  name               = "account-${var.environment}"
  enable_guardduty   = var.enable_guardduty
  enable_config      = var.enable_config
  enable_securityhub = var.enable_securityhub
  log_bucket_id      = module.account_config.bucket_id
}

module "network" {
  source   = "./modules/network"
  for_each = var.cells

  name                = "${each.key}-${var.environment}"
  vpc_cidr            = each.value.network.vpc_cidr
  az_count            = each.value.network.az_count
  single_nat_gateway  = each.value.network.single_nat_gateway
  flow_log_bucket_arn = module.logging[each.key].bucket_arn
  tags                = local.cell_tags[each.key]
}

module "database" {
  source   = "./modules/database"
  for_each = var.cells

  name                      = "${each.key}-${var.environment}"
  project                   = each.key
  vpc_id                    = module.network[each.key].vpc_id
  vpc_cidr                  = module.network[each.key].vpc_cidr
  subnet_id                 = module.network[each.key].data_subnet_ids[0]
  client_security_group_ids = []
  instance_type             = each.value.database.instance_type
  data_volume_gb            = each.value.database.data_volume_gb
  db_name                   = each.value.database.db_name
  log_group_name            = module.logging[each.key].log_group_names["db"]
  alert_topic_arn           = module.alerts[each.key].topic_arn
  backup_retention_days     = each.value.database.backup_retention_days
  private_zone_name         = "${each.key}.internal"
  tags                      = local.cell_tags[each.key]
}

module "runtime" {
  source   = "./modules/runtime"
  for_each = var.cells

  name               = "${each.key}-${var.environment}"
  project            = each.key
  vpc_id             = module.network[each.key].vpc_id
  vpc_cidr           = module.network[each.key].vpc_cidr
  public_subnet_ids  = module.network[each.key].public_subnet_ids
  private_subnet_ids = module.network[each.key].private_subnet_ids
  log_group_web      = module.logging[each.key].log_group_names["web"]
  log_group_api      = module.logging[each.key].log_group_names["api"]
  alert_topic_arn    = module.alerts[each.key].topic_arn
  db_secret_arn      = module.database[each.key].secret_arn
  db_kms_key_arn     = module.database[each.key].kms_key_arn
  db_host            = trimsuffix(module.database[each.key].hostname, ".")
  db_name            = each.value.database.db_name
  db_instance_id     = module.database[each.key].instance_id
  repositories       = each.value.runtime.repositories
  desired_count      = each.value.runtime.desired_count
  max_count          = each.value.runtime.max_count
  cpu_target_percent = each.value.runtime.cpu_target_percent
  cpu                = each.value.runtime.cpu
  memory             = each.value.runtime.memory
  image_tag          = each.value.runtime.image_tag
  tags               = local.cell_tags[each.key]
}

# Root owns this rule. runtime reads the DB secret, so database cannot also
# take the api security group from runtime.
resource "aws_vpc_security_group_ingress_rule" "api_to_postgres" {
  for_each = var.cells

  security_group_id            = module.database[each.key].security_group_id
  description                  = "Postgres from api tasks"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = module.runtime[each.key].api_security_group_id

  tags = local.cell_tags[each.key]
}

# Account-wide: one GitHub OIDC provider + CI roles for the whole account.
module "iam" {
  source = "./modules/iam"

  ecr_repository_arns = flatten([for m in module.runtime : m.ecr_repository_arns])
  ecs_service_arns    = flatten([for m in module.runtime : values(m.service_arns)])
  pass_role_arns      = flatten([for m in module.runtime : [m.execution_role_arn, m.task_role_arn]])
}
