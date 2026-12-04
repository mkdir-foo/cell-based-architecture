---
name: app-bugs
description: Minimal fixes made to api and web apps, health endpoints, and upstream quirks left alone.
metadata:
  type: project
paths:
  - "cells/node-3tier/api/app.js"
  - "cells/node-3tier/web/app.js"
  - "cells/node-3tier/web/routes/index.js"
---

# App Behavior

Application code is not ours (see `CLAUDE.md`): changes are minimal bug fixes and deployment needs only.

## Files

- `cells/node-3tier/api/app.js`: Express API. Still creates a `Pool` per request (upstream design, left alone). DB config from env `DBUSER`, `DB`, `DBPASS`, `DBHOST`, `DBPORT`. `DBSSL=require` turns on TLS with `rejectUnauthorized: false` because the server cert is self-signed (`CN=postgres.internal`).
  - `GET /api/status`: runs `SELECT now() as time`, responds 200 with `result.rows` (just `[{time}]`). Connect or query failure responds 500 with empty body. The trailing `pool.end()` is upstream and untouched.
  - `GET /api/health`: 200 `ok`. Never touches the DB. Use for API load balancer checks.
- `cells/node-3tier/web/app.js`: Express + Jade frontend. `GET /health` returns 200 `ok` without calling the API. Error handlers render the `error` view (404 and 500 work).
- `cells/node-3tier/web/routes/index.js`: unchanged. `GET /` calls `$API_HOST/api/status` (read at module load) and renders `time`.

Verified locally: `node --check` passes. No tests yet; the full test suite is a later deliverable (see [[guidelines]]). Neither the `/api/status` success path nor the 500 path has been run against a real DB (no Postgres in the container).

## Known upstream quirks, deliberately not fixed

- `cells/node-3tier/web/routes/index.js` reads `body[0].request_uuid`; the API never returns it (`node-uuid` is required in `cells/node-3tier/api/app.js` but unused), so the page's `<pre>` is empty.
- `cells/node-3tier/web/package.json` lists `redis` and `redis-url`; the code never uses them.
- `cells/node-3tier/web/routes/index.js` throws if the API returns an empty array (`body[0]`).

Related: [[environment]], [[architecture]].

# TODO / Future Projects

- Full test suite: write at the final stage, outside `cells/node-3tier/api/` and `cells/node-3tier/web/` if possible ([[guidelines]]).
