# infra/

Terraform for every cell in `var.cells` (today: `node-3tier`, env `prod`, `us-east-1`).
State: S3 backend in `versions.tf`. Apply: the `Cell apply` workflow, or `terraform apply` here.

## Runtime scripts

All take the cell name. `AWS_REGION` and `ENVIRONMENT` override `us-east-1` and `prod`.

| Script | Does |
| --- | --- |
| `scripts/start.sh <cell>` | `web` and `api` to 2 tasks, autoscaling floor 2, ceiling 6. |
| `scripts/stop.sh <cell>` | `web` and `api` to 0 tasks, floor and ceiling 0. |
| `scripts/scale.sh <cell> <web\|api\|all> <n>` | Desired count and floor to `n`. Ceiling `MAX_COUNT` (6) or `n` if higher. |
| `scripts/backup-db.sh <cell>` | `pg_dump` to S3 now, then an AWS Backup job for the data volume. |
| `scripts/restore-db.sh <cell> [stamp\|latest] [db]` | `pg_restore` a dump on the host via SSM. Default target is the scratch DB `<db>_restore`. Over the live DB needs `RESTORE_LIVE=yes`. |

The next apply resets the autoscaling floor and ceiling to the cell config (`runtime.desired_count`, `runtime.max_count`).

## Where to look

- Dashboard: CloudWatch `<cell>-<env>-runtime`.
- Logs: CloudWatch `/<cell>-<env>/{web,api,db}`. Saved Logs Insights queries `<cell>-<env>/*`. ALB access logs in S3 `<cell>-<env>-alb-*`.
- Alarms publish to SNS `<cell>-<env>` (email subscription).
- Backups: vault `<cell>-<env>-db` (daily 05:00 UTC), dumps in `<cell>-<env>-db-dumps-*` (nightly 03:30 UTC). Alarm `<cell>-<env>-pg-dump-missing` fires after 26 hours without a dump.
