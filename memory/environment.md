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

- `.github/workflows/tests.yml`: reusable tests workflow (`pull_request`, `workflow_dispatch`, `workflow_call`). The file is commented out, so it does not run. Self-hosted runner, matrix over `api` and `web` with working directory `cells/node-3tier/<app>`: `npm ci`, `node --check` on every JS file plus `bin/www`, `npm test --if-present`.
- `.github/workflows/deploy.yml`: GitHub Actions. Runs on push to `main` and manual dispatch. One `deploy` job on the self-hosted runner. Validates Terraform, logs in to ECR, then `.github/scripts/build-images.sh` builds and pushes every regular file at `cells/${CELL}/<component>/Dockerfile` with `docker buildx build --push` on the remote BuildKit at `unix:///run/user/1000/buildkit/buildkitd.sock` (`docker/setup-buildx-action@v4`, driver `remote`). The script refuses a cell name that is not a single path segment, and it refuses any `Dockerfile` that is not exactly `cells/<cell>/<component>/Dockerfile` after `realpath`. For cell `node-3tier` the components are `api` and `web`. Tags are `${registry}/${CELL}/<component>:${sha}`, one repository per component. No local `docker tag` or `docker push`. Roll step registers a task definition and updates the ECS service for each component the script listed. The socket path matches the runner pod. `setup-buildx-action` boot calls `docker buildx inspect --bootstrap`, which retries `Info()` until the context dies (`context deadline exceeded`) when that socket is not usable. RootlessKit maps host gid 1000 to gid 0 inside the daemon. The pod's `--group 1000` chowns the socket to a subordinate gid, so the runner (uid 1001, fsGroup 1000) cannot connect. Drop `--group 1000`. Default gid 0 is host gid 1000, mode 0660, and fsGroup 1000 can connect.
  - Auth: OIDC via `aws-actions/configure-aws-credentials@v5`, role `arn:aws:iam::575528165388:role/gha-mkdir-foo-deploy`, us-east-1. That role is the one `infra/modules/iam` manages. Trust is `repo:mkdir-foo/toptal-screen:ref:refs/heads/main`. ECR login is `aws ecr get-login-password | docker login` before the build, so buildx can push with those credentials.
  - If the task definition `node-3tier-prod-web` does not exist yet, the ECR login step prints that, sets `skip=true`, and exits 0. Build and roll are skipped.
  - Terraform: `fmt -check -recursive`, `init -backend=false`, `validate` in `infra/`. See [[infra]].
- `cells/node-3tier/api/package-lock.json`, `cells/node-3tier/web/package-lock.json`: generated so `npm ci` is reproducible.
- Verified: `node --check` passes locally on `cells/node-3tier/api/app.js`. `build-images.sh --list node-3tier` prints `api` and `web` and skips Dockerfiles outside that cell. The workflow has not run on GitHub yet. No real tests yet (see [[app-bugs]]).

Related: [[app-bugs]], [[architecture]].

# TODO / Future Projects

- Apply `infra/` so the OIDC trust matches `mkdir-foo/toptal-screen`, then push and confirm the workflow assumes `gha-mkdir-foo-deploy` and rolls the services.
