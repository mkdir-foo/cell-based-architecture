# Sourced by backup-db.sh and restore-db.sh. Needs $cell set.
# Runs a shell script on the cell's Postgres host through SSM Run Command.
# The host has no SSH and no public IP; SSM is the only way in.

region=${AWS_REGION:-us-east-1}
environment=${ENVIRONMENT:-prod}
name="${cell}-${environment}"

# run_on_db <comment> <script>: prints the host's output, fails unless Success.
run_on_db() {
  instance=$(aws ec2 describe-instances --region "$region" \
    --filters "Name=tag:Name,Values=${name}-postgres" "Name=instance-state-name,Values=running" \
    --query 'Reservations[0].Instances[0].InstanceId' --output text)
  if [ "$instance" = None ]; then
    echo "no running ${name}-postgres instance" >&2
    return 1
  fi

  params=$(jq -n --arg s "$2" '{commands: ($s | split("\n")), executionTimeout: ["3600"]}')
  id=$(aws ssm send-command --region "$region" --instance-ids "$instance" \
    --document-name AWS-RunShellScript --comment "$1" \
    --parameters "$params" --query Command.CommandId --output text)
  echo "ssm command $id on $instance" >&2

  while :; do
    status=$(aws ssm get-command-invocation --region "$region" --command-id "$id" \
      --instance-id "$instance" --query Status --output text 2>/dev/null || echo Pending)
    case "$status" in
      Pending | InProgress | Delayed) sleep 5 ;;
      *) break ;;
    esac
  done

  aws ssm get-command-invocation --region "$region" --command-id "$id" --instance-id "$instance" \
    --query '[StandardOutputContent,StandardErrorContent]' --output text
  echo "status: $status" >&2
  [ "$status" = Success ]
}
