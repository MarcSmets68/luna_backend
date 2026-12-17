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
const booking = "/web/documenten/afkeurrapport/91003";
const rappel = "/web/documenten/afkeurrapport/91004";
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
    return send(200, { writesEnabled: false, pakbonWritesEnabled: writesEnabled, factuurWritesEnabled: writesEnabled, afkeurWritesEnabled: writesEnabled });
  }
  if (req.method === "GET" && req.url === "/web/documenten/afkeurrapport/rappel?dagen=14&limit=50") {
    return send(200, { items: [{ rapnr: 91004, datum: "2026-11-25", leverancier: "Test", artnr: "123.206227" }], hasMore: false });
  }
  if (req.method === "GET" && (req.url === `${rappel}/pdf?rappelDagen=14` || req.url === `${booking}/pdf`)) {
    const bestandsnaam = req.url.startsWith(rappel) ? "rappel-afkeurrapport-91004.pdf" : "afkeurrapport-91003.pdf";
    return send(200, { bestandsnaam, mediaType: "application/pdf", base64: "JVBERi0xLjQK" });
  }
  if (req.method === "GET" && req.url === `${booking}/preview`) {
    return send(200, { soort: "afkeurrapport", stempel: verwerkt.has(booking) ? "V" : "O" });
  }
  if (req.method === "POST" && req.url === `${booking}/boeken`) {
    if (!writesEnabled) return error(403, "Schrijven uitgeschakeld");
    if (verwerkt.has(booking)) return error(409, "Niet meer open");
    verwerkt.add(booking);
    return send(200, { rapnr: 91003, stempel: "V", stockGeboekt: true });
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

const routes = ["Documenten/verzendnota definitief.bru", "Documenten/factuur definitief.bru", "Documenten/afkeurrapport boeken.bru"];
const reads = ["Documenten/afkeurrapport preview.bru", "Documenten/afkeurrapport pdf.bru",
  "Documenten/afkeurrapport rappel.bru", "Documenten/afkeurrapport rappel pdf.bru"];
const config = "Documenten/Config.bru";
const cwd = await mkdtemp(join(tmpdir(), "luna-finalisatie-bruno-"));
const run = async (status, token, requests = routes) => {
  const child = spawn(process.platform === "win32" ? "npx.cmd" : "npx", [
    "--offline", "@usebruno/cli@4.4.0", "run", ...requests,
    "--env-var", `baseUrl=http://127.0.0.1:${server.address().port}`,
    "--env-var", `authToken=${token}`, "--env-var", "finalisatiePaknr=91001",
    "--env-var", "finalisatieFacnr=91002", "--env-var", `finalisatieStatus=${status}`,
    "--env-var", "afkeurrapportNummer=91003", "--env-var", "afkeurRappelNummer=91004",
    "--env-var", `afkeurStatus=${status}`,
  ], { cwd, stdio: "inherit", shell: process.platform === "win32" });
  const [code] = await once(child, "exit");
  if (code !== 0) throw new Error(`Bruno exit: ${code}`);
};

try {
  await mkdir(join(cwd, "Documenten"));
  await Promise.all(["bruno.json", config, ...routes, ...reads].map((path) =>
    copyFile(new URL(`../bruno/${path}`, import.meta.url), join(cwd, path))));
  await run(401, "invalid");
  await run(403, "offline", [config, ...reads, ...routes]);
  if (verwerkt.size !== 0) throw new Error("Read-only or disabled request changed fixture state");
  writesEnabled = true;
  await run(200, "offline");
  await run(409, "offline");
} finally {
  server.close();
  await rm(cwd, { recursive: true, force: true });
}
