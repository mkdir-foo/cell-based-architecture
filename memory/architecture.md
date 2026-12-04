---
name: architecture
description: Target cloud architecture for Toptal 3-tier screening project. Requirements fixed; tech choices unconfirmed.
metadata:
  type: project
paths:
  - "memory/guidelines.md"
  - "cells/node-3tier/README.md"
  - "memory/infra.md"
---

# Target Architecture

## Files

- `memory/guidelines.md`: Toptal screening brief. Requirements checklist, deliverables, 7-day deadline. See [[guidelines]].
- `cells/node-3tier/README.md`: cell overview: `web <=> api <=> db`. Image builds read Dockerfiles in that directory only.

## Fixed Requirements (from brief)

- web and api reachable from Internet. DB not.
- All infra via IaC. Survive instance failure. Zero-downtime updates.
- Automated deploy pipeline, tests in pipeline is bonus.
- Daily DB backup. Centralized logs (not on hosts). Historical metrics. CDN.
- Deliverables in Toptal git: diagram/PPT, IaC, start/stop/scale scripts, backup scripts, pipeline code.
- Whole thing deployed and working before interview.

## Decided Stack

- Cloud: AWS. Container already has AWS SSO profile `power-developer` (us-east-1).
- IaC: Terraform. Installed in container; devcontainer ships terraform editor extensions.
- CI: pipeline code lives in the repo. See [[environment]].

## Runtime and Data Tier

- Database: one EC2 Postgres in a private data subnet. See [[infra]].
- Runtime: ECS Fargate. Two services, `web` and `api`, two tasks each, private subnets. ALB is the cell gateway. CloudFront (`PriceClass_All`) is the public door. See [[infra]].
- Web calls API at `http://api.svc.<cell>.internal:3000` (`API_HOST`). API calls `db.<cell>.internal` with `DBSSL=require`.
- Observability: CloudWatch dashboard `<cell>-<env>-runtime` (ALB, ECS, Postgres CPU). ALB and DB alarms publish to the cell SNS topic. Web, API, and Postgres logs are CloudWatch log groups.
- Backups: AWS Backup daily plus nightly pg_dump to S3.
- Incident response: TBD. Alerts land on one SNS topic.
- CDN: CloudFront in `infra/modules/runtime`. Default certificate. No custom domain in this account.

Related: [[environment]], [[app-bugs]].

# TODO / Future Projects

- Architecture diagram for interview.
- Apply `infra/` (NAT, database, Fargate, IAM trust). Not applied yet.
