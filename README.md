# Luna Backend (OpenEdge 12.8 / PASOE)

## Layout
```
Backend/
├── src/                  ABL source (WebHandlers, Business Entities, ProDataSets)
│   └── Luna/
│       ├── Web/
│       │   ├── TestHandler.cls        Smoke-test WebHandler (GET /web/test)
│       │   ├── LakproductieHandler.cls "Lakproduktie" overview (GET /web/lakproduktie) + create bestelling (POST /web/lakproduktie/bestelling)
│       │   ├── ArtikelHandler.cls     CRUD for `artikel` (GET/POST/PUT/DELETE /web/artikel[/{artnr}])
│       │   ├── KlantHandler.cls       CRUD for `klant` (GET/POST/PUT/DELETE /web/klant[/{klnr}])
│       │   ├── OfferteHandler.cls     CRUD for `offerte` (GET/POST/PUT/DELETE /web/offerte[/{offnr}/{versie}], offnr/versie auto-allocation on create), plus nested CRUD for `offlijn` (.../lijn[/{lijnnr}], lijnnr auto-allocation on create) and POST .../lijn/{lijnnr}/reorder
│       │   ├── BonHandler.cls         CRUD for `bon` (GET/POST/PUT/DELETE /web/bon[/{bonnr}]), plus nested CRUD for `bonlijn` (.../lijn[/{lijnnr}])
│       │   ├── FactuurHandler.cls     CRUD for `factuur` (GET/POST/PUT/DELETE /web/factuur[/{facnr}]), plus nested CRUD for `faclijn` (.../lijn[/{lijnnr}]) and `fac_led` (.../lijn/{lijnnr}/led[/{groepnr}/{ledLijn}])
│       │   ├── DashboardHandler.cls   Read-only dashboard summary (GET /web/dashboard)
│       │   ├── BestelorderHandler.cls Read + 2A inkoopbeheer writes for `order` (`/web/bestelorder[/{ordnr}]`) and nested `ordlijn` (`.../{ordnr}/lijn[/{lijnnr}[/leverdatum]]`), writes gated behind `BESTELORDER_WRITES_ENABLED` (default OFF)
│       │   ├── DevUsersHandler.cls    DEV/DEBUG ONLY - read-only flat list of `gebruiker` (GET /web/dev-users), Password never returned - do not extend/wire into auth
│       │   ├── LeverancierHandler.cls CRUD for `lever` (GET/POST/PUT/DELETE /web/leverancier[/{levnr}])
│       │   ├── PlaatsingHandler.cls   Plaatsing list/detail and dossier reads/writes
│       │   ├── ProjectPlaatsingHandler.cls  Project list/detail and shared dossier routing
│       │   ├── LoginHandler.cls       Auth-MVP login (POST /web/login) - see "Auth-MVP (login/logout)" section below
│       │   ├── LogoutHandler.cls      Auth-MVP logout (POST /web/logout, X-Auth-Token header) - see "Auth-MVP (login/logout)" section below
│       │   ├── AiSearchHandler.cls    AI-powered natural-language search (POST /web/ai-search) - see "AI Search" section below
│       │   ├── RapportageHandler.cls  Rapportage section (GET /web/rapportage/verkoop-fur - Verkoop FUR dealer overview), see Luna.BusinessLogic.VerkoopFurBE
│       │   ├── PricingHandler.cls     Iteratie A pricing engine (POST /web/pricing/bereken) - see "Pricing engine (Iteratie A, K1-K5)" section below
│       │   ├── BtwHandler.cls         Iteratie B BTW/VAT calculation engine (POST /web/btw/bereken) - see "BTW/VAT engine (Iteratie B)" section below
│       │   ├── LedRALHandler.cls      Read-only for led_RAL (GET /web/led-ral[/{ral}]) - see docs/backend/coating-reference-data.md
│       │   ├── LedNCSHandler.cls      Read-only for led_NCS (GET /web/led-ncs[/{ncs}]) - see docs/backend/coating-reference-data.md
│       │   └── LedKleurafwerkingHandler.cls  GET/POST/PUT /web/led-kleurafwerking[/{kleursoort}/{kode}]; DELETE returns 405
│       └── BusinessLogic/
│           ├── LakproductieBE.cls          1:1 port of legacy ExportLakProductie.w (3 sources: lopende-orders / lopende-productielijnen / min-max-voorraad)
│           ├── LakproductieVerkoopService.cls  Rolling 1/3/6/9/12-month verkoop totals per artnr, shared by LakproductieBE
│           ├── LakproductieCacheService.cls  On-disk cache for the Lakproduktie overview (see "Lakproduktie-cache" section below), refreshed every 5 minutes by scripts/RefreshLakproductieCache.ps1
│           ├── LakproductieBestellingBE.cls  Creates a purchase order (`order`+`ordlijn`) from a confirmed Lakproduktie bestelling-preview, bumps bonlijn/bonlijn_productie.besteld
│           ├── ArtikelBE.cls          DB access + validation for artikel CRUD (+ Fase 1 voorraad-verrijking, see design doc)
│           ├── StockAvailabilityBE.cls  Fase 1/FR-4: on-demand composiet-beschikbaarheid over `artlijn` (GET /web/artikel/{artnr}/beschikbaarheid)
│           ├── ArtlogBE.cls           Fase 1/FR-5: paged/filtered `artlog` movement history (GET /web/artikel/{artnr}/artlog)
│           ├── KlantBE.cls            DB access + validation for klant CRUD
│           ├── OfferteBE.cls          DB access + validation for offerte CRUD (cascades delete to offlijn)
│           ├── OfflijnBE.cls          DB access + validation for offlijn (offerte line) CRUD
│           ├── BonBE.cls              DB access + validation for bon CRUD
│           ├── BonLijnBE.cls          DB access + validation for bonlijn (order line) CRUD (no cascade delete)
│           ├── FactuurBE.cls          DB access + validation for factuur CRUD (cascades delete to faclijn/fac_led)
│           ├── FacLijnBE.cls          DB access + validation for faclijn (invoice line) CRUD (cascades delete to fac_led)
│           ├── FacLedBE.cls           DB access + validation for fac_led (LED-configuration detail) CRUD
│           ├── DashboardBE.cls        DB access for the dashboard summary (read-only)
│           ├── BestelorderBE.cls      DB access + 2A inkoopbeheer writes for `order` (purchase orders to suppliers; writes gated behind `BESTELORDER_WRITES_ENABLED`, default OFF)
│           ├── OrdlijnBE.cls          DB access + 2A inkoopbeheer line writes & WijzOrd leverdatum for `ordlijn` (child of BestelorderBE)
│           ├── DevUsersBE.cls         DEV/DEBUG ONLY - DB access for `gebruiker` (read-only, Password never referenced)
│           ├── LeverancierBE.cls      DB access + validation for lever (supplier) CRUD
│           ├── AuthBE.cls             Auth-MVP login/logout/session validation - see "Auth-MVP (login/logout)" section below
│           ├── AiSearchBE.cls         AI-search orchestration + hardcoded entity/field/operator whitelist - see "AI Search" section below
│           ├── GeminiGateway.cls      Thin wrapper around the Google Gemini REST API, used only by AiSearchBE - see "AI Search" section below
│           ├── VerkoopFurBE.cls       DB access for the Verkoop FUR rapportage overview (read-only, NO-LOCK) - Nomaled dealers who ordered a NOMALED.FUR* article in the rolling 12 months
│           ├── PricingEngineBE.cls    Iteratie A pure read-only pricing engine (K1-K5) - 1:1 port of legacy Include/Prijs.i - see "Pricing engine (Iteratie A, K1-K5)" section below
│           ├── BtwBerekeningBE.cls    Iteratie B pure read-only BTW/VAT calculation engine (max 2 btw-kode groups, K3/K5 document discount) - see "BTW/VAT engine (Iteratie B)" section below
│           ├── LedRALBE.cls           Read-only DB access for led_RAL (216 rows, RAL color reference) - see docs/backend/coating-reference-data.md
│           ├── LedNCSBE.cls           Read-only DB access for led_NCS (1950 rows, NCS color reference) - see docs/backend/coating-reference-data.md
│           └── LedKleurafwerkingBE.cls  DB access for led_kleurafwerking (exposes pre-existing `standaard`/standaardkleur flag)
├── build/                Compiled r-code (generated, not source of truth - safe to delete/regenerate)
├── scripts/
│   ├── compile.p         CLI compile-all procedure
│   ├── compile.ps1       Wrapper: run this after every backend change
│   ├── RefreshLakproductieCache.p    Batch entry point - refreshes the Lakproduktie cache file (see "Lakproduktie-cache" section below)
│   ├── RefreshLakproductieCache.ps1  Wrapper, meant to be run every 5 minutes by a Windows Scheduled Task
│   ├── Luna-RefreshLakproductieCache-task.xml  Scheduled Task definition for the above (import manually - see below)
│   ├── SeedTestPasswords.p    Batch entry point - sets gebruiker.Password to a shared test password on every row (see "Auth-MVP (login/logout)" section below)
│   ├── SeedTestPasswords.ps1  Wrapper - requires an explicit -Confirm switch, never run automatically
│   ├── SeedTestNiveaus.p      Batch entry point - sets gebruiker.niveau on a small NAMED list of test users only (ABNA -> 5, MS -> 1, JS -> 2; see "Auth-MVP (login/logout)" section below) - not a bulk/random reassignment
│   └── SeedTestNiveaus.ps1    Wrapper - requires an explicit -Confirm switch, never run automatically
└── bruno/                Bruno collection - import this folder directly in Bruno
```

Follow the architecture rule from [`AGENTS.md`](AGENTS.md): WebHandlers stay thin
(routing/parsing/response shaping only); all business logic and DB access
belongs in Business Entities (JsonObject, temp-tables or ProDataSets - see
[ADR-0003](docs/adr/0003-be-response-vorm.md)). Writes must respect
[docs/coexistentie.md](docs/coexistentie.md) because LunaV12 writes to the same DB.

## PASOE instance
This backend runs against the existing PASOE instance `MarcTest`
(`C:\OpenEdge\MarcOepas`, Tomcat ports 8080/8443). Its `openedge.properties`
has been extended with:
- `[AppServer.Agent.MarcTest] PROPATH` — includes `Backend/build` (compiled
  r-code, checked first) and `Backend/src` (source, PASOE dev-mode fallback).
- `[AppServer.SessMgr.MarcTest] agentStartupParam` — adds the `-db LunaNew
  -H <host> -S <port> -N TCP -U <user>` connection parameters so every agent
  connects to the shared LunaNew test database on startup. The actual host,
  port and database user are deliberately not documented in this repo: they
  live in the instance's `openedge.properties` (outside git) - ask the
  owner. This is the same broker the legacy frontend UI tests against -
  **never start, stop, or reconfigure the broker itself, and never touch
  anything else on the database host**; this backend only ever connects to it as an
  ordinary network client, same as any other Progress client. As of the
  codepage fix below, this same line also carries `-cpinternal UTF-8
  -cpstream UTF-8`.

### Session codepage (`-cpinternal`/`-cpstream` UTF-8)
Before this fix, sending a non-ASCII character (e.g. `é`) in a JSON request
body to any WebHandler (e.g. `POST /web/leverancier`) crashed the ABL session
mid-request and PASOE returned a raw HTML 500 page instead of JSON. Root
cause: the agent session had no explicit internal/stream codepage, so it
defaulted to a codepage that couldn't represent the incoming UTF-8 bytes.
Fix: appended `-cpinternal UTF-8 -cpstream UTF-8` to `agentStartupParam` in
`[AppServer.SessMgr.MarcTest]` (`C:\OpenEdge\MarcOepas\conf\openedge.properties`,
outside this workspace) and restarted PASOE. Verified end-to-end: characters
representable in the `LunaNew` database's own codepage (`iso8859-1` — e.g.
`é`, `ü`, `ñ`) now write and read back correctly as clean JSON, with no more
500s. Existing ASCII data (spot-checked via `GET /web/leverancier/1` and
`GET /web/klant/1`) is unaffected/uncorrupted.

**Known residual limitation, not fixed by this change**: `LunaNew`'s
database codepage is `iso8859-1`, which has no code point for the Euro sign
(`€`, U+20AC) at all — no agent-side session codepage setting can make the
database store a character outside its own codepage's repertoire. A `€`
sent in a request body is silently substituted with `?` on write (no error,
no corruption of other data, just that one character lost). Fixing this for
real would require changing `LunaNew`'s database codepage itself, which is a
schema/DB-admin-level change outside this ticket's approved scope — flagging
as a separate follow-up if Euro-sign support in free-text fields is
required.
- `[MarcTest.ROOT.WEB] handler1=Luna.Web.TestHandler: /test` — maps
  `GET /web/test` to the smoke-test WebHandler.
- `handler3=Luna.Web.ArtikelHandler: /artikel` — maps `/web/artikel` (and,
  via the implicit trailing wildcard, `/web/artikel/{artnr}`) to the artikel
  CRUD WebHandler.
- `handlerN=Luna.Web.CodeLijstHandler: /codes` — use the next free handler
  number. See [Beheer · Codelijsten](#beheer--codelijsten-webcodes).
- `handlerN=Luna.Web.KortingBeheerHandler: /korting` and
  `handlerM=Luna.Web.KortingBeheerHandler: /actie` — use two free handler
  numbers. The MarcTest deploy script registers both routes.
- `handlerN=Luna.Web.KleurLakBeheerHandler: /kleur-lak` — the MarcTest
  deploy script registers this route for the composite P4 lists.
- `handlerN=Luna.Web.SysteemParametersHandler: /systeem/parameters` — the
  MarcTest deploy script registers this route for P7 system parameters.
- `handlerN=Luna.Web.ArtikelBeheerHandler: /artikelbeheer` — use the next free
  handler number. Separate, write-gated article master data;
  see [Artikelbeheer](docs/modules/artikelbeheer.md) for routes and preflight.
- `handler4=Luna.Web.KlantHandler: /klant` — maps `/web/klant` (and, via the
  implicit trailing wildcard, `/web/klant/{klnr}`) to the klant CRUD
  WebHandler.
- `handler5=Luna.Web.OfferteHandler: /offerte` — maps `/web/offerte` (and,
  via the implicit trailing wildcard, `/web/offerte/{offnr}/{versie}` and
  `/web/offerte/{offnr}/{versie}/lijn[/{lijnnr}]`) to the offerte + offlijn
  CRUD WebHandler.
- `handler6=Luna.Web.BonHandler: /bon` — maps `/web/bon` (and, via the
  implicit trailing wildcard, `/web/bon/{bonnr}`) to the bon CRUD
  WebHandler.
- `handler7=Luna.Web.FactuurHandler: /factuur` — maps `/web/factuur` (and,
  via the implicit trailing wildcard, `/web/factuur/{facnr}`,
  `/web/factuur/{facnr}/lijn[/{lijnnr}]` and
  `/web/factuur/{facnr}/lijn/{lijnnr}/led[/{groepnr}/{ledLijn}]`) to the
  factuur + faclijn + fac_led CRUD WebHandler. Added to the actual
  `openedge.properties` at `C:\OpenEdge\MarcOepas\conf` (outside this
  workspace) and the PASOE instance has been restarted to pick it up. No
  further mapping changes were needed to add faclijn/fac_led CRUD - same
  approach as offerte/offlijn (handler5): nested resources are routed to
  the same handler via the mount point's implicit trailing wildcard.
- `handler8=Luna.Web.DashboardHandler: /dashboard` — maps `/web/dashboard`
  to the dashboard summary WebHandler. Added to the actual
  `openedge.properties` at `C:\OpenEdge\MarcOepas\conf` (outside this
  workspace) and the PASOE instance has been restarted to pick it up.
- `handler9=Luna.Web.BestelorderHandler: /bestelorder` — maps
  `/web/bestelorder` (and, via the implicit trailing wildcard,
  `/web/bestelorder/{ordnr}`) to the bestelorder (purchase order)
  WebHandler. The 2B receipt and article-movement subroutes reuse this
  mount and pick validation reuses `/pakbon`. See the
  [2B endpoint contract](docs/modules/ontvangst-pick.md). Add the mount to the actual `openedge.properties` at
  `C:\OpenEdge\MarcOepas\conf` (outside this workspace) and restart the
  PASOE instance to pick it up.
- `handler10=Luna.Web.DevUsersHandler: /dev-users` — maps `/web/dev-users`
  to a DEV/DEBUG-only WebHandler that returns a flat list of `gebruiker`
  rows (kode/naam/email/niveau/passief - `Password` is never read or
  returned, see `Luna.BusinessLogic.DevUsersBE` class header) for backend
  connectivity verification. Deliberately namespaced under `dev-users`, not
  `users`, so it's obviously not a production user-management endpoint - do
  not extend it with create/update/delete or wire it into auth. Added to
  the actual `openedge.properties` at `C:\OpenEdge\MarcOepas\conf` (outside
  this workspace) and the PASOE instance has been restarted to pick it up.
- `handlerN=Luna.Web.GebruikerHandler: /gebruiker` — gebruik het eerst vrije
  handlernummer onder `[MarcTest.ROOT.WEB]` voor de [gebruikerslijst](#gebruikerslijst-week-4-actie-4-4-lezen).
- `handler11=Luna.Web.LeverancierHandler: /leverancier` — maps
  `/web/leverancier` (and, via the implicit trailing wildcard,
  `/web/leverancier/{levnr}`) to the leverancier (supplier) CRUD
  WebHandler. Added to the actual `openedge.properties` at
  `C:\OpenEdge\MarcOepas\conf` (outside this workspace) and the PASOE
  instance has been restarted to pick it up.
- `handler12=Luna.Web.LoginHandler: /login` — maps `POST /web/login` to
  the Auth-MVP login WebHandler. Added to the actual `openedge.properties`
  at `C:\OpenEdge\MarcOepas\conf` (outside this workspace) and the PASOE
  instance has been restarted to pick it up.
- `handler13=Luna.Web.LogoutHandler: /logout` — maps `POST /web/logout`
  to the Auth-MVP logout WebHandler. Same as handler12 above - added to
  the actual `openedge.properties` and PASOE restarted.
- `handler14=Luna.Web.AiSearchHandler: /ai-search` — maps
  `POST /web/ai-search` to the AI-powered natural-language search
  WebHandler (see "AI Search" section below). Added to the actual
  `openedge.properties` at `C:\OpenEdge\MarcOepas\conf` (outside this
  workspace) and the PASOE instance has been restarted to pick it up.
- `POST /web/lakproduktie/bestelling` (create a purchase order from a
  Lakproduktie bestelling-preview, see `Luna.BusinessLogic.LakproductieBestellingBE`)
  needed no `openedge.properties` change - it's routed to the same
  `Luna.Web.LakproductieHandler` mapping already in place for
  `GET /web/lakproduktie`, via that mount point's implicit trailing
  wildcard (same approach as handler5/handler7 above). The read-only
  [GET /web/lakproduktie/export](docs/modules/lakexport.md) uses the same mapping.
- `handler15=Luna.Web.RapportageHandler: /rapportage` — maps
  `/web/rapportage` (and, via the implicit trailing wildcard,
  `/web/rapportage/{report}`) to the Rapportage WebHandler. Reports include
  `verkoop-fur`, `omzetanalyse-dealers`, `vervaldagbalans`,
  [`open-inkoop`](docs/modules/open-inkoop.md), [`omzet-marge`](docs/modules/omzet-marge.md),
  [`reservaties` and `inventarisverschillen`](docs/modules/voorraad-overzichten.md),
  [`recupel-aangifte`](docs/modules/recupel-aangifte.md) and
  [`klantorders/{lijst}`](docs/modules/klantorder-overzicht.md).
  These routes use the existing mapping; no additional handler number is needed. An unknown report is a
  400, any method other than GET is a 405. Added to the actual
  `openedge.properties` at `C:\OpenEdge\MarcOepas\conf` (outside this
  workspace) and the PASOE instance has been restarted to pick it up.
- Several other feature branches added `handler16`..`handler25` directly
  to the live `openedge.properties` (LED reference-data endpoints, pakbon)
  ahead of this README being updated for them - not documented here, see
  the live file at `C:\OpenEdge\MarcOepas\conf` for the current full list.
  `handler26=Luna.Web.PricingHandler: /pricing` —
  maps `POST /web/pricing/bereken` and `POST /web/pricing/formulier` to the pricing-engine WebHandler (see
  "Pricing engine (Iteratie A, K1-K5)" section below). Added to the actual
  `openedge.properties` at `C:\OpenEdge\MarcOepas\conf` (outside this
  workspace) and the PASOE instance has been restarted to pick it up.
  `handler27=Luna.Web.BtwHandler: /btw` — maps `POST /web/btw/bereken` to
  the BTW/VAT calculation engine WebHandler (see "BTW/VAT engine
  (Iteratie B)" section below). Also added to that same live
  `openedge.properties` and the PASOE instance restarted to pick it up.
- `handler28=Luna.Web.LedRALHandler: /led-ral`,
  `handler29=Luna.Web.LedNCSHandler: /led-ncs`,
  `handler30=Luna.Web.LedKleurafwerkingHandler: /led-kleurafwerking` — 3
  new coating-module reference-data handlers (see
  `docs/backend/coating-reference-data.md`). **Not yet added to the live
  `openedge.properties`, not yet compiled, PASOE not yet restarted** — the
  session that wrote this code ran in a sandbox that denied every command
  needed to do so (spawning `_progres.exe`/`tcman.bat`, creating new
  directories, editing files outside this git workspace). See "Known gap"
  in `docs/backend/coating-reference-data.md` for the exact remaining
  steps before this can be considered done per `AGENTS.md`.
- `handler31=Luna.Web.NPPBoxOverzichtHandler: /npp/boxoverzicht` — maps
  `GET /web/npp/boxoverzicht?scan=<rawScanValue>` to the NPP
  "Boxoverzicht" scan-lookup WebHandler (1:1 port of the read-side logic
  in `\<legacy share>\LunaV12\NPP\NPPBoxView.w` — see
  `Luna.BusinessLogic.NPPBoxOverzichtBE`). Given a raw scanned box label
  (e.g. `B12345-1` or `12345-1`), returns the bon header
  (bonnr/groepnr/klant), a status remark (opmerking), and the aggregated
  article list (bonlijn.gereserv summed per artnr, same
  subtotaal/kolomtitel/infolijn/montage/gereserv/swEffectief filter as
  the legacy `vul-temptable` procedure via index `bonlijn-x11`) for that
  bon/groep. An empty box (bon exists, zero matching bonlijn rows) is not
  an error - it returns 200 with `"empty": true, "articles": []`. Errors:
  400 `Ontbrekende parameter 'scan'` (missing/blank param, handler-level),
  400 `Onbekend boxlabel` (malformed scan value, BE-level), 404
  `Bon niet gevonden` (parsed bonnr doesn't exist, BE-level). **Not yet
  added to the live `openedge.properties`, PASOE not yet restarted** —
  this session's sandbox denied writing to
  `C:\OpenEdge\MarcOepas\conf\openedge.properties` (outside this git
  workspace), same known limitation documented above for
  handler28-30. Add `handler31=Luna.Web.NPPBoxOverzichtHandler:
  /npp/boxoverzicht` to that file and restart PASOE (`tcman.bat stop` /
  `start`) before this endpoint is reachable.
- `handler32=Luna.Web.NPPArtikelScanHandler: /npp/artikelscan` — maps
  `GET /web/npp/artikelscan?scan=<rawScanValue>&expectedArtnr=<optional>`
  to the NPP "Artikelscan" lookup WebHandler (1:1 port of the read-side
  logic in `\<legacy share>\LunaV12\CheckBarcode.p` — see
  `Luna.BusinessLogic.NPPArtikelScanBE`). Resolves a scanned value to a
  single article: direct `artikel.artnr` match, else the
  "`<nummer>-<milliAantal>`" dash form (splits on the FIRST dash only,
  left side `INTEGER` looked up against `artikel.nummer`
  (`artikel-x09`), right side `DECIMAL` divided by 1000 for `aantal` -
  the only path that adds an `aantal` key to `article`), else a
  deduplicated `artikel.barcode` (`artikel-x04`) / `art-subcodes.barcode`
  (`art-subcodes-x1`) candidate search. Zero candidates -> 200
  `"status": "not_found"`; exactly one -> 200 `"status": "resolved"`;
  2+ -> 200 `"status": "multiple"` with a `candidates` array (not an
  error in either case). An optional `expectedArtnr` query param adds a
  top-level `"match"` boolean (resolved article's artnr equals
  `expectedArtnr`; always `false` when not resolved) - not used by this
  tile's own frontend yet, but part of the contract for future callers.
  Errors: 400 `Ontbrekende parameter 'scan'` (missing/blank param,
  handler-level), 400 `Onbekend barcode-formaat` (scan contains a dash
  but either side fails to parse as INTEGER/DECIMAL, BE-level -
  validation the legacy `CheckBarcode.p` itself lacks, added
  deliberately per the API contract). **Divergence from the original
  design draft, documented in `NPPArtikelScanBE.cls`'s class header**:
  when the dash form parses but no `artikel.nummer` matches, the
  barcode/subcode fallback search in the true legacy code
  (`CheckBarcode.p`) runs against the left-of-dash numeric string (the
  working scan variable there gets overwritten before the fallback
  loops), NOT the whole original raw scan as the draft assumed - this BE
  replicates the verified legacy behaviour. `handler32` line has been
  added to the live `openedge.properties` at `C:\OpenEdge\MarcOepas\conf`
  by this session; PASOE restart + live-endpoint smoke test are done by
  the orchestrating session/backend-tester per the pipeline, not by this
  backend-coder session.
- Also note: a full from-scratch `scripts/compile.ps1` run in this
  worktree produced r-code for every `.cls` file it walked **except**
  `Luna.BusinessLogic.LakproductieBE` and
  `Luna.BusinessLogic.LakproductieCacheService` (both pre-existing,
  untouched by this change) - every other file, including the two new
  ones added here (`NPPBoxOverzichtBE`/`NPPBoxOverzichtHandler`),
  compiled cleanly. Not investigated further here since it's outside
  this feature's scope and those two files weren't touched - flagging
  for whoever next touches Lakproductie or does a full clean-build
  verification.

- `handler35=Luna.Web.InventarisHandler: /inventaris` — maps
  `/web/inventaris` for inventory counts, comparison, lists and stock correction.
  After merge, add this line under `[MarcTest.ROOT.WEB]` in
  `openedge.properties`, preserving CRLF. Writes remain off by default.
- `handlerN=Luna.Web.HerstelHandler: /herstel` — maps `/web/herstel`.
  In `[MarcTest.ROOT.WEB]`, replace `N` with the next free handler number and
  preserve CRLF. The existing `/bon` mapping serves the nested bon routes.

Restart the instance after changing `openedge.properties`:
```powershell
$env:DLC = "C:\Progress\OpenEdge"
& "C:\OpenEdge\MarcOepas\bin\tcman.bat" stop
& "C:\OpenEdge\MarcOepas\bin\tcman.bat" start
```

**Currently running (checked 2026-10-15):** `MarcTest` runs on the developer
machine itself, as a `java.exe` process (JDK 17, OpenEdge 12.8.0,
`-Dpsc.as.alias=MarcTest`) listening on 8080/8443; `GET /web/test` answers
`databaseConnected: true`.

## PASOE CI on LH-BART
The `pasoe-windows` runner on LH-BART compiles every PR and push to `main`
or `development`. On pushes to those branches, CI also deploys the compiled
backend to the `build` directory on the MarcTest PROPATH, restarts
`C:\OpenEdge\MarcOepas`, and checks that `http://localhost:8080/web/test`
reports `databaseConnected: true`. The old MarcDev instance is not used.

The runner service account needs access to the instance and write access to
the Luna backend's generated `build` directory. MarcTest's local
`openedge.properties` must have an absolute `build` entry before its
sibling `src` on PROPATH, and its `agentStartupParam` must explicitly select
`-db LunaNew -S 4500` (among the other connection options). CI refuses
unverified database settings and never starts or changes the database broker.

### Serve a PR branch on demand

Once the dispatch is on `main`, use **Actions → CI → Run workflow**, leaving
the workflow branch on `main` and setting the `branch` input to the repository
branch to test. Select comma-separated paths relative to that branch's `bruno/`.
For PRs #43 and #44 respectively:

```sh
gh workflow run ci.yml -R MarcSmets68/luna_backend --ref main \
  -f branch=devin/1796048360-lakorder-opvolging-backend \
  -f requests=Lakproductie/GetOpvolging.bru
gh workflow run ci.yml -R MarcSmets68/luna_backend --ref main \
  -f branch=devin/1796048370-voorraad-aanvulling-live \
  -f requests=Artikel/AanvullingSnapshot.bru,Artikel/AanvullingScopeVerplicht.bru
```

CI runs the selected bodyless GETs on localhost, without executing the
collection's scripts or write requests. It checks the declared status
assertion (200 by default); the `pasoe-get-results` artifact contains statuses
and top-level array counts, not response data. For a GET declaring
`X-Auth-Token`, CI uses the existing `LUNA_CI_AUTH_TOKEN` if available.
Without a token, a structured Luna 401 can satisfy an expected 200 as an
auth/reachability check only. An empty 200 does not pass. Run the full Bruno
contract separately for its JavaScript assertions. The selected branch stays
deployed until another deployment; MarcTest is shared with manual testers.

## Database
PASOE agents connect to the shared `LunaNew` test database (client/server,
`-N TCP`) — the same broker the legacy frontend UI uses to test against.
Host, port and database user are configuration that is **not stored in git**:
they are set in the PASOE instance's `openedge.properties` (`agentStartupParam`)
and in local environment/config on each developer machine - ask the owner for
the values. That broker is owned and operated on the database host; **this
backend only ever connects to it as a client and must never start, stop, or
change any configuration there.** There's nothing to start locally for this —
just confirm the port is reachable:
```powershell
Test-NetConnection -ComputerName <db-host> -Port <db-port>
```

### Local fallback copy (optional, dev-only)
A local copy of the database lives in `Databases/` and can be run as its
own broker on `localhost:3050` for offline development. It is **not** used
by default — `agentStartupParam` above points at the shared database host, so switching to
this fallback also requires pointing `agentStartupParam` back at
`-H localhost -S 3050` and restarting PASOE.
```powershell
$env:DLC = "C:\Progress\OpenEdge"
& "$env:DLC\bin\proserve.bat" "C:\LunaWEB - workspace\Databases\LunaNew" -H localhost -S 3050 -N TCP -minport 20000 -maxport 20050
```
Note: the local copy's `.st` structure file originally pointed at the old
network-share path (`F:\Shares\TestLuna\Databases`, now `T:\`). It has been
repaired with `prostrct repair` to point at the local `Databases/` files —
if you ever refresh this copy from the network share, you'll likely need to
repair it again the same way.

Shut down with:
```powershell
& "$env:DLC\bin\proshut.bat" "C:\LunaWEB - workspace\Databases\LunaNew" -by
```

## Token guard (AuthGuard, `AUTH_ENFORCE`)
`Luna.BusinessLogic.AuthGuard:Check(poRequest)` is called at the top of every
`HandleGet/HandlePost/HandlePut/HandleDelete` of all handlers except
`LoginHandler`, `TestHandler` (public smoke check) and `LogoutHandler`
(`AuthBE:Logout` validates and deletes the token itself).
`NPPStockBewegingHandler` and `NPPKwaliteitscontroleHandler` use the strict
`Check(poRequest, OUTPUT cKode)` overload, which requires a valid token even
when `AUTH_ENFORCE=false`. The guard reads the `X-Auth-Token` header, calls
`AuthBE:ValidateToken` and, controlled by the OS environment variable
`AUTH_ENFORCE` (default `false`, only `true` enables it; read on every call):
- `false`: a missing/invalid token only writes a warning to the PASOE agent
  log (subsystem `AuthGuard`, never the token itself) and the request goes on.
- `true`: 401 `{"error": {"message": "Ongeldige of verlopen sessie", "code": 401}}`.

CORS preflight (`OPTIONS`) is never guarded. The guard result is NOT used for
authorization per niveau (separate follow-up). `GET /web/dev-users` answers
404 unless the OS environment variable `DEV_ENDPOINTS_ENABLED` is `true`.
Bruno: every request sends `X-Auth-Token: {{authToken}}` (run `Auth/Login`
first); each handler group has a `MissingAuthToken401` request that only
passes with `AUTH_ENFORCE=true`.

### PASOE environment variables (`scripts/luna-env.local`)
`AUTH_ENFORCE`, `DEV_ENDPOINTS_ENABLED`, `AUTH_EVERYONE_ADMIN`,
`GEMINI_API_KEY` and `LUNA_READ_ONLY` are OS environment variables that the PASOE agents inherit
from the process that starts the instance. `RestartPasoe.ps1`,
`RestartMarcDev.ps1` and `start-luna-env.ps1` therefore dot-source
`scripts/Load-LunaEnv.ps1`, which reads `scripts/luna-env.local` (one
`NAME=VALUE` per line, gitignored, only allowlisted names accepted, values
never printed). Copy `scripts/luna-env.example` to `scripts/luna-env.local`
and fill it in; a PASOE restart is needed for changes to apply. Starting
PASOE by any other route (e.g. `tcman start` from a plain shell) does NOT
load this file.

Set `LUNA_READ_ONLY=true` in the production PASOE instance's own environment
and leave `AUTH_ENFORCE=true`. Unset, blank, or any value other than trimmed
`true` (case-insensitive) leaves existing behavior unchanged. The guard lets
GET, HEAD, OPTIONS, and POST to `/web/login` or `/web/logout` reach the
handler; other methods receive a JSON 403. This does not make the database
connection read-only: login and logout still maintain authentication tokens.

After deployment, verify the guard with
`scripts/Verify-ReadOnlyGuard.ps1 -BaseUrl http://localhost:8081/web -Credential (Get-Credential)`
(use the actual production PASOE port). Add `-FullMatrix` only in an approved
MarcTest slot to also check PUT, PATCH, DELETE and logout.

## Compiling (CLI workflow — no PDSOE/Eclipse)
```powershell
$env:DLC = "C:\Progress\OpenEdge"
powershell -File "Backend\scripts\compile.ps1"
```
This compiles everything under `src/` into `build/`, matching the package
structure. Run it after every meaningful change, before restarting PASOE.

## Testing the endpoint
- Browser: http://localhost:8080/web/test
- Bruno: open Bruno → "Open Collection" → select `Backend/bruno` → pick the
  `Local` environment → run "Test Endpoint".

Expected response:
```json
{
  "status": "ok",
  "message": "Luna backend test endpoint is up",
  "database": "LunaNew",
  "databaseConnected": true,
  "timestamp": "..."
}
```
`databaseConnected` reflects whether the ABL session serving the request is
connected to LunaNew — a `false` here usually means the DB broker isn't
running or the agent needs a restart to pick up `agentStartupParam`.

## NPP werkvloerreservaties (`/web/npp/reservaties`)

Use the existing prefix mapping `Luna.Web.NPPReservatieHandler: /npp/reservaties`
on MarcTest for both reads and actions. The queue GET accepts
`mode=direct|productie` (and `sikta` while enabled); the detail GET accepts optional `groepnr` and reports
`writesEnabled`. Each detail item has `artnr` for display (the article's nonblank `x-ref`, otherwise
the line's article number) and `scanArtnr` for manual scan entry (the stored `bonlijn.artnr`).
Actions require a valid session even when `AUTH_ENFORCE=false`.

| POST suffix after `/{bonnr}/lijn/{lijnnr}` | JSON body | Result |
| --- | --- | --- |
| `/scan` | `{scan, groepnr}` | read-only preview with signed `aantal` and `doel` |
| `/bevestig` | `{scan, groepnr, aantal, doel}` | `bevestigd` or retry result `al_bevestigd` |

The detail GET can include lines outside the worklists. Both actions return
`409` if an open line is not eligible for a live direct, productie or Sikta
worklist entry. An already completed, matching retry remains idempotent even
after confirmation removes the line from the worklist.

Both actions are disabled by default. Enable `NPP_RESERVATIE_WRITES_ENABLED=true`
only for an approved pilot. An installation missing the existing
`bonlijn.gereserv-bevestigd` field cannot enable writes; no schema changes are
included. See [scope and parity checks](docs/modules/npp-reservaties.md).

## NPP uitvoering (`/web/npp/taken`)

MarcTest's deploy registers `Luna.Web.NPPUitvoeringHandler: /npp/taken` in
`[MarcTest.ROOT.WEB]` when the deployed build contains the handler. It backs up
`openedge.properties` before changing it, and restores the backup if the
deployment rolls back. Deploys of older builds remove only the registration for
the missing 3A handler. Existing handler order is retained, shifting numbers
only when needed. The deploy preserves the file encoding, BOM and line
endings. This is active once the deploy
script is on the workflow's default branch. `/web/npp/planning` and
`/web/npp/productietijd` remain GET-only.

| Method | Path below `/web/npp/taken` | Response |
| --- | --- | --- |
| GET | `/{mode}` | `{items, writesEnabled}` |
| GET | `/{mode}/{bonnr}/{groepnr}/{lijnnr}` | Task detail, including status and components |
| GET | `/etiket/{soort}/{bonnr}/{groepnr}` | Read-only production label / zaagbon / montagebon JSON (`Luna.BusinessLogic.ProductieEtiketBE`) |
| GET | `/etiket/{soort}/{bonnr}/{groepnr}/{lijnnr}` | Same, with explicit `bonlijn.lijnnr` for `spot-ce`, `sikta`, `spot-box` (optional `?spotType=SIKTA|FUR|PENTAN`, `?aantal=N`) |
| POST | `/{mode}/{bonnr}/{groepnr}/{lijnnr}/{actie}` | Updated task detail |

`soort` is one of `led`, `ce`, `spot-ce`, `qc`, `sikta`, `box`, `spot-box`, `tekening`, `preproductie`, `zaagbon` or `montagebon`. All label/document endpoints are strictly read-only (`NO-LOCK` only): unlike V12 `LstMontage.p`, `montagebon` never recalculates or overwrites `bon_led.opm` serials and never writes stock/reservation snapshots back to `bon_led`; existing stored serials are displayed as-is with `serienummersAlleenLezen: true`.

`mode` is `zagen`, `assemblage`, `sikta`, `fur` or `verpakking`;
`actie` is `start`, `pauze`, `stop` or `afwerken`. Pass `{}` as the
action body, or `{"locatie":"A1"}` for an optional internal location at finish
of packaging or Sikta/FUR. Actions require an authenticated session and
`NPP_UITVOERING_WRITES_ENABLED=true` (default off; setting needs a PASOE
restart). See [pilot limits and transaction details](docs/modules/npp-uitvoering.md).

## Lakproduktie-cache
`GET /web/lakproduktie` (`Luna.Web.LakproductieHandler`) used to recompute
the full overview live on every request via
`Luna.BusinessLogic.LakproductieBE:GetOpenLakproductieItems()`, which takes
up to ~1 minute. It's now served from an on-disk cache
(`Luna.BusinessLogic.LakproductieCacheService`), refreshed every 5 minutes
by a standalone scheduled job — so a normal page load reads a small JSON
file instead of waiting on the live query.

- **Cache file**: `Backend/cache/lakproductie-cache.json` (gitignored —
  generated at runtime, not source of truth). One shared file for every
  user; `GET /web/lakproduktie` returns the same data for everyone today
  (no user-specific filtering server-side), so a single cache is enough.
- **Refresh mechanism**: `Backend/scripts/RefreshLakproductieCache.p` is a
  standalone ABL batch client (run via `_progres -b`, same pattern as
  `compile.ps1`) that calls
  `LakproductieCacheService:RefreshCache()`, which recomputes the overview
  live and writes it to the cache file **atomically** (first to a `.tmp`
  file, then `OS-RENAME`d over the real cache file), so
  `GET /web/lakproduktie` never observes a half-written file.
  `Backend/scripts/RefreshLakproductieCache.ps1` wraps that: it sets
  `PROPATH`/`DLC` and connects to the same `LunaNew` database the PASOE
  agents use (see "PASOE instance" above), same way any other client
  would — it never touches PASOE itself. This runs as its own ABL session,
  independent of the PASOE web agents, so a refresh never competes with or
  slows down normal request handling.
- **Scheduling**: `Backend/scripts/Luna-RefreshLakproductieCache-task.xml`
  is a Windows Scheduled Task definition (same style as
  `Luna-StartDbAndPasoe-task.xml`) that runs
  `RefreshLakproductieCache.ps1` every 5 minutes. Import it on the machine
  that runs PASOE:
  ```powershell
  schtasks /create /xml "C:\LunaWEB - Workspace\luna_backend\scripts\Luna-RefreshLakproductieCache-task.xml" /tn "Luna-RefreshLakproductieCache"
  ```
  (or import via the Task Scheduler UI: Action → Import Task...). This is
  a machine-level change, not something a repo checkout does for you.
- **Cold start / self-healing**: if the cache file doesn't exist yet (a
  fresh deploy, before the first scheduled run), `LakproductieHandler`
  still works — `LakproductieCacheService:GetItems()` falls back to a live
  recompute (paying the ~1 minute cost once) and writes the result to the
  cache file itself, so every request after that is fast again until the
  next scheduled refresh. The same fallback applies if the cache file is
  ever unreadable/corrupt.
- **Failure handling**: if a scheduled refresh fails (e.g. the DB is
  briefly unreachable), the error is appended to
  `Backend/cache/lakproductie-cache-refresh.log` and the existing cache
  file is left untouched — requests keep serving the last good snapshot
  rather than failing. There's no active alerting on this log in this
  scope; check it manually if data looks stale for longer than expected.
- **Staleness**: data can be up to ~5 minutes old (longer only if a
  scheduled refresh fails) — an accepted tradeoff for this feature, not a
  bug.

## Omzetanalyse dealers cache
`GET /web/rapportage/omzetanalyse-dealers` recomputes the full analysis
live on every request (~20s for the five-year DNOM dealer scan). The
dashboard page always fires one canned request — `soort=DNOM,
perDealer=true, leegRijen=false, inclusiefZonderOmzet=true`, no dates or
klnr — which `RapportageHandler` now serves from an on-disk cache
(`Luna.BusinessLogic.OmzetanalyseDealersCacheService`), modelled on the
Lakproduktie cache above. Every other parameter combination still
computes live.

- **Cache file**: `cache/omzetanalyse-dealers-dnom.json` under the backend
  root (gitignored — generated at runtime). The location is resolved from
  the class's own `.r`/`.cls` on PROPATH, so it follows wherever the
  checkout lives.
- **Refresh**: `scripts/RefreshOmzetanalyseDealersCache.ps1` wraps
  `scripts/RefreshOmzetanalyseDealersCache.p` (standalone `_progres -b`
  batch client against the same `LunaNew` db), meant to run every 5
  minutes as `Luna-RefreshOmzetanalyseDealersCache-task.xml` — same
  mechanism as the Lakproduktie cache. Writes are atomic (`.tmp` +
  rename); a failed refresh is logged to
  `cache/omzetanalyse-dealers-refresh.log` and leaves the previous
  snapshot in place.
- **Freshness guard**: unlike the Lakproduktie cache, a cache file older
  than ~6 minutes is recomputed on read — so the report stays fresh even
  when the scheduled task isn't registered, at the cost of one slow
  request. `generatedAt` in the response reflects the snapshot time, not
  the request time.

## Vervaldagbalans (`GET /web/rapportage/vervaldagbalans`)
Lees-only implementatie van Week 52 actie 52-3 (equivalent aan LunaV12 `Lijst/LstOpen.w`), ondersteund door `Luna.Web.RapportageHandler` en `Luna.BusinessLogic.VervaldagbalansBE`.

- **Query params**:
  - `modus`: `openstaand-vervallen` (default), `vervallen`, `vervallen-op-datum`, `30-60`, `60-90`, `90-plus`
  - `vervalDatum`: `YYYY-MM-DD` (verplicht bij `modus=vervallen-op-datum`)
  - `alleenVoorschot`: `true` / `false` (default `false`; filtert `factuur.swFactuur = TRUE`)
  - `klnr`: optioneel klantnummer (positief geheel getal; gebruikt `betaal-x2`)
- **Exactheid**: berekent altijd live `NO-LOCK` uit `betaal` (`swBetaald = FALSE`), `factuur` en `klant`, zonder cache of rijlimiet. Creditnota's (`betaal.type = FALSE`) krijgen teken `-1` conform V12 en DB-12. Bij bronaanomalieën (ontbrekende factuur, vervaldatum, bedrag/saldo of gemengde valuta's) retourneert de respons `exactTotaal: false` met blokkerende meldingen in `waarschuwingen`.

## Voorraadoverzichten (Week 52, 52-4)

| Method | Path | Optionele filters |
| --- | --- | --- |
| GET | `/web/rapportage/reservaties` | `artnr`, `groep`, `klnr`, `bonnr` |
| GET | `/web/rapportage/inventarisverschillen` | `artnr`, `groep`, `minPercAantal`, `minPercWaarde`, `alleenVerschillen` |

Beide routes vereisen `X-Auth-Token` en lezen uitsluitend `NO-LOCK`. Zie [Voorraadoverzichten](docs/modules/voorraad-overzichten.md) voor selectie, uitvoer en V12-vergelijking.

## Kantoorplanning (Week 3)

| Method | Path | Optionele filters |
| --- | --- | --- |
| GET | `/web/rapportage/kantoorplanning` | `datumVan`, `datumTot` (`YYYY-MM-DD`) |

Vereist `X-Auth-Token`, leest uitsluitend `NO-LOCK` en groepeert de V12-kantoorplanningsbronnen (`klantorders`, `inkoop`, `productie`, `leveringen`, `plaatsingen`) met behoud van afzonderlijke datumsoorten en niet-blokkerende labels. Zie [Kantoorplanning](docs/modules/kantoorplanning.md).

## Gebruikerslijst (Week 4, actie 4-4 lezen)

`GET /web/gebruiker` vereist een geldig `X-Auth-Token`. Het endpoint
retourneert `{"items":[...]}` met alle gebruikers (inclusief passieve),
gesorteerd op `kode`. Per gebruiker: `kode`, `naam`, `niveau`,
`swControle`, `swProductie`, `swPlanning` en `passief`. Er worden geen
wachtwoorden gelezen of teruggestuurd en er zijn geen databasewrites.
Zie de [modulebeschrijving](docs/modules/gebruikerslijst.md) en het
[Bruno-contract](bruno/Gebruiker/Get.bru).

## Artikel CRUD (`/web/artikel`)
Full CRUD over a curated core subset of the `artikel` table (~120 fields in
total; only identification, description, pricing, stock, supplier and
classification fields are exposed for now). See
`Luna.BusinessLogic.ArtikelBE` for the JSON-key-to-column field map.

| Method | Path                    | Purpose                              |
|--------|-------------------------|---------------------------------------|
| GET    | `/web/artikel`          | List, paged. Query params: `artnr` (prefix), `omschrijving` (substring on NL/FR), `groep` (exact), `onderMinimum` (`intern`/`extern`/`beide`, see below), `externInBewerking` (`true`/`false`), `page` (default 1), `pageSize` (default 25, max 200) |
| GET    | `/web/artikel/{artnr}`  | Get one. 404 if not found. |
| POST   | `/web/artikel`          | Create. Body must include `artnr`. 409 if it already exists. |
| PUT    | `/web/artikel/{artnr}`  | Update. Partial - only fields present in the body are changed. 404 if not found. |
| DELETE | `/web/artikel/{artnr}`  | Delete. 404 if not found. |
| GET    | `/web/artikel/{artnr}/beschikbaarheid` | Read-only bouwbaarheid uit vrije voorraad van directe voorraadcomponenten, met beperkende BOM-regels en afkapping op drie decimalen. Samengestelde artikelen slaan vaste regels met positieve voorraad over. De Sikta Spot-tak sluit componentcodes in de tabel `led_montage` uit, zet `siktaUitzonderingToegepast: true` en behoudt V12's 999999 zonder bruikbare regels. Een bestaande artikelcode buiten beide takken geeft 200 met `isSamengesteld: false`, `bouwbareEenheden: null` en lege `componenten`; een onbekende artikelcode geeft 404. |
| GET    | `/web/artikel/{artnr}/artlog` | Fase 1/FR-5: paged/filtered `artlog` movement history, see `Luna.BusinessLogic.ArtlogBE`. Query params: `page`, `pageSize`, `datumVan`, `datumTot` (`YYYY-MM-DD`), `beweging` (raw code, unmapped - see BR-3 note below). 404 if `artnr` doesn't exist; an empty `items` array if it has no `artlog` rows. |
| GET    | `/web/artikel?mode=etiket&artnr={artnr}` | Read-only article/barcode and price label data; see [etiketten](docs/modules/etiketten.md). |

Bouwbaarheid also accepts `?mode=beschikbaarheid&artnr={artnr}`. Both forms
require a valid `X-Auth-Token` and return 401 for an expired token without
deleting the session row.

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.
Write requests return 409 immediately if another session holds a required
record lock. This is distinct from 404 for a missing record. See
[transaction and lock rules](docs/coexistentie.md#4-transacties-en-locks).

### Replenishment pilot snapshot

`GET /web/artikel/aanvulling/snapshot?groep=…&levnr=…` reads active, unblocked
stock articles for one exact group and one supplier. Both parameters are
required; invalid or missing scope returns 400. The pilot scope is group
`NOMA` (Nomaled) and supplier Roevens (`levnr=272`). The response contains
`items`, `peildatum` (ISO timestamp at the start of the read), and `afgekapt`
(true when there are more than 5,000 matches). A truncated snapshot does not
represent a complete ranking. External quantities are separate from internal
quantities. No confirmed source exists for a deliberately set zero minimum,
open purchasing quantity, or a promised delivery date:
`minimumBewustIngesteld`, `openInkoop`, and `bevestigdeLeverdatum` are null.

### Fase 1 voorraad-verrijking (`docs/architecture/voorraad-fase1-ontwerp.md`)
Every list/detail row now also carries: `voorraadExtern` (`x-aantal`),
`gereserveerd`, `gereserveerdExtern` (`x-gereserveerd`), `beschikbaar`
(`aantal - gereserveerd`), `beschikbaarExtern` (`x-aantal - x-gereserveerd`),
`onderMinimumIntern`/`onderMinimumExtern` (computed booleans, always `false`
when `stock = false`), `magazijn`, `voorraadMinExtern`/`voorraadMaxExtern`
(`x-minv`/`x-maxv`), `swExtern`, `swExProductie` and `isSamengesteld`
(`EXISTS(FIRST artlijn WHERE artlijn.artnr = artikel.artnr)`, not
`artikel.swMaster` - see design doc OD-3).

`onderMinimum` (`intern`/`extern`/`beide`) and `externInBewerking` are
evaluated per-row on top of the existing `artnr`/`groep`/`omschrijving`
filters and are **not** index-backed - `onderMinimum`/`externInBewerking`
used alone (no `artnr`/`groep` narrowing) can scan a large portion of the
1.8M-row `artikel` table and take significantly longer than the normal
prefix-filtered list call. This is an accepted, documented trade-off (see
design doc §1.2.1), not a bug - always combine these filters with `artnr`/
`groep` in normal use.

`beweging` on `/artlog` is returned raw/unmapped (BR-3) - the exact code
list is not yet confirmed with Marc (see design doc §1.5/OV-1), do not
build translation logic against it without checking back.

**No exact `totalCount`:** `artikel` holds ~1.8M rows in this environment, so
computing an exact total on every list call would require a full table scan
and blow past PASOE's `requestWaitTimeout` (15s). The list response instead
returns `hasMore` (whether another page exists) and stops scanning as soon as
it has gathered one page + 1 row. `artnr`/`groep` filters use existing
indexes and narrow the scan quickly; an `omschrijving`-only filter still
scans every candidate row, so combine it with `groep`/`artnr` where possible.

PASOE can reject article numbers containing `%` in the URL path before
the request reaches the handler. To access these articles, put the article
number in the query string, encoding it once (for example,
`ZTEST-CRUD%002` becomes `ZTEST-CRUD%25002`):

| Method | Query form | Equivalent path operation |
|--------|------------|---------------------------|
| GET | `/web/artikel?mode=detail&artnr=ZTEST-CRUD%25002` | Exact article lookup |
| GET | `/web/artikel?mode=beschikbaarheid&artnr=ZTEST-CRUD%25002` | Composite availability |
| GET | `/web/artikel?mode=artlog&artnr=ZTEST-CRUD%25002` | Movement history (same pagination and filters) |
| PUT | `/web/artikel?artnr=ZTEST-CRUD%25002` | Update |
| DELETE | `/web/artikel?artnr=ZTEST-CRUD%25002` | Delete |

GET without `mode` remains a paged list; `artnr` is a prefix filter in
that form. A nonempty `mode` requires `artnr` and must be one of the three
values above; otherwise the endpoint returns 400. Existing path forms
remain unchanged.

## Project en plaatsing (deel 4)

Projecten: `GET /web/project[/{projectnr}]`. Plaatsingsdossiers en
contactnotities: `GET /web/plaatsing/{planr}/dossier`; de bestaande
plaatsingslijst en -detail blijven beschikbaar. Voor beide: `GET .../config`,
`POST` op de collectie en versiegebonden `PUT` op het dossier. Writes staan
standaard uit (`PROJECT_PLAATSING_WRITES_ENABLED=false`).

MarcTest registreert `Luna.Web.ProjectPlaatsingHandler: /project`; de bestaande
`Luna.Web.PlaatsingHandler: /plaatsing` blijft staan. Voor de optionele
MarcTest-aliassen `/web/projecten` en `/web/plaatsingen` gebruikt de eigenaar
`scripts/Set-MarcTestProjectPlaatsingMapping.ps1` (standaard alleen-lezen;
`-Apply` schrijft eerst een back-up). Zie
[deel 4: velden, gedrag en uitstel](docs/modules/project-plaatsing.md) en
[de testpilot](scripts/pilots/README.md#4-1-en-4-5-project-en-plaatsing).

## Inventaris en voorraadcorrectie (deel 5)

MarcTest gebruikt de hierboven beschreven mapping
`handler35=Luna.Web.InventarisHandler: /inventaris`.
Alle routes vereisen een geldige sessie. Writes staan standaard uit
(`INVENTARIS_WRITES_ENABLED=false`).

| Route onder `/web/inventaris` | Doel |
| --- | --- |
| GET `/config` | Vlag en rechten |
| GET `/artikel?artnr=...` of `/artikel?scan=...` | Exact artikel, voorraadbuckets en versie |
| GET `/vergelijking` | Tellers, verschil boek minus telling; filters `groep`, `prefix`, `aantalPerc`, `waardePerc`, `after` |
| GET `/lijst` | Live stock- of winkellijst; filters `mode` (stock of winkel), `groep`, `prefix`, `after` |
| GET `/stocklijst` | Ongepagineerde CSV-bron: `items` met `artnr`, `omschrijving`, `groep`, `magazijn`, `lijstAantal` (totale voorraad > 0), `telstock` (berekende voorraad op de stocklocatie), `pickingkode`, `pickingkleur`, `extern` en `winkel` |
| POST `/telpreview` | Alleen-lezen preview van hand- en scanregels |
| POST `/tellen` | Voeg een bevestigde telling toe |
| POST `/hertellen` | Vervang staging voor een bevestigd artikel |
| POST `/verwerken` | Zet vrije voorraad vanuit staging en schrijf een I-beweging bij verschil |
| POST `/correctie` | Corrigeer vrije voorraad en schrijf een S-beweging |

Zie [deel 5](docs/modules/inventaris.md) en de
[read-only preflight](scripts/pilots/README.md#5-inventaris-en-voorraadcorrectie).

## Herstel (deel 6)

Alle routes vereisen een sessie. `HERSTEL_WRITES_ENABLED` staat standaard uit
(HTTP 403, `error.code = "403"`). Kassa valt buiten dit deel.

| Methode en pad onder `/web/herstel` | Doel |
| --- | --- |
| GET `/config` | Schrijfvlag en capabilities |
| GET `/statussen` | Stamstatussen op volgnummer |
| GET `/bonnen` | Herstellingsbonnen; filters `stempel`, `locatie`, `technieker`, `artnr`, `klnr`, `q`, `limit`, `offset`. Standaard alle behalve HERSTELD; `stempel=ALLES` bevat ook HERSTELD. |
| GET `/rapporten` | Losse rapporten; filters `stempel`, `klnr`, `artnr`, `vanDatum`, `totDatum` (ISO-datums), `q`, `limit`, `offset` |
| GET `/rapporten/{rapnr}` of `/rapporten/{rapnr}/preview` | Rapport en alleen-lezen afdrukgegevens |
| POST `/rapporten`, PUT of DELETE `/rapporten/{rapnr}` | Intake, aanpassing of verwijdering |
| POST `/rapporten/{rapnr}/vrijgeven\|annuleren\|sluiten\|heropenen` | Expliciete overgang; sluiten accepteert `datumAfsluiting` en `afsluitOpm` |

Lijsten retourneren `{items, limit, offset, hasMore}`. Onder
`/web/bon/{bonnr}/herstel` accepteert PUT `/planning` de velden `herstelDatum`
en `herstelLocatieDatum` (ISO-datum of null). GET en POST `/afkeur` lezen of
maken een leveranciersafkeurrapport; POST accepteert `aantal`, `probleem`,
`actieOpm` en `lijnnr`, met leverancier uit de bon. Een bestaand
`bon_herstel.rapnr` verwijst uitsluitend naar `afkeur`, nooit naar `herstel`.
Afkeur registreert het dossier, maar verzendt niets en boekt geen voorraad.

Voorraad wordt nooit door preview of heropening geboekt. Vrijgave boekt alleen
bij de twee voorraadsvlaggen; annulering compenseert alleen een aantoonbare
niet-gecompenseerde HER-vrijgave. De statusdatum en afkeurkoppeling zijn niet direct
schrijfbaar via generieke bonherstel-update. Reserveerstatus is geen bewijs
van fysieke werkstart, afhaling, toestemming of facturatie. Deze defaults,
schrijfrechten, voorraadmoment en formele bewijzen blijven onder voorbehoud
van Marc's akkoord vóór schrijfuitrol. Zie de
[read-only preflight](scripts/pilots/README.md#6-herstel).

## Documenten afdrukken (deel 7)

MarcTest onder `[MarcTest.ROOT.WEB]`: `handler38=Luna.Web.DocumentenHandler: /documenten`.
Controleer op LH-BART eerst welk nummer vrij is (36 en 37 zijn bezet).
Alle routes vereisen `X-Auth-Token`. Voorbeeld, PDF, herdruk, rappel en werklijst blijven lees-only.

| Pad onder `/web/documenten` | Respons |
| --- | --- |
| GET `/config` | `{writesEnabled, pakbonWritesEnabled, factuurWritesEnabled, afkeurWritesEnabled, aanmaningWritesEnabled}`; elk standaard false. Optioneel `afkeurNummer` controleert ook het rapportpermit in pilotmodus. |
| `/werklijst` | `{items, hasMore}` met alleen stempel O; `soort`, `naNummer`, `naVersie`, `limit` (1–100, standaard 50) |
| `/{soort}/{nummer}/preview` | Documentmodel voor scherm |
| `/{soort}/{nummer}/pdf` en `/{soort}/{nummer}/herdruk` | `{mediaType, bestandsnaam, base64}` met dezelfde PDF-bytes bij identieke gegevens en opties |
| POST `/orderbevestiging/{bonnr}/definitief` | Geen body; `{bonnr, stempel}`. Alleen vanuit O; 409 bij conflict of tweede aanroep, 403 zonder `DOCUMENTEN_WRITES_ENABLED=TRUE`. |
| POST `/verzendnota/{paknr}/definitief` | Geen body; `{paknr, stempel, validatie, afgedrukt, compleet, printBijlage}`. Alleen vanuit O; 409 bij conflict of tweede aanroep, 403 zonder `PAKBON_DEFINITIEF_WRITES_ENABLED=TRUE`. |
| POST `/factuur/{facnr}/definitief` | Geen body; `{facnr, stempel, proforma:false}`. Alleen vanuit O; 409 bij conflict of tweede aanroep, 403 zonder `FACTUUR_DEFINITIEF_WRITES_ENABLED=TRUE`. |
| GET `/bellijst` | `{items, hasMore}`; `fase` (1–7), `alles`, cursor `naNummer` + `naProforma`, `limit` (1–100). |
| GET `/afhaallijst` | `{items, hasMore}`; `fase` (1–3), `plaatsing` (fase 1–2), cursor `naNummer`, `limit` (1–100). |
| GET `/aanmaning/{klnr}/registratie` | Voorbereiding met `facnr` en `niveau` (1–2); bevat `selectie` voor de POST. |
| POST `/aanmaning/{klnr}/registreren` | `{facnr, niveau, selectie, dispatchBevestigd:true}` → `{klnr, niveau, bijgewerkt}`. 403 zolang uitgeschakeld, 409 bij gewijzigde of verwerkte selectie. |
| GET `/afkeurrapport/rappel` | `{items, hasMore}` met stempel V zonder afsluitdatum; `dagen` (0–999, standaard 14), `naNummer`, `limit` (1–100, standaard 50). |
| POST `/afkeurrapport/{rapnr}/boeken` | Geen body; `{rapnr, stempel:"V", stockGeboekt}`. 409 bij conflict of tweede aanroep, 403 wanneer `AFKEUR_BOEKEN_WRITES_ENABLED` uit staat of het pilotpermit ontbreekt. |

Voor offertes is `versie` verplicht. Optionele layoutparameters:
`merk=lichthuis|nomaled`, `taal=nl|fr|en|de`, `prijs=met|zonder`,
`prijsBasis=netto|inclusief-btw`. Voor het afkeurrapport markeert
`rappelDagen` de preview, PDF of herdruk als rappel en past het hetzelfde selectiecriterium toe. Zie [deel 7](docs/modules/documenten.md)
voor sleutels, defaults en ontbrekende V12-layouts en [Bruno](bruno/Documenten)
voor voorbeelden. Stel in Bruno per type `<soort>Nummer` en voor offertes
`offerteVersie` in op de gekozen testdocumenten. Gebruik geen productie-DB.

## Leveranciersprijslijst (deel 5-7)

MarcTest-mapping onder `[MarcTest.ROOT.WEB]` (laat `handler36` voor `/herstel` staan):
`handler37=Luna.Web.LeveranciersprijslijstHandler: /leveranciersprijslijst`.
Alle routes vereisen een geldige sessie. Bevestigen vereist niveau 1 of 2 en
`LEVERANCIERSPRIJSLIJST_WRITES_ENABLED=true`; standaard staat schrijven uit.

| Route onder `/web/leveranciersprijslijst` | Doel |
| --- | --- |
| GET `/config` | Vlag en bevestigingsrecht |
| GET `/voorzetsels` | Leverancier/prefix, optioneel `levnr`, `q` en `after` |
| POST `/preview` | Alleen-lezen diff; JSON `levnr`, `voorzetsel`, `csv` en optioneel `regels` (bronnummers) |
| POST `/commit` | Bevestig exact dezelfde invoer en selectie met de bijbehorende `previewToken` |

Preview ondersteunt het V12-sjabloon zonder koprij, waarbij ontbrekende
puntkommakolommen aan het einde leeg blijven (3–11 kolommen). Limiet:
35.000 bronregels en 2 MB gedecodeerde CSV-inhoud per preview.
Lege aankoopprijs wordt bij een ingevulde verkoopprijs afgeleid met de
prefixkorting; ingevoerde nul blijft nul. Barcodes in Excel-notatie met
`E+` worden geweigerd.
Bestanden met fouten zijn niet bevestigbaar; kies maximaal 50 geldige regels
per atomaire bevestiging. De selectie zelf krijgt een nieuwe preview.
Bij 409: opnieuw controleren. Na een timeout: controleer de uitkomst vóór
een nieuw verzoek. Draai nooit gelijktijdig een V12-import of automatische
bestelling; de bestaande V12-markering en niet-unieke nummerindex bieden
geen sluitende uitsluiting tegen alle V12-schrijvers.
Zie [Bruno](bruno/Leveranciersprijslijst) voor voorbeelden.

## Klant CRUD (`/web/klant`)
Full CRUD over a curated core subset of the `klant` (customer) table (~50
fields in total; only identification, contact, address, financial and
status fields are exposed for now). See `Luna.BusinessLogic.KlantBE` for the
JSON-key-to-column field map.

Invoice responses include `recupelBedrag`, the stored `factuur.recupel-bedrag`
amount. It is read-only: POST and PUT do not accept it as an input field.

| Method | Path                | Purpose                              |
|--------|---------------------|---------------------------------------|
| GET    | `/web/klant`        | List, paged. Query params: `naam` (space-separated words, case-insensitive - every word must occur somewhere across naam+naam1, in any order, e.g. "Smets Marc" matches naam "Smets"/naam1 "Marc"), `page` (default 1), `pageSize` (default 25, max 200) |
| GET    | `/web/klant/{klnr}` | Get one. 400 if `klnr` is non-numeric. 404 if not found. |
| POST   | `/web/klant`        | Create. Body must include `klnr` (positive integer). 409 if it already exists. |
| PUT    | `/web/klant/{klnr}` | Update. Partial - only fields present in the body are changed. 400 if `klnr` is non-numeric, 404 if not found. |
| DELETE | `/web/klant/{klnr}` | Delete. 400 if `klnr` is non-numeric. 404 if not found. |

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.

Same pagination approach as `/web/artikel`: no exact `totalCount`, the list
response returns `hasMore` and stops scanning as soon as it has gathered one
page + 1 row. There is no index on `naam`/`naam1`, so a `naam` filter scans
every klant row (same tradeoff as the `naam` filter on `/web/factuur`).

**Fixed regression:** the single-get/update/delete `{klnr}` path-segment
validation used the `INTEGER(...) NO-ERROR` + `EQ ?` pattern, which on this
OpenEdge version doesn't detect a failed conversion - `INTEGER()` failing
leaves the target variable at its default (`0`), not the unknown value (`?`).
`GET/PUT/DELETE /web/klant/abc` therefore fell through to "not found" and
returned `404` instead of the documented `400`. Fixed by also checking
`ERROR-STATUS:ERROR` right after the `INTEGER()` call, matching the pattern
already used correctly elsewhere in this file (e.g. `/web/bon`) - confirmed
live, `GET /web/klant/abc` now correctly returns `400` ("Invalid klnr abc").

## Leverancier CRUD (`/web/leverancier`)
Full CRUD over a curated core subset of the `lever` (supplier) table (only
identification, contact, address, financial and status fields are exposed
for now). See `Luna.BusinessLogic.LeverancierBE` for the JSON-key-to-column
field map.

| Method | Path                     | Purpose                              |
|--------|--------------------------|---------------------------------------|
| GET    | `/web/leverancier`         | List, paged. Query params: `naam` (space-separated words, case-insensitive - every word must occur somewhere across naam+naam1, in any order, e.g. "Smets Marc" matches naam "Smets"/naam1 "Marc"), `page` (default 1), `pageSize` (default 25, max 200) |
| GET    | `/web/leverancier/{levnr}` | Get one. 400 if `levnr` is non-numeric. 404 if not found. |
| POST   | `/web/leverancier`         | Create. `levnr` is generated server-side (last existing `levnr` + 1, first row gets `1`) - any `levnr` in the body is ignored, not required, never rejected. |
| PUT    | `/web/leverancier/{levnr}` | Update. Partial - only fields present in the body are changed. 400 if `levnr` is non-numeric, 404 if not found. |
| DELETE | `/web/leverancier/{levnr}` | Delete. 400 if `levnr` is non-numeric. 404 if not found. |

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.

Same pagination approach as `/web/klant`: no exact `totalCount`, the list
response returns `hasMore` and stops scanning as soon as it has gathered one
page + 1 row. There is no index on `naam`/`naam1`, so a `naam` filter scans
every lever row (same tradeoff as the `naam` filter on `/web/klant`). `type`
and `controle` are raw booleans on `lever` (no semantic label translation,
unlike `klant.geblokkeerd`) - passed straight through as JSON `true`/`false`.

**`levnr` auto-generation:** `LeverancierBE:CreateLeverancier` computes the
next `levnr` server-side, mirroring `BonBE:CreateBon` - inside the same
`DO TRANSACTION` as the `CREATE`, it does
`FIND LAST lever USE-INDEX lever-x1 EXCLUSIVE-LOCK` then
`iNewLevnr = (IF AVAILABLE lever THEN lever.levnr ELSE 0) + 1`. There is
deliberately no retry loop/`Progress.Lang.Error` catch for the
FIND-LAST/CREATE race, same tradeoff already accepted for `/web/bon`.

**Fixed regression:** the single-get/update/delete `{levnr}` path-segment
validation used the `INTEGER(...) NO-ERROR` + `EQ ?` pattern, which on this
OpenEdge version doesn't detect a failed conversion - `INTEGER()` failing
leaves the target variable at its default (`0`), not the unknown value (`?`).
`GET/PUT/DELETE /web/leverancier/abc` therefore fell through to "not found"
and returned `404` instead of the documented `400`. Fixed by also checking
`ERROR-STATUS:ERROR` right after the `INTEGER()` call, matching the pattern
already used correctly elsewhere in this file (e.g. `/web/bon`) - confirmed
live, `GET /web/leverancier/abc` now correctly returns `400` ("Invalid levnr
abc").

**Fixed regression (raw 500 on POST/PUT with a malformed JSON body,
e.g. a leading UTF-8 BOM):** every write-capable WebHandler
(`ArtikelHandler`, `BonHandler`, `FactuurHandler`, `KlantHandler`,
`LakproductieHandler`, `LeverancierHandler`, `OfferteHandler`) shares an
identical `GetJsonBody()` helper that lazily triggers PASOE's own
request-body-to-`JsonObject` deserialization the first time it reads
`poRequest:Entity`. If the raw body isn't valid JSON - most commonly
because some HTTP client/tool prepended a UTF-8 byte-order-mark (BOM)
before the `{` - that lazy deserialization throws a plain
`Progress.Json.ObjectModel`/ABL parser error (message 16068,
"Json Parser Error ... lexical error: invalid char in json text"), **not**
a `Progress.Lang.AppError`. Every `HandlePost`/`HandlePut` method only ever
caught `Progress.Lang.AppError`, so this error escaped uncaught, past our
code entirely, straight into PASOE's generic framework error handler -
which returns a raw `500` (an HTML error page, or, with
`Accept: application/json`, a JSON envelope with the
`exception_class`/`exception_message`/`exception_stack_trace` fields all
empty, since the framework never got a real ABL exception object to
describe). This reproduced 100% of the time for any client that
consistently sent a BOM'd body (e.g. a body written to a temp file via a
tool whose default text encoding includes a BOM, then posted from that
file) and affected **every** write endpoint identically, not just
`/web/leverancier` and `/web/klant` - it was never a PASOE
restart/agent-pool issue and never specific to the `levnr`-path-parsing
fix above. Confirmed via `C:\OpenEdge\MarcOepas\logs\MarcTest.agent.*.log`,
which logged `[OE.W.InternalWebRouter ERROR] Request error for POST
/web/leverancier: status code 500` immediately followed by
`Json Parser Error at offset 1: lexical error: invalid char in json
text.. (16068)` for the exact request. Fixed by having `GetJsonBody()`
wrap the `poRequest:Entity` access in its own `CATCH oError AS
Progress.Lang.Error` block: `Progress.Lang.AppError`s (e.g. the existing
"body must be a JSON object" check) are re-thrown as-is, and anything else
(the JSON parser error case) is converted into a clean `AppError` 400
("Malformed JSON request body: ..."), which the existing
`CATCH oAppError AS Progress.Lang.AppError` in every `HandlePost`/
`HandlePut` already maps to the documented
`{"error": {"message": "...", "code": 400}}` response - confirmed live on
both `/web/leverancier` and `/web/klant` with a BOM'd body (now `400`, was
`500`), and confirmed a normal (non-BOM) `POST`/`PUT` on both endpoints
still returns `201`/`200` as documented.

## Offerte CRUD (`/web/offerte`)
Full CRUD over a curated core subset of the `offerte` (quote) table (~90
fields in total; only identification, customer, amount and status fields
are exposed for now). See `Luna.BusinessLogic.OfferteBE` for the
JSON-key-to-column field map. Offerte response objects include the raw,
read-only `stempel` status code (`"O"` for open offertes) and `typeKorting`
(`offerte.type-korting`). Creating an offerte defaults a blank type to
`"K1"`, like LunaV12 (`Offerte.w:13386` sets the default, `:14082–14087`
saves it, and `:17669` lists the K1–K5 options). Converting an existing
offerte with a blank type uses K1 for line pricing without changing its
stored type. An unrecognized non-blank type still returns 400.

| Method | Path                            | Purpose                              |
|--------|---------------------------------|---------------------------------------|
| GET    | `/web/offerte`                  | List, paged. Query params: `klnr` (exact), `offgroep` (exact), `offnr` (prefix match on the string form), `naam` (substring), `page` (default 1), `pageSize` (default 25, max 200). Newest `offnr`/`versie` first. |
| GET    | `/web/offerte/{offnr}/{versie}` | Get one. 400 for non-numeric `offnr` or `versie`. 404 if not found. |
| POST   | `/web/offerte`                  | Create. Either provide both `offnr` and `versie` (both positive integers, 409 if that combination already exists), or omit both for server auto-allocation (`offnr` = last `offnr` + 1, `versie` = 1). Providing exactly one of the two is 400. |
| PUT    | `/web/offerte/{offnr}/{versie}` | Update. Partial - only fields present in the body are changed. 404 if not found. Business rule: if the body is non-empty, `verloren` was previously `true`, and the body does not itself include a `verloren` key, `verloren` is auto-cleared to `false` (an explicit `verloren` key in the body always wins). |
| DELETE | `/web/offerte/{offnr}/{versie}` | Delete. Cascades to every `offlijn` row for this offnr+versie. 404 if not found. |

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.

Same pagination approach as `/web/klant`: no exact `totalCount`, the list
response returns `hasMore` and stops scanning as soon as it has gathered one
page + 1 row. `klnr` uses the existing `offerte-x3` index and `offgroep`
uses `offerte-x2`; a `naam`-only filter scans every candidate row, so
combine it with `klnr`/`offgroep` where possible.

Note: each row is one `offerte` revision (`offnr` + `versie`) - the list
does not dedupe to "latest versie per offnr". This also applies when
filtering by `offnr`: it still returns every matching `versie` row for that
quote number.

`offnr`/`versie` auto-allocation (added for Offertebeheer Fase 1): when both
are omitted from the `POST /web/offerte` body, `OfferteBE:CreateOfferte`
computes `offnr` as `(last offerte.offnr, via the offerte-x1 index) + 1` and
`versie` as `1`, under the same `EXCLUSIVE-LOCK`/transaction as the
`CREATE` - same locking pattern as `Luna.BusinessLogic.BonBE:CreateBon`'s
`bonnr` allocation. The explicit-`offnr`+`versie` path is unchanged.

## Offlijn CRUD (`/web/offerte/{offnr}/{versie}/lijn`)

When creating or updating an offertelijn, a blank `btwKode` uses the
article's VAT code, then the standard VAT code if the article has none or
cannot be found. Changing the article without supplying `btwKode` also
reapplies that default. Conversion resolves blank codes the same way for both
the new bonlijn and VAT calculation, without rewriting the source code.
Non-blank codes are preserved and still subject to VAT validation.
Converted headings and info lines are copied to the order but do not
count toward its VAT codes.
LunaV12 reference: `Offerte.w:6475` requires a code, `:11201,11246,11730`
default line VAT from the article, `:13145–13148` look up the standard
code for a blank, and `:11936` copies the offertelijn code to the bonlijn.
Full CRUD over a curated core subset of the `offlijn` (quote line) table
(~60 fields in total; only identification, article, quantity, pricing and
status fields are exposed for now). See `Luna.BusinessLogic.OfflijnBE` for
the JSON-key-to-column field map. `offlijn` is a child of `offerte` (linked
via `offnr`+`versie`), so every endpoint below is nested under its parent
offerte and every method 404s if that offnr+versie doesn't exist.

| Method | Path                                             | Purpose                              |
|--------|--------------------------------------------------|---------------------------------------|
| GET    | `/web/offerte/{offnr}/{versie}/lijn`              | List every line for this offerte, ordered by `lijnnr`. Not paged - a quote has a bounded number of lines. |
| GET    | `/web/offerte/{offnr}/{versie}/lijn/{lijnnr}`     | Get one. 400 for non-numeric path parameters. 404 if not found. |
| POST   | `/web/offerte/{offnr}/{versie}/lijn`              | Create. Provide `lijnnr` explicitly (positive integer, 409 if it already exists), or omit it for server auto-allocation (`MAX(lijnnr for this offerte, default 0) + 10`). 400 if more than one of `subtotaal`/`kolomtitel`/`infolijn` is `true`, or if `subtotaal: true` is requested with no preceding plain line (all three flags `false`) to sum. |
| PUT    | `/web/offerte/{offnr}/{versie}/lijn/{lijnnr}`     | Update. Partial - only fields present in the body are changed. 404 if not found. 400 if the resulting merged state (existing row + body) would leave more than one of `subtotaal`/`kolomtitel`/`infolijn` `true`. |
| DELETE | `/web/offerte/{offnr}/{versie}/lijn/{lijnnr}`     | Delete. 404 if not found. |
| POST   | `/web/offerte/{offnr}/{versie}/lijn/{lijnnr}/reorder` | Moves the line one position `up` or `down` (body: `{"direction": "up"|"down"}`) by swapping `lijnnr` with its immediate neighbor in that direction. 404 if the line or the neighbor doesn't exist. 400 if the swap would decrease a `subtotaal` line's `lijnnr` (moving a subtotaal line down/away from its group is allowed). Returns `200` with the full refreshed `{"items": [...]}` line list, ordered by `lijnnr` - see `Luna.BusinessLogic.OfflijnBE:ReorderOfflijn`. |
| POST   | `/web/offerte/{offnr}/{versie}/omzetten-naar-order` | Iteratie D - converts an open (`stempel = "O"`) offerte into a new `bon` (order). Body not read (send `{}`). 404 if not found, 409 if not `stempel = "O"`, 400 if no overdraagbare (transferable) lines. See `docs/backend/offerte.md`'s "Iteratie D" section and `Luna.BusinessLogic.OfferteConversieBE` for the full algorithm. |

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.
Deleting the parent offerte (`DELETE /web/offerte/{offnr}/{versie}`)
cascades to every line here - lines don't need to be deleted individually
first.

Every create/update/delete recalculates the offerte totals (`bedrag`,
`btw`). Group member lines (`groepnr` <> 0) keep `bedrag` 0; the group price
is on its `subtotaal` line. That line follows the sum of its members when a
member changes, unless its price already differed from that sum (a manually
set group price is kept).

`lijnnr` auto-allocation and the `subtotaal`/`kolomtitel`/`infolijn`
structural guards, plus the `reorder` action, were added for Offertebeheer
Fase 1 (Create/Edit UI). `reorder` is routed through the same
`Luna.Web.OfferteHandler` mount point (no new `openedge.properties` entry
needed) - the handler only gained path-segment routing for the extra
`/reorder` suffix; all swap/guard logic lives in
`Luna.BusinessLogic.OfflijnBE`.

## Beheer · Systeemparameters

`GET /web/systeem/parameters` en `PUT /web/systeem/parameters` vereisen een
geldige `X-Auth-Token` en Directie/Beheer (niveau 1 of de bestaande admin-vlag).
Beide geven 200 met `{ canWrite, groepen, waarden }`. Elke groep bevat
`{ key, label, velden }` en elk veld bevat `{ name, label, type, readOnly }`,
eventueel aangevuld met `maxLength` en `multiline`. `type` is `string`,
`integer`, `decimal` of `boolean`. `waarden` gebruikt de veldnamen als
sleutels; een onbekende waarde in de database is `null`.

PUT accepteert een niet-leeg JSON-object met alleen de te wijzigen
velden, bijvoorbeeld `{"telefoon":"0000 00 00 00"}`. Ongeldige waarden,
onbekende velden en wijzigingen aan alleen-lezen velden geven 400;
er wordt dan niets geschreven. Zonder token: 401. Zonder rechten of bij een
alleen-lezen omgeving voor PUT: 403 (`canWrite: false` voor GET in die
omgeving). Ontbrekende parameters geven 404, een gelockt record geeft 409.
POST en DELETE zijn niet toegestaan. Iedere echte wijziging bevat de
veldnamen en uitvoerende gebruiker in de bestaande PASOE-auditlog.
Conform 3A zijn de zes `email_*`-roladressen, `email_PEPPOL`, `mailkop`,
`peppol-kode`, `dosnr-boekhouding` en `dagboek-boekhouding` wijzigbaar.
`SmtpHost`, `admin` en de tellers blijven alleen-lezen.

Zie [P7 systeemparameters](docs/modules/codelijsten.md#p7-systeemparameters)
en [Bruno](bruno/Systeem).

## Beheer · Codelijsten (`/web/codes`)

| Methode | Pad | Resultaat |
|---|---|---|
| GET | `/web/codes` | `{ lijsten }`: sleutel, label, categorie, `keyField`, mogelijkheden (incl. `canDelete`), schrijfrechten en veldmetadata |
| GET | `/web/codes/{lijst}?q=tekst` | `{ lijst, items, total, canWrite, canDelete }`; filter is hoofdletterongevoelig |
| GET | `/web/codes/{lijst}/{kode}` | Code als JSON-object |
| POST | `/web/codes/{lijst}` | 201; aangemaakte code, de body vereist het veld uit `keyField` |
| PUT | `/web/codes/{lijst}/{kode}` | 200; gewijzigde code. Alleen aangeleverde velden wijzigen; geen primaire sleutel in de body |
| DELETE | `/web/codes/{lijst}/{kode}` | 200; `{ "deleted": true }` |

Stuur `X-Auth-Token`; schrijven vereist doorgaans niveau 1 of 2 (zie P5 en P6 voor uitzonderingen). Gebruik éénmalige
URL-encoding, bv. `T%2B%207` voor `T+ 7`. Als PASOE een teken in het pad niet
doorlaat (bv. een slash), kan detail/PUT/DELETE ook met
`/web/codes/{lijst}?kode=...`. Gebruik daar geen tweede queryparameter.
Ongeldige invoer: 400; geen geldige sessie: 401; onvoldoende rechten: 403;
onbekende lijst/code: 404; dubbel, vergrendeld of in gebruik: 409.
De primaire sleutel heet doorgaans `kode`, behalve bij `herstelstatus` (`stempel`)
en de hieronder vermelde uitzonderingen;
gebruik bijvoorbeeld `/web/codes/herstelstatus/IN%20HERSTELLING`. De vijf
P2-lijsten (`btermijn`, `bwijze`, `transport`, `vwde` en `herstelstatus`)
staan in categorie `voorwaarden` (Voorwaarden & Statussen). Numerieke
velden hebben type `integer` of `decimal` en verwachten JSON-getallen;
`min` geeft een eventuele ondergrens aan. `multiline: true` duidt op
meerdere regels in een tekstveld of per element van de tekstarray. Op een vaste herstelstatus
is `swVast: false` niet toegestaan (400) en verwijderen geeft 409.
Zie [de module](docs/modules/codelijsten.md) en
[`bruno/Codelijsten`](bruno/Codelijsten) voor het volledige contract.

### P8 · Sikta-stamdata

De [acht Sikta-lijsten](docs/modules/codelijsten.md#p8--sikta-stamdata)
staan in categorie `sikta`. Gebruik bij samengestelde sleutels voor detail
en PUT één URL-gecodeerde JSON-array van strings in `?kode=`, in de
volgorde van `keyFields`. Bijvoorbeeld:
`/web/codes/siktafilters?kode=%5B%221%22%2C%22S40M%22%2C%2220%22%5D`.
POST vereist elk sleutelveld; PUT mag geen sleutelveld bevatten.
`createOnly` markeert een veld dat alleen via POST mag worden gezet;
`requiredOnCreate` markeert verplichte niet-sleutelvelden bij POST.
DELETE geeft 405 voor alle acht lijsten. De bestaande `/codes`-mapping
en de configuratorroutes veranderen niet.

### P6 · Landen, talen, postcodes en documentteksten

De lijsten gebruiken `/web/codes/{lijst}`. Lezen mag voor elke
geauthenticeerde gebruiker. Schrijven vereist niveau 1 of 2, behalve
voor `mail_tekst`, `privacy` en `verkvwde`: daarvoor geldt Directie/Beheer
(sessievlag `admin` of niveau 1).
`LUNA_READ_ONLY=TRUE` blokkeert elke wijziging.

| Categorie | Lijst | Sleutel | Overige velden (max. tekens per tekst) |
|---|---|---|---|
| `regio-talen` | `land` | `kode` (3) | `omschr` (35), `tel-prefix` (5), `standaard` (boolean) |
| `regio-talen` | `taal` | `kode` (1) | `omschr` (35), `boekhouding` (1), `standaard` (boolean) |
| `regio-talen` | `post` | `land` (3), `postnr` (8) | `stad` (25), `boekhouding` (geheel getal, 0–9999) |
| `documentteksten` | `aanmaan` | `kode` (3), `taal` (1) | `omschr` (30), `tekst1` (1500), `tekst2` (500) |
| `documentteksten` | `mail_tekst` | `omschr` (20) | `titel` (4 × 30), `subject` (4 × 60), `opm` (4 × 2000) |
| `documentteksten` | `offerte_tekst` | `tekst` (20) | `bruto_intro`, `netto_intro` (4 × 5000), `bruto_slot`, `netto_slot` (4 × 2500) |
| `documentteksten` | `tekst` | `omschr` (35) | `opm` (4 × 500) |
| `documentteksten` | `vakantie`, `privacy` | `taal` (`N`, `F`) | `opm` (2000) |
| `documentteksten` | `verkvwde` | `kode` (`X`) | `tekst-nl`, `tekst-fr` (8000) |

Voor samengestelde sleutels vermeldt metadata beide velden in `keyFields`.
Stuur beide sleutelvelden als afzonderlijke velden in POST; voor detail,
PUT en DELETE stuur je één queryparameter `kode` met een JSON-array van
de sleutelwaarden in dezelfde volgorde, éénmalig URL-gecodeerd. Bijvoorbeeld:
`/web/codes/post?kode=%5B%22BE%22%2C%221000%22%5D` voor `["BE","1000"]`.
De sleutels zijn niet wijzigbaar. Postcodes vereisen een bestaand land bij
POST en geven 409 als het paar al bestaat of door klant of leverancier
wordt gebruikt bij DELETE. `standaard: true` wist de standaardvlag op
andere rijen van dezelfde lijst. Bij `aanmaan` moet de taal bestaan.
Alleen een dubbel paar `kode` + `taal` geeft bij aanmaak 409; bij
verwijderen geeft een verwijzing in `klant.aanmaning` ook 409.

Voor `vakantie`, `privacy` en `verkvwde` retourneert GET altijd de vaste
rijen (lege teksten indien afwezig). PUT maakt zo nodig aan; POST en
DELETE geven 405 (`canCreate: false`, `canDelete: false`).
DELETE is ook uitgeschakeld voor `mail_tekst`, en voor `land` en
`taal` tot de databasefase wegens ongeïndexeerde historische referenties.
Zie [V12-pariteit](docs/modules/codelijsten.md#p6--landen-talen-postcodes-en-documentteksten)
en [Bruno](bruno/Codelijsten).

### P5 · Fiscale en financiële parameters

De zes lijsten gebruiken `/web/codes/{lijst}` en categorie `financieel`.
Lezen mag als Directie/Beheer (sessievlag `admin`) of Facturatie (niveau ≤ 2);
andere sessies zien deze lijsten niet in de metadata en krijgen 403 op lijst en detail.
Schrijven vereist `admin`, ook voor Facturatie, en is uitgeschakeld bij
`LUNA_READ_ONLY=TRUE`. Elke geslaagde wijziging wordt gelogd in PASOE.

| Lijst | Sleutel | Overige velden |
|---|---|---|
| `btw-kode` | `kode` (tekst, 1 teken) | `omschr`, `btw` (0–100, 2 decimalen), `boekhouding`, `reknr`, `reknr-recup`, `vomschr` (4 teksten), `standaard` |
| `btw-regime` | `kode` (geheel getal) | `omschr`, `sw1` (BTW berekenen), `boekhouding`, `reknr`, `reknr-recup`, `vomschr` (4 meertalige teksten van max. 2000 tekens, meerdere regels), `standaard` |
| `recupel` | `kode` (tekst, max. 8) | `omschr`, `recupel` (≥ 0, 2 decimalen) |
| `munt` | `kode` (tekst, max. 3) | `omschr`, `koers` (> 0, 4 decimalen, verplicht bij POST), `afrond`, `standaard` |
| `rekening` | `reknr` (geheel getal) | `omschr`, `standaard` |
| `bank` | `kode` (tekst, max. 8) | `naam`, `bicnr` |

Gehele getallen zijn niet-negatief; stuur ze als JSON-getal in de body en
als cijfers in het pad of in `?kode=...`. Primaire sleutels blijven onveranderlijk.
Numerieke metadata vermeldt waar van toepassing `min`, `max`,
`exclusiveMin` en `decimals` (maximaal aantal decimalen). DELETE geeft 409
bij gebruik; voor `btw-kode` is DELETE uitgeschakeld (`canDelete: false`, 405).
Zie [V12-pariteit en referenties](docs/modules/codelijsten.md#p5--fiscale-en-financiële-parameters)
en [Bruno](bruno/Codelijsten).

### P4 · Kleur, lak, productie en QC

De volgende lijsten gebruiken `/web/codes/{lijst}` en categorie `kleur-lak`.
Onderstaande velden vormen het detailobject; bij POST is alleen de sleutel
verplicht, bij PUT mag de sleutel niet in de body staan. Tenzij anders
aangegeven zijn velden JSON-strings.

| Lijst | Sleutel | Overige velden |
|---|---|---|
| `led_kleursoort` | `kode` | `omschr` |
| `led_sp` | `kode` | `omschrijving, hexKleur, rgbWaarde` |
| `led_sc` | `sc` | `omschrijving, hexKleur, rgbWaarde, kleurkode` |
| `led_kleurkode` | `kode` | `omschr`, gehele getallen `bgkleur, fgkleur` |
| `led_profkleur` | `kode` | `omschr, tekening, kleurkode` |
| `led_profielgroep` | `kode` | `dagen_productie` (geheel getal ≥ 0) |
| `led_ral` (alleen lezen) | `ral` (geheel getal) | `omschrijving, hexKleur, rgbWaarde` |
| `led_ncs` (alleen lezen) | `ncs` | `omschrijving, hexKleur, rgbWaarde` |

De samengestelde lijsten gebruiken `/web/kleur-lak/{lijst}`:

| Methode | Pad | Resultaat |
|---|---|---|
| GET | `/web/kleur-lak/{lijst}` | 200; `{ items, total, canWrite, canDelete }` |
| POST | `/web/kleur-lak/{lijst}` | 201; de aangemaakte rij |
| GET | `/web/kleur-lak/{lijst}?{sleutel}` | 200; de opgevraagde rij |
| PUT | `/web/kleur-lak/{lijst}?{sleutel}` | 200; de gewijzigde rij; alleen opgegeven niet-sleutelvelden wijzigen |
| DELETE | `/web/kleur-lak/{lijst}?{sleutel}` | 200; `{ "deleted": true }` |

| Lijst | Detailquery | JSON-rij |
|---|---|---|
| `afwerkingen` | `kleursoort=...&kode=...` | `{"kleursoort":"RAL","kode":"MAT","omschr":"Mat","standaard":false}` |
| `laktechnieken` | `kode=...&kleurafwerking=...` | `{"kode":"POED","kleurafwerking":"MAT","omschr":"Poederlak","kleursoort":"RAL,NCS"}` |
| `technieklever` | `laktechniek=...&kleursoort=...&ledType=...&levnr=...` | `{"laktechniek":"POED","kleursoort":"RAL","ledType":"Profiel","levnr":1,"instelkost":-2.5,"vprijs":10}` |
| `qc-controlepunten` | `profielgroep=...&swComplex=true\|false&lijnnr=...` | `{"profielgroep":"TEST","swComplex":false,"lijnnr":100,"omschr":"Testcontrole","swInfo":false}` |

POST vereist de sleutelvelden behalve `lijnnr`: die kent de server toe
in de combinatie `profielgroep`/`swComplex` (100 bij de eerste rij, daarna
`max + 100`). Met optioneel `insertBeforeLijnnr` (geheel getal) voegt de
server een rij in vóór een bestaand punt in dezelfde groep, zonder
bestaande punten te hernummeren. Zonder vrije positie volgt 409.
PUT accepteert geen sleutelvelden of `insertBeforeLijnnr`.
`ledType` is `Geen`, `SIKTA`, `Profiel` of `Toebehoren`; beide bedragen
zijn JSON-getallen. Bij `standaard: true` worden alleen de andere
standaardafwerkingen van dezelfde kleursoort teruggezet.

Dezelfde authenticatie en foutcodes als bij `/web/codes` gelden hier.
Tot de databasefase is DELETE uitgeschakeld voor `led_kleursoort`,
`led_sp`, `led_sc` en `afwerkingen` (`led_kleurafwerking`):
`canDelete: false` en HTTP 405 voor een bevoegde gebruiker. Toevoegen en
wijzigen blijven toegestaan; `canWrite` en `LUNA_READ_ONLY` blijven gelden.
Zie [de codelijstenmodule](docs/modules/codelijsten.md#p4--kleur--lak--en-productie-qc-codes)
voor de meetresultaten.
De bestaande RAL- en NCS-routes blijven ongewijzigd. Ook de bestaande
`/web/led-kleurafwerking/{kleursoort}/{kode}` geeft 405 op DELETE.

## Beheer · Kortingen & Acties

| Methode | Pad | Invoer en resultaat |
|---|---|---|
| GET | `/web/korting` | Filters `klnr` en `artnr` (deeltekst), `q` (ook naam en omschrijving), `swGroep=true\|false`, `limit` (standaard 200, max. 500), `offset` (standaard 0). Geeft `{ items, total, limit, offset, canWrite }`; `klnr` is tekst. |
| POST | `/web/korting/kopieer` | `{ vanKlnr, naarKlnr, confirm? }` met gehele klantnummers. Preview: `bronAantal`, `doelAantal`; bevestigd: `deletedCount`, `copiedCount`. Beide geven ook beide klantnummers, `vanNaam`, `naarNaam` en `confirmed`. |
| GET | `/web/korting/basis` | `{ items, total, canWrite }`, op code gesorteerd. |
| POST | `/web/korting/basis` | `{ kode, korting?, lijnen? }` → 201 en `{ kode, korting, lijnen }`; standaardkorting 0 en lege lijst. |
| GET / PUT / DELETE | `/web/korting/basis/{kode}` | Detail; vervangen met `{ korting, lijnen }`; of verwijderen met `{ "deleted": true }`. |
| POST | `/web/korting/basis/{kode}/toepassen` | `{ klnr, confirm? }` met een geheel klantnummer. Preview: `toCreate`, `toSkip`; bevestigd: `createdCount`, `skippedCount`. Beide geven ook `kode`, `klnr`, `klantNaam`, `korting`, `total` en `confirmed`. |
| GET | `/web/actie` | `q` zoekt in artikelnummer en omschrijving; `alleenActief=true` filtert op het huidige datumvenster. Geeft `{ items, total, canWrite }`. |
| POST | `/web/actie` | `{ artnr, vprijs, vdatum, tdatum }` → 201 en de actieprijs. |
| GET / PUT / DELETE | `/web/actie/{artnr}` | Detail; vervangen met `{ vprijs, vdatum, tdatum }`; of verwijderen met `{ "deleted": true }`. |

Kortingsregels bevatten `klnr`, `artnr`, `korting`, `swGroep`,
`klantNaam` en `artikelOmschr`. Actieprijzen bevatten `artnr`,
`omschr`, `basisVprijs`, `vprijs`, `vdatum`, `tdatum` en `actief`;
ontbrekende legacy-datums en ontbrekende basisprijzen zijn `null`.
Gebruik ISO-datums (`YYYY-MM-DD`) en JSON-getallen voor prijzen,
percentages en klantnummers in beide POST-acties. Basisregels bevatten
bestaande voorzetsels. Primaire sleutels zijn niet wijzigbaar.

Bij speciale tekens kunnen detail, wijziging en verwijdering ook via
`/web/korting/basis?kode=...` of `/web/actie?artnr=...`, en toepassen via
`/web/korting/basis/toepassen?kode=...`. Gebruik dan één queryparameter.
Verstuur eerst een preview (zonder `confirm` of met `false`) en vraag de
gebruiker om bevestiging voor `confirm: true`. Kopiëren **vervangt alle**
kortingen van de doelklant; toepassen slaat bestaande regels over.

Stuur `X-Auth-Token`; schrijven vereist niveau 1 of 2 en is niet
toegestaan op een alleen-lezen instantie. Validatie geeft 400, onvoldoende
rechten 403, niet gevonden 404, en een dubbele code of lock 409. Zie de
[pariteitsnotities](docs/modules/codelijsten.md#p3--kortingen--acties) en
[`bruno/Codelijsten`](bruno/Codelijsten).

## SIKTA-configurator (`/web/offerte/{offnr}/{versie}/sikta`, `/web/bon/{bonnr}/sikta`)

Stelt een SIKTA-spot samen volgens LunaV12 (`GetSiktaSpot.w`). Geen nieuwe
PASOE-mapping: de routes vallen onder de bestaande offerte- en bon-handler.

| Methode | Pad | Doel |
|---|---|---|
| POST | `.../sikta/preview` | opties, fouten en voorgestelde lijnen; schrijft niets |
| POST | `.../sikta` | bevestigen (vereist `token` van de preview) |
| GET | `.../sikta/{lijnnr}` | bestaande configuratie heropenen |

Scope: opbouwtypes `S40M`, `S40R`, `S40J`, `S50M`, `S50R`, `S50J`. Regels en beperkingen:
[docs/modules/sikta-configurator.md](docs/modules/sikta-configurator.md).

## Bon CRUD (`/web/bon`)
Full CRUD over a curated core subset of the `bon` (customer order) table
(~70 fields in total; only identification, customer, amount and status
fields are exposed for now). See `Luna.BusinessLogic.BonBE` for the
JSON-key-to-column field map.

| Method | Path                | Purpose                              |
|--------|---------------------|---------------------------------------|
| GET    | `/web/bon`          | List, paged. Query params: `klnr` (exact, 0/absent = no filter), `type` (exact, 0/absent = no filter), `page` (default 1), `pageSize` (default 25, max 200). Newest `bonnr` first. |
| GET    | `/web/bon/{bonnr}`  | Get one. 400 if `bonnr` is non-numeric. 404 if not found. |
| POST   | `/web/bon`          | Create. `bonnr` is server-generated (last `bonnr` + 1, computed under the same lock/transaction as the insert - no race between the two). `bonnr`, `bedrag` and `btw` in the body (if sent) are silently ignored. |
| PUT    | `/web/bon/{bonnr}`  | Update. Partial - only fields present in the body are changed. `bonnr`, `bedrag` and `btw` in the body (if sent) are silently ignored. 400 if `bonnr` is non-numeric, 404 if not found, 409 if changing `klnr` on a bon that was not already in status `O`. |
| DELETE | `/web/bon/{bonnr}`  | Delete. 400 if `bonnr` is non-numeric. 404 if not found. 409 if the order still has related rows in `bonlijn`, `bonlijn_productie`, `bonlijn_variabel`, `bon_herstel`, `bon_led` or `bon_led_qc`. |

`bonnr`, `bedrag` (`b-bedrag`) and `btw` (`tot-btw`) are **not writable**
via this API on create/update: `bonnr` is assigned server-side, and
`bedrag`/`btw` are computed order totals owned by the order-lines feature
(not yet exposed here). Sending them in a POST/PUT body is accepted but has
no effect - the response always reflects the server-computed values.

`POST /web/bon` creates only the header. After the lines are saved, use
`POST /web/documenten/orderbevestiging/{bonnr}/definitief` to finalise an
open bon and book its counters. `PUT /web/bon/{bonnr}` rejects a direct
`stempel` change from `O` to `V`, `B` or `D` with HTTP 409.
Cancellation keeps the legacy formula: it subtracts the currency-converted
sum of `te-leveren * vprijs * (1 - korting / 100)` for non-delivered,
non-held lines.

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.
Unlike `/web/klant` and `/web/offerte`, invalid (non-numeric) `klnr`,
`page` or `pageSize` on the list endpoint return `400` rather than
silently defaulting - this was an explicit part of the `/web/bon` contract.
The same non-numeric-input-is-400 rule applies to the `{bonnr}` path
segment on the get/update/delete endpoints.

Same pagination approach as `/web/offerte`: no exact `totalCount`, the list
response returns `hasMore` and stops scanning as soon as it has gathered one
page + 1 row. `klnr` uses the existing `bon-x3` index; a `type`-only filter
scans every row in the table, so combine it with `klnr` where possible.

The list endpoint checks `ERROR-STATUS:ERROR` immediately after each
`INTEGER(...) NO-ERROR` conversion for `klnr`, `page` and `pageSize`.

**Fixed regression from the bonlijn-nesting refactor:** the single-get/
update/delete `{bonnr}` path-segment validation used to use
`ERROR-STATUS:ERROR` (correctly returning `400` for a non-numeric `bonnr`).
The refactor that introduced `ParseBonnr`/`ParseLijnnr` (shared by the
nested `lijn` routes) temporarily switched those two methods to the
`INTEGER(...) NO-ERROR` + `EQ ?` pattern, which on this OpenEdge version
doesn't detect the failed conversion: the target keeps its default value
(`0`), not the unknown value (`?`). As a result,
`GET/PUT/DELETE /web/bon/abc` and `.../lijn/abc` briefly returned `404`
instead of `400`. `ParseBonnr`/`ParseLijnnr` have been switched back to
`ERROR-STATUS:ERROR`, matching the pattern that already worked correctly
elsewhere in this file; `GET /web/bon/abc` and
`GET /web/bon/123/lijn/abc` now correctly return `400`
("Invalid bonnr abc"/"Invalid lijnnr abc") again - confirmed live, numeric
happy paths unaffected.

## Bonlijn CRUD (`/web/bon/{bonnr}/lijn`)
Full CRUD over a curated core subset of the `bonlijn` (order line) table
(~90 fields in total; only identification, article, quantity, pricing and
status fields are exposed for now - production/LED/voorproductie/lock/
offerte-link fields are explicitly out of scope). See
`Luna.BusinessLogic.BonLijnBE` for the JSON-key-to-column field map.
`bonlijn` is a child of `bon` (linked via `bonnr`), so every endpoint below
is nested under its parent bon and every method 404s if that `bonnr`
doesn't exist.

| Method | Path                              | Purpose                              |
|--------|------------------------------------|---------------------------------------|
| GET    | `/web/bon/{bonnr}/lijn`            | List every line for this bon, ordered by `lijnnr`. Not paged - a bon has a bounded number of lines. |
| GET    | `/web/bon/{bonnr}/lijn/{lijnnr}`   | Get one. 404 if not found. |
| POST   | `/web/bon/{bonnr}/lijn`            | Create. `lijnnr` is server-generated (last `lijnnr` for this bonnr + 1, computed under the same lock/transaction as the insert). `bonnr`/`lijnnr` in the body (if sent) are silently ignored. |
| PUT    | `/web/bon/{bonnr}/lijn/{lijnnr}`   | Update. Partial - only fields present in the body are changed. `bonnr`/`lijnnr` are immutable. 404 if not found. |
| DELETE | `/web/bon/{bonnr}/lijn/{lijnnr}`   | Delete. 404 if not found. No cascade - `bonlijn` has no child tables in this scope. |

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.

**No cascade from the parent bon:** unlike `/web/factuur`'s `faclijn`
cascade, `DELETE /web/bon/{bonnr}` does **not** delete its `bonlijn` rows -
`BonBE:DeleteBon`/`HasChildRows` are unchanged and still return `409` if any
`bonlijn` (or `bonlijn_productie`/`bonlijn_variabel`/`bon_herstel`/`bon_led`/
`bon_led_qc`) rows exist. Delete every `bonlijn` row individually via the
endpoint above first, then delete the bon.

Implementation note: `BonHandler` was refactored from a single-segment
`GetBonnrFromPath` helper to the `GetPathRemainder`/`SegmentCount`/`Parse*`
path-parsing pattern (mirroring `Luna.Web.FactuurHandler`) to support this
nesting - the existing `/web/bon` and `/web/bon/{bonnr}` endpoints keep the
same request/response contract as before.

## Factuur CRUD (`/web/factuur`)
Full CRUD over a curated core subset of the `factuur` (invoice) table (~60
fields in total; only identification, customer, amount and status fields
are exposed for now). See `Luna.BusinessLogic.FactuurBE` for the
JSON-key-to-column field map.

v1 only ever operates on **invoices**, never credit notes: `factuur.type EQ
TRUE` is hard-coded inside `FactuurBE`/`FacLijnBE` (not a caller-supplied
filter), and `type` itself is not settable via the API - it's always set to
`TRUE` on create. A credit note (`type EQ FALSE`) looked up/updated/deleted
by `facnr` is treated identically to "doesn't exist" - always `404`.

| Method | Path                    | Purpose                              |
|--------|-------------------------|---------------------------------------|
| GET    | `/web/factuur`          | List, paged. Query params: `klnr` (exact), `naam` (substring), `datum` (exact, `YYYY-MM-DD`), `projectnr` (exact), `page` (default 1), `pageSize` (default 25, max 200). Newest `datum` then `facnr` first. |
| GET    | `/web/factuur/{facnr}`  | Get one. 400 for non-numeric `facnr`. 404 if not found or if it's a credit note. |
| POST   | `/web/factuur`          | Create. Body must include `facnr` (positive integer). 409 if it already exists (as an invoice or a credit note - `facnr` is unique across both). `type` in the body is ignored - always created as an invoice. |
| PUT    | `/web/factuur/{facnr}`  | Update. Partial - only fields present in the body are changed. `facnr`/`type` are immutable/not settable. 404 if not found or it's a credit note. |
| DELETE | `/web/factuur/{facnr}`  | Delete. Cascades to every `faclijn` row for this `facnr` and, for each of those, every `fac_led` row - no orphan lines/LED-detail rows are left behind. 404 if not found or it's a credit note. |

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.

Same pagination approach as `/web/offerte`/`/web/bon`: no exact
`totalCount`, the list response returns `hasMore` and stops scanning as
soon as it has gathered one page + 1 row. `klnr` uses the existing
`factuur-x2` index, `datum` uses `factuur-x4` and `projectnr` uses
`factuur-x5`; a `naam`-only filter scans every candidate row, so combine it
with `klnr`/`datum`/`projectnr` where possible.

### Billtobox-boekhoudexport (52-6)

`GET /web/factuur/boekhoudexport?van=YYYY-MM-DD&tot=YYYY-MM-DD` gebruikt de
bestaande FactuurHandler. Beide datums zijn verplicht en inclusief. Een geldig
`X-Auth-Token` is altijd vereist. De export bevat verkoopfacturen en creditnota's
uit de periode, ook als ze eerder geboekt zijn, maar geen open documenten
(`stempel = O`). De export gebruikt alleen `NO-LOCK` en wijzigt noch
`factuur.boekhouding` noch `klant.boekhouding`.

De download is een ZIP met één UBL 2.1 XML per document, telkens met de in Luna
gegenereerde PDF ingesloten. De XML bevat boekhoudregels per btw-basis, inclusief
Recupel; de PDF bevat de documentregels. Pak de ZIP uit en kies de XML-bestanden
onder [Uitgaand in Billtobox](https://support.billtobox.com/en/articles/402012-how-to-import-accounts-receivable-manually).
Controleer eerst dat [automatische verzending van XML uitstaat](https://support.billtobox.com/en/articles/402138-accounts-receivable-settings)
als de documenten alleen voor de boekhouding bestemd zijn. Luna verstuurt niets
naar Billtobox, klanten of Peppol.

De XML gebruikt de Peppol BIS Billing 3.0-profielkenmerken. Een Belgische
onderneming krijgt schema `0208` als het genormaliseerde BE-btw-nummer een
geldig ondernemingsnummer bevat. Voor kopers moeten ook het factuurland BE
en het btw-regime anders dan particulier (5) zijn. Voor Nederlandse
niet-particuliere kopers gebruikt de export schema `9944` als het btw-nummer
aan het gepubliceerde Peppol-formaat voldoet (`NL`, negen cijfers, `B`, twee
cijfers) en het factuurland NL is. Dat bevestigt geen netwerkregistratie.
Andere buitenlandse, particuliere en niet betrouwbaar identificeerbare kopers
krijgen geen elektronisch adres.
Hun documenten blijven in de boekhoud-ZIP, maar zijn zonder adres niet
Peppol-conform. Een buitenlands btw-nummer blijft wel opgenomen in de
btw-gegevens. De tweede klantnaam staat in het adres. Als de klantreferentie
ontbreekt, wordt het klantnummer als `BuyerReference` gebruikt.

De export raadt geen gestructureerde mededeling uit het factuurnummer of
originele factuurreferentie uit een vrije tekst of naburig nummer.
Bij intracommunautaire levering gebruikt de XML uitsluitend de opgeslagen
afleveringsdatum. Als straat, postcode en plaats van het afleveradres leeg
zijn of overeenkomen met het factuuradres, gebruikt de XML het factuurland als
afleverland. De UBL-notitie toont het label **niet via Peppol verzendbaar (G3)**
met documentnummer en reden bij een zakelijke koper zonder btw-/ondernemingsnummer,
een afwijkend afleveradres zonder opgeslagen afleverland of een intracommunautaire
levering zonder opgeslagen afleveringsdatum.

Een ongeldige periode of export boven 1.000 documenten / 32 MiB geeft 400;
een lege periode geeft 404; gegevens die niet te verzoenen zijn geven 409,
zonder gedeeltelijke download.
Als opgeslagen btw-bases niet optellen tot het opgeslagen nettototaal
(inclusief Recupel), noemt de 409 alle betrokken factuur- en creditnotanummers
in `error.message`. Ook een verschil van één cent wordt niet stilzwijgend
afgerond.

Voor de MarcTest-pilot: geef `-SchematronDirectory` mee met
`Saxon-HE-10.9.jar`, `EN16931-UBL-validation.xslt` uit
[EN 16931 UBL 1.3.17](https://github.com/ConnectingEurope/eInvoicing-EN16931/releases/tag/validation-1.3.17),
en `CEN-EN16931-UBL.xsl` en `PEPPOL-EN16931-UBL.xsl`. Compileer die laatste
twee uit de gelijknamige `.sch`-bestanden van
[Peppol BIS Billing 3.0 (2026-Q4)](https://docs.peppol.eu/poacc/billing/3.0/2026-Q4/)
met de SchXslt 2.0-pipeline `pipeline-for-svrl.xsl`.
De pilot vereist Java op LH-BART (of gebruik `-JavaPath`), bewaart de
SVRL-rapporten en meldt fatale fouten en waarschuwingen apart per bestand.
Documenten zonder elektronisch adres voor een particuliere koper (btw-regime
5) of een factuurland zonder ondersteund schema worden met nummer en reden
gemeld als **niet Peppol-geschikt (boekhouding-only)**. Ze moeten nog steeds
foutloos door UBL 2.1 en EN 16931; daarop wordt geen Peppol BIS toegepast.
G3-documenten blijven in de ZIP en moeten voldoen aan UBL 2.1. De pilot en
offline validator melden elk G3-document apart en toetsen het niet aan EN 16931
of Peppol BIS. Alle verzendbare documenten moeten foutloos door beide controles;
een aanwezig maar onbruikbaar btw-nummer is geen G3-vrijstelling. De pilot en
offline ZIP-validatie vereisen minstens één op Peppol BIS getoetst document.
Geef zo nodig een expliciete inclusieve testperiode met
`-From yyyy-MM-dd -To yyyy-MM-dd` op; zonder die parameters gebruikt de pilot
de maand van factuur 2280323.

Een bestaande download kan offline met dezelfde regels worden gevalideerd:

```powershell
./scripts/Test-BilltoboxExport.ps1 -UblSchemaRoot <uitgepakte-UBL-2.1> `
    -SchematronDirectory <regelbestanden> -ZipPath <export.zip> -EvidenceDirectory <nieuwe-map>
```

Gebruik indien beschikbaar `-SnapshotPath <before.json>` met de bronsnapshot
van dezelfde pilot om particuliere kopers te herkennen en G3 te toetsen aan de
stamgegevens. Bij een oudere ZIP zonder G3-label is bronevidence nodig om een
uitsluiting vast te stellen.

### Factuur uit pakbon (3B)

Alle routes gebruiken de bestaande FactuurHandler en `X-Auth-Token`.
Zie de [Bruno-requests](bruno/Factuur) voor de payloads.

| Methode | Route onder `/web/factuur` | Gebruik |
|---|---|---|
| GET | `/pakbon/config` | Schrijf- en proformaconfiguratie |
| GET | `/pakbon/bronnen?klnr=…` | Selecteerbare pakbonnen en actuele lijnrestanten |
| GET | `/pakbon/proformas?klnr=…` | Omzetbare pakbonproforma's |
| GET | `/{facnr}/pakbon/stand` | Acties, aflevernota en saldo |
| POST | `/pakbon/factuur` | Genummerd open opslaan of meteen verwerken |
| POST | `/pakbon/proformas`, `/pakbon/converteer` | Proforma aanmaken of zonder tweede afboeking omzetten |
| POST | `/{facnr}/pakbon/{actie}` | `verwerken`, `betalen`, `aflevernota`, `annuleer-betaling`, `annuleer-verwerking`, `verwijderen` |

`PAKBON_FACTUUR_WRITES_ENABLED` is standaard uit (403); alle 3B-writes
vereisen een geldige sessietoken, ook als `AUTH_ENFORCE=false`. Geselecteerde
restanten worden onder lock herlezen (409 bij wijziging). Alleen gevalideerde
pakbonnen met stempel V/B komen in aanmerking, met de V12-afhaalregel per
installatie. Selecties met verschillende munten worden afgewezen (400);
de prijzen worden niet omgerekend. Een uit een O-order ontstane, 2B-gevalideerde pakbon die stempel O
behield, bereikt 3B vandaag niet. 2B is niet gewijzigd.

Marc heeft beslist dat facturen en creditnota's tijdens de co-existentie de
gedeelde V12-reeks behouden bij opslaan en omzetting.
Op beslissing van Marc wordt betalingsannulering geweigerd als gewone
contante betaalregels (niet-VS) de factuur vereffenen.

Er is geen reservering van nummers, gapvrijheid, replaygarantie
of aparte originele-factuurreferentie. Bij annuleren wordt alleen ondubbelzinnige
bronhistorie hersteld; na meerdere consumpties of plaatsing/aflevernota kan
handmatige V12-controle nodig zijn. Een nog niet toegewezen gewoon voorschot
dat al expliciet aan de pakbon hangt, gaat bij volledige consumptie mee naar
de factuur of proforma. Deelverwerking met zo'n voorschot vereist toewijzing
in V12. Fiscale voorschotten/lichtstudies worden
niet als gewone VS-verrekening geboekt. Structuurregels, Sikta/LED,
plaatsing en legacy-opvolgingsvarianten vereisen pariteitscontrole op 4500.
Formaat/finaliteit wacht nog op Marc; Peppol en
boekhoudpakket/dagboek/importbevestiging vallen buiten 3B.

Uitgesteld zonder schemawijziging: DB-02 tekenset; DB-03 duurzame
requestidentiteit; DB-05/06 upstream inkoop-/lakidentiteit; DB-08 indexen;
DB-09 audit-/batchbewijs; DB-10 sequences; DB-11 array-/veldlimieten en
ontbrekende unieke indexen; DB-12 BTW-uitbreiding en creditkoppeling; DB-14
Peppolstatus; DB-16 relationele plaatsingskoppeling.

## Faclijn CRUD (`/web/factuur/{facnr}/lijn`)
Full CRUD over a curated core subset of the `faclijn` (invoice line) table
(~55 fields in total; only identification, article, quantity, pricing and
status fields are exposed for now). See `Luna.BusinessLogic.FacLijnBE` for
the JSON-key-to-column field map. `faclijn` is a child of `factuur` (linked
via `facnr`), so every endpoint below is nested under its parent factuur
and every method 404s if that `facnr` doesn't exist (or is a credit note).

| Method | Path                                       | Purpose                              |
|--------|---------------------------------------------|---------------------------------------|
| GET    | `/web/factuur/{facnr}/lijn`                | List every line for this factuur, ordered by `lijnnr`. Not paged - an invoice has a bounded number of lines. |
| GET    | `/web/factuur/{facnr}/lijn/{lijnnr}`       | Get one. 404 if not found. |
| POST   | `/web/factuur/{facnr}/lijn`                | Create. Body must include `lijnnr` (positive integer). 409 if it already exists for this factuur. |
| PUT    | `/web/factuur/{facnr}/lijn/{lijnnr}`       | Update. Partial - only fields present in the body are changed. 404 if not found. |
| DELETE | `/web/factuur/{facnr}/lijn/{lijnnr}`       | Delete. Cascades to every `fac_led` row for this `facnr`+`lijnnr`. 404 if not found. |

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.
Deleting the parent factuur (`DELETE /web/factuur/{facnr}`) cascades to
every line here - lines don't need to be deleted individually first.

## Fac_led CRUD (`/web/factuur/{facnr}/lijn/{lijnnr}/led`)
Full CRUD over a curated core subset of the `fac_led` (LED-configuration
detail per invoice line) table (~35 fields in total; only identification,
article, dimensions, pricing and routing/config fields are exposed for
now). See `Luna.BusinessLogic.FacLedBE` for the JSON-key-to-column field
map. `fac_led` is a child of `faclijn` (linked via `facnr`+`lijnnr`), so
every endpoint below is nested under its parent faclijn and every method
404s if that `facnr`+`lijnnr` doesn't exist. Its own key within that scope
is `groepnr`+`ledLijn` (both non-negative integers).

| Method | Path                                                              | Purpose                              |
|--------|--------------------------------------------------------------------|---------------------------------------|
| GET    | `/web/factuur/{facnr}/lijn/{lijnnr}/led`                          | List every LED-detail row for this faclijn, ordered by `groepnr` then `ledLijn`. Not paged. |
| GET    | `/web/factuur/{facnr}/lijn/{lijnnr}/led/{groepnr}/{ledLijn}`      | Get one. 404 if not found. |
| POST   | `/web/factuur/{facnr}/lijn/{lijnnr}/led`                          | Create. Body must include `groepnr` and `ledLijn` (non-negative integers). 409 if that combination already exists for this faclijn. |
| PUT    | `/web/factuur/{facnr}/lijn/{lijnnr}/led/{groepnr}/{ledLijn}`      | Update. Partial - only fields present in the body are changed. 404 if not found. |
| DELETE | `/web/factuur/{facnr}/lijn/{lijnnr}/led/{groepnr}/{ledLijn}`      | Delete. 404 if not found. |

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.
Deleting the parent faclijn (or, transitively, the parent factuur) cascades
to every fac_led row here - rows don't need to be deleted individually
first.

**Implementation note (WebHandler pattern):** every write path always
assigns the Business Entity instance (`FactuurBE`/`FacLijnBE`/`FacLedBE`) to
a local variable before calling a method on it and using its returned
temp-table handle (e.g. `oFactuurBE = NEW FactuurBE(). hResult =
oFactuurBE:GetFactuur(...)`), rather than chaining `NEW FactuurBE():GetX(...)`
inline. The inline form was tried first and intermittently produced a
runtime `3135`/`3140` ("Invalid handle" / "Cannot access the WRITE-JSON
attribute") error when the handler serialized the result - the anonymous
BE instance (and its instance-scoped temp-table) can get garbage collected
before `WRITE-JSON` runs on the handle it returned. Keeping a named
reference to the instance for the lifetime of the call avoids this. Worth
checking `Luna.Web.OfferteHandler` (which does use the inline form for a
few write paths) if any similar handle errors show up there under load.

## Dashboard summary (`/web/dashboard`)
Read-only aggregate over `offerte`, `bon`, `factuur` and `artikel` for the
Luna homepage dashboard: stat cards, a recent-activity feed and open orders
due this week ("productie deze week"). See `Luna.BusinessLogic.DashboardBE`
for the full business rules and field map. There is no dedicated
activity-log or production-stage table in the schema (`bonlijn_productie`
only tracks material reservation per orderlijn) - both features are
derived from existing offerte/bon/factuur data instead.

| Method | Path            | Purpose                    |
|--------|-----------------|-----------------------------|
| GET    | `/web/dashboard` | Returns `statCards` (object), `recentActivity` (array, newest first) and `productionThisWeek` (array). No query params. |

## Bestelorder (`/web/bestelorder`)

`GET /web/bestelorder/{ordnr}/lijn/{lijnnr}/etiket` exposes
[read-only box label context](docs/modules/etiketten.md), independent of the receiving and shipping write flags.
Read access plus 2A inkoopbeheer write operations for the `order` (purchase
order to supplier/leverancier) and `ordlijn` tables. All write operations are
gated behind environment variable `BESTELORDER_WRITES_ENABLED` (default OFF;
returns HTTP `403` when disabled). Real order confirmation (`O -> V`) is
deliberately NOT implemented until duplicate-order protection is approved. See
`Luna.BusinessLogic.BestelorderBE` and `Luna.BusinessLogic.OrdlijnBE` for the
full field map and coexistence rules.

Named "Bestelorder" rather than "Order" throughout this feature (class
names, buffer alias, endpoint path) for two reasons: `ORDER` is an
ABL/SQL-reserved word (`BestelorderBE` uses an explicit `DEFINE BUFFER
bBestelorder FOR order.` alias rather than a bare `order` buffer), and to
avoid confusion with the unrelated, pre-existing `bon`-based "Orders &
Productie" feature (customer sales orders, `Luna.BusinessLogic.BonBE`) -
`order` (purchase orders to suppliers) and `bon` (customer orders) are
different tables.

| Method | Path                                              | Purpose |
|--------|---------------------------------------------------|---------|
| GET    | `/web/bestelorder/config`                         | Returns `{"writesEnabled": boolean}` reflecting `BESTELORDER_WRITES_ENABLED`. |
| GET    | `/web/bestelorder`                                | List, paged. Query params: `levnr` (exact, 0/absent = no filter), `ordnr` (prefix match on the string form, absent = no filter), `naam` (substring match on the leverancier name, case-insensitive, absent = no filter), `sortField` (`ordnr`/`datum`/`naam`/`stempel`, absent/unrecognized falls back to `ordnr`), `sortDir` (`asc`/`desc`, absent/unrecognized falls back to `desc`), `page` (default 1), `pageSize` (default 25, max 200). Response echoes the effective `sortField`/`sortDir`. Defaults to newest `ordnr` first. |
| GET    | `/web/bestelorder/{ordnr}`                        | Get one. 404 if not found, 400 if non-numeric `{ordnr}`. |
| GET    | `/web/bestelorder/{ordnr}/lijn`                   | List the `ordlijn` (purchase order line) rows for this order, ordered by `lijnnr`. Returns `{"items": []}` if a numeric `{ordnr}` doesn't exist; 400 if non-numeric. |
| GET    | `/web/bestelorder/{ordnr}/lijn/{lijnnr}`          | Get one `ordlijn`. 404 if not found, 400 if non-numeric. |
| POST   | `/web/bestelorder`                                | Create a new open (`stempel = "O"`) supplier purchase order + optional `lines`. Allocates `ordnr` as `last ordnr + 1` inside a short transaction with `EXCLUSIVE-LOCK NO-WAIT`. Validates open balance on linked `bonlijn`/`bonlijn_productie`; no automatic rounding. Gated (`403` when off). |
| PUT    | `/web/bestelorder/{ordnr}`                        | Update header fields on an open (`stempel = "O"`) purchase order. Optional `propagateLevDatum: true` updates non-`D` lines matching the previous header `levDatum`. Returns `409` if `stempel != "O"` or locked. Gated (`403` when off). |
| POST   | `/web/bestelorder/{ordnr}/annuleer`               | Cancel a purchase order (`O`, `V`, or `B`): sets header + open lines to `stempel = "D"`, zeroes `te-leveren`, decrements linked `besteld`, adjusts `lever.besteld` & `artikel.besteld-lv` for `V`/`B` backorders, and writes `order-annulatie` + `order-annulijn`. Refuses orders with active `ex_productie`/transit lines. Gated (`403` when off). |
| POST   | `/web/bestelorder/{ordnr}/lijn`                   | Add a line to an open (`stempel = "O"`) purchase order (`lijnnr = last + 1000`, no renumbering). Validates open balance; no automatic rounding. Gated (`403` when off). |
| PUT    | `/web/bestelorder/{ordnr}/lijn/{lijnnr}`          | Update an `ordlijn` IN PLACE on an open (`stempel = "O"`) purchase order (preserves `lijnnr` and `prod_volgnr`). Gated (`403` when off). |
| PUT    | `/web/bestelorder/{ordnr}/lijn/{lijnnr}/leverdatum` | WijzOrd delivery-date update on any non-`D` line (`O`, `V`, `B`): updates `ordlijn.lev-dat` and sets `ordlijn.gewijzigd = true` when changed; leaves `order.lev-dat`, `bonlijn.lev-dat`, stock and `stempel` untouched. Returns `lateForCustomerOrder: true` when a linked open `bonlijn.project-dat < levDatum`. Gated (`403` when off). |
| DELETE | `/web/bestelorder/{ordnr}/lijn/{lijnnr}`          | Delete a non-`D` line from an open (`stempel = "O"`) purchase order, decrementing linked `besteld` and recording `order-annulatie`/`order-annulijn` when `order.volgnr > 0`. Gated (`403` when off). |

Errors are returned as `{"error": {"message": "...", "code": <status>}}`.

Non-numeric `{ordnr}` path segments return `400` on all routes. Unlike
`/web/bon`, invalid list query parameters `levnr`, `page` and `pageSize`
still fall back to no filter or the pagination defaults.

Same pagination approach as `/web/bon`: no exact `totalCount`, the list
response returns `hasMore` and stops scanning as soon as it has gathered one
page + 1 row. `levnr` uses the existing `order-x3` index; an unfiltered list
scans every row in the table (~40k rows in this environment).

Filtering (`ordnr`/`naam`) and sorting on anything but `ordnr` can't use
that early-stop scan directly - `BestelorderBE` stages every matching row
first, then sorts/pages that staged set. Every sort branch is still a
plain static `FOR EACH ... BY ...` (no dynamic queries) - see the class
header and `EmitRow()` in `Luna.BusinessLogic.BestelorderBE` for details.

Notable business rules (see `DashboardBE` class header for the full
reasoning):
- **Open offertes**: latest versie per offnr, not passief/verkocht/verloren,
  AND `datum` within the last 90 days. The date window was added after
  finding that old offerte rows are not consistently marked
  closed in production data - 27457 of 28405 rows matching only the status
  flags were dated before 2025-01-01 (oldest: 2000-02-29), which massively
  overcounted "open" offertes. This 90-day window is a pragmatic choice, not
  a confirmed business definition - revisit with Marc/sales if a more
  reliable "open" indicator surfaces.
- **Lage voorraad**: requires a full scan of ~1.8M `artikel` rows (no index
  on `stock`/`aantal`/`minv`) and can take 45-70s on a cold call. The
  frontend caches this endpoint for 60s (Next.js `revalidate`) so this cost
  isn't paid on every dashboard page load - expect the same latency here on
  a cold call from Bruno. A dedicated index or a precomputed/background
  figure would be the real fix if this becomes a bottleneck.

## Auth-MVP (login/logout)
Sessions use 44 lowercase hexadecimal characters generated from the OpenEdge
cryptographic random source. The client sends the session token in
`X-Auth-Token`, not `Authorization: Bearer`. All DB access
(`gebruiker.Password`, `authenticationToken`) lives exclusively in
`Luna.BusinessLogic.AuthBE`.

| Method | Path         | Purpose                                          |
|--------|--------------|---------------------------------------------------|
| POST   | `/web/login`  | Body `{"kode": "...", "password": "..."}`. 200 with `{token, kode, naam, niveau, everyoneAdminActive, swControle, swProductie, swPlanning, admin, klant, expiresAt}` on success. 400 (empty field), 401 (unknown kode/wrong password, identical generic message), 403 (passief account, after the password check). |
| POST   | `/web/logout` | Requires `X-Auth-Token: <token>` header (not `Authorization` - see deviation note above). 200 `{"message": "Uitgelogd"}` on success, 401 if the token is missing/unknown/expired, 409 if a valid token is locked. Deletes the `authenticationToken` row on success. |

- **Admin levels**: only `gebruiker.niveau` 1 or 2 grants admin capabilities
  in inventory and supplier price-list import, following the LunaV12 scale.
- **Login `admin` / `klant`**: `admin` is true when the kode is in the
  comma-separated `syspara.admin` list (or `AUTH_EVERYONE_ADMIN` is on);
  `klant` is `syspara.klant`. Both are informational and do not change
  server-side rights.
- **`AUTH_EVERYONE_ADMIN` feature flag**: an OS-environment variable read
  fresh (no caching) via `OS-GETENV()` on every `AuthBE:GetEffectiveNiveau()`
  call (used by both `Login()` and `ValidateToken()`), so a flag change
  applies to already-open sessions immediately - no re-login needed. Only
  the exact value `true` (case-insensitive) activates it; anything else,
  including unset, is treated as `false` (fail-closed). When active, every
  login/session gets the hardcoded highest niveau (`1`) regardless of the
  user's actual `gebruiker.niveau`. Must be set in the environment the
  PASOE `MarcTest` agent process itself runs in (e.g. exported before
  `tcman start`) - a PASOE restart is required to pick up a change.
- **Session duration**: fixed 8 hours from login (`expiryDate = NOW + 8
  hours`), no sliding/rolling expiry. `AuthBE:ValidateToken()` (reusable by
  future Business Entities that need an auth check) deletes an expired
  `authenticationToken` row the moment it's found (passive cleanup) - no
  separate scheduled cleanup job.
- **Seed script (`scripts/SeedTestPasswords.p`/`.ps1`)**: sets
  `gebruiker.Password` to a single shared test password on every existing
  `gebruiker` row (~32). Test-only - the password is NOT stored in the repo:
  it is a mandatory parameter (`-TestPassword` on the wrapper) that you
  choose when running the script.
  Deliberately **not** wired into `compile.ps1` or any scheduled task -
  it's a manual, one-off operational script with two independent guards
  against an accidental run against a real database: the `.ps1` wrapper
  refuses to run without an explicit `-Confirm` switch, and the `.p`
  script itself refuses to touch the database without the exact `-param
  CONFIRM` flag. Run it like:
  ```powershell
  powershell -File "Backend\scripts\SeedTestPasswords.ps1" -Confirm -TestPassword "<choose-a-test-password>"
  ```
- **Seed script (`scripts/SeedTestNiveaus.p`/`.ps1`)**: sets
  `gebruiker.niveau` on a small, explicit, NAMED list of test users only —
  `ABNA -> 5` (kept a "gewone gebruiker" test account, not admin),
  `MS -> 1` and `JS -> 2` (simulate the two V12 admin levels) — so per-user
  differences (dashboard/rechten) can be exercised through login. Every
  other `gebruiker` row is left untouched; this is a predictable,
  documentable data fix, **not** a bulk/random reassignment. Same two
  independent guards as `SeedTestPasswords.p`/`.ps1` above (`-Confirm` on
  the wrapper, `-param CONFIRM` on the batch script) and, likewise,
  deliberately **not** wired into `compile.ps1` or any scheduled task. Run
  it like:
  ```powershell
  powershell -File "Backend\scripts\SeedTestNiveaus.ps1" -Confirm
  ```
- **Known infra quirk (see login-auth-ontwerp.md §1.4)**: the standard
  `Authorization` header never reaches `OpenEdge.Web.WebHandler` code in
  this PASOE `MarcTest` configuration - PASOE/Tomcat intercepts it first.
  Confirmed live; use `X-Auth-Token` for any future endpoint that needs to
  read an auth token from a header.

### Login throttling (429)
`AuthBE:Login` refuses a kode after 5 failed attempts within 15 minutes with
`429` and a Dutch message ("Te veel mislukte inlogpogingen. Probeer het over
N minuten opnieuw."). State lives in `Luna.BusinessLogic.LoginThrottle`: one
append-only file per kode (SHA-256 of the upper-cased kode) in
`cache/login-attempts/` (gitignored, shared by all PASOE agents, survives a
restart, stale files swept automatically; I/O problems fail open). Failures
are counted for existing and non-existing kodes alike and the check runs
before the password check, so the response never reveals whether a kode
exists. A successful login clears the counter; `403` (passief) is not counted.
Password hashing proposal (not implemented): `docs/wachtwoord-hashing-voorstel.md`.

## AI Search (`/web/ai-search`)
AI-powered natural-language search over bon/offerte/klant/artikel/factuur/
bestelorder data, using Google Gemini for stage 1 (NL prompt -> structured
intent) and stage 2 (results -> short NL summary). No auth required, same
as the other list endpoints. See `Luna.BusinessLogic.AiSearchBE`'s class
header for the full orchestration and the exact whitelist.

| Method | Path            | Purpose |
|--------|-----------------|---------|
| POST   | `/web/ai-search` | Body `{"prompt": "..."}` (required, non-empty, max 500 chars - `400` otherwise). Always `200` for a search that ran (even with zero results or an ambiguous prompt) - see response shapes below. |

**Config - `GEMINI_API_KEY`:** the Gemini API key is read from the
`GEMINI_API_KEY` OS-environment variable by `Luna.BusinessLogic.
GeminiGateway` (never hardcoded) - same pattern as `AUTH_EVERYONE_ADMIN` in
`Luna.BusinessLogic.AuthBE`. The key is sent in the `x-goog-api-key` request header (not as a `?key=` query parameter, so it never ends up in URLs/logs). Must be set in the environment the PASOE
`MarcTest` agent process itself runs in (e.g. exported before `tcman
start`) - a PASOE restart is required to pick up a new/changed key. If it's
unset (or the Gemini call otherwise fails/times out - 8s timeout), stage 1
fails and the endpoint returns `502` with a fixed Dutch message (see error
table below) - **confirmed live** in this environment (no key configured
here): `POST /web/ai-search` with a normal search prompt returns exactly
`{"error": {"message": "De AI-zoekfunctie is momenteel niet beschikbaar.
Probeer het later opnieuw.", "code": 502}}`.

**Response shapes** (`resultType`: `results` / `no_results` /
`clarification`, all `200 OK`):
```json
{
  "queryText": "...", "resultType": "results", "entity": "bon",
  "intent": { "entity": "bon", "filters": [...], "aggregation": {...}, "confidence": 0.91 },
  "items": [ {...} ], "page": 1, "pageSize": 25, "hasMore": false,
  "summary": "...", "clarificationQuestion": null
}
```
`no_results` and `clarification` are the same shape with `items: []` and
`entity`/`intent`/`summary` set to `null` (clarification) or a
deterministic Dutch "no rows matched" summary with no second Gemini call
(no_results) - see the design contract in the class header.

**Error responses** (real HTTP errors, not part of the shapes above):

| Situation | Status | Message |
|---|---|---|
| Empty/missing `prompt` | 400 | `prompt is required` |
| `prompt` > 500 characters | 400 | `prompt is too long (max 500 characters)` |
| Stage 1 (Gemini NL->intent) fails/times out | 502 | `De AI-zoekfunctie is momenteel niet beschikbaar. Probeer het later opnieuw.` |
| Unexpected internal error | 500 | `Er is een fout opgetreden bij het verwerken van je zoekopdracht.` |
| Method other than POST | 405 | `Method not allowed on /ai-search` |

A stage 2 (summary generation) failure/timeout is **never** a 502 - it
falls back to a deterministic template summary (design contract, see
`AiSearchBE:BuildFallbackSummary`).

**Whitelist (`AiSearchBE:InitWhitelist`)** - hardcoded ABL temp-tables,
**not** a new DB table. An LLM-produced intent is only ever translated into
a DB query through this whitelist and the existing entity Business
Entities' own typed parameters - the model's text never reaches a WHERE
clause. Deliberately scoped to what those BEs already support as filter
parameters today (see the "Divergences from the original design doc" note
in `AiSearchBE`'s class header for the handful of fields the original
architect design listed that aren't wired up yet - e.g. `bon.datum`/
`levDatum`, `offerte.passief`/`verkocht`/`verloren`, and `range` on
`factuur.datum`):

| Entity | Aggregatable fields | Filterable fields (operator, indexed?) |
|---|---|---|
| bon | bedrag | klnr (eq, indexed), bonnr (prefix, indexed), type (eq), naam (contains), geparkeerd (eq), verzonden (eq) |
| offerte | bedrag, btw | klnr (eq, indexed), offnr (prefix, indexed), naam (contains) |
| klant | saldo | klnr (eq, indexed), naam (contains) |
| artikel | voorraad, aankoopprijs, verkoopprijs | artnr (prefix, indexed), groep (eq) - `omschrijving` deliberately NOT whitelisted (existing 15.000-row scan-depth cap/performance hotspot on `ArtikelBE:GetArtikelen`, not to be made worse here) |
| factuur | totaal, nBedrag, totBtw | klnr (eq, indexed), datum (eq only, indexed), projectnr (eq, indexed), naam (contains) |
| bestelorder | bedrag | levnr (eq, indexed), ordnr (prefix), naam (contains) |

Every entity `requiresSelectiveFilter` (at least one filter on an
`indexed` field) and caps `pageSize` at 50 - a prompt that doesn't resolve
to a selective filter, a non-whitelisted entity/field/operator, or a
confidence below `0.6`/an explicit `clarificationNeeded` from Gemini all
produce a `clarification` result rather than ever touching the database.

**`Luna.BusinessLogic.BonBE:GetBonnen`** gained a new `pcVerzonden`
parameter (tri-state `""`/`"true"`/`"false"`, same convention as the
existing `pcGeparkeerd`) so AI Search's flagship "openstaande orders"
example (`geparkeerd = false AND verzonden = false`) is expressible -
additive change, `Luna.Web.BonHandler`'s existing call site now passes
`""` (no `?verzonden=` query param wired there yet, AiSearchBE is the only
caller today).

**Anti-hallucination check:** every number Gemini's stage-2 summary
mentions is checked against the actual server-computed aggregates/sample
data (`AiSearchBE:ValidateSummaryAgainstData`) - a best-effort digit-only
comparison (ignores thousands/decimal punctuation, skips single-digit
tokens), not a mathematically perfect one, but enough to catch a model
inventing a materially different number. Any mismatch discards the
generated summary in favor of the deterministic template.

**Privacy note:** the prompt (stage 1) and a small, already-authorized
data sample - aggregates + up to 20 sample rows, which can include
customer/invoice data (stage 2) - are sent to Google's external Gemini
API (no confirmed EU data residency). This is a deliberate,
product-owner-approved tradeoff for this feature, not an oversight - see
`Luna.BusinessLogic.GeminiGateway`'s class header.

## Pricing engine (Iteratie A, K1-K5) (`/web/pricing/bereken`)
Pure read-only pricing service - does NOT write to `offlijn`/`bonlijn` or
any other table. 1:1 port of the legacy `Include/Prijs.i` procedures
(`CprijsI`/`GprijsI`/`AprijsI`) plus the promotie (`actie`) override
confirmed against 4 independent legacy call sites. See
`Luna.BusinessLogic.PricingEngineBE`'s class header for the full
orchestration, the exact legacy source verified against
(`\<legacy share>\LunaV12\Include\Prijs.i`), and the documented,
feature flags controlling V12 price lookup. The single-article endpoint
defaults to non-group lookup and allows clearance prices.

| Method | Path                     | Purpose |
|--------|--------------------------|---------|
| POST   | `/web/pricing/bereken`   | Body `{"artnr", "klnr", "aantal", "typeKorting", "documentKorting"}` - computes vprijs/aprijs/korting/promotie for one artnr/klnr/aantal/typeKorting combination. |
| POST   | `/web/pricing/formulier` | Authenticated, read-only calculation for `document: "offerte"` or `"bon"`. Takes `klnr`, discount and optional VAT context, plus `regels`; returns priced lines, VAT per code, totals and margin. See `bruno/Pricing/Formulier*.bru`. |

**Request body:**
```json
{
  "artnr": "ART-001",
  "klnr": 10165,
  "aantal": 3,
  "typeKorting": "K1",
  "documentKorting": 0
}
```
`typeKorting` must be one of `K1`-`K5`. K1 defaults to `klant.soort`,
K2 to `klant.soort2`, and both prioritize customer-specific discounts.
Only K4 uses `documentKorting` as a line percentage. K3 and K5 return
zero line discount; the document discount is calculated separately.

**Response 200:**
```json
{
  "artnr": "ART-001", "klnr": 10165, "aantal": 3,
  "vprijs": 84.2, "aprijs": 42.1, "korting": 0,
  "kortingLocked": false, "promotieActief": false,
  "nettoPrijsToegepast": false, "uitverkoopToegepast": false
}
```

**Errors** (same `{"error":{"message","code"}}` envelope as the other
handlers):
- `401` - missing, invalid or expired `X-Auth-Token`; expired session rows are
  not deleted by this endpoint.
- `400` - `typeKorting` not one of `K1`-`K5` (raised in
  `PricingEngineBE:BerekenPrijs`).
- `400` - `klnr`/`aantal`/`artnr` missing or non-numeric where required
  (checked in `PricingHandler`, the thin parsing layer).
- `404` - `artnr` not found in `artikel`.
- `500` - fallback for anything unexpected (no ABL stack trace ever
  reaches the client).

See `bruno/Pricing/` for the request examples and assertions.

## BTW/VAT engine (Iteratie B) (`/web/btw/bereken`)
Pure read-only VAT calculation service - the only DB access is a
`NO-LOCK FIND` on `btw-kode` to resolve a group's percentage. Does not
write to any table. See `Luna.BusinessLogic.BtwBerekeningBE`'s class
header for the full algorithm.

| Method | Path                | Purpose |
|--------|---------------------|---------|
| POST   | `/web/btw/bereken`  | Body `{"regels", "swRegime", "swPrijsRecup", "typeKorting", "documentKortingBedrag", "documentKortingPercentage"}` - groups `regels` by `btwKode` (max 2 unique), applies a document-level discount (K3 fixed amount pro-rata by group share, K5 uniform percentage, or none), then applies each group's btw-kode percentage. |

**Request body:**
```json
{
  "regels": [
    { "btwKode": "21", "bedrag": 100.00, "totaalRecupel": 0 },
    { "btwKode": "6", "bedrag": 50.00, "totaalRecupel": 5.00 }
  ],
  "swRegime": true,
  "swPrijsRecup": true,
  "typeKorting": "K5",
  "documentKortingPercentage": 10,
  "documentKortingBedrag": 0
}
```
`typeKorting` is optional, one of `""` (no discount, default), `"K3"`
(fixed `documentKortingBedrag` deducted from each group when no discount
article is used) or `"K5"` (uniform `documentKortingPercentage` applied
per group before Recupel). When `swRegime` is `false`,
the btw-kode grouping/lookup is skipped entirely: the discount is applied
to the flat sum of all `regels[].bedrag`, followed by enabled Recupel.
`groepen` comes back empty and `totBtw` is always `0`.

**Response 200** (matches the worked example above - 100 @ 21% + 55
(50 + 5 recupel) @ 6% raw basis, 10% K5 discount before Recupel):
```json
{
  "totaal": { "regimeToegepast": true, "totaalBasis": 140.00, "totBtw": 21.90, "totaalInclBtw": 161.90 },
  "groepen": [
    { "btwKode": "21", "percentage": 21, "basis": 90.00, "btwBedrag": 18.90 },
    { "btwKode": "6", "percentage": 6, "basis": 50.00, "btwBedrag": 3.00 }
  ]
}
```

**Errors** (same `{"error":{"message","code"}}` envelope as the other
handlers):
- `400` - malformed JSON body, missing/empty `regels`, `swRegime`/
  `swPrijsRecup` missing or not boolean (checked in `BtwHandler`, the
  thin parsing layer).
- `400` - unrecognized `typeKorting` (not `""`/`K3`/`K5`), or more than 2
  unique `btwKode` values across `regels` (both raised in
  `BtwBerekeningBE:BerekenBtw`).
- `404` - a `btwKode` used by a group does not exist in `btw-kode`
  (raised in `BtwBerekeningBE:FindBtwKodeGroep`).
- `500` - fallback for anything unexpected (no ABL stack trace ever
  reaches the client).

Confirmed live against `MarcTest` 2026-09-27: the worked happy-path
example above (139.50/21.87/161.37), `swRegime: false` flat-totals path,
more than 2 unique `btwKode` values (400), unknown `btwKode` (404), and
an unrecognized `typeKorting` (400) - see `Backend/bruno/Btw/` for the
exact requests/assertions. Standard `btw-kode` rows for `"21"` and `"6"`
already exist in the shared `LunaNew` test database (confirmed via the
live smoke test, not assumed).

**Not yet exercised live in this environment** (no matching test data
found in `LunaNew` at the time of writing - flagging for backend-tester
to set up/locate before signing off on full coverage): a `korting` row
that actually matches one of the 15 hierarchy steps (so `korting > 0` on
the response), an `art_profiel` row for the test artikel (to exercise the
profielgroep-based steps b/g/l), an `art_netto` exact-match row
(`nettoPrijsToegepast: true`), an `artikel.uitverkoop = TRUE` row with a
non-zero `uit-prijs`/`korting` (`uitverkoopToegepast: true` and the
korting early-return), a composite (`artikel.soort = TRUE`) article with
`artlijn` rows (BOM recomputation path in both `BepaalVerkoopprijs` and
`BepaalAankoopprijs`), and an `actie` row with `vdatum <= TODAY <= tdatum`
and a non-zero `vprijs` (`promotieActief: true`, `kortingLocked: true`).
