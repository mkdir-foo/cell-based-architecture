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

- `.github/workflows/tests.yml`: reusable tests workflow (`pull_request`, `workflow_dispatch`, `workflow_call`). Self-hosted runner, matrix over `api` and `web`: `npm ci`, `node --check` on every JS file plus `bin/www`, `npm test --if-present`.
- `.github/workflows/deploy.yml`: GitHub Actions. Runs on push to `main` and manual dispatch. One `deploy` job on the self-hosted runner. Validates Terraform, builds `web` and `api` images, pushes them to ECR, registers a task definition tagged with the git SHA, and rolls both ECS services.
  - Auth: OIDC via `aws-actions/configure-aws-credentials@v5`, role `arn:aws:iam::575528165388:role/gha-mkdir-foo-deploy`, us-east-1. That role is the one `infra/modules/iam` manages. Trust is `repo:mkdir-foo/toptal-screen:ref:refs/heads/main`.
  - If the task definition `node-3tier-prod-web` does not exist yet, the push step prints that and exits 0.
  - Terraform: `fmt -check -recursive`, `init -backend=false`, `validate` in `infra/`. See [[infra]].
- `api/package-lock.json`, `web/package-lock.json`: generated so `npm ci` is reproducible.
- Verified: `node --check` passes locally on `api/app.js`. The workflow has not run on GitHub yet. No real tests yet (see [[app-bugs]]).

Related: [[app-bugs]], [[architecture]].

# TODO / Future Projects

- Apply `infra/` so the OIDC trust matches `mkdir-foo/toptal-screen`, then push and confirm the workflow assumes `gha-mkdir-foo-deploy` and rolls the services.
