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

Een push naar `main` (ook door een merge) start bij een geslaagde compile een
deploy en herstart van MarcTest, ook als alleen deze map wijzigt. Stem de
merge af met wie MarcTest gebruikt.
