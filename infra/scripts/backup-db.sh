#!/bin/sh
# Usage: backup-db.sh <cell>
# On-demand backup, e.g. before a risky change. Runs the nightly pg_dump now
# (pg-backup.service on the host, via SSM), then starts an AWS Backup job for
# the Postgres data volume in the cell's vault. Prints the backup job ID.
set -eu

cell=${1:?cell name, e.g. node-3tier}
. "$(dirname "$0")/db-host.sh"

run_on_db "pg_dump now" 'set -eu
systemctl start pg-backup.service
tail -n 2 /var/log/pg-backup.log'

account=$(aws sts get-caller-identity --query Account --output text)
volume=$(aws ec2 describe-volumes --region "$region" \
  --filters "Name=tag:Name,Values=${name}-postgres-data" \
  --query 'Volumes[0].VolumeId' --output text)
role=$(aws iam get-role --role-name "${name}-backup" --query Role.Arn --output text)

aws backup start-backup-job --region "$region" \
  --backup-vault-name "${name}-db" \
  --resource-arn "arn:aws:ec2:${region}:${account}:volume/${volume}" \
  --iam-role-arn "$role" \
  --lifecycle "DeleteAfterDays=${RETENTION_DAYS:-35}" \
  --query BackupJobId --output text
