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

## Alleen-lezen kandidaatzoekers

Voer deze ABL-programma's alleen uit met een verbinding naar LunaNew op
testpoort 4500. Ze bieden geen toestemming om een kandidaat te verwerken.

| Bestand | Doel |
|---|---|
| `2b-kandidaten.p` | Eerste verkenning van recente ontvangst- en pickkandidaten. |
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
