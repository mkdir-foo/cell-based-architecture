#!/bin/sh
# Usage: scale.sh <cell> <web|api|all> <count>
set -eu

cell=${1:?cell name, e.g. node-3tier}
service=${2:?web, api, or all}
count=${3:?desired count}
region=${AWS_REGION:-us-east-1}
environment=${ENVIRONMENT:-prod}
cluster="${cell}-${environment}"

scale() {
  aws ecs update-service \
    --region "$region" \
    --cluster "$cluster" \
    --service "$1" \
    --desired-count "$count" \
    --query 'service.serviceName' \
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
