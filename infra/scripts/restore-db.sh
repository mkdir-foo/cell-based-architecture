#!/bin/sh
# Usage: restore-db.sh <cell> [<stamp>|latest] [<target-db>]
# Restores a nightly dump, s3://<cell>-<env>-db-dumps-.../pg_dump/<stamp>/,
# on the Postgres host via SSM. <stamp> looks like 20261205T205305Z.
#
# The default target is the scratch database <db>_restore, dropped and
# recreated each run, so a restore drill never touches live data. To restore
# over the live database, pass its name as <target-db> and set RESTORE_LIVE=yes.
# A lost data volume is a different path: restore the volume from the AWS
# Backup vault and attach it in place of the old one.
set -eu

cell=${1:?cell name, e.g. node-3tier}
stamp=${2:-latest}
target=${3:-}
live=${RESTORE_LIVE:-no}
. "$(dirname "$0")/db-host.sh"

printf '%s' "$stamp" | grep -Eq '^(latest|[0-9]{8}T[0-9]{6}Z)$' ||
  { echo "stamp must be latest or like 20261205T205305Z" >&2; exit 1; }
[ -z "$target" ] || printf '%s' "$target" | grep -Eq '^[a-z0-9_]+$' ||
  { echo "target-db must match [a-z0-9_]+" >&2; exit 1; }
[ "$live" = yes ] || live=no

# Runs as root on the host. STAMP, TARGET, RESTORE_LIVE are prepended below.
remote=$(cat <<'REMOTE'
set -eu
. /etc/db-bootstrap.env
export AWS_DEFAULT_REGION="$AWS_REGION"
[ -n "$TARGET" ] || TARGET="${DB_NAME}_restore"
if [ "$TARGET" = "$DB_NAME" ] && [ "$RESTORE_LIVE" != yes ]; then
  echo "refusing to restore over live database $DB_NAME without RESTORE_LIVE=yes" >&2
  exit 1
fi
if [ "$STAMP" = latest ]; then
  STAMP=$(aws s3api list-objects-v2 --bucket "$BACKUP_BUCKET" --prefix pg_dump/ --delimiter / \
    --query 'CommonPrefixes[-1].Prefix' --output text | cut -d/ -f2)
fi
work=$(mktemp -d /var/tmp/pg-restore.XXXXXX)
trap 'rm -rf -- "$work"' EXIT
aws s3 cp "s3://$BACKUP_BUCKET/pg_dump/$STAMP/$DB_NAME.dump" "$work/db.dump" --only-show-errors
chown -R postgres:postgres "$work"
if [ "$TARGET" != "$DB_NAME" ]; then
  runuser -u postgres -- dropdb --if-exists "$TARGET"
  runuser -u postgres -- createdb --owner="$DB_USER" "$TARGET"
fi
runuser -u postgres -- pg_restore --dbname="$TARGET" --clean --if-exists \
  --no-owner --role="$DB_USER" --exit-on-error "$work/db.dump"
tables=$(runuser -u postgres -- psql -d "$TARGET" -tAc \
  "SELECT count(*) FROM pg_tables WHERE schemaname NOT IN ('pg_catalog', 'information_schema')")
echo "restored pg_dump/$STAMP into $TARGET ($tables user tables)"
REMOTE
)

run_on_db "restore pg_dump $stamp" "STAMP='$stamp'
TARGET='$target'
RESTORE_LIVE='$live'
$remote"
