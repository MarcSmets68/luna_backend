# LH-BART: Bouwbaarheid, alleen LunaNew TEST

1. Reserveer één MarcTest-herstartslot bij de Bot; voer geen herstart uit
   terwijl lakexport het slot heeft. Houd het werk op LunaNew TEST
   `lhdc01:4500`. Verifieer vooraf de daadwerkelijke `-S 4500` in de
   MarcTest-agentconfiguratie en `LUNA_READ_ONLY=true`; noteer ook de huidige
   afzonderlijke schrijf-flags zonder ze voor deze proef in te schakelen.
2. Plaats de ongewijzigde `LunaV12\CheckStock.p` uit de bijlage in een
   verse werkmap buiten V12, zonder gelijknamige `.r`.
   De gecontroleerde bron heeft SHA-256
   `0e311e75a710b54f204d400de2d92f959b803c050c6f86123b1117389df9e340`.
   De batch roept deze bron met de artnr als input en hoeveelheid als output
   aan, niet een V12-scherm. `-NL` zet de impliciete lock van de Sikta
   `FOR EACH artlijn` op NO-LOCK.
3. Kopieer de twee scripts uit `scripts/pilots` naar dezelfde werkmap op
   LH-BART en controleer de hash van de V12-bron voor de batch:

   ```powershell
   if ((Get-FileHash '.\CheckStock.p').Hash -ne '0e311e75a710b54f204d400de2d92f959b803c050c6f86123b1117389df9e340') { throw 'Unexpected V12 source.' }
   & "$env:DLC\bin\_progres.exe" -b -NL -p '.\select-bouwbaarheid.p' -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8 -param "$PWD\CheckStock.p|$PWD\bouwbaarheid-fixtures.json"
   if ($LASTEXITCODE -ne 0) { throw 'Fixture batch failed.' }
   ```

   Volg `Get-Content .\bouwbaarheid-fixtures.json.log -Wait` in een tweede
   shell. De batch logt fasen, tellers, gevonden en niet gevonden soorten,
   en schrijft de artikel-JSON al voor de orderscan. Elke soort krijgt
   maximaal één treffer. Artikelpasses stoppen na 60 seconden of 20.000
   bronregels per pass (FUR: 250); de orderscan stopt na 60 seconden of
   5.000 kandidaten, maximaal 250 per typeprefix. Elke artikelpass heeft
   een eigen budget van 15.000 detailregels. De batch zoekt eerst een
   artikel buiten beide V12-takken dat nergens in de BOM voorkomt, en
   zoekt voor Sikta een Spot met `soort = TRUE` en een BOM. Voor de
   gewone samenstelling probeert hij bekende 4500-kandidaten eerst en
   vereist hij een meetellende voorraadregel en een positief V12-resultaat.
   Ontbrekende vereiste soorten betekenen dat de begrensde selectie geen
   kandidaat vond.

   Noteer peildatum, schema, case/parent artnr, BOM-regels, voorraad en norm.
   Kies gewone samenstelling, lege berekening (noteer welke tak), ongebruikt
   artikel, Sikta Spot via de gewone soort-tak, en FUR. De aparte Sikta-tak
   is niet live gedekt: de 4500-probe vond 399.656 Sikta Spots met
   `soort = TRUE` en geen zonder. De Sikta-fixture controleert dus
   `siktaUitzonderingToegepast = false`; de batch slaat `spotEmpty` en
   `montageMismatch` over. Dit vervangt geen bewijs van montage-uitsluiting.
   Bestaande nulnorm, ontbrekend artikel en dubbele component alleen indien
   gevonden; voer voor nulnorm geen onbeschermde V12-deling uit. De batch
   slaat de optionele cyclische `led-alu`-fixture over; `CheckStock.p` volgt
   de keten niet.
   Bestaande Bruno-candidaten (nog herbevestigen): `ALV.Bamboo`,
   `#CEILINGBOX or ROSETTE`. Voor Sikta/FUR zijn geen concrete artnrs geverifieerd;
   neem de artnrs die de selectiebatch retourneert, verzin er geen.
4. Compileer de backendbranch met `scripts/compile.ps1` in een verse
   feature-worktree. Maak een bytegetrouwe back-up van MarcTest's main-build
   en gebruik de huidige main-versie van `scripts/RestartMarcDev.ps1 -BuildPath X`
   om naar de feature-build te gaan. Wacht op `/web/test` met
   `databaseConnected:true`. Elke merge naar `main` triggert een CI-redeploy
   van MarcTest. Die kan de feature-build overschrijven of botsen met
   `RestartMarcDev` (`tcman` exit 36). Wacht dan tot CI klaar is, controleer
   welke build actief was tijdens de meting en herhaal de check zo nodig.
5. Voer kort na de V12-meting de GET-vergelijking uit, zonder voorraad te boeken:

   ```powershell
   powershell -ExecutionPolicy Bypass -File '.\Compare-Bouwbaarheid.ps1' -FixtureJson '.\bouwbaarheid-fixtures.json' -ReportPath '.\bouwbaarheid-resultaat.json'
   ```

   Leg eventuele veranderingen in de voorraad tussen metingen vast. De
   vergelijking onderscheidt letterlijke matches, web-`null` buiten beide
   takken (V12: 0) en de nulnorm-veiligheidsproef. De lege Sikta-tak
   geeft letterlijk 999999; dit is een sentinel, geen beschikbare voorraad.
6. Render de branch-frontend tegen dezelfde MarcTest-backend en sla de
   echte artikelpagina's op als screenshots, minstens gewone samenstelling
   en Sikta Spot. Meld af in de browser. De vergelijkingsscript-sessie wordt
   apart afgemeld in `finally`. Herstel ook bij fouten de nieuwste
   `origin/main`: gebruik de back-up alleen als die nog bij de nieuwste
   commit hoort. Controleer de actieve commit en `databaseConnected:true`,
   en meld meteen de commit en dat het herstartslot vrij is. Open pas
   daarna beide PR's, backend eerst.

Voor ordergebonden gevallen uit §6 zoekt de batch bestaande
`bonnr/lijnnr/groepnr/subgroepnr`-kandidaten met NO-LOCK en vergelijkt
voor hun artnr alleen de artikelbouwbaarheid met `CheckStock.p`.
Orderreserves en tijdsporen staan apart in de JSON, zonder klantnamen
of claim-ID's. De kenmerken zijn selectiefilters, geen bewijs van
lijsttoelating, boeking, labelafgifte of een unieke tijdsessie. Laat het
Testteam kandidaten, ontbrekende soorten en eventuele verdere read-only
snapshots van die werkstromen apart beoordelen; voer geen NPP-acties uit.

## Offline bewijs voor de aparte Sikta-tak

Vóór de live-proef, vanuit de backend-worktree op LH-BART. De compilecheck
gebruikt TEST 4500; de pilot zelf draait zonder databaseverbinding. Geen
MarcTest-herstart nodig.

```powershell
& '.\scripts\compile.ps1'
if ($LASTEXITCODE -ne 0) { throw 'Backend compile failed.' }

$worktree = (Resolve-Path '.').Path
$wrapper = Join-Path $worktree 'build\run-bouwbaarheid-sikta-offline.p'
try {
    @'
BLOCK-LEVEL ON ERROR UNDO, THROW.
PROPATH = SESSION:PARAMETER + "," + PROPATH.
RUN VALUE("scripts/pilots/bouwbaarheid-sikta-offline.p").
'@ | Set-Content -LiteralPath $wrapper -Encoding ASCII
    $offlineResult = & "$env:DLC\bin\_progres.exe" -b -p $wrapper -param "$worktree\build,$worktree\src" -cpinternal UTF-8 -cpstream UTF-8
    $offlineResult
    if ($LASTEXITCODE -ne 0 -or $offlineResult -notcontains 'PASS bouwbaarheid-sikta-offline (4 cases)') { throw 'Offline Sikta test failed.' }
} finally {
    Remove-Item -LiteralPath $wrapper
}
```

De pilot gebruikt dezelfde berekening als de backend met synthetische
BOM-regels: montage-uitsluiting, kap op drie decimalen, lege tak (999999),
negatieve voorraad (0) en voorrang van `soort`. Dit controleert niet de
database-lookup of HTTP-route. Noteer bij de PR dat TEST 4500 alleen
Sikta Spots met `soort = TRUE` bevatte; de aparte tak wordt daarom alleen
offline afgedekt. Vermeld het testresultaat pas na uitvoering.

## Bewuste verschillen met V12

- `CheckStock.p:52–56`: V12 geeft 0 buiten beide takken of voor een
  onbekend artikel. HTTP behoudt respectievelijk `null` (n.v.t.) en 404.
- `CheckStock.p:23,43`: HTTP slaat nulnormen over in plaats van onbewaakt
  te delen. Onbekende normen/voorraden leveren geen componentdetail op
  (`CheckStock.p:23–25,43–46` voegt geen onbekende ratio aan het minimum toe).
- `CheckStock.p:35–50`: de API behoudt 999999 bij een lege Sikta-tak;
  de artikelfiche toont daarvoor geen fictief bouwbaar aantal.
- `CheckStock.p:36–37`: de backend leest de BOM expliciet met NO-LOCK.
