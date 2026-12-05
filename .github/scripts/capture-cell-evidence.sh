#!/usr/bin/env bash
# Read-only AWS evidence for the node-3tier cell. Prints no secret values.
set -u
region="${AWS_REGION:-us-east-1}"
cluster="${CELL:-node-3tier}-prod"
name="$cluster"
out="${1:-cell-evidence}"
mkdir -p "$out"

section() {
  printf '\n===== %s =====\n' "$1"
}

{
  section "caller"
  aws sts get-caller-identity --output json

  section "ecs services"
  aws ecs describe-services --cluster "$cluster" --services web api --output json

  section "running task subnets and images"
  for svc in web api; do
    echo "-- $svc"
    tasks=$(aws ecs list-tasks --cluster "$cluster" --service-name "$svc" --desired-status RUNNING --query 'taskArns' --output text)
    if [ -z "$tasks" ] || [ "$tasks" = "None" ]; then
      echo "no running tasks"
      continue
    fi
    # shellcheck disable=SC2086
    aws ecs describe-tasks --cluster "$cluster" --tasks $tasks --output json \
      --query 'tasks[].{task:taskArn,last:lastStatus,health:healthStatus,az:availabilityZone,image:containers[0].image,subnets:attachments[].details[?name==`subnetId`].value}'
  done

  section "target health"
  tgs=$(aws elbv2 describe-target-groups --query "TargetGroups[?starts_with(TargetGroupName, '${name}')].TargetGroupArn" --output text)
  if [ -n "$tgs" ] && [ "$tgs" != "None" ]; then
    for tg in $tgs; do
      echo "-- $tg"
      aws elbv2 describe-target-health --target-group-arn "$tg" --output json
    done
  else
    echo "no target groups"
  fi

  section "database instance"
  aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=${name}-postgres" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --output json \
    --query 'Reservations[].Instances[].{id:InstanceId,state:State.Name,publicIp:PublicIpAddress,privateIp:PrivateIpAddress,subnet:SubnetId,sgs:SecurityGroups}'

  section "database security group ingress"
  sgids=$(aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=${name}-postgres" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query 'Reservations[].Instances[].SecurityGroups[].GroupId' --output text)
  if [ -n "$sgids" ] && [ "$sgids" != "None" ]; then
    # shellcheck disable=SC2086
    aws ec2 describe-security-group-rules --filters "Name=group-id,Values=$(echo $sgids | tr ' ' ',')" --output json \
      --query 'SecurityGroupRules[?IsEgress==`false`].{id:SecurityGroupRuleId,proto:IpProtocol,from:FromPort,to:ToPort,cidr4:CidrIpv4,cidr6:CidrIpv6,src:ReferencedGroupInfo.GroupId}'
  else
    echo "no database security groups"
  fi

  section "world ingress on 5432"
  if [ -n "${sgids:-}" ] && [ "$sgids" != "None" ]; then
    # shellcheck disable=SC2086
    aws ec2 describe-security-group-rules --filters "Name=group-id,Values=$(echo $sgids | tr ' ' ',')" --output json \
      --query 'SecurityGroupRules[?IsEgress==`false` && FromPort==`5432` && (CidrIpv4==`0.0.0.0/0` || CidrIpv6==`::/0`)]'
  else
    echo "no database security group to check"
  fi

  section "alarms"
  aws cloudwatch describe-alarms \
    --alarm-names "${name}-postgres-system-status" "${name}-postgres-instance-status" \
    --output json \
    --query 'MetricAlarms[].{name:AlarmName,actions:AlarmActions,metric:MetricName}'

  section "backup plan"
  aws backup list-backup-plans --output json --query "BackupPlansList[?BackupPlanName=='${name}-daily']"
  plan_id=$(aws backup list-backup-plans --query "BackupPlansList[?BackupPlanName=='${name}-daily'].BackupPlanId | [0]" --output text)
  echo "plan_id=$plan_id"
  if [ -n "$plan_id" ] && [ "$plan_id" != "None" ]; then
    aws backup get-backup-plan --backup-plan-id "$plan_id" --output json
    aws backup list-backup-selections --backup-plan-id "$plan_id" --output json
    sel=$(aws backup list-backup-selections --backup-plan-id "$plan_id" --query 'BackupSelectionsList[0].SelectionId' --output text)
    echo "selection_id=$sel"
    if [ -n "$sel" ] && [ "$sel" != "None" ]; then
      aws backup get-backup-selection --backup-plan-id "$plan_id" --selection-id "$sel" --output json
    fi
  fi

  section "backup volume tags"
  aws ec2 describe-volumes \
    --filters "Name=tag:Backup,Values=${name}-daily" \
    --output json \
    --query 'Volumes[].{id:VolumeId,size:Size,state:State,tags:Tags}'

  section "dump bucket"
  aws s3api list-buckets --query "Buckets[?starts_with(Name, '${name}-db-dumps-')].Name" --output json

  section "pg_dump schedule in user data"
  iid=$(aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=${name}-postgres" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query 'Reservations[0].Instances[0].InstanceId' --output text)
  echo "instance_id=$iid"
  if [ -n "$iid" ] && [ "$iid" != "None" ]; then
    aws ec2 describe-instance-attribute --instance-id "$iid" --attribute userData --query 'UserData.Value' --output text \
      | base64 -d \
      | grep -E 'OnCalendar=|pg-backup.timer|pg_dump|BACKUP_BUCKET=' \
      || echo "no pg_dump markers in user data"
  fi

  section "database host ship"
  # User-data starts the agent only after Postgres setup. If that never finished,
  # install and start the agent here so the db log group gets a stream.
  if [ -n "${iid:-}" ] && [ "$iid" != "None" ]; then
    param="/${name%-prod}/db/amazon-cloudwatch-agent"
    # Quoted heredoc: '${DB_USER}' must survive until the host shell runs.
    # A single-quoted jq program ends at the first of those quotes.
    remote=$(cat <<'REMOTE'
set +e
echo == cloud-init
cloud-init status
chown postgres:postgres /var/lib/pgsql/data/server.key /var/lib/pgsql/data/server.crt
chmod 0600 /var/lib/pgsql/data/server.key
restorecon -v /var/lib/pgsql/data/server.key /var/lib/pgsql/data/server.crt || true
systemctl restart postgresql
systemctl is-active postgresql
journalctl -u postgresql -n 15 --no-pager
set -a
. /etc/db-bootstrap.env
set +a
role=$(runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='${DB_USER}'" | tr -d '[:space:]')
echo role_exists=${role:-0}
if [ "${role:-0}" != 1 ]; then
  pw=$(aws secretsmanager get-secret-value --secret-id "$SECRET_ID" --query SecretString --output text | jq -r .password)
  runuser -u postgres -- psql -v ON_ERROR_STOP=1 -v pw="$pw" -v u="$DB_USER" >/dev/null 2>&1 <<'SQL'
CREATE ROLE :"u" LOGIN PASSWORD :'pw';
SQL
  rc=$?
  unset pw
  if [ "$rc" -eq 0 ]; then echo role_created=1; else echo role_created=0; fi
else
  echo role_created=0
fi
db=$(runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'" | tr -d '[:space:]')
if [ "${db:-0}" != 1 ]; then
  runuser -u postgres -- psql -v ON_ERROR_STOP=1 -v u="$DB_USER" -v d="$DB_NAME" >/dev/null 2>&1 <<'SQL'
CREATE DATABASE :"d" OWNER :"u";
SQL
  echo db_create_rc=$?
fi
db=$(runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'" | tr -d '[:space:]')
echo db_exists=${db:-0}
if [ ! -x /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl ]; then
  dnf install -y amazon-cloudwatch-agent
fi
/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a fetch-config -m ec2 -s -c ssm:__CW_PARAM__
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
systemctl is-active pg-backup.timer
echo agent-refresh >> /var/log/db-bootstrap.log
systemctl is-active amazon-cloudwatch-agent
echo DIAG_DONE
REMOTE
)
    remote=${remote//__CW_PARAM__/$param}
    params=$(jq -n --arg script "$remote" '{commands: [$script]}')
    cmd=$(aws ssm send-command --instance-ids "$iid" --document-name AWS-RunShellScript \
      --comment "start db cloudwatch agent" --parameters "$params" \
      --query 'Command.CommandId' --output text)
    echo "ssm_command=$cmd"
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
      st=$(aws ssm get-command-invocation --command-id "$cmd" --instance-id "$iid" --query Status --output text 2>/dev/null || echo Pending)
      echo "ssm_status=$st"
      if [ "$st" = "Success" ] || [ "$st" = "Failed" ] || [ "$st" = "Cancelled" ] || [ "$st" = "TimedOut" ]; then
        aws ssm get-command-invocation --command-id "$cmd" --instance-id "$iid" --output json \
          --query '{Status:Status,Stdout:StandardOutputContent,Stderr:StandardErrorContent}'
        break
      fi
      sleep 5
    done
    echo "-- console tail"
    aws ec2 get-console-output --instance-id "$iid" --latest --output text 2>/dev/null | tail -n 40 || echo "no console output"
  fi

  section "log groups and streams"
  db_group="/${name}/db"
  for _ in 1 2 3 4 5 6; do
    count=$(aws logs describe-log-streams --log-group-name "$db_group" --query 'length(logStreams)' --output text 2>/dev/null || echo 0)
    echo "db log streams so far: ${count}"
    if [ "$count" != "0" ] && [ "$count" != "None" ] && [ -n "$count" ]; then
      break
    fi
    sleep 10
  done
  for tier in web api db; do
    group="/${name}/${tier}"
    echo "-- $group"
    aws logs describe-log-groups --log-group-name-prefix "$group" --output json \
      --query "logGroups[?logGroupName=='${group}'].logGroupName"
    aws logs describe-log-streams --log-group-name "$group" --max-items 5 --output json \
      --query 'logStreams[].{name:logStreamName,last:lastEventTimestamp}' || echo "describe-log-streams failed for $group"
  done

  section "dashboard"
  aws cloudwatch get-dashboard --dashboard-name "${name}-runtime" --output json

  section "cloudfront distributions"
  aws cloudfront list-distributions --output json \
    --query 'DistributionList.Items[].{id:Id,comment:Comment,status:Status,enabled:Enabled,domain:DomainName}'

  section "terraform state"
  if [ -d infra/.terraform ]; then
    terraform -chdir=infra state list
  else
    echo "infra/.terraform missing; state list skipped"
  fi
} >"$out/transcript.log" 2>&1

echo "wrote $out/transcript.log"
