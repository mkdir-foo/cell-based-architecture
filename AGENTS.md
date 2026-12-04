# Instructions

- Project memory lives in `memory/` (index: `memory/MEMORY.md`). Read the relevant entry before changing a subsystem, and update it afterward (use the `intree-memory` skill).
- Git remotes: push to `origin` (disregard `final`)


## Standards
- When merging a pull request to main, ensure that the pull request title uses Conventional Commits. Ensure that the final commit message uses Conventional Commits without emojis and a 72-character wrap limit. Always rebase merge from the `gh` cli to ensure the deployment monitoring hook triggers.

- When making unavoidable changes to application code (`cells/node-3tier/api/`, `cells/node-3tier/web/`), make the minimum viable change. We are not codeowners of the application code. We do not refactor; we do not improve. We fix bugs and make necessary changes for deployment. Do not write tests unless instructed to.
