#!/usr/bin/env node
// Integration suite for the node-3tier cell.
// Run from the repo root: node cells/node-3tier/tests/run.mjs
//
// Starts this cell's api/bin/www and web/bin/www plus a disposable Postgres.
// Talks to those servers over HTTP only.
// API_HOST is read once when the web process loads, so each web case
// gets its own process. DB* is read once when the api process loads.

import { spawn } from 'node:child_process';
import net from 'node:net';
import path from 'node:path';
import process from 'node:process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const CELL = path.resolve(HERE, '..');
const API_DIR = path.join(CELL, 'api');
const WEB_DIR = path.join(CELL, 'web');
const API_BIN = path.join(API_DIR, 'bin/www');
const WEB_BIN = path.join(WEB_DIR, 'bin/www');
const PG_NAME = 'node-3tier-it-pg';
const PG_IMAGE = 'postgres:16-alpine';
const PG_USER = 'app';
const PG_PASSWORD = 'app';
const PG_DATABASE = 'app';

const servers = [];
let cleaningUp = false;

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function pass(name) {
  console.log(`PASS ${name}`);
}

function fail(name, detail) {
  const error = new Error(`${name}: ${detail}`);
  error.suiteFailure = true;
  throw error;
}

function run(cmd, args, { ignoreStatus = false } = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] });
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (chunk) => {
      stdout += chunk;
    });
    child.stderr.on('data', (chunk) => {
      stderr += chunk;
    });
    child.on('error', reject);
    child.on('close', (code) => {
      if (code === 0 || ignoreStatus) {
        resolve({ code, stdout, stderr });
        return;
      }
      reject(new Error(`${cmd} ${args.join(' ')} exited ${code}\n${stderr}${stdout}`));
    });
  });
}

function freePort() {
  return new Promise((resolve, reject) => {
    const server = net.createServer();
    server.once('error', reject);
    server.listen(0, '127.0.0.1', () => {
      const { port } = server.address();
      server.close(() => resolve(port));
    });
  });
}

function baseEnv(extra) {
  return {
    PATH: process.env.PATH,
    HOME: process.env.HOME || '',
    LANG: process.env.LANG || 'C.UTF-8',
    ...extra,
  };
}

function startServer(bin, cwd, env) {
  const child = spawn(process.execPath, [bin], {
    cwd,
    env,
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  const proc = { child, log: '' };
  const capture = (chunk) => {
    proc.log += chunk.toString();
    if (proc.log.length > 20000) {
      proc.log = proc.log.slice(-20000);
    }
  };
  child.stdout.on('data', capture);
  child.stderr.on('data', capture);
  servers.push(proc);
  return proc;
}

function stopServer(proc) {
  return new Promise((resolve) => {
    const { child } = proc;
    if (child.exitCode !== null || child.signalCode !== null) {
      resolve();
      return;
    }
    const timer = setTimeout(() => {
      try {
        child.kill('SIGKILL');
      } catch {
        resolve();
      }
    }, 2000);
    child.once('exit', () => {
      clearTimeout(timer);
      resolve();
    });
    try {
      child.kill('SIGTERM');
    } catch {
      clearTimeout(timer);
      resolve();
    }
  });
}

async function cleanup() {
  if (cleaningUp) {
    return;
  }
  cleaningUp = true;
  const running = servers.splice(0);
  await Promise.all(running.map(stopServer));
  await run('docker', ['rm', '-f', PG_NAME], { ignoreStatus: true });
  cleaningUp = false;
}

async function fetchUrl(url) {
  const response = await fetch(url, { signal: AbortSignal.timeout(10000) });
  const body = Buffer.from(await response.arrayBuffer());
  return {
    status: response.status,
    contentType: response.headers.get('content-type') || '',
    body,
    text: body.toString('utf8'),
  };
}

async function waitForHttp(proc, url) {
  const deadline = Date.now() + 15000;
  let last = 'no response';
  while (Date.now() < deadline) {
    if (proc.child.exitCode !== null) {
      throw new Error(`server exited ${proc.child.exitCode} before ${url}\n${proc.log}`);
    }
    try {
      const response = await fetchUrl(url);
      if (response.status === 200) {
        return;
      }
      last = `HTTP ${response.status}`;
    } catch (error) {
      last = error.message;
    }
    await sleep(100);
  }
  throw new Error(`timed out waiting for ${url} (${last})\n${proc.log}`);
}

async function ensurePostgresImage() {
  const inspect = await run('docker', ['image', 'inspect', PG_IMAGE], { ignoreStatus: true });
  if (inspect.code === 0) {
    return;
  }
  await run('docker', ['pull', '--quiet', PG_IMAGE]);
}

async function startPostgres(port) {
  await run('docker', ['rm', '-f', PG_NAME], { ignoreStatus: true });
  await ensurePostgresImage();
  await run('docker', [
    'run',
    '-d',
    '--name',
    PG_NAME,
    '-e',
    `POSTGRES_USER=${PG_USER}`,
    '-e',
    `POSTGRES_PASSWORD=${PG_PASSWORD}`,
    '-e',
    `POSTGRES_DB=${PG_DATABASE}`,
    '-p',
    `127.0.0.1:${port}:5432`,
    PG_IMAGE,
  ]);
  const deadline = Date.now() + 60000;
  let last = '';
  while (Date.now() < deadline) {
    const ready = await run(
      'docker',
      ['exec', PG_NAME, 'pg_isready', '-U', PG_USER, '-d', PG_DATABASE],
      { ignoreStatus: true },
    );
    if (ready.code === 0) {
      const query = await run(
        'docker',
        ['exec', PG_NAME, 'psql', '-U', PG_USER, '-d', PG_DATABASE, '-c', 'SELECT 1'],
        { ignoreStatus: true },
      );
      if (query.code === 0) {
        return;
      }
      last = query.stderr || query.stdout;
    } else {
      last = ready.stderr || ready.stdout;
    }
    await sleep(300);
  }
  throw new Error(`postgres did not become ready\n${last}`);
}

function assertStatus(name, response, status) {
  if (response.status !== status) {
    fail(name, `expected HTTP ${status}, got ${response.status}, body ${JSON.stringify(response.text)}`);
  }
}

function assertRecentTime(name, value) {
  const parsed = new Date(value);
  if (Number.isNaN(parsed.getTime())) {
    fail(name, `time is not a date: ${JSON.stringify(value)}`);
  }
  const skew = Math.abs(Date.now() - parsed.getTime());
  if (skew > 5 * 60 * 1000) {
    fail(name, `time ${parsed.toISOString()} is more than 5 minutes from now`);
  }
  return parsed;
}

async function main() {
  const [apiBadPort, apiGoodPort, webClosedPort, webBadPort, webGoodPort, pgPort, closedPort] =
    await Promise.all([freePort(), freePort(), freePort(), freePort(), freePort(), freePort(), freePort()]);

  const apiBad = startServer(API_BIN, API_DIR, baseEnv({
    PORT: String(apiBadPort),
    DBUSER: PG_USER,
    DB: PG_DATABASE,
    DBPASS: PG_PASSWORD,
    DBHOST: '127.0.0.1',
    DBPORT: String(closedPort),
  }));
  await waitForHttp(apiBad, `http://127.0.0.1:${apiBadPort}/api/health`);

  const apiHealth = await fetchUrl(`http://127.0.0.1:${apiBadPort}/api/health`);
  assertStatus('health GET /api/health', apiHealth, 200);
  if (apiHealth.text !== 'ok') {
    fail('health GET /api/health', `expected body ok, got ${JSON.stringify(apiHealth.text)}`);
  }
  pass('health GET /api/health 200 ok');

  const apiMissing = await fetchUrl(`http://127.0.0.1:${apiBadPort}/no-such-path`);
  assertStatus('api 404 Not Found', apiMissing, 404);
  if (!apiMissing.contentType.includes('json')) {
    fail('api 404 Not Found', `expected JSON, got ${apiMissing.contentType}`);
  }
  const apiMissingBody = JSON.parse(apiMissing.text);
  if (apiMissingBody.message !== 'Not Found') {
    fail('api 404 Not Found', `expected message Not Found, got ${JSON.stringify(apiMissingBody)}`);
  }
  pass('api 404 Not Found');

  const apiRefused = await fetchUrl(`http://127.0.0.1:${apiBadPort}/api/status`);
  assertStatus('database-refused 500', apiRefused, 500);
  if (apiRefused.text !== '') {
    fail('database-refused 500', `expected empty body, got ${JSON.stringify(apiRefused.text)}`);
  }
  pass('database-refused 500 empty body');

  const closedApiHost = `http://127.0.0.1:${closedPort}`;
  const webClosed = startServer(WEB_BIN, WEB_DIR, baseEnv({
    PORT: String(webClosedPort),
    API_HOST: closedApiHost,
  }));
  await waitForHttp(webClosed, `http://127.0.0.1:${webClosedPort}/health`);

  const webHealth = await fetchUrl(`http://127.0.0.1:${webClosedPort}/health`);
  assertStatus('health GET /health', webHealth, 200);
  if (webHealth.text !== 'ok') {
    fail('health GET /health', `expected body ok, got ${JSON.stringify(webHealth.text)}`);
  }
  pass('health GET /health 200 ok');

  const webMissing = await fetchUrl(`http://127.0.0.1:${webClosedPort}/no-such-path`);
  assertStatus('web 404 Not Found', webMissing, 404);
  if (!/html/i.test(webMissing.contentType) && !/<!DOCTYPE html>|<html/i.test(webMissing.text)) {
    fail('web 404 Not Found', `expected HTML, got ${webMissing.contentType} ${JSON.stringify(webMissing.text.slice(0, 200))}`);
  }
  if (!webMissing.text.includes('Not Found')) {
    fail('web 404 Not Found', `body missing Not Found: ${JSON.stringify(webMissing.text)}`);
  }
  pass('web 404 Not Found');

  const unreachableUrl = `${closedApiHost}/api/status`;
  const webUnreachable = await fetchUrl(`http://127.0.0.1:${webClosedPort}/`);
  assertStatus('api-down 500 unreachable', webUnreachable, 500);
  if (!webUnreachable.text.includes(`error running request to ${unreachableUrl}`)) {
    fail('api-down 500 unreachable', `body ${JSON.stringify(webUnreachable.text)}`);
  }
  pass('api-down 500 unreachable');

  const badApiHost = `http://127.0.0.1:${apiBadPort}`;
  const webBad = startServer(WEB_BIN, WEB_DIR, baseEnv({
    PORT: String(webBadPort),
    API_HOST: badApiHost,
  }));
  await waitForHttp(webBad, `http://127.0.0.1:${webBadPort}/health`);
  const badStatusUrl = `${badApiHost}/api/status`;
  const webNon200 = await fetchUrl(`http://127.0.0.1:${webBadPort}/`);
  assertStatus('api-down 500 non-200', webNon200, 500);
  if (!webNon200.text.includes(`error running request to ${badStatusUrl}`)) {
    fail('api-down 500 non-200', `body ${JSON.stringify(webNon200.text)}`);
  }
  pass('api-down 500 non-200 /api/status');

  await startPostgres(pgPort);
  const apiGood = startServer(API_BIN, API_DIR, baseEnv({
    PORT: String(apiGoodPort),
    DBUSER: PG_USER,
    DB: PG_DATABASE,
    DBPASS: PG_PASSWORD,
    DBHOST: '127.0.0.1',
    DBPORT: String(pgPort),
  }));
  await waitForHttp(apiGood, `http://127.0.0.1:${apiGoodPort}/api/health`);

  const apiStatus = await fetchUrl(`http://127.0.0.1:${apiGoodPort}/api/status`);
  assertStatus('/api/status success', apiStatus, 200);
  let rows;
  try {
    rows = JSON.parse(apiStatus.text);
  } catch (error) {
    fail('/api/status success', `body is not JSON: ${error.message} ${JSON.stringify(apiStatus.text)}`);
  }
  if (!Array.isArray(rows) || rows.length < 1 || rows[0] == null || !('time' in rows[0])) {
    fail('/api/status success', `expected a JSON array with time, got ${JSON.stringify(rows)}`);
  }
  const statusTime = assertRecentTime('/api/status success', rows[0].time);
  pass(`/api/status success 200 parseable time ${statusTime.toISOString()}`);

  const goodApiHost = `http://127.0.0.1:${apiGoodPort}`;
  const webGood = startServer(WEB_BIN, WEB_DIR, baseEnv({
    PORT: String(webGoodPort),
    API_HOST: goodApiHost,
  }));
  await waitForHttp(webGood, `http://127.0.0.1:${webGoodPort}/health`);

  const home = await fetchUrl(`http://127.0.0.1:${webGoodPort}/`);
  assertStatus('web home page', home, 200);
  if (!home.text.includes('3tier App') || !home.text.includes("Welcome, it's")) {
    fail('web home page', `missing required text: ${JSON.stringify(home.text)}`);
  }
  const timeMatch = home.text.match(/Welcome, it's\s+([^<]+)/);
  if (!timeMatch) {
    fail('web home page', `missing timestamp after Welcome, it's: ${JSON.stringify(home.text)}`);
  }
  const homeTime = assertRecentTime('web home page', timeMatch[1].trim());
  const drift = Math.abs(homeTime.getTime() - statusTime.getTime());
  if (drift > 60 * 1000) {
    fail('web home page', `home time ${homeTime.toISOString()} is more than 60s from /api/status ${statusTime.toISOString()}`);
  }
  pass(`web home page 200 3tier App Welcome, it's ${homeTime.toISOString()}`);

  const css = await fetchUrl(`http://127.0.0.1:${webGoodPort}/stylesheets/style.css`);
  assertStatus('static assets stylesheet', css, 200);
  if (css.body.length === 0) {
    fail('static assets stylesheet', 'empty body');
  }
  pass('static assets stylesheet 200');

  const gif = await fetchUrl(`http://127.0.0.1:${webGoodPort}/images/nyan.gif`);
  assertStatus('static assets nyan.gif', gif, 200);
  if (gif.body.length < 6 || gif.body.subarray(0, 4).toString('ascii') !== 'GIF8') {
    fail('static assets nyan.gif', `expected a GIF, got ${gif.body.length} bytes`);
  }
  pass('static assets nyan.gif 200');

  console.log('node-3tier integration suite passed');
}

let finished = false;
async function finish(exitCode) {
  if (finished) {
    return;
  }
  finished = true;
  try {
    await cleanup();
  } catch (error) {
    console.error(error);
    exitCode = exitCode || 1;
  }
  process.exit(exitCode);
}

process.on('SIGINT', () => {
  finish(130);
});
process.on('SIGTERM', () => {
  finish(143);
});

main()
  .then(() => finish(0))
  .catch((error) => {
    console.error(`FAIL ${error.message}`);
    if (error.stack && !error.suiteFailure) {
      console.error(error.stack);
    }
    for (const proc of servers) {
      if (proc.log) {
        console.error(proc.log);
      }
    }
    return finish(1);
  });
