# Voorraadoverzichten (Week 52, 52-4)

De routes gebruiken de bestaande PASOE-mapping `/rapportage` en vereisen
`X-Auth-Token`. Ze lezen live en uitsluitend `NO-LOCK`, zonder cache,
rijlimiet, voorraadboeking of schemamutatie. De cliënt gebruikt dezelfde
gefilterde JSON voor overzicht en CSV; `artnr`, `klnr` en `bonnr`
zijn de sleutels voor navigatie naar de bestaande fiches.

## `GET /web/rapportage/reservaties`

`LstReservatie.w:399–430`: selecteert artikelen met een niet-nul
`artikel.gereserveerd` en bonregels met een niet-nul `bonlijn.gereserv`
waarvoor een `bon` bestaat. De datum komt van `bonlijn.bon-datum` en
de getoonde klantnaam van de bon, zoals in V12. Zonder klant- of
bonfilter blijft een artikel zonder bijbehorende bonregels zichtbaar.
De impliciete SHARE-LOCK van V12 is niet overgenomen.

- `artnr`: artikelnummerprefix. `groep`: één exacte artikelgroep.
- `klnr`, `bonnr`: positief geheel getal. Filteren de detailregels;
  artikelen zonder match vervallen. Het artikelbedrag blijft de volledige
  artikelreservatie; het bonlijnbedrag betreft alleen de getoonde regels.
- `aantalArtikels`, `aantalRegels`, `totalen` en `artikels` vormen de
  respons. `verschil` is artikelreservatie min getoonde bonlijnreservatie.

## `GET /web/rapportage/inventarisverschillen`

`LstVgl.w:485–530,635–643`: telt alle inventarisregels op per artikel,
neemt de teller-ID's in een kommagescheiden veld op en sluit tellingen
zonder artikel uit. Negatief verschil betekent meer geteld dan geboekt.
`LstInvent.w` is de inventarislijst, niet de vergelijking van tellingen.

- `artnr`: artikelnummerprefix of hoofdletterongevoelig deel van de
  Nederlandse omschrijving. `groep`: één exacte artikelgroep.
- `minPercAantal`, `minPercWaarde`: niet-negatieve decimalen met punt
  (standaard 0). Als beide nul zijn, passeert elk percentage; anders
  moeten beide percentages bekend zijn en hun minimum halen. Net als in
  V12 is het percentage bij nulbasis ongedefinieerd, niet 0 of 100.
- `alleenVerschillen=true` selecteert bekende verschillen ongelijk aan nul
  (standaard `false`).
- `aantalLijnen`, `totalen` en `regels` vormen de respons. Het
  getekende verschil is `artikel.aantal - geteld`; waardeverschil is
  dit verschil maal `artikel.aprijs`. Dit is geen voorraadwaardering.

Aantallen, prijzen, waarden en percentages zijn decimale strings met
tien decimalen, zonder valutaconversie; onbekende waarden zijn JSON
`null`. Een onbekende bronwaarde maakt het betrokken totaal eveneens
onbekend, niet nul of benaderd. Een lege selectie heeft nulrijen en
nultotalen. Ongeldige filterwaarden geven 400; zonder token geeft de route
401. Zie `bruno/Rapportage/` voor de uitvoercontracten.

## Vergelijking op LunaNew test (4500)

Voer de livecheck op LH-BART uit, alleen met het exclusieve MarcTest-slot,
beide feature-worktrees en geïnstalleerde frontend-dependencies:

```powershell
& 'C:\Users\Marc\pilots-wt\scripts\pilots\Run-52-4-LiveCheck.ps1' -BackendWorktree 'C:\Users\Marc\pilots-wt' -FrontendWorktree 'C:\Users\Marc\luna-frontend-52-4' -OutputDir 'C:\Users\Marc\bewijs-52-4'
```

Gebruik een nieuwe of lege bewijsmap. De opdracht compileert en wisselt
tijdelijk de r-code, schrijft `v12.json` en `summary.json`, maakt twee
screenshots, logt uit en herstelt de originele build. Behandel screenshots
met klantgegevens als privé. Bij een mislukte restore blijft de backup op
het pad in `summary.json` staan; inspecteer eerst de logs.

Voer `scripts/pilots/52-4-reservaties-inventaris-v12.p` batchgewijs uit
met `-param <OUTPUT_JSON>` op LunaNew test (4500). Het bestand bevat
`reservaties` (artikel- en bonregelaantallen plus totalen) en
`inventarisverschillen` (rijaantal plus totalen). Vergelijk beide met de
respectieve ongefilterde GET-respons kort na de batch: omdat beide
lezingen `NO-LOCK` zijn, is dit geen gezamenlijke momentopname.
