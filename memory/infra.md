---
name: infra
description: Terraform stack in infra/. Cell (per-project) sharding model, which modules are per-cell vs account singletons, where defaults live, and known per-cell gaps.
metadata:
  type: project
paths:
  - "infra/"
---

# Infra (Terraform)

Greenfield. One AWS account (575528165388, an AWS Organizations linked account; management account 133652389253), sharded into cells. A cell = one project/workload (e.g. `node-3tier`). No backwards-compat constraints.

## Files

- `infra/variables.tf`: `var.cells` (per-cell config, with the VPC overlap validation) plus account-wide knobs (`environment`, `region`, `account_log_retention_days`, `enable_guardduty/config/securityhub`).
- `infra/main.tf`: module wiring and `local.cell_tags`. Per-cell modules use `for_each = var.cells`. `database` does not take the api security group; `aws_vpc_security_group_ingress_rule.api_to_postgres` in the root attaches it, because `runtime` reads the DB secret.
- `infra/outputs.tf`: per-cell outputs as maps keyed by cell name (CloudFront domain, ALB, ECS cluster, ECR, DB).
- `infra/scripts/start.sh`, `stop.sh`, `scale.sh`: set ECS desired count for `web` and `api`.
- `infra/modules/runtime`: Fargate cluster, ALB, CloudFront, ECR, Cloud Map.
- `cells/node-3tier/api/Dockerfile`, `cells/node-3tier/web/Dockerfile`: image build for repositories `<cell>/api` and `<cell>/web`. `.github/scripts/build-images.sh` is the only image build, and it reads Dockerfiles at `cells/<cell>/<component>/Dockerfile`.
- `infra/modules/*/variables.tf`: own the defaults for every per-cell knob.
- `infra/.checkov.yaml`: accepted checkov findings.

## Cells Model

`var.cells` is `map(object)`. Key = cell name; used as resource prefix `<cell>-<environment>` and as the project slug (ECR prefix, secret path, `<cell>.internal` zone). Value groups settings by module name (`alerts`, `billing`, `logging`, `network`, `runtime`, `database`); attribute names match the module variable names exactly.

`network.vpc_cidr` is required per cell (no module default). Every other attribute is `optional()` with no default, so unset = `null`. Module variables declare the default and `nullable = false`, so a passed `null` falls through to the module default. Defaults live in exactly one place: the module. Do not add defaults in `optional(..., x)` in the root.

## Per-cell vs Account Singletons

- Per cell: `logging`, `alerts`, `billing`, `network`, `runtime`, `database`.
- Account singletons: `account_config` (CloudTrail, account archive bucket, SSM prefs, SERVICE anomaly monitor, EventBridge rules targeting the platform topic), `security` (GuardDuty/Config/SecHub are one-per-account), `iam` (one GitHub OIDC provider per account; deploy role gets ECR ARNs, ECS service ARNs, and PassRole flattened across cells). GitHub repo default is `mkdir-foo/toptal-screen`. Role names stay `gha-mkdir-foo-<plan|deploy|apply>`.
- Account-wide events (GuardDuty high, root login, AWS Health, cost anomalies) go to a separate platform topic (`module.platform_alerts`, `platform_alert_email`), not to cell topics. Cell topics carry only that cell's alarms, budget and backup notices.

## Cell Tag and Cost Attribution

Terraform (1.15) has no `for_each` on provider blocks, so `default_tags` cannot carry a per-cell tag. Instead every per-cell module takes `var.tags`, and every taggable resource sets `tags = var.tags` or `merge(var.tags, {...})`. Root passes `{ Cell = <cell key> }` from `local.cell_tags`. New taggable resources in per-cell modules must do the same, or their spend falls outside the cell budget.

- `billing` budget filters on `TagKeyValue user:Cell$<cell>`.
- Linked-account limits (confirmed by AWS API errors, 2026-12-04): this account cannot create CUSTOM/tag-scoped anomaly monitors ("Linked accounts can only create AWS Services monitor") and cannot list or activate cost-allocation tags. So anomaly detection is the single DIMENSIONAL/SERVICE monitor in `account_config` (one subscription, platform topic), and `Cell` must be activated as a cost-allocation tag in the management account. Until then per-cell budgets read $0.
- Alerts topic and its KMS key allow `costalerts.amazonaws.com`, which anomaly notifications publish as.

## AWS Config Delivery

Config delivers to the account archive bucket in `account_config` (`bucket_id` output, prefix `config/`). Bucket policy and KMS key allow `config.amazonaws.com`, scoped to this account. Per-cell logging buckets carry only VPC flow logs.

## Network

Each cell sets its own `network.vpc_cidr`. `var.cells` validation rejects any two cells whose ranges overlap (IPv4 only), so cells stay peerable.

One NAT gateway per cell (`single_nat_gateway` default true) sits in the first public subnet. Private and data route tables default-route to it. Fargate pulls images through it. The DB host reaches SSM, Secrets Manager, CloudWatch, and package repos through it. The NAT that was destroyed on 2026-12-04 is back in the configuration and is not applied yet.

## Runtime

Cell `node-3tier`, environment `prod`:

- Cluster `node-3tier-prod`. Services `web` and `api`. Task size 0.25 vCPU / 512 MB. Desired count 2. Spread across the private subnets. Min healthy 100%, max 200%, circuit breaker on.
- ALB in the public subnets. Default rule to `web`. `/api/*` to `api`. Health checks `/health` and `/api/health`. Security group allows port 80 only from the CloudFront origin-facing prefix list.
<!-- - CloudFront price class All, viewer redirect to HTTPS, default certificate. `/stylesheets/*` and `/images/*` cached. HTML and `/api/*` not cached. Public URL is the `cloudfront_domains` output. -->
- CloudFront price class All, viewer redirect to HTTPS, default certificate. `/stylesheets/*` and `/images/*` cached. HTML and `/api/*` not cached. The `aws_cloudfront_distribution` block in `infra/modules/runtime/cdn.tf` is commented out because this account returns 403 on CreateDistribution until AWS verifies it. `cloudfront_domain_name` is null until that block is uncommented.
- Web to API is Cloud Map `api.svc.<cell>.internal:3000`, not the ALB. API to Postgres is `db.<cell>.internal:5432`.
- ECR repos `<cell>/web` and `<cell>/api`, immutable tags. Each keeps its newest 30 images and expires untagged images after 7 days. Terraform's first task definition uses tag `bootstrap`. CI registers a new revision per git SHA. The ECS service ignores `task_definition` and `desired_count`, so a later apply does not roll the image or reset the count. An env change in the task definition needs a taint or a CI run to reach the service. Repositories are created empty; images arrive only when CI pushes.
- `DBPASS` comes from the Secrets Manager JSON key `password`.

## Database

One `t4g.small` in `data_subnet_ids[0]`. Terraform writes the initial password (`random_password`, no symbols) into Secrets Manager. The host reads it on first boot. `secret_string` is `ignore_changes`. The value is in Terraform state; the state bucket is encrypted.

Host failure: EC2 recover on system status, reboot on instance status. AZ loss is a restore from the daily backup.

## Database Backups

AWS Backup selection is tag-based, scoped per cell: tag `Backup = <cell>-<env>-daily`. A shared tag value would make every cell's vault back up every cell's volumes. Nightly `pg_dump` is a systemd timer on the host, 03:30 UTC, into the cell's dump bucket.

## Verification
<!-- `terraform validate` passes. Live ECR repositories are `node-3tier/web` and `node-3tier/api`. Both are empty. `gha-mkdir-foo-deploy` inline policy `deploy` allows `ecr:PutImage` on both. Task definitions `node-3tier-prod-web:1` and `node-3tier-prod-api:1` use tag `bootstrap` in those repositories. A full apply still wants `aws_cloudfront_distribution.this`, which this account cannot create until AWS verifies it, plus `aws_iam_role_policy.deploy_ecs` and `aws_vpc_security_group_ingress_rule.api_to_postgres`. checkov passes with the skips in `infra/.checkov.yaml`. -->
`terraform validate` passes. Live ECR repositories are `node-3tier/web` and `node-3tier/api`. Both are empty. `gha-mkdir-foo-deploy` inline policy `deploy` allows `ecr:PutImage` on both. Task definitions `node-3tier-prod-web:1` and `node-3tier-prod-api:1` use tag `bootstrap` in those repositories. The CloudFront distribution block is commented out. A full apply still wants `aws_iam_role_policy.deploy_ecs` and `aws_vpc_security_group_ingress_rule.api_to_postgres`. checkov passes with the skips in `infra/.checkov.yaml`.

# TODO / Future Projects

- Apply the stack. Push images after the task definitions exist (`.github/workflows/deploy.yml` exits 0 with a message until `${cell}-${env}-web` exists).
- Activate `Cell` as a cost-allocation tag in the management account (133652389253) once it appears there (up to 24h after first tagged resource). Outside this stack; needs payer-account access.
