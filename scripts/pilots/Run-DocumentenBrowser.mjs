import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { existsSync, writeSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { randomBytes, randomUUID, timingSafeEqual } from 'node:crypto';

const marcTest = 'http://127.0.0.1:8080';
const allowed = /^\/web\/documenten\/(?:werklijst|(?:factuur|offerte)\/\d+\/preview)$/;
const opvolglijstRoutes = /^\/web\/documenten\/(?:werklijst|bellijst|afhaallijst)$/;

export function createGetOnlyProxy(upstream, token, browserKey, audit, routes = allowed) {
  const expected = Buffer.from(browserKey);
  return createServer(async (request, response) => {
    let url;
    try { url = new URL(request.url, upstream); } catch { response.writeHead(400).end(); return; }
    const supplied = Buffer.from(request.headers['x-auth-token'] ?? '');
    const authorized = supplied.length === expected.length && timingSafeEqual(supplied, expected);
    const permitted = request.method === 'GET' && url.origin === upstream && routes.test(url.pathname);
    const event = { method: request.method, path: url.pathname, forwarded: authorized && permitted };
    audit.push(event);
    if (!event.forwarded) {
      response.writeHead(authorized ? 405 : 401).end();
      return;
    }
    try {
      const result = await fetch(url, { method: 'GET', redirect: 'error', signal: AbortSignal.timeout(30000),
        headers: { 'X-Auth-Token': token, Accept: 'application/json' } });
      event.status = result.status;
      response.writeHead(result.status, { 'Content-Type': result.headers.get('content-type') ?? 'application/json' });
      response.end(Buffer.from(await result.arrayBuffer()));
    } catch {
      response.writeHead(502).end();
    }
  });
}

async function listen(server) {
  await new Promise((done, fail) => server.once('error', fail).listen(0, '127.0.0.1', done));
  return server.address().port;
}

async function until(label, probe, timeout = 60000) {
  const deadline = Date.now() + timeout;
  do {
    try { const value = await probe(); if (value) return value; } catch { /* not ready */ }
    await delay(200);
  } while (Date.now() < deadline);
  throw new Error(`Timed out waiting for ${label}.`);
}

export async function capture({ browser, origin, browserKey, output, opvolglijsten = false }) {
  const [, , , input, outputPipe] = browser.stdio;
  let buffer = '';
  let id = 0;
  let sessionId;
  const pending = new Map();
  const encodingNotes = [];
  input.on('error', () => {});
  outputPipe.setEncoding('utf8');
  outputPipe.on('data', chunk => {
    buffer += chunk;
    let separator;
    while ((separator = buffer.indexOf('\0')) >= 0) {
      const message = JSON.parse(buffer.slice(0, separator));
      buffer = buffer.slice(separator + 1);
      pending.get(message.id)?.(message);
    }
  });
  const send = (method, params = {}) => new Promise((done, fail) => {
    const call = ++id;
    const timer = setTimeout(() => { pending.delete(call); fail(new Error(`Browser command timed out: ${method}`)); }, 20000);
    pending.set(call, ({ result, error }) => {
      pending.delete(call); clearTimeout(timer);
      if (error) fail(new Error(`Browser command failed: ${method}`)); else done(result);
    });
    input.write(JSON.stringify({ id: call, method, params, sessionId }) + '\0', error => {
      if (error) { pending.delete(call); clearTimeout(timer); fail(new Error('Browser debug pipe closed.')); }
    });
  });
  const evaluate = async expression => {
    const { result, exceptionDetails } = await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
    if (exceptionDetails) throw new Error('Browser page evaluation failed.');
    return result.value;
  };
  const select = (label, value) => evaluate(`(() => {
    const input = [...document.querySelectorAll('form label')].find(el => el.firstChild.textContent.trim() === ${JSON.stringify(label)}).querySelector('select');
    input.value = ${JSON.stringify(value)};
    input.dispatchEvent(new Event('change', { bubbles: true }));
  })()`);
  const preview = async (...numbers) => {
    await evaluate(`(() => {
      const inputs = document.querySelectorAll('form input[type="number"]');
      const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      ${JSON.stringify(numbers)}.forEach((value, i) => {
        set.call(inputs[i], value);
        inputs[i].dispatchEvent(new Event('input', { bubbles: true }));
      });
    })()`);
    await evaluate('document.querySelector("form button[type=submit]").click()');
  };
  const screenshot = async name => {
    await evaluate('document.fonts.ready.then(() => true)');
    assert.ok(await evaluate(`!!document.querySelector('nav a[href="/rapportage/documenten"][aria-current="page"]')`), 'Documents sidebar item is not active.');
    const clean = await evaluate('!document.body.innerText.includes(String.fromCharCode(0xC3))');
    const { cssContentSize: { width, height } } = await send('Page.getLayoutMetrics');
    const { data } = await send('Page.captureScreenshot', opvolglijsten ? { format: 'png' } : {
      format: 'png', captureBeyondViewport: true, clip: { x: 0, y: 0, width, height, scale: 1 },
    });
    await writeFile(join(output, name), Buffer.from(data, 'base64'), { flag: 'wx' });
    if (!clean) encodingNotes.push(`${name}: page text contains U+00C3 (possible mojibake on main).`);
  };
  try {
    const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
    ({ sessionId } = await send('Target.attachToTarget', { targetId, flatten: true }));
    await send('Emulation.setDeviceMetricsOverride', { width: 1440, height: 1450, deviceScaleFactor: 1, mobile: false });
    const user = { kode: 'PILOT', naam: 'Documenten pilot', niveau: 9, everyoneAdminActive: false, expiresAt: new Date(Date.now() + 3600000).toISOString() };
    for (const cookie of [{ name: 'luna.auth.token', value: browserKey, httpOnly: true },
      { name: 'luna.auth.user', value: encodeURIComponent(JSON.stringify(user)) }]) {
      assert.ok((await send('Network.setCookie', { url: origin, ...cookie })).success, 'Could not set browser session.');
    }
    await send('Page.navigate', { url: `${origin}/rapportage/documenten` });
    if (opvolglijsten) {
      const open = async (name, selector) => {
        await until(name + ' control', () => evaluate(`(() => {
          const button = [...document.querySelectorAll('button')].find(el => el.textContent.trim() === '${name}');
          if (button?.getAttribute('aria-pressed') === 'true') return true;
          button?.click();
          return false;
        })()`), 120000);
        await until(name + ' rows', () => evaluate(`!!document.querySelector('${selector} tbody tr')`));
      };
      const scroll = selector => evaluate(`document.querySelector('${selector}').scrollIntoView({block:'start'})`);
      await open('Bellijst', '#bellijst');
      await scroll('#bellijst');
      await screenshot('bellijst.png');
      const find11790 = async () => {
        for (let page = 0; page < 12; page++) {
          const result = await evaluate(`(() => {
            const section = document.querySelector('#bellijst');
            const rows = [...section.querySelectorAll('tbody tr')];
            const fixture = rows.find(row => row.cells[1].textContent.endsWith('(11790)'));
            if (fixture) { fixture.scrollIntoView({block:'center'}); return { found: true }; }
            const next = [...section.querySelectorAll('button')].find(el => el.textContent === 'Volgende pagina');
            if (!next) return {};
            const previous = rows[0].cells[0].textContent;
            next.click();
            return { previous };
          })()`);
          if (result.found) return true;
          if (!result.previous) return false;
          await until('next bellijst page', () => evaluate(`(() => {
            const first = document.querySelector('#bellijst tbody td')?.textContent;
            return first && first !== ${JSON.stringify(result.previous)};
          })()`));
        }
        return false;
      };
      let found = await find11790();
      if (!found) {
        await evaluate("document.querySelector('#bellijst input[type=checkbox]').click()");
        await until('planned AN1 list', () => evaluate("!document.querySelector('#bellijst [role=status]')"));
        assert.ok(await evaluate("!document.querySelector('#bellijst [role=alert]')"), 'Could not load planned AN1 list.');
        if (await evaluate("!!document.querySelector('#bellijst tbody tr')")) found = await find11790();
      }
      if (found) await screenshot('bellijst-an1-11790.png');
      console.log(found ? 'Found test customer 11790 in AN1.' : 'Test customer 11790 was not visible in the bounded AN1 search.');
      await open('Afhaallijst', '#afhaallijst');
      await scroll('#afhaallijst');
      await screenshot('afhaallijst.png');
      return;
    }
    await until('offerte worklist', () => evaluate('!!document.querySelector("section[aria-labelledby=document-werklijst] li")'));
    await screenshot('01-werklijst.png');
    await select('Documenttype', 'factuur');
    await select('Taal', 'nl');
    await select('Totalen', 'netto');
    await preview(2280255);
    await until('factuur 2280255', () => evaluate("document.querySelector('article')?.innerText.includes('2280255')"));
    await screenshot('02-factuur.png');
    await select('Documenttype', 'offerte');
    await select('Merk', 'nomaled');
    await select('Taal', 'fr');
    await select('Prijzen', 'zonder');
    await select('Totalen', '');
    await preview(2167937, 1);
    await until('offerte 2167937-1', () => evaluate("document.querySelector('article')?.innerText.includes('2167937-1')"));
    await screenshot('03-offerte-zonder-prijzen.png');
    const headings = await evaluate("[...document.querySelectorAll('article th')].map(el => el.textContent)");
    assert.equal(headings.length, 3, 'Hidden-price quote should have only three columns.');
    assert.deepEqual(headings.slice(0, 2), ['Article', 'Description']);
    assert.match(headings[2], /^Quantit/, 'Hidden-price quote should show a quantity column.');
    if (headings[2] !== 'Quantité') encodingNotes.push('03-offerte-zonder-prijzen.png: expected accented French quantity heading was not rendered exactly.');
    assert.ok(await evaluate("!document.querySelector('article').innerText.includes('EUR')"), 'Hidden-price quote shows currency.');
  } finally {
    input.end();
    for (const note of encodingNotes) console.log(`Encoding note: ${note}`);
    await writeFile(join(output, 'encoding-notes.txt'), encodingNotes.length ? encodingNotes.join('\n') + '\n' : 'No encoding issues observed.\n');
  }
}

function run(command, args, options) {
  const result = spawnSync(command, args, options);
  if (result.error || result.status !== 0) throw new Error(`${command} failed (exit ${result.status}).`);
}

export function loginWithPilotCredentials() {
  const command = `
    $ErrorActionPreference = 'Stop'
    $credential = Import-Clixml -LiteralPath (Join-Path $HOME '.luna-pilot-cred.xml')
    if ($credential -isnot [PSCredential]) { throw 'Expected a DPAPI-encrypted PSCredential.' }
    $loginJson = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    $opts = @{ Uri = 'http://127.0.0.1:8080/web/login'; Method = 'Post'; ContentType = 'application/json; charset=utf-8'
        Body = [Text.Encoding]::UTF8.GetBytes($loginJson); UseBasicParsing = $true; TimeoutSec = 20; MaximumRedirection = 0 }
    $login = Invoke-RestMethod @opts
    if ([string]::IsNullOrWhiteSpace($login.token)) { throw 'Login did not produce a token.' }
    [Console]::WriteLine($login.token)
  `;
  const result = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-EncodedCommand', Buffer.from(command, 'utf16le').toString('base64')],
    { encoding: 'utf8', timeout: 30000, windowsHide: true });
  const token = result.stdout?.trim();
  if (result.error || result.status !== 0 || !/^[a-f0-9]{44}$/i.test(token ?? '')) throw new Error('MarcTest pilot login failed.');
  return token;
}

async function assertTestDatabase() {
  const conf = 'C:\\OpenEdge\\MarcOepas\\conf';
  const properties = await readFile(join(conf, 'openedge.properties'), 'latin1');
  const startup = /^\[AppServer\.SessMgr\.MarcTest\]\r?\n(?:(?![ \t]*\[)[^\r\n]*\r?\n)*?[ \t]*agentStartupParam[ \t]*=[ \t]*([^\r\n]+)$/m.exec(properties)?.[1];
  assert.ok(startup && !/\\\s*$/.test(startup), 'Expected MarcTest agent startup options.');
  const options = [...startup.matchAll(/"[^"]*"|[^\s"]+/g)].map(([option]) => option.replace(/^"|"$/g, ''));
  for (const [option, value] of [['-db', 'LunaNew'], ['-H', 'lhdc01'], ['-S', '4500']]) {
    const index = options.indexOf(option);
    assert.ok(index >= 0 && options.lastIndexOf(option) === index && options[index + 1] === value,
      'MarcTest must be configured for LunaNew test 4500.');
  }
  assert.ok(!options.includes('3500') && !options.some(option => /^-(?:S\d|db\S|pf\S|H\S)/.test(option)), 'Unexpected database options.');
  const index = options.indexOf('-pf');
  if (index >= 0) {
    const parameterFile = join(conf, 'openedge.pf');
    assert.ok(options.lastIndexOf('-pf') === index &&
      ['${catalina.base}/conf/openedge.pf', parameterFile.replaceAll('\\', '/')].includes(options[index + 1]?.replaceAll('\\', '/')),
    'Unexpected MarcTest parameter file.');
    const parameters = (await readFile(parameterFile, 'latin1')).split(/\r?\n/).filter(line => !/^\s*#/.test(line)).join(' ');
    assert.ok(!/(?:^|[\s"])(?:-(?:S|H|db|pf)|3500(?:\s|$))/.test(parameters), 'Unexpected database options in openedge.pf.');
  }
}

async function assertMarcTestReadOnly(token, label) {
  await assertTestDatabase();
  const get = async (route, headers) => {
    const reply = await fetch(`${marcTest}/web/${route}`, { headers, redirect: 'error', signal: AbortSignal.timeout(10000) });
    assert.equal(reply.status, 200, `${route} failed (${label}).`);
    return reply.json();
  };
  const smoke = await get('test');
  assert.equal(smoke.database, 'LunaNew');
  assert.equal(smoke.databaseConnected, true);
  const envFile = 'C:\\LunaWEB - Workspace\\luna_backend\\scripts\\luna-env.local';
  const localFlags = [...(await readFile(envFile, 'utf8')).matchAll(/^[ \t]*([A-Z0-9_]+_WRITES_ENABLED)[ \t]*=([^\r\n]*)/gmi)];
  for (const [, name, value] of localFlags) {
    assert.match(value.trim(), /^(?:|0|false)$/i, `Expected ${name} off in luna-env.local (${label}).`);
  }
  const headers = { 'X-Auth-Token': token };
  const config = await get('documenten/config', headers);
  for (const name of ['writesEnabled', 'pakbonWritesEnabled', 'factuurWritesEnabled', 'aanmaningWritesEnabled', 'afkeurWritesEnabled']) {
    assert.equal(config[name], false, `Expected ${name} off (${label}).`);
  }
  console.log(`${label}: LunaNew:4500 databaseConnected=true; document writes off and local write flags off.`);
}

async function main(evidenceDirectory) {
  assert.equal(process.platform, 'win32', 'Run the live pilot on Windows LH-BART only.');
  assert.equal(process.env.COMPUTERNAME?.toUpperCase(), 'LH-BART');
  assert.ok(Number(process.versions.node.split('.')[0]) >= 24, 'Node.js 24+ is required.');
  const childEnv = { ...process.env, NEXT_TELEMETRY_DISABLED: '1' };
  delete childEnv.LUNA_CI_AUTH_TOKEN;
  const repository = 'C:\\LunaWEB - Workspace\\luna_frontend';
  const edge = [process.env['ProgramFiles(x86)'], process.env.ProgramFiles, process.env.LOCALAPPDATA]
    .filter(Boolean).map(dir => join(dir, 'Microsoft', 'Edge', 'Application', 'msedge.exe')).find(existsSync);
  assert.ok(edge, 'Expected Microsoft Edge on LH-BART.');
  assert.ok(existsSync(repository), 'Expected the Luna frontend checkout on LH-BART.');
  await assertTestDatabase();
  const opvolglijsten = evidenceDirectory !== undefined;
  const output = evidenceDirectory ?? 'C:\\Users\\Marc\\docs-bewijs\\run5\\browser';
  assert.ok(!existsSync(output), 'Browser evidence already exists; refusing to overwrite it.');
  const smoke = await (await fetch(`${marcTest}/web/test`, { method: 'GET', redirect: 'error', signal: AbortSignal.timeout(10000) })).json();
  assert.equal(smoke.database, 'LunaNew');
  assert.equal(smoke.databaseConnected, true);
  const token = (!opvolglijsten && process.env.LUNA_CI_AUTH_TOKEN?.trim()) || loginWithPilotCredentials();
  if (opvolglijsten) await assertMarcTestReadOnly(token, 'Before capture');
  await mkdir(output);
  const scratch = join(process.env.TEMP, `luna-browser-${randomUUID()}`);
  const worktree = join(scratch, 'frontend');
  const profile = join(scratch, 'edge');
  await mkdir(scratch);
  const audit = [];
  const browserKey = randomBytes(32).toString('hex');
  const proxy = createGetOnlyProxy(marcTest, token, browserKey, audit, opvolglijsten ? opvolglijstRoutes : allowed);
  const gitOptions = { cwd: repository, env: childEnv, stdio: 'inherit' };
  const children = [];
  let checkedOut = false;
  try {
    const proxyPort = await listen(proxy);
    const api = `http://127.0.0.1:${proxyPort}/web`;
    const branch = opvolglijsten ? 'devin/1797435460-aanmaning-registreren' : 'development';
    run('git', ['fetch', '--no-tags', 'origin', `refs/heads/${branch}`], gitOptions);
    run('git', ['worktree', 'add', '--detach', worktree, 'FETCH_HEAD'], gitOptions);
    checkedOut = true;
    run(process.env.ComSpec, ['/d', '/c', 'npm.cmd ci'], { cwd: worktree, env: childEnv, stdio: 'inherit' });
    const reserve = createServer();
    const port = await listen(reserve);
    await new Promise(done => reserve.close(done));
    assert.ok(port !== 3000 && port !== 8080, 'Expected a separate frontend port.');
    const origin = `http://127.0.0.1:${port}`;
    const next = spawn(process.execPath, ['node_modules/next/dist/bin/next', 'dev', '--hostname', '127.0.0.1', '--port', String(port)],
      { cwd: worktree, env: { ...childEnv, API_BASE_URL: api }, stdio: 'ignore', windowsHide: true });
    next.on('error', () => {});
    children.push(next);
    await until('Next dev server', async () => (await fetch(`${origin}/login`, { signal: AbortSignal.timeout(3000) })).ok, 120000);
    const browser = spawn(edge, ['--headless=new', '--disable-background-networking', '--no-first-run',
      '--remote-debugging-pipe', `--user-data-dir=${profile}`, 'about:blank'],
    { env: childEnv, stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'], windowsHide: true });
    browser.on('error', () => {});
    children.push(browser);
    await capture({ browser, origin, browserKey, output, opvolglijsten });
    assert.ok(audit.every(entry => entry.method === 'GET' && entry.forwarded), 'Blocked an unexpected frontend backend request.');
    console.log(`Captured ${opvolglijsten ? 'list' : '3'} screenshots; all ${audit.length} proxied backend requests were GET. Keep the screenshots private.`);
  } finally {
    try {
      const cleanupFailures = [];
      for (const child of children.reverse()) {
        if (child.pid && child.exitCode === null) {
          const stop = spawnSync('taskkill.exe', ['/pid', String(child.pid), '/t', '/f'], { windowsHide: true });
          if (stop.status !== 0) {
            await delay(100);
            if (child.exitCode === null && child.signalCode === null) cleanupFailures.push(`process ${child.pid}`);
          }
        }
      }
      proxy.closeAllConnections();
      await new Promise(done => proxy.close(done));
      await writeFile(join(output, 'backend-methods.json'), JSON.stringify(audit, null, 2));
      if (checkedOut) {
        await rm(join(worktree, 'node_modules'), { recursive: true, force: true, maxRetries: 3 });
        await rm(join(worktree, '.next'), { recursive: true, force: true, maxRetries: 3 });
        await rm(join(worktree, 'next-env.d.ts'), { force: true });
        run('git', ['worktree', 'remove', worktree], gitOptions);
      }
      await rm(scratch, { recursive: true, force: true, maxRetries: 3 });
      if (cleanupFailures.length) throw new Error(`Could not stop: ${cleanupFailures.join(', ')}.`);
    } finally {
      if (opvolglijsten) await assertMarcTestReadOnly(token, 'After capture');
    }
  }
}

if (import.meta.url === pathToFileURL(resolve(process.argv[1] ?? '')).href) {
  main(process.argv[2]).catch(error => { writeSync(2, `${error.message}\n`); process.exit(1); });
}
