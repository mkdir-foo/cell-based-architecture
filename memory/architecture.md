---
name: architecture
description: Target cloud architecture for Toptal 3-tier screening project. Requirements fixed; tech choices unconfirmed.
metadata:
  type: project
paths:
  - "memory/guidelines.md"
  - "README.md"
---

# Target Architecture

## Files

- `memory/guidelines.md`: Toptal screening brief. Requirements checklist, deliverables, 7-day deadline. See [[guidelines]].
- `README.md`: upstream app overview: `web <=> api <=> db`.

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

## Proposed, NOT confirmed by user

Runtime TBD. Ask before building. A very expensive demo project, do NOT do this:

- Runtime: ECS Fargate behind ALB, rolling deploys. RDS Postgres Multi-AZ in private subnets. CloudFront in front of web.
- Observability: CloudWatch Logs, Container Insights, RDS Performance Insights, dashboard.
- Backups: AWS Backup daily.

Related: [[environment]], [[app-bugs]].

# TODO / Future Projects

- Get user decision on runtime
- Architecture diagram for interview.
