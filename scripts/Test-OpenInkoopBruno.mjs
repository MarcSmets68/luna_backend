import { spawn } from "node:child_process";
import { once } from "node:events";
import { createServer } from "node:http";

const regel = {
  ordnr: 1234567, lijnnr: 1, artnr: "A-1", omschrijving: "Armatuur",
  besteldatum: "2026-01-01", leverdatum: null, teLeveren: 3,
};
const openRegels = [
  { ...regel, prijs: 10, korting: 10, bedrag: 27, munt: "EUR" },
  { ...regel, lijnnr: 2, teLeveren: 0, prijs: 2, korting: 0, bedrag: 0, munt: "EUR" },
  { ...regel, lijnnr: 3, teLeveren: -1, prijs: 5, korting: 0, bedrag: -5, munt: "EUR" },
];
const leverancier = { levnr: 272, naam: "Voorbeeld" };
const server = createServer((req, res) => {
  const send = (status, body) => {
    res.writeHead(status, { "content-type": "application/json" });
    res.end(JSON.stringify(body));
  };
  const url = new URL(req.url, "http://localhost");
  if (req.method !== "GET" || url.pathname !== "/web/rapportage/open-inkoop") {
    return send(404, { error: { code: 404 } });
  }
  if (req.headers["x-auth-token"] !== "offline") return send(401, { error: { code: 401 } });
  if (!url.search) {
    return send(200, { leveranciers: [{ ...leverancier, totaal: 22, munt: "EUR", gemengdeMunt: false, regels: openRegels }] });
  }
  if (url.search === "?mode=leverancier&datumVan=2026-01-01&datumTot=2026-12-31") {
    return send(200, { leveranciers: [{ ...leverancier, regels: [regel] }] });
  }
  if (url.searchParams.get("mode") === "open,overtijd") {
    return send(400, { error: { code: 400, message: "Ongeldige inkoopweergave." } });
  }
  return send(400, { error: { code: 400 } });
});
server.listen(0, "127.0.0.1");
await once(server, "listening");
try {
  const child = spawn(process.platform === "win32" ? "npx.cmd" : "npx", [
    "--offline", "@usebruno/cli@4.4.0", "run",
    "Rapportage/OpenInkoop.bru", "Rapportage/OpenInkoopPositief.bru", "Rapportage/OpenInkoopOngeldigeMode.bru",
    "--env-var", `baseUrl=http://127.0.0.1:${server.address().port}`,
    "--env-var", "authToken=offline",
  ], { cwd: new URL("../bruno/", import.meta.url), stdio: "inherit", shell: process.platform === "win32" });
  const [code] = await once(child, "exit");
  if (code !== 0) throw new Error(`Bruno exit: ${code}`);
} finally {
  server.close();
}
