import { spawn } from "node:child_process";
import { createServer } from "node:http";
import { once } from "node:events";
import { copyFile, mkdir, mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";

const cases = {
  verzendnota: { paknr: 91001, stempel: "V", validatie: true, afgedrukt: true, compleet: false, printBijlage: false },
  factuur: { facnr: 91002, stempel: "V", proforma: false },
};
const verwerkt = new Set();
let writesEnabled = false;
const server = createServer((req, res) => {
  const send = (status, body) => {
    res.writeHead(status, { "content-type": "application/json" });
    res.end(JSON.stringify(body));
  };
  const error = (status, message) => send(status, { error: { code: String(status), message } });
  if (req.headers["x-auth-token"] !== "offline") return error(401, "Niet aangemeld");
  if (req.method === "GET" && req.url === "/web/documenten/config") {
    return send(200, { writesEnabled: false, pakbonWritesEnabled: writesEnabled, factuurWritesEnabled: writesEnabled });
  }
  for (const [soort, body] of Object.entries(cases)) {
    if (req.method !== "POST" || req.url !== `/web/documenten/${soort}/${body.paknr ?? body.facnr}/definitief`) continue;
    if (Number(req.headers["content-length"] ?? 0) !== 0) return error(400, "Body niet toegestaan");
    if (!writesEnabled) return error(403, "Schrijven uitgeschakeld");
    if (verwerkt.has(soort)) return error(409, "Niet meer open");
    verwerkt.add(soort);
    return send(200, body);
  }
  return error(404, "Niet gevonden");
});
server.listen(0, "127.0.0.1");
await once(server, "listening");

const routes = ["Documenten/verzendnota definitief.bru", "Documenten/factuur definitief.bru"];
const config = "Documenten/Config.bru";
const cwd = await mkdtemp(join(tmpdir(), "luna-finalisatie-bruno-"));
const run = async (status, token, requests = routes) => {
  const child = spawn(process.platform === "win32" ? "npx.cmd" : "npx", [
    "--offline", "@usebruno/cli@4.4.0", "run", ...requests,
    "--env-var", `baseUrl=http://127.0.0.1:${server.address().port}`,
    "--env-var", `authToken=${token}`, "--env-var", "finalisatiePaknr=91001",
    "--env-var", "finalisatieFacnr=91002", "--env-var", `finalisatieStatus=${status}`,
  ], { cwd, stdio: "inherit", shell: process.platform === "win32" });
  const [code] = await once(child, "exit");
  if (code !== 0) throw new Error(`Bruno exit: ${code}`);
};

try {
  await mkdir(join(cwd, "Documenten"));
  await Promise.all(["bruno.json", config, ...routes].map((path) =>
    copyFile(new URL(`../bruno/${path}`, import.meta.url), join(cwd, path))));
  await run(401, "invalid");
  await run(403, "offline", [config, ...routes]);
  writesEnabled = true;
  await run(200, "offline");
  await run(409, "offline");
} finally {
  server.close();
  await rm(cwd, { recursive: true, force: true });
}
