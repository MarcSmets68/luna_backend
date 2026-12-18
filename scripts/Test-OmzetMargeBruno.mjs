import { spawn } from "node:child_process";
import { once } from "node:events";
import { createServer } from "node:http";

const rule = {
  facnr: 1000001, lijnnr: 1, datum: "2026-12-01", klnr: 42,
  naam: "Voorbeeld", vrtgw: "A", artnr: "A-1", omschrijving: "Armatuur", groep: "LAMP",
  creditnota: false, aantal: "3.0000000000", omzet: "55.6875000000",
  kost: "30.3702000000", marge: "25.3173000000", margePct: "45.4631649832",
};
const credit = {
  ...rule, facnr: 1000002, creditnota: true, aantal: "-1.0000000000",
  omzet: "-18.5625000000", kost: "-10.1234000000", marge: "-8.4391000000",
};
const exact = {
  exactTotaal: true, waarschuwingen: [], munt: "EUR", regels: [rule, credit],
  totalen: { aantal: "2.0000000000", omzet: "37.1250000000", kost: "20.2468000000",
    marge: "16.8782000000", margePct: "83.3623091056" },
};
const blocked = [
  "Onbekende bronwaarde voor omzet of kost (document 1000001, regel 1).",
  "Onbekend regeltype (kolomtitel, infolijn of subtotaal) (document 1000001, regel 1).",
  "Onbekende subtotaalaanduiding voor dezelfde groep (document 1000001, regel 1).",
].map((warning) => ({
  exactTotaal: false, waarschuwingen: [warning], totalen: null, regels: [], munt: null,
}));
let reportRequests = 0;
const server = createServer((req, res) => {
  const send = (status, body) => {
    res.writeHead(status, { "content-type": "application/json" });
    res.end(JSON.stringify(body));
  };
  const url = new URL(req.url, "http://localhost");
  if (req.method !== "GET" || url.pathname !== "/web/rapportage/omzet-marge")
    return send(404, { error: { code: 404 } });
  if (req.headers["x-auth-token"] !== "offline")
    return send(401, { error: { code: 401 } });
  if (url.search === "?datumVan=2026-12-08&datumTot=2026-12-07")
    return send(400, { error: { code: 400 } });
  if (url.search === "?datumVan=2026-12-01&datumTot=2026-12-07&klnr=999999999&vrtgw=A&voorzetsel=SWF-TEST-NIET-GEBRUIKT&groepen=LAMP&margeOpAankoop=true")
    return send(200, { ...exact, regels: [], munt: "", totalen: Object.fromEntries(
      Object.keys(exact.totalen).map((key) => [key, "0.0000000000"]),
    ) });
  if (url.search !== "?datumVan=2026-12-01&datumTot=2026-12-07")
    return send(400, { error: { code: 400 } });
  return send(200, [exact, ...blocked][reportRequests++]);
});

server.listen(0, "127.0.0.1");
await once(server, "listening");
try {
  const run = async (...requests) => {
    const child = spawn(process.platform === "win32" ? "npx.cmd" : "npx", [
      "--offline", "@usebruno/cli@4.4.0", "run", ...requests,
      "--env-var", `baseUrl=http://127.0.0.1:${server.address().port}`,
      "--env-var", "authToken=offline",
    ], { cwd: new URL("../bruno/", import.meta.url), stdio: "inherit", shell: process.platform === "win32" });
    const [code] = await once(child, "exit");
    if (code !== 0) throw new Error(`Bruno exit: ${code}`);
  };
  await run("Rapportage/OmzetMarge.bru", "Rapportage/OmzetMargeOngeldigePeriode.bru",
    "Rapportage/OmzetMargeGeenToken.bru", "Rapportage/OmzetMargeFilters.bru");
  for (const _ of blocked) await run("Rapportage/OmzetMarge.bru");
} finally {
  server.close();
}
