#!/bin/sh
# Usage: scale.sh <cell> <web|api|all> <count>
# Sets the service's desired count and moves the autoscaling floor to <count>.
# The ceiling is MAX_COUNT (default 6) or <count> if higher; 0 stops the
# service and pins the ceiling to 0 so target tracking cannot restart it.
# The next Terraform apply restores the floor and ceiling from the cell config.
set -eu

cell=${1:?cell name, e.g. node-3tier}
service=${2:?web, api, or all}
count=${3:?desired count}
region=${AWS_REGION:-us-east-1}
environment=${ENVIRONMENT:-prod}
cluster="${cell}-${environment}"
ceiling=${MAX_COUNT:-6}

case "$count" in
  ''|*[!0-9]*)
    echo "count must be a non-negative integer" >&2
    exit 1
    ;;
esac
if [ "$count" -eq 0 ]; then
  ceiling=0
elif [ "$count" -gt "$ceiling" ]; then
  ceiling=$count
fi

scale() {
  aws application-autoscaling register-scalable-target \
    --region "$region" \
    --service-namespace ecs \
    --scalable-dimension ecs:service:DesiredCount \
    --resource-id "service/${cluster}/$1" \
    --min-capacity "$count" \
    --max-capacity "$ceiling" \
    >/dev/null
  aws ecs update-service \
    --region "$region" \
    --cluster "$cluster" \
    --service "$1" \
    --desired-count "$count" \
    --query 'service.[serviceName,desiredCount]' \
    --output text
}

case "$service" in
  web|api) scale "$service" ;;
  all)
    scale web
    scale api
    ;;
  *)
    echo "service must be web, api, or all" >&2
    exit 1
    ;;
esac
