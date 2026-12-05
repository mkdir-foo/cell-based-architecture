#!/bin/bash
# First-boot configuration of the Postgres host. Idempotent: if the data
# volume already holds a cluster (instance replacement), it is reused as-is.
set -euo pipefail
# shellcheck disable=SC1091
source /etc/db-bootstrap.env
export AWS_DEFAULT_REGION="$AWS_REGION"

PGDATA="$DATA_MOUNT/data"

echo "== packages"
dnf install -y postgresql16-server postgresql16-contrib amazon-cloudwatch-agent jq

echo "== data volume"
dev="/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${DATA_VOLUME_ID//-/}"
for _ in $(seq 1 90); do
  [ -e "$dev" ] && break
  sleep 2
done
[ -e "$dev" ] || { echo "data volume $DATA_VOLUME_ID never appeared" >&2; exit 1; }

if ! blkid "$dev" >/dev/null 2>&1; then
  mkfs.xfs -L pgdata "$dev"
fi
uuid="$(blkid -s UUID -o value "$dev")"
grep -q "$uuid" /etc/fstab || echo "UUID=$uuid $DATA_MOUNT xfs defaults,noatime,nofail 0 2" >> /etc/fstab
mountpoint -q "$DATA_MOUNT" || mount "$DATA_MOUNT"
chown postgres:postgres "$DATA_MOUNT"

first_init=0
if [ ! -f "$PGDATA/PG_VERSION" ]; then
  first_init=1
  echo "== initdb"
  PGSETUP_INITDB_OPTIONS="--auth-local=peer --auth-host=scram-sha-256 --data-checksums" \
    postgresql-setup --initdb
fi

echo "== configuration"
mkdir -p "$PGDATA/conf.d"
grep -q "^include_dir = 'conf.d'" "$PGDATA/postgresql.conf" || echo "include_dir = 'conf.d'" >> "$PGDATA/postgresql.conf"

if [ ! -f "$PGDATA/server.crt" ]; then
  openssl req -new -x509 -days 3650 -nodes -subj "/CN=postgres.internal" \
    -keyout "$PGDATA/server.key" -out "$PGDATA/server.crt"
fi
# Postgres refuses a server key that is not owned by the database user.
chown postgres:postgres "$PGDATA/server.key" "$PGDATA/server.crt"
chmod 0600 "$PGDATA/server.key"
restorecon -v "$PGDATA/server.key" "$PGDATA/server.crt" || true

cat > "$PGDATA/conf.d/10-app.conf" <<CONF
listen_addresses = '*'
password_encryption = scram-sha-256
ssl = on
ssl_cert_file = 'server.crt'
ssl_key_file = 'server.key'
ssl_min_protocol_version = 'TLSv1.2'

logging_collector = on
log_directory = 'log'
log_filename = 'postgresql-%a.log'
log_truncate_on_rotation = on
log_rotation_age = 1d
log_rotation_size = 0
log_line_prefix = '%m [%p] %q%u@%d '
log_connections = on
log_disconnections = on
log_checkpoints = on
log_lock_waits = on
log_temp_files = 0
log_min_duration_statement = 500
CONF

# Remote access: TLS + SCRAM for the app role only, from inside the VPC.
# The security group additionally limits sources to the runtime nodes.
cat > "$PGDATA/pg_hba.conf" <<HBA
local   all        postgres                       peer
local   all        all                            peer
hostssl $DB_NAME   $DB_USER   $VPC_CIDR           scram-sha-256
HBA
chown -R postgres:postgres "$PGDATA/conf.d" "$PGDATA/pg_hba.conf"

systemctl enable --now postgresql
systemctl reload postgresql

echo "== app role and database"
# first_init is not enough: a failed start used to exit before this ran,
# after PG_VERSION already existed, so a retry skipped the role.
if ! runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='${DB_USER}'" | grep -q 1; then
  pw=""
  for _ in $(seq 1 30); do
    if secret_json="$(aws secretsmanager get-secret-value --secret-id "$SECRET_ID" --query SecretString --output text 2>/dev/null)"; then
      pw="$(printf '%s' "$secret_json" | jq -r '.password // empty')"
      [ -n "$pw" ] && break
    fi
    sleep 2
  done
  [ -n "$pw" ] || { echo "secret $SECRET_ID has no password" >&2; exit 1; }
  runuser -u postgres -- psql -v ON_ERROR_STOP=1 -v pw="$pw" -v u="$DB_USER" <<'SQL' >/dev/null
CREATE ROLE :"u" LOGIN PASSWORD :'pw';
SQL
  unset pw secret_json
  echo "created ${DB_USER}"
else
  echo "role ${DB_USER} already exists"
fi
if ! runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'" | grep -q 1; then
  runuser -u postgres -- psql -v ON_ERROR_STOP=1 -v u="$DB_USER" -v d="$DB_NAME" <<'SQL' >/dev/null
CREATE DATABASE :"d" OWNER :"u";
SQL
  echo "created ${DB_NAME}"
else
  echo "database ${DB_NAME} already exists"
fi

echo "== cloudwatch agent"
/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 -s -c "ssm:$CW_CONFIG_PARAM"

echo "== nightly logical backup"
cat > /etc/systemd/system/pg-backup.service <<'UNIT'
[Unit]
Description=Nightly pg_dump to S3
After=postgresql.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/pg-backup.sh
UNIT

cat > /etc/systemd/system/pg-backup.timer <<'UNIT'
[Unit]
Description=Nightly pg_dump to S3

[Timer]
OnCalendar=*-*-* 03:30:00 UTC
Persistent=true
RandomizedDelaySec=600

[Install]
WantedBy=timers.target
UNIT

systemctl daemon-reload
systemctl enable --now pg-backup.timer

echo "== done"
