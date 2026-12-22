import { spawn } from "node:child_process";
import { mkdtemp, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { setTimeout as delay } from "node:timers/promises";

const frontend = "http://localhost:3117";
const backend = "http://localhost:8080";
const fixtures = [
  [1, 2157686, 1, 2159056], [2, 2156497, 2, 2158360],
  [3, 2167836, 1, 2177618], [4, 2157444, 1, 0], [5, 2167897, 1, 0],
  [6, 2164863, 1, 2172135], [7, 2167648, 2, 2177152],
  [9, 0, 0, 2177732], [10, 0, 0, 2155264],
];
const totals = new Map([
  ["Netto excl. btw", "netto"], ["Algemene korting", "kortingBedrag"],
  ["Recupel", "recupel"], ["Totaal btw", "btw"], ["Totaal incl. btw", "inclBtw"],
  ["Korting voor contant", "kvk"], ["Aankoop", "aankoop"], ["Marge", "marge"],
]);
const key = (part, id, field) => [part, id, field].join(";");

function permitted(method, url) {
  if (method === "GET") return true;
  if (method !== "POST") return false;
  return [
    backend + "/web/login", backend + "/web/logout", backend + "/web/pricing/formulier",
    frontend + "/api/backend/pricing/formulier",
  ].includes(url);
}

function parseReference(text, expected) {
  const docs = new Map();
  let current, mode, end;
  for (const row of text.replace(/^\uFEFF/, "").trim().split(/\r?\n/)) {
    const parts = row.match(/(?:^|;)(?:"(?:[^"]|"")*"|[^;"]*)/g) ?? [];
    if (parts.join("") !== row) throw new Error("Invalid reference CSV row");
    const [kind, ...v] = parts.map(s => s.replace(/^;/, "").replace(/^"|"$/g, "").replaceAll('""', '"'));
    if (kind === "prijsmodus") mode = v[0];
    if (kind === "WEEK53_REFERENCE_OK") end = true;
    if (kind === "offerte" || kind === "bon") {
      const id = kind === "offerte" ? v.slice(0, 2).join("/") : v[0];
      if (id !== expected[kind] || docs.has(kind)) throw new Error("Reference fixture key mismatch");
      current = new Map();
      current.titleRows = new Set();
      docs.set(kind, current);
    } else if (kind === "lijn" || kind === "btw" || kind === "netto-korting-recupel-btw-incl-kvk-aankoop-marge-kleur") {
      if (!current) throw new Error("Reference row has no document");
      if (kind === "lijn" && v[1].trim().toUpperCase() === "K00") current.titleRows.add(v[0]);
      const entries = kind === "lijn"
        ? [["vprijs", v[3]], ["aprijs", v[4]], ["korting", v[5]], ["btwKode", v[6]], ["bedrag", v[7]], ["recupel", v[8]]]
        : kind === "btw"
          ? [["percentage", v[1]], ["basis", v[2]], ["btwBedrag", v[3]]]
          : [...totals.values(), "margeKleur"].map((field, i) => [field, v[i]]);
      for (const [field, value] of entries) {
        const k = key(kind.startsWith("netto-") ? "totaal" : kind, kind.startsWith("netto-") ? "" : v[0], field);
        if (value === undefined || current.has(k)) throw new Error("Invalid or duplicate reference value");
        current.set(k, value);
      }
    }
  }
  if (mode !== "openen" || !end || Object.entries(expected).some(([kind, id]) =>
    id && !docs.get(kind)?.has(key("totaal", "", "inclBtw")))) throw new Error("Incomplete opening reference");
  return docs;
}

function readOverview() {
  const overview = document.querySelector('dl[aria-label="Prijsberekening"]');
  const table = [...document.querySelectorAll("table")].find(t => {
    const headers = [...t.querySelectorAll("thead th")].map(h => h.textContent.trim());
    return ["Lijnnr", "Vprijs", "Korting", "Bedrag"].every(h => headers.includes(h));
  });
  if (!overview || !table || !overview.querySelector("dd")) return null;
  const titleRows = new Set();
  const headers = [...table.querySelectorAll("thead th")].map(h => h.textContent.trim());
  const lines = [...table.querySelectorAll("tbody tr")].flatMap(tr => {
    const id = tr.cells[headers.indexOf("Lijnnr")]?.textContent.trim();
    if (!/^\d+$/.test(id)) return [];
    if (tr.cells.length !== headers.length) {
      titleRows.add(id);
      return [];
    }
    const values = { id };
    for (const name of ["Vprijs", "Korting", "Bedrag", "Aankoopprijs", "Btw"]) {
      const cell = tr.cells[headers.indexOf(name)];
      if (!cell) continue;
      const input = cell.querySelector("input");
      values[name] = [input?.value ?? cell.textContent.trim(), Boolean(input && input.type === "number")];
    }
    return [values];
  });
  const amounts = [...overview.querySelectorAll("dt")].map(dt =>
    [dt.textContent.trim(), dt.nextElementSibling.textContent.trim(), dt.nextElementSibling.className]);
  return { lines, amounts, titleRows: [...titleRows] };
}

function expandPricePage() {
  const main = document.querySelector("main");
  for (let el = main; el; el = el.parentElement) {
    Object.assign(el.style, { height: "auto", maxHeight: "none", overflow: "visible" });
  }
  main.querySelectorAll('[data-slot="table-container"]').forEach(el => { el.style.overflow = "visible"; });
  window.scrollTo(0, 0);
}

function measurements(dom, kind) {
  const found = new Map();
  for (const [label, value, color] of dom.amounts) {
    if (totals.has(label)) found.set(key("totaal", "", totals.get(label)), [value, "fixed"]);
    if (label === "Marge") found.set(key("totaal", "", "margeKleur"),
      [color.includes("text-red-600") ? "12" : color.includes("text-blue-600") ? "9" : "0", "raw"]);
    const vat = /^Btw (.+?) \((.+?)%\) over (.+)$/.exec(label);
    if (vat) {
      for (const [field, raw, format] of [["percentage", vat[2], "raw"], ["basis", vat[3], "fixed"], ["btwBedrag", value, "fixed"]]) {
        found.set(key("btw", vat[1], field), [raw, format]);
      }
    }
  }
  for (const line of dom.lines) {
    for (const [label, field] of [["Vprijs", "vprijs"], ["Korting", "korting"], ["Bedrag", "bedrag"], ["Aankoopprijs", "aprijs"], ["Btw", "btwKode"]]) {
      if (!(label in line)) continue;
      const [value, input] = line[label];
      const format = field === "btwKode" ? "text" :
        (input || field === "korting" || kind === "offerte" ? "raw" : "fixed");
      found.set(key("lijn", line.id, field), [value, format]);
    }
  }
  return found;
}

function compare(expected, shown, format) {
  if (expected === undefined) return "EXTRA";
  if (!shown) return "MISSING";
  if (format === "text") return expected === shown ? "OK" : "DIFF";
  if (expected === "?") return shown === "—" ? "OK" : "DIFF";
  if (!/^[+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(expected)) return "DIFF";
  if (format === "fixed") {
    const formatted = Number(expected.replace(",", ".")).toLocaleString("nl-BE", {
      minimumFractionDigits: 2, maximumFractionDigits: 2,
    });
    return shown.replace(/%$/, "").replace(/\s/g, "") === formatted.replace(/\s/g, "") ? "OK" : "DIFF";
  }
  return /^[+-]?\d+(?:[.,]\d+)?$/.test(shown) &&
    Number(expected.replace(",", ".")) === Number(shown.replace(",", ".")) ? "OK" : "DIFF";
}

function compareDocument(reference, visible, kind, hiddenRows = []) {
  return [...new Set([...reference.keys(), ...visible.keys()])].map(k => {
    const [part, id, field] = k.split(";");
    const [shown, format] = visible.get(k) ?? [];
    const expected = reference.get(k);
    const hidden = part === "lijn" && (["recupel", "btwKode"].includes(field) ||
      (field === "aprijs" && kind === "bon") ||
      hiddenRows.includes(id) || reference.titleRows.has(id));
    return [part, id, field, expected ?? "", shown ?? "",
      !shown && hidden ? "NOT_SHOWN" : compare(expected, shown, format)];
  });
}

async function request(path, options = {}) {
  const response = await fetch(backend + "/web/" + path, {
    ...options, redirect: "error", signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) throw new Error(`MarcTest ${path}: HTTP ${response.status}`);
  return response.json();
}

async function retry(fn, label) {
  const end = Date.now() + 180000;
  do {
    const result = await fn();
    if (result) return result;
    await delay(250);
  } while (Date.now() < end);
  throw new Error(`Timed out: ${label}`);
}

async function captureAll(referenceDir, output, chromePath) {
  const references = new Map();
  for (const [profile, off, version, bon] of fixtures) {
    const raw = await readFile(join(referenceDir, `reference-${profile}.csv`), "utf8");
    references.set(profile, parseReference(raw, { offerte: off ? `${off}/${version}` : "", bon: bon ? String(bon) : "" }));
  }
  await mkdir(output);
  const rows = [["profile", "document", "documentKey", "part", "key", "field", "reference", "displayed", "status"]];
  const blocked = [];
  let chrome, profileDir, socket, token, failure;
  try {
    const db = await request("test");
    if (db.databaseConnected !== true || db.database !== "LunaNew") throw new Error("MarcTest is not connected to LunaNew");
    let input = "";
    process.stdin.setEncoding("utf8");
    for await (const chunk of process.stdin) input += chunk;
    const session = await request("login", { method: "POST", headers: { "Content-Type": "application/json" }, body: input });
    input = "";
    const { token: authToken, ...user } = session;
    if (!authToken) throw new Error("Login returned no token");
    token = authToken;
    profileDir = await mkdtemp(join(output, ".chrome-"));
    chrome = spawn(chromePath, ["--headless=new", "--disable-gpu", "--no-first-run",
      `--user-data-dir=${profileDir}`, "--remote-debugging-port=0", "--window-size=1920,1080", "about:blank"], { stdio: "ignore" });
    let spawnError;
    chrome.on("error", error => { spawnError = error; });
    const port = await retry(async () => {
      if (spawnError || chrome.exitCode !== null) throw new Error("Chrome did not start");
      return (await readFile(join(profileDir, "DevToolsActivePort"), "utf8").catch(() => "")).split("\n")[0];
    }, "Chrome DevTools port");
    const targets = await retry(async () => fetch(`http://127.0.0.1:${port}/json/list`)
      .then(r => r.json()).catch(() => null), "Chrome page target");
    socket = new WebSocket(targets.find(t => t.type === "page").webSocketDebuggerUrl);
    await new Promise((ok, fail) => {
      const timer = setTimeout(() => fail(new Error("CDP connect timed out")), 10000);
      socket.addEventListener("open", () => { clearTimeout(timer); ok(); }, { once: true });
      socket.addEventListener("error", () => { clearTimeout(timer); fail(new Error("CDP connection failed")); }, { once: true });
    });
    let id = 0;
    const pending = new Map();
    const send = (method, params = {}) => new Promise((ok, fail) => {
      const current = ++id;
      const timer = setTimeout(() => { pending.delete(current); fail(new Error(`CDP timed out: ${method}`)); }, 60000);
      pending.set(current, result => {
        clearTimeout(timer);
        if (result.error) fail(new Error(`CDP failed: ${method}`));
        else ok(result.result);
      });
      socket.send(JSON.stringify({ id: current, method, params }));
    });
    socket.addEventListener("message", ({ data }) => {
      const msg = JSON.parse(data);
      if (pending.has(msg.id)) {
        pending.get(msg.id)(msg);
        pending.delete(msg.id);
      }
      if (msg.method === "Fetch.requestPaused") {
        const { requestId, request: { method, url } } = msg.params;
        const allow = permitted(method, url);
        if (!allow) blocked.push(method);
        void send(allow ? "Fetch.continueRequest" : "Fetch.failRequest",
          allow ? { requestId } : { requestId, errorReason: "BlockedByClient" })
          .catch(error => { failure ??= error; });
      }
    });
    const evaluate = async expression => {
      const result = await send("Runtime.evaluate", { expression, returnByValue: true });
      if (result.exceptionDetails) throw new Error("DOM evaluation failed");
      return result.result.value;
    };
    await send("Network.enable");
    await send("Network.setBypassServiceWorker", { bypass: true });
    await send("Fetch.enable", { patterns: [{ urlPattern: "*" }] });
    for (const [name, value, httpOnly] of [
      ["luna.auth.token", "v1:test:" + token, true], ["luna.auth.user", JSON.stringify(user), false],
    ]) {
      const result = await send("Network.setCookie", { name, value: encodeURIComponent(value), url: frontend, httpOnly });
      if (!result.success) throw new Error("CDP could not set the pilot session cookie");
    }
    const button = `[...document.querySelectorAll("button")].find(b => b.textContent.trim() === "Prijsberekening tonen")`;
    for (const [profile, off, version, bon] of fixtures) {
      for (const [kind, docKey, path, heading] of [
        ["offerte", off ? `${off}/${version}` : "", `/offertes/${off}/${version}`, `Offerte ${off}/${version}`],
        ["bon", bon ? String(bon) : "", `/orders/${bon}`, `Bon ${bon}`],
      ]) {
        if (!docKey) continue;
        const prefix = `profile-${profile}-${kind}-${docKey.replace("/", "-")}`;
        try {
          await send("Page.navigate", { url: frontend + path });
          await retry(() => evaluate(`location.pathname === ${JSON.stringify(path)} &&
            [...document.querySelectorAll("h1,h2")].some(h => h.textContent.trim() === ${JSON.stringify(heading)}) &&
            !!(${button}) && Object.keys(${button}).some(k => k.startsWith("__reactProps"))`), prefix + " hydration");
          await evaluate(`(${button}).click()`);
          const dom = await retry(async () => {
            const result = await evaluate(`({
              dom: (${readOverview.toString()})(),
              failed: !!(${button})?.closest("section")?.querySelector('[role="alert"]')
            })`);
            if (result.failed) throw new Error("The form reported a pricing error");
            return result.dom;
          }, prefix + " calculated prices");
          await evaluate(`(${expandPricePage.toString()})()`);
          const { cssContentSize: { width, height } } = await send("Page.getLayoutMetrics");
          const { data } = await send("Page.captureScreenshot", { format: "png", captureBeyondViewport: true,
            clip: { x: 0, y: 0, width: Math.ceil(width), height: Math.ceil(height), scale: 1 } });
          await writeFile(join(output, prefix + ".png"), Buffer.from(data, "base64"));
          const result = compareDocument(references.get(profile).get(kind), measurements(dom, kind), kind, dom.titleRows);
          for (const row of result) rows.push([profile, kind, docKey, ...row]);
          const counts = Object.fromEntries(["OK", "DIFF", "EXTRA", "MISSING", "NOT_SHOWN"]
            .map(status => [status, result.filter(row => row.at(-1) === status).length]));
          console.log(prefix, JSON.stringify(counts));
          if (counts.DIFF || counts.EXTRA || counts.MISSING) failure ??= new Error("DOM comparison mismatches");
        } catch (error) {
          failure ??= error;
          console.error(prefix + ": " + error.message);
          rows.push([profile, kind, docKey, "", "", "", "", "", "ERROR"]);
        }
      }
    }
  } catch (error) {
    failure ??= error;
  } finally {
    if (token) {
      try {
        await request("logout", { method: "POST", headers: { "X-Auth-Token": token } });
        console.log("MarcTest logout OK");
      } catch { failure ??= new Error("MarcTest logout failed"); }
    }
    socket?.close();
    if (chrome?.pid && chrome.exitCode === null) {
      const exited = new Promise(ok => chrome.once("exit", ok));
      chrome.kill();
      await Promise.race([exited, delay(3000)]);
    }
    if (profileDir) await rm(profileDir, { recursive: true, force: true, maxRetries: 5 }).catch(() => {
      failure ??= new Error("Could not remove the disposable Chrome profile; remove it before sharing shots.");
    });
    const csv = rows.map(row => row.map(v => '"' + String(v).replaceAll('"', '""') + '"').join(";")).join("\r\n");
    await writeFile(join(output, "values.csv"), "\uFEFF" + csv + "\r\n");
  }
  if (blocked.length) {
    console.error(`Blocked browser non-GET requests: ${blocked.length}`);
    failure ??= new Error("Unexpected browser write attempts blocked");
  }
  if (failure) throw failure;
}

if (process.argv[2] === "--self-test") {
  const { default: assert } = await import("node:assert/strict");
  const reference = parseReference([
    '"prijsmodus";"openen"', '"offerte";2157444;1;1;"EUR";"K3"',
    '"lijn";10;"a;""b";1;1.23;1;0;"3";1.23;0', '"btw";"3";21;1.23;.26',
    '"netto-korting-recupel-btw-incl-kvk-aankoop-marge-kleur";1.23;0;0;.26;1.49;0;1;18.7;12',
    "WEEK53_REFERENCE_OK",
  ].join("\r\n"), { offerte: "2157444/1", bon: "" }).get("offerte");
  assert.equal(reference.get(key("lijn", "10", "vprijs")), "1.23");
  const visible = measurements({ lines: [{ id: "10", Vprijs: ["1.23", true] }],
    amounts: [["Btw 3 (21%) over 1,23", "0,26", ""], ["Marge", "18,70%", "text-red-600"]] }, "offerte");
  const result = compareDocument(reference, visible, "offerte");
  assert.equal(result.find(r => r[2] === "marge").at(-1), "OK");
  assert.equal(result.find(r => r[2] === "btwBedrag").at(-1), "OK");
  assert.equal(result.find(r => r[2] === "bedrag").at(-1), "MISSING");
  assert.equal(result.find(r => r[0] === "lijn" && r[2] === "recupel").at(-1), "NOT_SHOWN");
  assert.equal(compare("10.12", "10,13", "fixed"), "DIFF");
  assert.equal(compare("1000.125", "1.000,13", "fixed"), "OK");
  assert.equal(compare("1.234", "1.234", "raw"), "OK");
  assert.equal(compare("?", "—", "fixed"), "OK");
  for (const url of [frontend + "/orders/1", frontend + "/api/backend/bonlijn", backend + "/web/offertes", backend + "/web/pricing/formulier?x=1"]) {
    assert.ok(!permitted("POST", url));
  }
  assert.ok(permitted("POST", frontend + "/api/backend/pricing/formulier"));
  assert.ok(!permitted("DELETE", backend + "/web/pricing/formulier"));
  console.log("Week 53 browser helpers: reference parsing, displayed precision, missing values and request allowlist OK");
} else {
  const [, , runDir, output, chrome] = process.argv;
  if (!runDir || !output || !chrome) throw new Error("Run through Invoke-Week53Evidence.ps1");
  try { await captureAll(resolve(runDir), resolve(output), chrome); }
  catch (error) { console.error(error.message); process.exitCode = 1; }
}
