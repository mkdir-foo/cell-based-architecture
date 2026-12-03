#!/usr/bin/env bash
# Runs after `gh pr merge`. Waits for the PR's merge commit on main, then
# watches the Deploy workflow run that the merge triggers.
set -euo pipefail

export GH_PROMPT_DISABLED=1

# Resolve OWNER/REPO from origin (GitHub); repo also has a non-GitHub `final` remote
GH_REPO=$(git remote get-url origin | sed -E 's#^(git@github\.com:|https://github\.com/)##; s#\.git$##')
export GH_REPO

# PR selector from the command (number/url/branch); empty = current branch
CMD=$(jq -r '.tool_input.command // empty' 2>/dev/null || true)
PR=""
if [[ "$CMD" =~ gh[[:space:]]+pr[[:space:]]+merge[[:space:]]+([^-[:space:]][^[:space:]]*) ]]; then
  PR="${BASH_REMATCH[1]}"
fi

emit() {
  jq -n --arg msg "$1" '{
    "systemMessage": $msg,
    "hookSpecificOutput": {"hookEventName": "PostToolUse", "additionalContext": $msg}
  }'
  exit 0
}

# Wait for the PR to actually merge (merge may be queued/auto), up to ~2 min
SHA=""
for _ in $(seq 1 24); do
  SHA=$(gh pr view $PR --json state,mergeCommit \
    --jq 'select(.state=="MERGED") | .mergeCommit.oid' 2>/dev/null || true)
  [ -n "$SHA" ] && break
  sleep 5
done
[ -n "$SHA" ] || emit "PR ${PR:-for current branch} not merged yet; no deploy to monitor."

# Wait for the Deploy run on the merge commit (up to ~30s)
RUN_ID=""
for _ in 1 2 3 4 5 6; do
  RUN_ID=$(gh run list --workflow deploy.yml --branch main --commit "$SHA" --limit 1 \
    --json databaseId --jq '.[0].databaseId // empty' 2>/dev/null || true)
  [ -n "$RUN_ID" ] && break
  sleep 5
done
[ -n "$RUN_ID" ] || emit "No Deploy run found for merge commit $SHA in $GH_REPO."

if gh run watch "$RUN_ID" --exit-status >/dev/null 2>&1; then
  emit "Deploy workflow succeeded for merge commit $SHA."
else
  emit "Deploy workflow FAILED for merge commit $SHA. Logs: gh run view $RUN_ID --log-failed -R $GH_REPO"
fi
