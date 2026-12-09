# 2B-pilots — ontvangst, pick en artikelverzending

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
configuratie-, GET- en ABL-snapshotcontroles. De beoogde synthetische BE-klant
is **999900** met exacte naam **SWF PIECE4 TEST**, niet geblokkeerd. Deze
fixture is niet aangemaakt of op 4500 geverifieerd; de pilot stopt zonder
write als ze ontbreekt of afwijkt.

```powershell
.\scripts\pilots\Run-ProjectPlaatsingPilot.ps1 -Klnr 999900
.\scripts\pilots\Run-ProjectPlaatsingPilot.ps1 -Klnr 999900 -RunApprovedWrite -CredentialFile "$HOME\.luna-pilot-cred.xml" -Approval 'APPROVE CREATE PROJECT AND PLAATSING FOR 999900'
```

Het goedgekeurde pad logt lokaal in, controleert de uitgeschakelde beginsituatie
en start de bestaande build tijdelijk met de vlag aan. Het maakt één project
met referentie `SWF PIECE4 F01` (contacten 1/2; uurregels 1/2) en één gratis
plaatsing (`SWF Testwerf 1`, Facturatie ok; notities 1000/2000) voor die klant.
De eigen V12-reeksen wijzen de nieuwe nummers toe en de pilot drukt de
werkelijk aangemaakte nummers af. Geen wijziging van bestaande dossiers,
bonnen, facturen, voorraad, mail, shares of print. Beide saves zijn afzonderlijke
transacties: na uitval tussen de twee kan het project al bestaan. Niet opnieuw
starten zonder controle. De afsluitstap herstart dezelfde build met writes uit
en verwacht HTTP 403 op beide POST- en PUT-routes.

## Alleen-lezen kandidaatzoekers

Voer deze ABL-programma's alleen uit met een verbinding naar LunaNew op
testpoort 4500. Ze bieden geen toestemming om een kandidaat te verwerken.

| Bestand | Doel |
|---|---|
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
