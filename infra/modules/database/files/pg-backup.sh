#!/bin/bash
# Logical backup: custom-format dump of the app database plus global objects,
# uploaded to the KMS-encrypted dump bucket. Restore with pg_restore.
set -euo pipefail
exec >> /var/log/pg-backup.log 2>&1
# shellcheck disable=SC1091
source /etc/db-bootstrap.env
export AWS_DEFAULT_REGION="$AWS_REGION"

ts="$(date -u +%Y%m%dT%H%M%SZ)"
work="$(mktemp -d /var/tmp/pg-backup.XXXXXX)"
trap 'rm -rf -- "$work"' EXIT

echo "$ts dump start"
runuser -u postgres -- pg_dump --format=custom --compress=6 "$DB_NAME" > "$work/$DB_NAME.dump"
runuser -u postgres -- pg_dumpall --globals-only | gzip > "$work/globals.sql.gz"

for f in "$DB_NAME.dump" globals.sql.gz; do
  aws s3 cp "$work/$f" "s3://$BACKUP_BUCKET/pg_dump/$ts/$f" \
    --sse aws:kms --sse-kms-key-id "$BACKUP_KMS_KEY" --only-show-errors
done
echo "$ts dump uploaded to s3://$BACKUP_BUCKET/pg_dump/$ts/"
