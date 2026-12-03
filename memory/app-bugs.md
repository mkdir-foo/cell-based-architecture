---
name: app-bugs
description: Known bugs in upstream web and api code that break health checks, error pages, and pipeline.
metadata:
  type: project
paths:
  - "api/app.js"
  - "web/app.js"
  - "web/routes/index.js"
  - "web/package.json"
---

# Upstream App Bugs

All verified by reading code. Code unchanged since initial commit `7341e1f`. None fixed yet.

## Files

- `api/app.js`: Express API. Only route `GET /api/status` runs `SELECT now()` against Postgres. DB config from env `DBUSER`, `DB`, `DBPASS`, `DBHOST`, `DBPORT`.
- `web/app.js`: Express + Jade frontend. Sets up middleware, static files, error handlers.
- `web/routes/index.js`: `GET /` calls `$API_HOST/api/status`, renders `views/index.jade`.
- `web/package.json`: web deps.

## Bugs

- `api/app.js:21-36`: new `Pool` created per request. On connect or query error, handler only logs; request never responds, client hangs. `pool.end()` at line 36 runs before async query finishes.
- `web/routes/index.js:21`: reads `body[0].request_uuid`. API never returns it (`node-uuid` required in `api/app.js:3` but unused). Renders empty.
- `web/app.js:40,51`: error handlers call `res.render({...})` with no view name. Any error (including 404) throws second error.
- No `/health` endpoint on either tier. Load balancer health checks need one that does not depend on DB for web.
- `web/package.json`: lists `redis` and `redis-url`; code never uses them.

Related: [[environment]], [[architecture]].

# TODO / Future Projects

- Fix bugs above. Add tests so pipeline has something real to run (brief gives bonus for tests in pipeline).
