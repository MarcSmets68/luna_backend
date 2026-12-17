# Pakbon/factuur definitief — MarcTest pilot (7-4/7-5)

## Afkeurrapport boeken — MarcTest pilot (7-9)

In het exclusieve LH-BART-slot, met de afkeurbranch in de dedicated
`C:\Users\Marc\pilots-wt`-worktree en de bestaande Documenten-mapping:

```powershell
& 'C:\Users\Marc\pilots-wt\scripts\pilots\Run-AfkeurBoekenPilot.ps1' -Approval 'Marc-11790-123.206227-1' -CredentialFile 'C:\Users\Marc\.luna-pilot-cred.xml' -OutputDirectory 'C:\Users\Marc\afkeur-7-9-proof'
```

De opdracht compileert, bewaart de vorige workspace-build en start
MarcTest met een tijdelijk rapportpermit. De vaste proef maakt één
synthetisch afkeurrapport (11790, 123.206227, één stuk); ze controleert
preview/PDF/rappel zonder wijzigingen, boekt één keer, eist 409 op de
herhaling, vergelijkt exacte rijen en verifieert de vlag uit plus 403.
Gebruik nooit V12-previews. Bij afgebroken of onduidelijke uitvoering:
inspecteer de bewijsmap en rijen, niet opnieuw uitvoeren of automatisch
opruimen. Permits verlopen na 180 seconden en worden in `finally`
verwijderd.

Maak na `AFKEUR_PILOT_OK` in de webbranch een screenshot van het
verwerkte rapport (Rapportage → Documenten → Afkeurrapport) en het
rappel (0 dagen voor het proefrapport). Herstel daarna de bewaarde build
met `scripts\RestartMarcDev.ps1 -BuildPath <bewijsmap>\previous-build -EnvFile <workspace>\scripts\luna-env.local`.

## Pakbon/factuur

Run from `C:\Users\Marc\pilots-wt` on LH-BART. Agree an exclusive
MarcTest deploy window first. The pilot itself never compiles the backend,
restarts PASOE, opens V12 or contacts production.

```powershell
$wt = 'C:\Users\Marc\pilots-wt'
$envFile = 'C:\LunaWEB - Workspace\luna_backend\scripts\luna-env.local'
$cred = 'C:\Users\Marc\.luna-pilot-cred.xml'
$pilot = Join-Path $wt 'scripts\pilots\Run-HandelsdocumentFinalisePilot.ps1'
powershell.exe -NoProfile -File "$wt\scripts\compile.ps1" -BackendRoot $wt
# Continue only with 0 compile errors and an exclusive MarcTest window.
$env:LUNA_MARCTEST_HANDELSDOCUMENT_PILOT = 'C:\OpenEdge\MarcOepas\conf\handelsdocument-pilot'
New-Item -ItemType Directory -Path $env:LUNA_MARCTEST_HANDELSDOCUMENT_PILOT -Force | Out-Null
# Ensure the permit folder is empty of markers and writable only by trusted local operators.
$env:PAKBON_DEFINITIEF_WRITES_ENABLED = 'false'
$env:FACTUUR_DEFINITIEF_WRITES_ENABLED = 'false'
& "$wt\scripts\RestartMarcDev.ps1" -BuildPath "$wt\build" -EnvFile $envFile
# Existing restart smoke test verifies databaseConnected=true.
& $pilot -FindCandidate -OutputDirectory 'C:\Users\Marc\finalise-find'
# Set $pak and $fac to one synthetic, approved candidate of each type.
& $pilot -Prepare -Paknr $pak -Facnr $fac -OutputDirectory 'C:\Users\Marc\finalise-review'
# Review before.txt with the selected keys; set $approval to the printed SHA-256.
& $pilot -RunApprovedWrite -Paknr $pak -Facnr $fac -CredentialFile $cred -Approval $approval `
    -OutputDirectory 'C:\Users\Marc\finalise-run'
Remove-Item Env:LUNA_MARCTEST_HANDELSDOCUMENT_PILOT
```

Once PASOE is up, the dedicated gate authorises only the selected document
numbers for at most three minutes. The runner checks HTTP 403 before each
route is enabled, books once, proves HTTP 409 and byte-identical after/replay
snapshots, then deletes its permits and checks the flags and HTTP 403 again.
Do not rerun the write after a missing or ambiguous write response: inspect
the evidence and DB rows first. Review exact field values in `before.txt`
and `after.txt`, then take browser screenshots of the new frontend's read-only
previews. Do not preview either fixture in V12.

If there are no suitable open documents, prepare a single synthetic pair on
4500 using the compiled worktree. These fixture steps do not need PASOE or
its write flags. Do not use invoice-number anchors as documents.

```powershell
& $pilot -FindFixtureInputs -OutputDirectory 'C:\Users\Marc\fixture-inputs'
# Set $klant and $artikel to the approved synthetic customer and ordinary stock article.
& $pilot -PlanFixture -Klnr $klant -Artnr $artikel -OutputDirectory 'C:\Users\Marc\fixture-plan'
# Review fixture-plan.txt; set $fixtureApproval to the printed FIXTURE_APPROVAL.
& $pilot -CreateFixture -Klnr $klant -Artnr $artikel -Approval $fixtureApproval `
    -OutputDirectory 'C:\Users\Marc\fixture-create'
```

The approval binds the selected inputs, the original stock values and the
next V12 invoice number. Creation returns the new pakbon and factuur
numbers only after committing both documents and their lines. Keep
`fixture-create\before.txt` and `cleanup.txt`. Then use those keys with
`-Prepare` to obtain the separate finalisation approval. If creation fails
or returns incomplete output, inspect the keyed rows before retrying.

## Pakbon zonder orderbron → factuur

Deze aparte pilot maakt alleen een open EUR-pakbon voor testklant **11790**
met één regel artikel **123.206227** (aantal/restant 1, orderbron 0/0).
Geen bon, reservatie of losse factuur bij setup. Gebruik uitsluitend LH-BART,
MarcTest 8080 en LunaNew test 4500 in een exclusief testvenster.

```powershell
$wt = 'C:\Users\Marc\pilots-wt'
$pilot = Join-Path $wt 'scripts\pilots\Run-PakbonZonderOrderbronPilot.ps1'
$cred = 'C:\Users\Marc\.luna-pilot-cred.xml'
$envFile = 'C:\LunaWEB - Workspace\luna_backend\scripts\luna-env.local'
$evidence = Join-Path 'C:\Users\Marc' ("pakbon-zonder-orderbron-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
powershell.exe -NoProfile -File "$wt\scripts\compile.ps1" -BackendRoot $wt
# Stop bij compileerfouten. Elke stap hieronder vereist een nieuwe uitvoermap.
& $pilot -PlanFixture -OutputDirectory "$evidence-plan"
# Beoordeel fixture-plan.txt; stel $fixtureApproval in op de getoonde FIXTURE_APPROVAL.
& $pilot -CreateFixture -Approval $fixtureApproval -OutputDirectory "$evidence-create"
# Stel $pak in op FIXTURE_PAK. Beoordeel de precieze rijen in created.txt.
& $pilot -Prepare -Paknr $pak -OutputDirectory "$evidence-prepare"
# Beoordeel before.txt; stel $approval in op de getoonde SHA-256.
$env:LUNA_MARCTEST_HANDELSDOCUMENT_PILOT = 'C:\OpenEdge\MarcOepas\conf\handelsdocument-pilot'
New-Item -ItemType Directory -Path $env:LUNA_MARCTEST_HANDELSDOCUMENT_PILOT -Force | Out-Null
# Map leeg van .enabled/.permit-bestanden en alleen schrijfbaar voor bevoegde operators.
# Laat PAKBON_FACTUUR_WRITES_ENABLED ook in het geladen env-bestand uit voor de terugkeer naar main.
$env:PAKBON_FACTUUR_WRITES_ENABLED = 'false'
$env:PAKBON_DEFINITIEF_WRITES_ENABLED = 'false'
$env:FACTUUR_DEFINITIEF_WRITES_ENABLED = 'false'
$env:DOCUMENTEN_WRITES_ENABLED = 'false'
& "$wt\scripts\RestartMarcDev.ps1" -BuildPath "$wt\build" -EnvFile $envFile
# Wacht op de smoke test (tot 360 s); alleen verder met databaseConnected=true.
& $pilot -RunApprovedWrite -Paknr $pak -Approval $approval -CredentialFile $cred -OutputDirectory "$evidence-run"
```

De runner opent eerst `verzendnota.enabled` en `verzendnota-<paknr>.permit`
voor één definitief-POST (200). Pas na de tussenmeting en bronnencheck opent
hij `pakbon-factuur.enabled` en `pakbon-factuur-<paknr>.permit`. Dat permit
geldt alleen voor de directe 3B-factuuractie op die synthetische pakbon
(één regel, verwerken, geen proforma); acties op bestaande facturen krijgen
er geen schrijfrechten door. Bestanden vervallen na 180 s en worden ook bij
falen verwijderd. De runner verwacht 201 en daarna 409 bij de herhaling,
byte-identieke eind- en herhalingssnapshots, vervolgens beide flags uit en
beide POST-routes 403. Start geen nieuwe schrijfactie na onduidelijk bewijs.

Maak na `UNLINKED_PILOT_OK` screenshots in de nieuwe frontend, niet in V12.
Verwijder de pilot-omgevingsvariabele uit de herstartshell en zet MarcTest
terug op het vooraf gecompileerde `main`-build met schrijfvlaggen uit;
controleer daarna `/web/test` en beide configuratie-endpoints. De runner
start PASOE niet zelf en verwijdert de fixture niet; zie `cleanup.txt`.

# 2B-pilots — ontvangst, pick en artikelverzending

## 7-3: Orderbevestiging definitief maken

Start op LH-BART vanaf de vastgelegde pilotbranch. Plan de schrijfrun in een
exclusief MarcTest-venster en coördineer met andere pilotgebruikers. Alleen
LunaNew op testpoort 4500 is toegestaan. Kies voor elke run een nieuwe lokale
bewijsmap buiten git; de snapshots bevatten volledige bon/bonlijn-rijen en
kunnen klantgegevens bevatten.

```powershell
.\scripts\pilots\Run-OrderbevestigingFinalisePilot.ps1 -FindCandidate `
  -OutputDirectory 'C:\Users\Marc\7-3-kandidaat'
```

Deze preflight compileert in een afzonderlijke worktree en verandert niets
aan MarcTest of aan de DB. Geef eventueel `-Bonnr` op om één specifieke bon te
controleren. Beoordeel de exacte oude en verwachte waarden in `candidate.json`
en de cutover-signalen hieronder vóór goedkeuring; de pilot filtert niet op
webherkomst of bestaande productieregels.
De kandidaatselectie verkiest een positieve `klant.besteld`-delta boven
nul. Nul is alleen toegestaan bij `nettofac = 0`; bij gelijke voorkeur
krijgen samengestelde artikelen en hold-regels voorrang. De pilot blijft
beperkt tot EUR; V12 gebruikt geen EUR-terugval bij een lege muntcode.
`candidate-abl.txt` telt afwijzingen en toont waar beschikbaar de
`nettofac` van voorbeelden. De gekozen `nettofac` staat ook in
`candidate.json` en `report.txt`.

`-FindCandidate` schrijft ook `cutover-reconciliation.json`; gebruik
`-ListCutover` om alleen die lijst te maken. Voeg de beoordeelde lijst als
cutoverpunt toe aan de PR, zonder rijen te corrigeren. Ze bevat bonnr,
lijnnr, artnr en hoeveelheden voor open bons met een positieve gereserveerde
hoeveelheid op de bonlijn of productieregel. Die velden worden ook door
andere flows gevuld (waaronder V12); `webbonnr` verwijst naar een portalorder,
niet naar deze web-CRUD. Het rapport bewijst daarom geen herkomst of bedrag
in de gedeelde artikeltellers en kan eerdere boekingen missen als het
reserveringssignaal inmiddels is gewijzigd of verwijderd. Een match is
aanleiding tot controle, geen automatische correctie of bewijs van dubbeltelling.

Bij een fout kan dezelfde goedgekeurde finalisatie eerst in batch getest worden:

```powershell
.\scripts\pilots\Run-OrderbevestigingFinalisePilot.ps1 -DryRun `
  -Bonnr <goedgekeurd-bonnr> -Approval '<approval uit report.txt>' `
  -OutputDirectory 'C:\Users\Marc\7-3-dryrun'
```

`-DryRun` wijzigt MarcTest niet. Het draait de Business Entity rechtstreeks
op LunaNew test 4500 binnen een transactie die altijd wordt teruggedraaid.
Het neemt kort dezelfde DB-locks als echte finalisatie; voer het alleen uit
voor een goedgekeurde testbon. Zie `dryrun-abl.txt` voor het resultaat of de
ABL-foutmeldingen en callstack; bij succes vergelijkt het script de snapshots.

```powershell
.\scripts\pilots\Run-OrderbevestigingFinalisePilot.ps1 -RunApprovedWrite `
  -Bonnr <goedgekeurd-bonnr> -Approval '<approval uit report.txt>' `
  -CredentialFile 'C:\Users\Marc\.luna-pilot-cred.xml' `
  -OutputDirectory 'C:\Users\Marc\7-3-bewijs'
```

Deze run gebruikt aparte worktrees voor pilot en main, en herstelt na de
POST-/PUT-403-controles de tijdelijke mapping en main. De goedkeuring koppelt
de write aan de exacte momentopname, ook onder lock. Zie `report.txt`,
`before.json`, `after.json` en `after-duplicate.json`. HTTP-responsen staan
ook in `http-NNN.txt` en het rapport, behalve de loginbody (bevat mogelijk
een token). Onverwachte finalisatiefouten staan met ABL-details in het
MarcTest-agentlog. Bij een onbekende
POST-uitkomst niet opnieuw proberen: eerst de rijen lezen. Een cleanup-fout
vereist onmiddellijk controle van MarcTest en de writeflag door de operator.

## 7: Documenten alleen lezen

### 7-8: Aanmaningen op LunaNew testpoort 4500

- Draai eerst `7-aanmaning-gebruik.p` met `_progres.exe -b -p <proc> -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8`.
  Uitvoer is alleen aggregaten (11790 apart); datums en markeringen bewijzen
  geen daadwerkelijke verzending. Open geen V12-scherm.
- `Run-AanmaningStap1.ps1` bundelt compile en gebruikscheck in een aparte worktree;
  het script herstart MarcTest niet. Bekijk de tellingen voordat je verdergaat.
- Alleen in een exclusief MarcTest-slot: `Run-AanmaningStap2.ps1 -DispatchBevestigd`
  laadt de geteste worktreebuild, gebruikt alleen 11790 en herstelt in de
  `finally` de eerdere build en configuratie. Gebruik desgewenst
  `-BrowserWindowSeconds 45` om na de pilot, met writes uit, live
  read-only browserevidence vast te leggen vóór herstel.
- Stap 2 kiest eerst een geschikte bestaande AN1/AN2-bron, met maximaal vijf
  onbetaalde posten. Zonder bron maakt het voor 11790 één open, niet-geboekte
  testfactuur zonder datum, munt of regels, één onbetaalde EUR 1-post en één
  niet-proforma bellijstpost met AN1 vervallen sinds gisteren. Het vrije
  nummer komt uit 117900–117919, onder het bestaande maximum. De drie
  testrecords blijven staan als bewijs; er is geen herstelwrite.
- Draai `Run-AanmaningPilot.ps1 -Facnr <nr> -Niveau <1|2> -CredentialFile <xml> -PilotDirectory <map> -OutputDirectory <bewijsmap>`
  zonder approval voor de selectie en exacte before-velden. Voer na de
  review en bevestigde synthetische dispatch opnieuw uit met een nieuwe
  bewijsmap en `-Approval <hash> -DispatchBevestigd`. De write geldt alleen
  voor 11790; de pilot slaat de before/after-velden en duplicate-409 op
  en verifieert dat writes in de `finally` weer uit staan. Geen herstelwrite
  of automatisch opnieuw versturen wanneer de uitkomst onbekend is.
- Leg ook een browserscreenshot vast en herstel de vorige MarcTest-build en
  configuratie binnen hetzelfde slot.

1. Plan een exclusief MarcTest-venster (geen parallelle deploy of V12-test).
   Maak een aparte worktree van de backend-branch op LH-BART, buiten
   `C:\actions-runner` en zonder `scripts\luna-env.local`. Controleer
   `AppServer.SessMgr.MarcTest` in `C:\OpenEdge\MarcOepas\conf\openedge.properties`:
   uitsluitend LunaNew op `lhdc01:4500`. Stop bij afwijking.
2. Draai `powershell.exe -NoProfile -File .\scripts\compile.ps1` vanuit de
   worktree. Test de PDF-renderer daarna zonder DB. De tijdelijke ABL-wrapper
   zet `PROPATH` in de sessie; `_progres -b` neemt de omgevingsvariabele op
   LH-BART niet over:

   ```powershell
   $wrapper = Join-Path $env:TEMP ("luna-documenten-pdf-{0}.p" -f [guid]::NewGuid())
   @'
   PROPATH = ENTRY(1, SESSION:PARAMETER, "|") + "," + PROPATH.
   RUN VALUE(ENTRY(2, SESSION:PARAMETER, "|")).
   '@ | Set-Content -LiteralPath $wrapper -Encoding ASCII
   try {
       & 'C:\Progress\OpenEdge\bin\_progres.exe' -b -p $wrapper `
           -param "$PWD\build|$PWD\scripts\pilots\7-documenten-pdf-test.p" `
           -cpinternal UTF-8 -cpstream UTF-8
   } finally {
       Remove-Item -LiteralPath $wrapper
   }
   ```

   Verwacht `DOCUMENTEN_PDF_TEST_OK`.
3. Maak buiten git een byte-identieke back-up van `openedge.properties`.
   Laat de LH-BART-operator onder `[MarcTest.ROOT.WEB]` de eerstvolgende
   vrije mapping aanbrengen, met behoud van encoding en CRLF:
   `handler38=Luna.Web.DocumentenHandler: /documenten` als 38 nog vrij is.
   Laat 36 en 37 staan. Deploy vanuit de worktree met
   `.\scripts\RestartMarcDev.ps1 -BuildPath "$PWD\build"`. De pilot zelf
   wijzigt de configuratie niet; hij controleert mapping, DB, PID en
   r-code-hashes.
4. Kies bestaande, afgeschermde testdocumenten voor de zeven vereiste types;
   kies waar mogelijk O, een ongevalideerde pakbon en een klant met
   onbetaalde betaalregels. Gebruik V12 Scherm **niet**. Zoek sleutels en
   aantallen voor de 7-1 werklijst met de lees-only kandidaatzoeker:

   ```powershell
   & 'C:\Progress\OpenEdge\bin\_progres.exe' -b -p "$PWD\scripts\pilots\7-documenten-kandidaten.p" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8
   ```

   Neem per vereist type één van de getoonde kandidaten. Laat `-ProformaNr`
   en `-AflevernotaNr` weg als er geen fixtures zijn; voeg ze anders toe met
   respectievelijk `proforma.facnr` en `levering.bonnr`. Aanmaning gebruikt
   `klant.klnr`, offerte beide sleutels.

   ```powershell
   .\scripts\pilots\Run-DocumentenReadOnlyPilot.ps1 `
     -CredentialFile 'C:\Users\Marc\.luna-pilot-cred.xml' `
     -Offnr <offnr> -Versie <versie> -Bonnr <bonnr> -Paknr <paknr> `
     -Facnr <facnr> -Ordnr <ordnr> -AanmaningKlnr <klnr> -AfkeurRapnr <rapnr> `
     -OutputDirectory 'C:\Users\Marc\luna-documenten-bewijs'
   ```

   Voor weggelaten types bevestigen beide NO-LOCK-snapshots dat sleutel
   `999999999` niet bestaat. De pilot vereist daarna JSON HTTP 404 voor
   preview en PDF en schrijft `geen fixture op 4500` in `summary.txt`.
5. Verwacht één PDF per opgegeven document (zeven tot negen), de eventuele
   JSON 404-responsen en een leeg `diff.txt` tussen `before.txt` en
   `after.txt` (25 tabellen, geselecteerde documenten en gekoppelde
   regels/klanten/leveranciers/artikelen; geen integrale DB-checksum).
   Login maakt een sessie **vóór** de eerste snapshot. Open de PDF's in een
   viewer en controleer daadwerkelijk de inhoud, en toon de frontend tegen
   deze PASOE. Publiceer geen echte klant- of betaalgegevens. Verifieer
   de GET-contracten via Bruno met dezelfde fixtures. Bij een onverwacht
   verschil, compilefout of ontbrekende route: stop; wijzig geen fixtures.
6. Na bewijs: herstel de vorige mapping in overleg met de operator en
   deploy de afgesproken build terug vanuit de aparte main-worktree;
   controleer opnieuw `/web/test`.

### Open orderbevestigingen: bewijs vóór en na

`Run-OpenBonTotalsProof.ps1 -ExclusiveMarcTestWindow` bewaart de JSON en
PDF voor de drie orderfixtures eerst op de draaiende main, en daarna op
de kandidaat. De pilot gebruikt de overige fixtures van `run3` voor de
25-tabellensnapshot per bon, vereist een lege `diff.txt` en zet main
terug, ook als een controle faalt. Handler38 moet al aanwezig zijn. Bewaar
de uitvoer onder `C:\Users\Marc\docs-bewijs\open-bon-totalen` privé. Een
herhaling kiest een nieuwe map met suffix en behoudt de vorige logs.

### Afgesproken eindrun (run5, één Local Hands-opdracht)

Wacht tot de labels-test en andere MarcTest-operators het venster hebben
vrijgegeven. Start in Git Bash op LH-BART, met Windows PowerShell 5.1 en
Node.js en `npx.cmd` op PATH (de runner gebruikt Bruno CLI v4.4.0):

```bash
powershell.exe -NoProfile -Command '$ErrorActionPreference = "Stop"; Set-Location "C:\Users\Marc\docs-wt"; if (@(git status --porcelain).Count -ne 0 -or $LASTEXITCODE -ne 0) { throw "Expected clean docs-wt" }; git fetch origin devin/1796891499-documenten-encoding; if ($LASTEXITCODE -ne 0) { throw "Fetch failed" }; git switch --detach FETCH_HEAD; if ($LASTEXITCODE -ne 0) { throw "Checkout failed" }; & ".\scripts\pilots\Run-DocumentenFinalLive.ps1" -ExclusiveMarcTestWindow'
```

Kies met `-RunName` een nieuwe naam als er al bewijs voor `run5` bestaat. De run hergebruikt de
sleutels uit de privé-JSON van `docs-bewijs\run3`.
Een bestaande factuur met korting, Recupel en voorschot wordt indien gevonden
aan dezelfde snapshot toegevoegd en in beide prijslayouts getest. Bruno
draait vóór de tweede snapshot; alleen de eerder bevestigde afwezige
fixtures mogen 404 geven. De bestaande login maakt vooraf een sessietoken;
de vergelijking geldt voor de document-GETs en de 25 gesnapshotte tabellen.
`run5` bevat de onbewerkte werklijst/preview-JSON, PDF's, snapshots en het
Bruno-rapport zonder headers en bodies. De runner controleert de Franse
accenten in de preview. Als extra controle bewaart hij de JSON van GET
`/web/lakproduktie` vóór en na de deploy en vergelijkt hij de aanwezigheid
van het middenpunt in `groepeerKleur` en van mojibake. Deze GET kan de
bestandscache vullen, maar schrijft niet naar de database; de extra login
maakt vóór de vergelijking een sessietoken. Het middenpunt wordt in ABL via
`CHR(183)` gemaakt en de GET kan bestaande cachedata teruggeven. Dit is dus
een regressiecontrole van de weergave, geen tweede test van UTF-8-bronliterals.

Een bestaande exacte handler38 blijft ongewijzigd. Bij een nieuwe mapping
blijft de originele instellingenback-up buiten de bewijsmap bewaard.
De runner bouwt vooraf de afgesproken `origin/main` op `718c6aa` in een
aparte worktree. Na de pilot zet hij die build terug op de gebruikelijke
MarcTest PROPATH, ook als een bewijscontrole faalt. Hij laat handler38 staan,
wacht op een bevestigde LunaNew-verbinding en controleert de offertewerklijst
met de pilotlogin. Op deze main-build kunnen accenten nog verkeerd
verschijnen; de UTF-8-pin zit alleen in de follow-up.
Behandel `run5` als privé en kopieer geen instellingenback-up mee.

Gebruik deze bestanden alleen op LH-BART met LunaNew **testpoort 4500**. Start
de PowerShell-pilots zonder `-RunApprovedWrite` voor de alleen-lezen preflight.
Elke pilot zoekt zijn ABL-snapshot naast het script via `$PSScriptRoot` en
schrijft daar ook het lokale logbestand. Commit de logbestanden niet.

## 7-10: leesproef etiketten

Compileer de featurebranch op LH-BART met `scripts/compile.ps1`. Installeer de build
op MarcTest met `scripts/RestartMarcDev.ps1 -BuildPath` en het omgevingsbestand
uit de vaste workspace; gebruik een aparte pilotworktree. Houd andere pilots,
deployments en gebruikerswijzigingen buiten het meetvenster.

```powershell
& 'C:\Progress\OpenEdge\bin\_progres.exe' -b -p "$PWD\scripts\pilots\7-etiketten-kandidaten.p" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8
.\scripts\pilots\Run-EtikettenReadOnly.ps1 -RecupelArtnr '<RecupelArtnr>' `
  -ZonderRecupelArtnr '<ZonderRecupelArtnr>' -Ordnr <Ordnr> -Lijnnr <Lijnnr> `
  -CredentialFile 'C:\Users\Marc\.luna-pilot-cred.xml' -EvidenceDirectory 'C:\Users\Marc\etiketten-evidence'
```

De login maakt één sessietoken aan **vóór** de nulmeting; er is geen logout.
Na de nulmeting zijn er alleen GETs. De voor-/nameting bevat SHA-1-hashes
van de betrokken rijen, inclusief barcode- en klantgegevens, en het aantal
sessietokens. Ze vergelijkt create/update/delete voor het gemeten
`_TableStat`-bereik én voor de gehele database (`_ActRecord`), onafhankelijk
van het ingestelde tabelbereik. Het script stopt bij enig verschil, ook als
een andere sessie de wijziging heeft veroorzaakt, of als een snapshot meer
dan 30 seconden duurt. Houd de onbewerkte JSON lokaal:
het bestelregeletiket bevat klantgegevens.

### Eén LH-BART-opdracht voor het etikettenbewijs

Start in Local Hands Git Bash, ingelogd op de interactieve Windows-desktop als
de gebruiker van het DPAPI-bestand. Stem het MarcTest-venster af met de andere
sessies. Gebruik de bestaande backend- en frontend-pilotworktrees.

```bash
wt=/c/Users/Marc/pilots-wt; test -z "$(git -C "$wt" status --porcelain)" && git -C "$wt" fetch origin devin/1796832665-label-pdfs && git -C "$wt" switch --detach FETCH_HEAD && powershell.exe -NoProfile -ExecutionPolicy Bypass -File 'C:\Users\Marc\pilots-wt\scripts\pilots\Run-EtikettenBewijs.ps1' -EvidenceDirectory 'C:\Users\Marc\etiketten-bewijs'
```

Iedere uitvoering schrijft naar een nieuwe submap. De runner hergebruikt de
frontend-installatie als `npm ls --depth=0` slaagt en wacht vóór de deployment
op een lokaal inactieve GitHub Actions-worker; lokaal wachten ziet geen nog
niet toegewezen jobs. Het script controleert de MarcTest-listener, configuratie
en label-r-code rond de browsercontrole; een wissel maakt het bewijs ongeldig.
De API-snapshot meet alleen het venster rond de drie GETs, niet de logins.
De browser gebruikt expliciet `API_BASE_URL=http://localhost:8080/web` en
`AUTH_COOKIE_SECURE=false` voor localhost, zonder frontend-envbestanden te lezen.
MarcTest blijft na afloop op deze build met ontvangst/pick/verzending uit.

Open `manifest.json` na afloop. `private\` bevat de logs, ruwe JSON, UI-shots
en PDF's; deel ze niet. `share\` bevat uitsluitend vergelijkingen op gelijke
mediamaten; controleer ze visueel voordat je ze deelt. Het klantblok wordt met
een ondoorzichtig masker afgedekt. De actuele artikelmedia volgen de database:
de andere maat wordt niet geforceerd en een verzendoptie wordt alleen gebruikt
als de bestaande fixture daar zichtbaar is. V12 gebruikt alleen zijn eigen
afdrukvoorbeeld: er gaat geen taak naar de Windows-wachtrij. De runner
probeert alle vijf de labels. Ontbrekende vergelijkingen geven een foutstatus.

Zijn de browser-PDF's al opgeslagen, geef dan `-ResumeEvidenceDirectory
<bestaande uitvoermap>` in plaats van `-EvidenceDirectory` mee. Deze optie
slaat alle MarcTest-, aanmeld- en browserstappen over. Ze leest de bestaande
PDF's uit `private\`, start V12 rechtstreeks tegen LunaNew-testpoort 4500 en
schrijft een nieuwe `resume-v12-*`-submap met vergelijkingen en een manifest.
Het oorspronkelijke bewijs blijft ongewijzigd.

### V12-referenties vanaf dezelfde testfixtures

Start op het interactieve Windows-bureaublad van LH-BART, vanuit de
pilotworktree. De 32-bit OpenEdge-installatie is alleen runtime: de runner
compileert de driver en launcher met `C:\Progress\OpenEdge\bin\prowin.exe`.
De 64-bit compiler gebruikt een tijdelijke INI met alleen `[Fonts]` en
`[Colors]` uit `LunaNew32.ini`; de V12-instellingen voor DLC en PROPATH
worden niet overgenomen. De uitvoer toont zowel de exitcode (indien
beschikbaar) als de aanwezigheid van de succesmarker.
Hij meldt welke V12-afhankelijkheden al als r-code bestaan en compileert
ontbrekende r-code vanuit bron naar een tijdelijke map, nooit naar `O:\LunaV12`.
Beide stappen gebruiken LunaNew op poort 4500 en ISO8859-15. De runner toont
beide OpenEdge-versies. De 32-bit batchclient moet de nieuwe launcher en
driver daadwerkelijk kunnen laden en de r-code van de afhankelijkheden
kunnen lezen. Bij OpenEdge-fout 2888 (verkeerde r-codeversie) probeert de
runner in dezelfde uitvoering de broncode via de 64-bit `prowin.exe`.
Andere preflightfouten stoppen de run vóór de labelstarts. Bij een geslaagde
32-bit preflight gebruikt hij `prowin32.exe`. Beide labelclients draaien
zonder `-b`; `VsPrint8.w` gebruikt een Windows ActiveX-printcontrol en zijn
`VsPrint8.wrx`. Bij een timeout bewaart de automatische runner per
zichtbaar venster van zijn eigen V12-proces een PrintWindow-poging onder
`private\v12-*-timeout-*`, voordat hij dat proces stopt.
Elke start staat met argumenten en exitcode in het manifest. Bij fouten
toont de runner de staarten van het clientlog en de bijbehorende tijdelijke
diagnostiek direct in de uitvoer; deel deze ruwe bestanden niet in de PR.
De driver wijzigt geen V12-bronbestanden, draait geen ontvangst en start
`LstLabel.w` niet. Gebruik nooit `nstart.pf`: dat start een productieverbinding.

De originele procedures kiezen de DYMO-papierinstellingen. Een tijdelijke
kopie van `VsPrint8.w` toont na `EndDoc` het afdrukvoorbeeld op 100%, zonder
afdrukopdracht. Bron en r-code op `O:\LunaV12` blijven ongewijzigd.
De runner gebruikt PrintWindow voor de VSPrinter-control van het eigen proces,
meet de DPI van dat venster, snijdt de pagina uit en sluit het voorbeeld.
De control, uitsnede en oorspronkelijke paginamaten (twips) blijven onder
`private\`. Alleen bij overeenkomende mediamaten schaalt de runner de uitsnede
naar het 203-DPI raster van de browser-PDF. Dat voegt geen detail toe aan het
afdrukvoorbeeld. Controleer de uitsnede en barcodefonts voordat je het deelt.

De doosreferentie gebruikt de bestaande bestelde hoeveelheid voor regel
2169063/2000 (één doos) en de magazijnlocatie van bon 2177618; dit is geen
nieuwe ontvangst. Gebruik diezelfde hoeveelheid in de browservergelijking.
De prijsreferentie opent alleen `LstPrijsEtiket.w` en gebruikt de knop die
`rapport` → `rapport-prijs` uitvoert, met exact één artikel in het bereik.

## Ontvangst, pick en artikelverzending

| PowerShell-pilot | Alleen-lezen ABL-snapshot | Doel |
|---|---|---|
| `Run-OntvangstPilot.ps1` | `2b-ontvangst-snapshot.p` | Eén eenheid ontvangen op de opgegeven bestelregel. |
| `Run-PickPilot.ps1` | `2b-pick-snapshot.p` | De opgegeven pakbon valideren voor de getoetste pickvariant. |
| `Run-VerzendingPilot.ps1` | `2b-verzending-snapshot.p` | De vastgelegde verzendregel voor 2169045/5000 verwerken. De snapshot toont ook de latere ontvangstfactor. |

Voorbeelden van alleen-lezen preflights vanuit deze map:

```powershell
.\Run-OntvangstPilot.ps1 -Ordnr 2169084 -Lijnnr 5000 -VerwachtOpen 20
.\Run-PickPilot.ps1 -Paknr 2164277
.\Run-VerzendingPilot.ps1
```

De voorbeelden verwijzen naar eerdere pilotdoelen; na verwerking kan de
preflight terecht stoppen. Gebruik `-RunApprovedWrite` pas na een geslaagde
preflight en Marcs expliciete goedkeuring van de exacte regel of pakbon,
hoeveelheid en effecten. Geef de gevraagde `APPROVE`-tekst exact op.
Houd MarcTest vrij van andere pilots en deployments tijdens de schrijfproef.
Gebruik een aparte worktree op vertrouwde `main`, buiten de CI-checkout.
De pilots gebruiken de restart- en loader-scripts uit dezelfde worktree en
controleren hun hashes. Het bestaande MarcTest-configuratiebestand en de
gecompileerde build blijven op hun vaste locaties. Maak geen
`scripts/luna-env.local` in de pilotworktree en werk de worktree niet bij
tijdens een pilot.

```powershell
git fetch origin
git worktree add -b pilots-main C:\Users\Marc\pilots-wt origin/main
git -C C:\Users\Marc\pilots-wt pull --ff-only
Set-Location C:\Users\Marc\pilots-wt\scripts\pilots
```

Als de pilotfix nog niet op `main` staat, gebruik dan een aparte worktree
met de gecontroleerde pilotcommit; gebruik nooit de CI-checkout.
De pilot controleert de identieke herhaling (409) en verifieert daarna dat
schrijven weer uitstaat (403).

Zonder interactieve invoer: geef `-Approval '<exacte APPROVE-tekst>'` en
`-CredentialFile "$HOME\.luna-pilot-cred.xml"` op naast `-RunApprovedWrite`.
Maak het inlogbestand vooraf op LH-BART aan onder hetzelfde Windows-account
dat de pilot uitvoert:

```powershell
Get-Credential | Export-Clixml "$HOME\.luna-pilot-cred.xml"
```

Gebruik de MarcTest-gebruikerscode als gebruikersnaam. Windows beveiligt het
wachtwoord met DPAPI voor die gebruiker op die machine. Bewaar het bestand
buiten de repository. Zonder deze opties blijven de prompts beschikbaar.

## 3B-2: F01 factuur uit één pakbon

Alleen op LH-BART. De standaardaanroep is alleen-lezen: geef het echte
synthetische F01-pakbonnummer door nadat dit is klaargezet op LunaNew 4500.
Het script verwacht een gevalideerde pakbon V/B met twee gewone regels
(restant 2 en 1), geldige order-/orderregelbron, EUR en geen bestaande
factuur, proforma of voorschot. Het retourneert de exacte goedkeuringstekst.
Er is geen vooraf geïdentificeerd echt pakbonnummer in deze wijziging.

Zoek desgewenst eerst maximaal vijf kandidaten op LH-BART. De zoeker bekijkt
de 250 recentste mogelijke pakbonkoppen, controleert de F01-regels en sorteert
de twee-regelkandidaten op geschat nettobedrag in EUR (hoeveelheid × stukprijs
na lijnkorting, zonder btw). De uitkomst vervangt de preflight niet.

```powershell
& 'C:\Progress\OpenEdge\bin\_progres.exe' -b -p "$PWD\scripts\pilots\3b-factuur-kandidaten.p" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8
.\scripts\pilots\Run-FactuurUitPakbonPilot.ps1 -Paknr <F01-paknr>
.\scripts\pilots\Run-FactuurUitPakbonPilot.ps1 -CheckWritesDisabled -CredentialFile "<pad-naar-encrypted-PSCredential.xml>"
.\scripts\pilots\Run-FactuurUitPakbonPilot.ps1 -Paknr <F01-paknr> -RunApprovedWrite -CredentialFile "<pad-naar-encrypted-PSCredential.xml>" -Approval "<exacte Preflight passed-tekst na de dubbele punt>"
```

Controleer HTTP 403 terwijl de pilotbranch al draait maar de vlag nog **uit**
staat. Deze controle leest eerst de configuratie en stuurt dan een
geauthenticeerde factuur-POST zonder bronregels. Ook met de vlag aan kan dit
payload geen factuur maken: de selectie wordt vóór de transactie geweigerd.
De controle werkt niet op een build zonder de 3B-route.

Compileer de pilotbranch in een aparte worktree. Gebruik bij een goedgekeurde
deploy `RestartMarcDev.ps1 -BuildPath <worktree>\build` uit **diezelfde
worktree**, niet uit de CI-runnercheckout. Bij `-BuildPath` leest het
deployscript de vlag uit `scripts\luna-env.local` in de MarcTest-workspace,
naast de gedeployde `build`. Herstel het env-bestand na de proef en zet de
afgesproken build terug. De pilot zelf compileert, deployt of herstart niets.

De schrijfrun vereist een reeds goedgekeurde deploy met
`PAKBON_FACTUUR_WRITES_ENABLED=true`; hij herstart of deployt niets. De enige
3B-write is één POST opslaan + verwerken. Verwacht: factuur V, twee
faclijnen met `paknr/plijnnr/bonnr/blijnnr`, betaalrij met open saldo,
bellijst, klant `to-boekhouding=true`, paklijnrestanten 0 en stempel D,
pakbon D met `facnr` en gekoppelde orderkoppen met `facnr`. De
afhaallijst wordt afgehandeld indien de installatie dat gebruikt. Geen
extra stock- of orderregelafboeking. De postcheck vereist exact twee
faclijnen van type `P` met de verwachte pakbon, paklijnnummers en
hoeveelheden, een niet-proforma-bellijst voor dezelfde klant en een
betaalsaldo gelijk aan het factuurbedrag. Hij controleert ook de orderkoplinks
en een steekproef van stock- en orderregelvelden. Herhaal de POST niet na een
fout of timeout.

## 4-1 en 4-5: project en plaatsing

Alleen door de eigenaar op LH-BART tegen LunaNew **TEST 4500**, met de
uitgerolde deel-4-code op MarcTest, in een aparte pilot-worktree zonder eigen
`luna-env.local`. Reserveer MarcTest: geen parallelle pilots, V12-invoer of
merges/deploys. De pilot deployt niets. De standaardmodus doet alleen de
configuratie-, GET- en ABL-snapshotcontroles. De finder toont maximaal vijf
bestaande, niet-geblokkeerde Belgische testklanten met naam, straat,
viercijferige postcode en gemeente ingevuld. Kies zelf een klant die voor de
test gebruikt mag worden; geen vooraf aangemaakte klant nodig. De pilot
hercontroleert de voorwaarden met `NO-LOCK` voor de gekozen `-Klnr`.

Start in de lokale Git-checkout op LH-BART; kies één worktree, vóór of na merge.
```powershell
git fetch origin
# Vóór merge (alleen 'worktree add' bij het eerste gebruik):
git worktree add --detach C:\Users\Marc\pilots-wt origin/devin/1796814018-piece4-project-plaatsing
Set-Location C:\Users\Marc\pilots-wt
# Of na merge (gebruik de uitrol via main als die al is afgerond):
# git worktree add --detach C:\Users\Marc\main-wt origin/main
# Set-Location C:\Users\Marc\main-wt

.\scripts\Set-MarcTestProjectPlaatsingMapping.ps1
.\scripts\Set-MarcTestProjectPlaatsingMapping.ps1 -Apply -WhatIf
.\scripts\Set-MarcTestProjectPlaatsingMapping.ps1 -Apply
.\scripts\compile.ps1
.\scripts\RestartMarcDev.ps1 -BuildPath (Resolve-Path .\build).Path

& 'C:\Progress\OpenEdge\bin\_progres.exe' -b -p (Resolve-Path .\scripts\pilots\4-project-plaatsing-kandidaten.p).Path -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8
$klnr = [int](Read-Host 'Gekozen klantnummer uit de finder')
.\scripts\pilots\Run-ProjectPlaatsingPilot.ps1 -Klnr $klnr
# Pas na expliciet akkoord voor deze klant en effecten:
.\scripts\pilots\Run-ProjectPlaatsingPilot.ps1 -Klnr $klnr -RunApprovedWrite -CredentialFile "$HOME\.luna-pilot-cred.xml" -Approval "APPROVE CREATE PROJECT AND PLAATSING FOR $klnr"
```

Stop bij een fout. Werk een al bestaande, schone detached worktree vooraf bij
met `git switch --detach origin/main` of de gekozen branch-ref; nooit tijdens
een pilot. Wacht na een merge tot de CI-deploy is afgerond voordat je test.
Sla compile/deploy over als precies deze main-build al is uitgerold en de
mapping niets heeft gewijzigd. Als alleen de mapping na de CI-deploy is
gewijzigd, is een restart van diezelfde build voldoende.

Het goedgekeurde pad logt lokaal in, controleert de uitgeschakelde beginsituatie
en start de bestaande build tijdelijk met de vlag aan. Het maakt één project
met referentie `SWF PIECE4 F01` (contacten 1/2; uurregels 1/2) en één gratis
plaatsing (`SWF Testwerf 1`, Facturatie ok; notities 1000/2000) voor die klant.
De eigen V12-reeksen wijzen de nieuwe nummers toe en de pilot drukt de
werkelijk aangemaakte nummers af. Geen wijziging van bestaande dossiers,
bonnen, facturen, voorraad, mail, shares of print. Beide saves zijn afzonderlijke
transacties: na uitval tussen de twee kan het project al bestaan. Niet opnieuw
starten zonder controle. Beide herstarts wachten op `/web/test` met
`databaseConnected=true` voor LunaNew. De afsluitstap herstart dezelfde build
met writes uit en verwacht HTTP 403 op beide POST- en PUT-routes. Als het
herstel faalt, blijft de oorspronkelijke fout zichtbaar naast de herstelmelding.

Als herstel niet bevestigd is: houd MarcTest gereserveerd, controleer dat de
deployed `scripts/luna-env.local` de vlag niet aan zet, en voer uit vanuit
dezelfde pilot-worktree (geen eigen `scripts/luna-env.local`):

```powershell
.\scripts\RestartMarcDev.ps1 -EnvFile 'C:\LunaWEB - Workspace\luna_backend\scripts\luna-env.local' -ProjectPlaatsingWritesEnabled false
# Wacht op HTTP 200 en databaseConnected=true:
Invoke-RestMethod http://127.0.0.1:8080/web/test
.\scripts\pilots\Run-ProjectPlaatsingPilot.ps1 -Klnr $klnr -VerifyWritesOff -CredentialFile "$HOME\.luna-pilot-cred.xml"
```

`-VerifyWritesOff` logt in en verwacht `writesEnabled=false` en HTTP 403 op
beide POST- en PUT-routes; het herstart niets en maakt geen dossiers.

## Alleen-lezen kandidaatzoekers

Voer deze ABL-programma's alleen uit met een verbinding naar LunaNew op
testpoort 4500. Ze bieden geen toestemming om een kandidaat te verwerken.

| Bestand | Doel |
|---|---|
| `4-project-plaatsing-kandidaten.p` | Maximaal vijf bestaande actieve BE-klanten voor de F01/F05-preflight. |
| `2b-kandidaten.p` | Eerste verkenning van recente ontvangst- en pickkandidaten. |
| `3b-factuur-kandidaten.p` | Maximaal vijf gewone F01-pakbonnen voor de 3B-2-preflight zoeken. |
| `2b-ontvangst-gewoon.p` | Gewone ontvangstregels zonder bijkomende voorraadroute zoeken. |
| `2b-pick-kandidaten.p` | Nog niet gevalideerde pakbonnen met boekbare regels zoeken. |
| `2b-verzending-kandidaten.p` | Bestaande verzendregels voor de gewone voorraadvariant zoeken. |
| `2b-verzending-rij.p` | De enige bestaande verzendregel diagnosticeren en de verwachte effecten tonen. |
| `2b-verzending-bron.p` | Mogelijke artikel-/bestelregelparen voor één eenheid tonen; maakt geen verzendregel aan. |

## Aanvullende 2B-proeven

- **Bestelregel sluiten:** zoek regels met precies één open stuk via
  `2b-ontvangst-gewoon.p -param sluiten,5000`. Gebruik de ontvangstpilot met
  `-SluitRegel -SluitArtikel '<artnr>' -VerwachtOpen <open>` op de gekozen
  bestelregel. De volledige open hoeveelheid wordt geboekt. Verwacht regel
  `D`, en order `D` als er geen andere open regel meetelt, anders `B`.
  Goedkeuring: `APPROVE CLOSE <ordnr>/<lijnnr> [<artnr>] <open> OF <open>`.
- **Gereserveerde pick:** zoek via `2b-pick-kandidaten.p -param reservatie,2000000`.
  Gebruik `Run-PickPilot.ps1 -Paknr <paknr> -ReservedTarget
  'paklijnnr|bonnr|bonlijnnr|klnr|artnr'`. Er mag precies één boekbare regel
  zijn, met één effectief gereserveerd stuk en zonder bijkomende tekstsluitingen.
  Goedkeuring: `APPROVE RESERVED <paknr> <ReservedTarget> 1`.
- **Orderlock:** voer de ontvangstpilot op een nog open bestelregel uit met
  `-LockProbe`, niet met `-SluitRegel`. Na preflight en goedkeuring stuurt
  de pilot dezelfde aanvraag naar een niet-bestaande lijn van die order:
  eerst 404, met de tijdelijke orderlock 409, na vrijgave weer 404. Het
  bijhorende ABL-programma `2b-ontvangst-lock.p` neemt kort een exclusieve
  orderlock, doet geen databasewijziging en verlaat de transactie met `UNDO`.
  Goedkeuring: `APPROVE LOCK <ordnr>/9999999 NO WRITE`. Gebruik dit
  vóór een eventuele sluiting van dezelfde bestelregel.
- **Meerlevering weigeren:** serveer eerst deze branch met de nieuwe
  saldo-validatie op MarcTest. Gebruik `Run-OntvangstPilot.ps1 -Ordnr 2169084
  -Lijnnr 5000 -VerwachtOpen 19 -OverReceiptProbe`. De schrijfmodus stuurt
  één aanvraag voor 20 tegen saldo 19 en vereist `400 Geleverd aantal is te
  groot!`, een ongewijzigde snapshot en een 403 nadat schrijven weer uitstaat.
  Goedkeuring: `APPROVE OVERRECEIPT 2169084/5000 20 OF 19 NO WRITE`.
  De schrijfmodus stopt vóór de herstart als de fouttekst niet terug te
  vinden is in de uitgerolde `BestelOntvangstBE.r`. Voer de schrijfmodus
  niet uit tegen de oude build: die kan wel boeken.

Een push naar `main` (ook door een merge) start bij een geslaagde compile een
deploy en herstart van MarcTest, ook als alleen deze map wijzigt. Stem de
merge af met wie MarcTest gebruikt.

## 5 Inventaris en voorraadcorrectie

Gebruik een apart pilot-worktree op LH-BART. Compileer de branch, zet de
MarcTest-handler voor `/inventaris` (zie root README) en serveer de branch
met `INVENTARIS_WRITES_ENABLED` uit. Controleer met:

```powershell
./scripts/pilots/Run-InventarisReadOnly.ps1 -Artnr '<bevestigde test-SKU>' -CredentialFile 'C:\Users\Marc\.luna-pilot-cred.xml'
```

De preflight controleert de DB-configuratie vóór HTTP, pint de uitgerolde
r-code en listener, leest config, artikel, vergelijking en beide lijsten,
en controleert de uitvlag opnieuw. Met `-Scan` kan ook een geselecteerde
scan worden geverifieerd. Naast login worden alleen GET-verzoeken gestuurd;
de scriptmodus kan geen telling of voorraad boeken.

### Stocklijst: scanbenchmark en schema-inventaris

Kopieer `stocklijst-timing.p` en `stocklijst-metadata.p` naar `C:\Users\Marc` op LH-BART. Gebruik een directe batchclient op LunaNew **TEST**. `-T $env:TEMP` voorkomt de lbia-fout 354.

```powershell
$dlc = if ($env:DLC) { $env:DLC } else { 'C:\Progress\OpenEdge' }
$exe = Join-Path $dlc 'bin\_progres.exe'
$testDb = @('-b', '-T', $env:TEMP, '-db', 'LunaNew', '-H', 'lhdc01', '-S', '4500', '-N', 'TCP', '-U', 'ABNA', '-cpstream', 'UTF-8', '-cpinternal', 'UTF-8')

Push-Location -LiteralPath $env:TEMP
try {
    $pilot = 'C:\Users\Marc\stocklijst-timing.p'
    $runId = Get-Date -Format 'yyyyMMdd-HHmmss'
    function Invoke-StocklijstTiming([string]$Label, [string[]]$Extra = @()) {
        $log = Join-Path $env:TEMP "stocklijst-$runId-$Label.log"
        Write-Host "=== $Label ==="
        $lines = & $exe @testDb -p $pilot -param both -clientlog $log -logentrytypes 'QryInfo:3' @Extra
        $exit = $LASTEXITCODE
        $lines
        if ($exit -ne 0 -or @($lines -match '^mode=(scan|where) elapsedMs=').Count -ne 2) {
            throw "Benchmark onvolledig (exit $exit); zie $log. Geen verdere runs."
        }
        Select-String -LiteralPath $log -Pattern 'Records from server|Select By Client' | ForEach-Object { $_.Line }
    }
    Invoke-StocklijstTiming -Label 'baseline'
    Invoke-StocklijstTiming -Label 'client-Mm-control' -Extra @('-Mm', '16384')
} finally {
    Pop-Location
}
```

Voor het schemarapport, gebruik `& $exe @testDb -p 'C:\Users\Marc\stocklijst-metadata.p'`. Het leest uitsluitend de vier metatabellen en toont alle indexen op `artikel` en op naamgebaseerde kandidaattabellen; er worden geen bedrijfsrecords geteld.

De benchmark meet twee scans (geen HTTP of JSON). `loopRows` telt iteraties in ABL, niet hoeveel records de server leest of verstuurt. Vergelijk `positiveRows` op een rustige database en controleer in QryInfo `Records from server` en `Select By Client` om te zien waar de selectie gebeurt. Herhaal afzonderlijk met `-param where` en `-param scan` als opwarming de vergelijking beïnvloedt.

`-prefetchNumRecs`, `-prefetchFactor` en `-prefetchDelay` zijn **DB-serverparameters**, geen clientopties. De serverwaarde van `-Mm` gaat voor; de tweede run is alleen een controle van een clienthint en kan geweigerd worden als de server `-enforceMm` gebruikt. Voor een apart goedgekeurde TEST-servermeting: meet eerst de ingestelde waarden; probeer daarna één wijziging per keer (bijvoorbeeld `-prefetchNumRecs 128` bij een huidige waarde van 64, of server-`-Mm 16384` bij 8192) en voer dezelfde clientbenchmark opnieuw uit. Een hogere `-prefetchFactor` kan helpen als de ingestelde waarde lager dan 100 is; `-prefetchDelay` beïnvloedt vooral het eerste bericht en is geen eerste keuze voor een volledige scan. Geen van beide scripts schrijft naar de database of herstart PASOE.

## 6 Herstel

Gebruik op LH-BART een aparte pilot-worktree zonder `scripts\luna-env.local`.
Serveer de branch op MarcTest met de `/herstel`-mapping en met
`HERSTEL_WRITES_ENABLED` uit. Stem het testmoment af met de andere gebruikers
van MarcTest. Start vanuit de worktree:

```powershell
.\scripts\pilots\Run-HerstelReadOnly.ps1 -CredentialFile 'C:\Users\Marc\.luna-pilot-cred.xml'
```

De preflight verifieert de 4500-configuratie, listener, r-code en uitvlag,
en doet na login alleen GETs. De aparte `6-herstel-readonly.p` gebruikt
`NO-LOCK` voor §8 F02/F03 op LunaNew test: 90/365-dagenvensters, onbekende
datums, hoogste nummers, verweesde rijen, HER-bewegingen voor een gekozen
recente rapport/SKU-combinatie, gekoppelde afkeur en herstelstamstatussen.
De peildatum komt uit de testomgeving. Bevestig bij Marc de herkomst van de
testdata (kopie, import of synthetisch); dit bewijst geen productiegebruik.
De pilot deployt of herstart niets en kan geen functionele writes uitvoeren.
