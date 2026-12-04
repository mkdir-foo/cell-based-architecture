---
name: app-bugs
description: Minimal fixes made to api and web apps, health endpoints, and upstream quirks left alone.
metadata:
  type: project
paths:
  - "api/app.js"
  - "web/app.js"
  - "web/routes/index.js"
---

# App Behavior

Application code is not ours (see `CLAUDE.md`): changes are minimal bug fixes and deployment needs only.

## Files

- `api/app.js`: Express API. Still creates a `Pool` per request (upstream design, left alone). DB config from env `DBUSER`, `DB`, `DBPASS`, `DBHOST`, `DBPORT`. `DBSSL=require` turns on TLS with `rejectUnauthorized: false` because the server cert is self-signed (`CN=postgres.internal`).
  - `GET /api/status`: runs `SELECT now() as time`, responds 200 with `result.rows` (just `[{time}]`). Connect or query failure responds 500 with empty body. The trailing `pool.end()` is upstream and untouched.
  - `GET /api/health`: 200 `ok`. Never touches the DB. Use for API load balancer checks.
- `web/app.js`: Express + Jade frontend. `GET /health` returns 200 `ok` without calling the API. Error handlers render the `error` view (404 and 500 work).
- `web/routes/index.js`: unchanged. `GET /` calls `$API_HOST/api/status` (read at module load) and renders `time`.

Verified locally: `node --check` passes. No tests yet; the full test suite is a later deliverable (see [[guidelines]]). Neither the `/api/status` success path nor the 500 path has been run against a real DB (no Postgres in the container).

## Known upstream quirks, deliberately not fixed

- `web/routes/index.js` reads `body[0].request_uuid`; the API never returns it (`node-uuid` is required in `api/app.js` but unused), so the page's `<pre>` is empty.
- `web/package.json` lists `redis` and `redis-url`; the code never uses them.
- `web/routes/index.js` throws if the API returns an empty array (`body[0]`).

Related: [[environment]], [[architecture]].

# TODO / Future Projects

- Full test suite: write at the final stage, outside `api/` and `web/` application directories if possible ([[guidelines]]).
