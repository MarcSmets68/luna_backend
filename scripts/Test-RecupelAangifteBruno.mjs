import { spawn } from "node:child_process";
import { once } from "node:events";
import { createServer } from "node:http";

const stortenRow = {
  richting: "storten", categorie: "1.1", categorieOmschrijving: "Verlichtingstoestellen",
  artnr: "IMP-100", omschrijving: "LED armatuur", facnr: 2280323, datum: "2026-12-01",
  land: "BE", creditnota: false, klnr: 42, naam: "Klant BE NV",
  aantal: "4.0000000000", recupel: "0.8000000000",
};
const stortenCredit = {
  ...stortenRow, facnr: 2280324, creditnota: true,
  aantal: "-1.0000000000", recupel: "-0.2000000000",
};
const vorderenRow = {
  richting: "vorderen", categorie: "1.1", categorieOmschrijving: "Verlichtingstoestellen",
  artnr: "BEL-200", omschrijving: "Inbouwspot", facnr: 2280325, datum: "2026-12-02",
  land: "NL", creditnota: false, klnr: 99, naam: "Klant NL BV",
  aantal: "2.0000000000", recupel: "0.4000000000",
};
const exact = {
  exactTotaal: true,
  waarschuwingen: [],
  munt: "EUR",
  storten: {
    categorieen: [{ categorie: "1.1", omschrijving: "Verlichtingstoestellen", regels: 2, aantal: "3.0000000000", recupel: "0.6000000000" }],
    regels: [stortenRow, stortenCredit],
    totaal: { regels: 2, aantal: "3.0000000000", recupel: "0.6000000000" },
  },
  vorderen: {
    categorieen: [{ categorie: "1.1", omschrijving: "Verlichtingstoestellen", regels: 1, aantal: "2.0000000000", recupel: "0.4000000000" }],
    regels: [vorderenRow],
    totaal: { regels: 1, aantal: "2.0000000000", recupel: "0.4000000000" },
  },
  nettoTeStorten: "0.2000000000",
};
const emptySectie = {
  categorieen: [],
  regels: [],
  totaal: { regels: 0, aantal: "0.0000000000", recupel: "0.0000000000" },
};
const exactWithSkipped = {
  ...exact,
  waarschuwingen: [
    "Voorzetsel niet gevonden voor artikel blanco (document 2280077, regel 10) - artikel niet verwerkt (zoals V12).",
    "Voorzetsel niet gevonden voor artikel REC.LAMPEN (document 2280191, regel 20) - artikel niet verwerkt (zoals V12).",
  ],
};
const blocked = [
  "Artikel ONB-1 niet gevonden (document 2280323, regel 1).",
  "Creditnota met al negatieve bronwaarde (risico op dubbel teken, document 2280324, regel 1).",
  "Landcode ontbreekt op document 2280326.",
].map((warning) => ({
  exactTotaal: false,
  waarschuwingen: [warning],
  munt: null,
  storten: null,
  vorderen: null,
  nettoTeStorten: null,
}));

let reportRequests = 0;
const server = createServer((req, res) => {
  const send = (status, body) => {
    res.writeHead(status, { "content-type": "application/json" });
    res.end(JSON.stringify(body));
  };
  const url = new URL(req.url, "http://localhost");
  if (req.method !== "GET" || url.pathname !== "/web/rapportage/recupel-aangifte")
    return send(404, { error: { code: 404 } });
  if (req.headers["x-auth-token"] !== "offline")
    return send(401, { error: { code: 401 } });
  if (url.search === "?datumVan=2026-12-08&datumTot=2026-12-07")
    return send(400, { error: { code: 400 } });
  if (url.search === "?datumVan=2026-12-01&datumTot=2026-12-07&richting=storten&categorie=1.1&artnr=SWF-TEST-NIET-GEBRUIKT&land=BE")
    return send(200, {
      exactTotaal: true, waarschuwingen: [], munt: "",
      storten: emptySectie, vorderen: emptySectie, nettoTeStorten: "0.0000000000",
    });
  if (url.search !== "?datumVan=2026-12-01&datumTot=2026-12-07")
    return send(400, { error: { code: 400 } });
  return send(200, [exact, exactWithSkipped, ...blocked][reportRequests++]);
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
  await run(
    "Rapportage/RecupelAangifte.bru",
    "Rapportage/RecupelAangifteOngeldigePeriode.bru",
    "Rapportage/RecupelAangifteGeenToken.bru",
    "Rapportage/RecupelAangifteFilters.bru",
  );
  await run("Rapportage/RecupelAangifte.bru");
  for (const _ of blocked) await run("Rapportage/RecupelAangifte.bru");
} finally {
  server.close();
}
