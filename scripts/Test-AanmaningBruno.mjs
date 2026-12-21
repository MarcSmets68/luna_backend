import { spawn } from "node:child_process";
import { createServer } from "node:http";
import { once } from "node:events";
import { copyFile, mkdir, mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";

let enabled = false;
let registered = false;
const selectie = "fixture-state";
const server = createServer(async (req, res) => {
  const send = (status, body) => {
    res.writeHead(status, { "content-type": "application/json" });
    res.end(JSON.stringify(body));
  };
  const error = (status) => send(status, { error: { code: String(status), message: "Fixture" } });
  if (req.headers["x-auth-token"] !== "offline") return error(401);
  const url = new URL(req.url, "http://localhost");
  const route = url.pathname;
  if (req.method === "GET") {
    if (route.endsWith("/config")) return send(200, {
      writesEnabled: false, pakbonWritesEnabled: false, factuurWritesEnabled: false, aanmaningWritesEnabled: enabled,
    });
    if (route.endsWith("/bellijst") && url.search === "?fase=4&limit=1") {
      const rows = [
        { nummer: 91000, klnr: 11435, naam: "ZTEST", swProforma: false, kanRegistrerenAanmaning: false, saldo: 0, swBetaald: true },
        { nummer: 91001, klnr: 11790, naam: "ZTEST", swProforma: false, kanRegistrerenAanmaning: true, saldo: 98, swBetaald: false },
        { nummer: 91002, klnr: 11790, naam: "ZTEST", swProforma: false, kanRegistrerenAanmaning: true, saldo: 0, swBetaald: false },
      ];
      const open = rows.filter(row => row.swBetaald === false);
      return send(200, { items: open.slice(0, 1).map(({ swBetaald, ...row }) => row), hasMore: open.length > 1 });
    }
    if (route.endsWith("/afhaallijst") && url.search === "?fase=1&plaatsing=false")
      return send(200, { items: [{ nummer: 92001, klnr: 11790, naam: "ZTEST", plaatsing: false }], hasMore: false });
    if (route.endsWith("/11790/registratie") && url.search === "?facnr=91001&niveau=1")
      return send(200, { klnr: 11790, facnr: 91001, niveau: 1, selectie });
  }
  if (req.method !== "POST" || !route.endsWith("/registreren")) return error(404);
  if (!enabled || !route.endsWith("/11790/registreren")) return error(403);
  let raw = "";
  for await (const chunk of req) raw += chunk;
  let body;
  try { body = JSON.parse(raw); } catch { return error(400); }
  if (body.dispatchBevestigd !== true || body.facnr !== 91001 || body.niveau !== 1) return error(400);
  if (registered || body.selectie !== selectie) return error(409);
  registered = true;
  return send(200, { klnr: 11790, niveau: 1, bijgewerkt: 1 });
});
server.listen(0, "127.0.0.1");
await once(server, "listening");
const cwd = await mkdtemp(join(tmpdir(), "luna-aanmaning-bruno-"));
const registreren = "Documenten/aanmaning registreren.bru";
const config = "Documenten/Aanmaning config.bru";
const reads = [config, "Documenten/Bellijst.bru", "Documenten/Afhaallijst.bru", "Documenten/aanmaning registratie.bru"];
const run = async (requests, status, token = "offline", key = 11790, confirmation = true, snapshot = selectie) => {
  const child = spawn(process.platform === "win32" ? "npx.cmd" : "npx", [
    "--offline", "@usebruno/cli@4.4.0", "run", ...requests,
    "--env-var", `baseUrl=http://127.0.0.1:${server.address().port}`, "--env-var", `authToken=${token}`,
    "--env-var", `aanmaningSelectie=${snapshot}`, "--env-var", `aanmaningKlnr=${key}`,
    "--env-var", `aanmaningStatus=${status}`, "--env-var", `dispatchBevestigd=${confirmation}`,
    "--env-var", `aanmaningWritesEnabled=${enabled}`,
  ], { cwd, stdio: "inherit", shell: process.platform === "win32" });
  const [code] = await once(child, "exit");
  if (code !== 0) throw new Error(`Bruno exit: ${code}`);
};
try {
  await mkdir(join(cwd, "Documenten"));
  await Promise.all(["bruno.json", ...reads, registreren].map((path) =>
    copyFile(new URL(`../bruno/${path}`, import.meta.url), join(cwd, path))));
  await run(reads, 200);
  await run([registreren], 401, "invalid");
  await run([registreren], 403);
  enabled = true;
  await run([config], 200);
  await run([registreren], 403, "offline", 11791);
  await run([registreren], 400, "offline", 11790, false);
  await run([registreren], 409, "offline", 11790, true, "stale");
  await run([registreren], 200);
  await run([registreren], 409);
} finally {
  server.close();
  await rm(cwd, { recursive: true, force: true });
}
