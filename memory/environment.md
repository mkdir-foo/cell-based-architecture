---
name: environment
description: What the dev container has installed, where git and CI point, and which local files never reach git.
metadata:
  type: project
paths:
  - ".devcontainer/devcontainer.json"
  - ".claude/settings.json"
  - ".claude/hooks/monitor-deploy.sh"
  - ".gitignore"
  - ".env"
  - ".github/workflows/tests.yml"
  - ".github/workflows/deploy.yml"
  - "cells/node-3tier/tests/run.mjs"
---

# Dev Environment

## Files

- `.devcontainer/devcontainer.json`: builds container. Installs terraform feature and ansible-core (pip). Writes `~/.aws/config` for SSO profile `power-developer` (us-east-1). Mounts docker volume `limitless-build` at `build/`.
- `.claude/settings.json`: PostToolUse hook. After any `git push`, runs `monitor-deploy.sh` async (300s timeout).
- `.claude/hooks/monitor-deploy.sh`: resolves OWNER/REPO from `origin`, polls up to ~30s for the workflow run on the pushed commit, then `gh run watch --exit-status`. Reports pass/fail back to Claude. Reports "no run found" for branches other than `main`, since `deploy.yml` only triggers there.
- `.gitignore`: ignores `build/` (volume mount, holds unrelated bootstrap checkout) and `.env`.
- `.env`: secrets. Never commit, never print.

## Installed Tools

- aws, gh, jq, node/npm, python3, terraform, docker, ansible-core.

## Git

- origin: `git@github.com:mkdir-foo/toptal-screen.git`.
- final: `git@git.toptal.com:screening-ops/Sage-smith.git` (Toptal git).
- `.claude/` and `.devcontainer/` excluded via `.git/info/exclude`. Eventually, these will become deliverable.

## CI

Pipeline code must end up in Toptal git (brief requirement, see [[architecture]]).

- `.github/workflows/tests.yml`: cell test workflow (`pull_request`, `workflow_dispatch`, `workflow_call`). Runs on `ubuntu-latest` because the self-hosted runner only has a remote BuildKit socket and this suite needs `docker run`. Node 24. `npm ci` in `cells/node-3tier/api` and `cells/node-3tier/web`, `node --check` on each app's JavaScript and `bin/www`, then `node cells/node-3tier/tests/run.mjs` (see [[app-bugs]]).
- `.github/workflows/deploy.yml`: GitHub Actions. Runs on push to `main` and manual dispatch. The `test` job calls `.github/workflows/tests.yml` and the `deploy` job `needs` it, so a failing suite skips rollout. The `deploy` job runs on the self-hosted runner. It validates Terraform, logs in to ECR, then `.github/scripts/build-images.sh` builds and pushes every regular file at `cells/${CELL}/<component>/Dockerfile` with `docker buildx build --push` on the remote BuildKit at `unix:///run/user/1000/buildkit/buildkitd.sock` (`docker/setup-buildx-action@v4`, driver `remote`). The script refuses a cell name that is not a single path segment, and it refuses any `Dockerfile` that is not exactly `cells/<cell>/<component>/Dockerfile` after `realpath`. For cell `node-3tier` the components are `api` and `web`. Tags are `${registry}/${CELL}/<component>:${sha}`, one repository per component. No local `docker tag` or `docker push`. Roll step registers a task definition and updates the ECS service for each component the script listed. `Wait for rollout` then runs `aws ecs wait services-stable` and fails unless each service's PRIMARY deployment is the revision this run registered with rollout `COMPLETED`, so a circuit-breaker rollback fails the run. The socket path matches the runner pod. Do not pass `--group 1000` to the BuildKit pod: that chowns the socket away from the runner and `docker buildx inspect --bootstrap` dies with `context deadline exceeded`. With the default gid mapping, Deploy connects and pushes both images.
  - Auth: OIDC via `aws-actions/configure-aws-credentials@v5`, role `arn:aws:iam::575528165388:role/gha-mkdir-foo-deploy`, us-east-1. That role is the one `infra/modules/iam` manages. Trust is `repo:mkdir-foo@315348116/toptal-screen@1481755547:ref:refs/heads/main`. ECR login is `aws ecr get-login-password | docker login` before the build, so buildx can push with those credentials.
  - If the task definition `node-3tier-prod-web` does not exist yet, the ECR login step prints that, sets `skip=true`, and exits 0. Build and roll are skipped.
  - Terraform: `fmt -check -recursive`, `init -backend=false`, `validate` in `infra/`. See [[infra]].
  - `.github/workflows/cell-apply.yml`: manual `workflow_dispatch` on the self-hosted runner, environment `production`, role `gha-mkdir-foo-apply`. Applies `infra/` with `terraform_wrapper` off and refuses a plan that replaces the database instance or data volume. CloudFront stays commented out.
- `cells/node-3tier/api/package-lock.json`, `cells/node-3tier/web/package-lock.json`: generated so `npm ci` is reproducible.
- Verified: `node --check` passes locally on `cells/node-3tier/api/app.js`. `build-images.sh --list node-3tier` prints `api` and `web` and skips Dockerfiles outside that cell. Deploy run 47557966125 on `763c075` concluded success: it pushed `node-3tier/api` and `node-3tier/web` at that SHA and updated both ECS services. Deploy calls `tests.yml` before rollout. The suite command is `node cells/node-3tier/tests/run.mjs` (see [[app-bugs]]).

Related: [[app-bugs]], [[architecture]].

# TODO / Future Projects

- Uncomment the CloudFront distribution after AWS allows CreateDistribution. Deploy on `main` already assumes `gha-mkdir-foo-deploy` and rolls both services.
