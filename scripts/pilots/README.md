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
