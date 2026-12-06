---
name: app-bugs
description: Minimal fixes made to api and web apps, health endpoints, integration suite, and upstream quirks left alone.
metadata:
  type: project
paths:
  - "cells/node-3tier/api/app.js"
  - "cells/node-3tier/web/app.js"
  - "cells/node-3tier/web/routes/index.js"
  - "cells/node-3tier/tests/run.mjs"
---

# App Behavior

Application code is not ours (see `CLAUDE.md`): changes are minimal bug fixes and deployment needs only.

## Files

- `cells/node-3tier/api/app.js`: Express API. Still creates a `Pool` per request (upstream design, left alone). DB config from env `DBUSER`, `DB`, `DBPASS`, `DBHOST`, `DBPORT`. `DBSSL=require` turns on TLS with `rejectUnauthorized: false` because the server cert is self-signed (`CN=postgres.internal`).
  - `GET /api/status`: runs `SELECT now() as time`, responds 200 with `result.rows` (just `[{time}]`). Connect or query failure responds 500 with empty body. The trailing `pool.end()` is upstream and untouched.
  - `GET /api/health`: 200 `ok`. Never touches the DB. Use for API load balancer checks.
- `cells/node-3tier/web/app.js`: Express + Jade frontend. `GET /health` returns 200 `ok` without calling the API. Error handlers render the `error` view (404 and 500 work).
- `cells/node-3tier/web/routes/index.js`: unchanged. `GET /` calls `$API_HOST/api/status` (read at module load) and renders `time`. `API_HOST` is fixed for the life of that process.
- `cells/node-3tier/tests/run.mjs`: this cell's integration suite. Command: `node cells/node-3tier/tests/run.mjs`. Starts the shipped `api/bin/www` and `web/bin/www` plus a disposable `postgres:16-alpine` container. HTTP only; `pg` and the route handlers are not mocked. `api/` and `web/` stay unmodified. `.github/workflows/tests.yml` runs this command (see [[environment]]).

`node cells/node-3tier/tests/run.mjs` covers `GET /api/health` and `GET /health` (200 `ok`) without the other tier, `GET /api/status` 200 JSON with a parseable `time` against Postgres, web `GET /` HTML (`3tier App`, `Welcome, it's`, a timestamp), `GET /stylesheets/style.css` and `GET /images/nyan.gif` on that same web process, api 500 with an empty body when the database port refuses connections, web 500 containing `error running request to ` plus the status URL when the api is unreachable and when `/api/status` is non-200, and 404 `Not Found` (JSON from the api, HTML from the web). `node --check` passes on the app files.

## Known upstream quirks, deliberately not fixed

- `cells/node-3tier/web/routes/index.js` reads `body[0].request_uuid`; the API never returns it (`node-uuid` is required in `cells/node-3tier/api/app.js` but unused), so the page's `<pre>` is empty.
- `cells/node-3tier/web/package.json` lists `redis` and `redis-url`; the code never uses them.
- `cells/node-3tier/web/routes/index.js` throws if the API returns an empty array (`body[0]`).

Related: [[environment]], [[architecture]], [[guidelines]].
