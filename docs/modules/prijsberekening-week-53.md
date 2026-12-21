# Week 53 — prijspariteit op LunaNew TEST

De pilot schrijft niet naar de database. Vanuit de backend-clone op
LH-BART volstaat `powershell.exe -NoProfile -File <pad>\Run-Week53ReadOnly.ps1`.
Optioneel wijst `-Repository` naar de clone. De runner maakt twee nieuwe
worktrees, compileert beide zonder herstart en bewaart revisies, logs en
de 4500-pilotuitvoer onder `week53-output` naast het script.
Voeg `-PilotsOnly` toe om alleen de form-branch te compileren en de
read-only pilots te draaien. De pariteitspilot gebruikt de r-code uit die
run; de article-branch wordt in deze stand niet opgehaald of gecompileerd.
Gebruik in plaats daarvan `-CompileOnly` om alleen de form-branch te
compileren (inclusief de pilot-syntaxcontrole), zonder de pilots uit te voeren.
De runner doet eerst een korte read-only 4500-probe (15 seconden). Daarna
classificeert hij de 2.000 recentste nummers per reeks (offerte, gewone
bon < 5.000.000, weborder > 5.000.000) in één pass per reeks,
met een deadline van 180 seconden voor alle profielen samen en 60 seconden
per referentie. `candidates.csv` meldt treffers en voortgang per 250
gelezen offertes of bonnen, met verstreken tijd. Dezelfde offerte of bon
mag meerdere profielen bewijzen als die aan elk van de criteria voldoet.
Na elke referentie zet `53-prijs-pariteit-start.p` de verse form-build
vooraan op de ABL-`PROPATH` en vergelijkt `53-prijs-pariteit.p` de CSV met
`FormPricingBE:Calculate` uit de opgehaalde branch, ook in `-PilotsOnly`.
Elke vergelijking heeft 60 seconden. De standaardstand `openen` gebruikt
opgeslagen regelprijzen, kortingen, bedragen en Recupel zoals bij het openen
van een bestaand document in V12. Alleen de afgeleide totalen worden berekend,
met de gecorrigeerde K5-formule, niet met de historisch opgeslagen kopstanden.
Voor de offerte van profiel 7 controleert de runner de actuele nettostaffel
ook apart met expliciete `herprijs`-invoer (`net-tier-reference-7.csv` en
`net-tier-parity-7.csv`). De berekening draait in een teruggedraaide
transactie op TEST 4500.
`parity-<n>.csv` rapporteert per veld beide waarden, inclusief ontbrekende
regels of BTW-groepen, met exacte numerieke gelijkheid (tolerantie 0,00)
en afsluitend `PARITY <n> OK 0` of `PARITY <n> DIFF <aantal>`.
Verschillen worden ook in `failures.txt` gemeld; latere profielen lopen door.
De afzonderlijke actieprijscheck schrijft `parity-11.csv`.
Bij ontbrekende profielen kan Marc gericht verruimen met `-CandidateWindow`
(maximaal 20.000) en indien nodig `-CandidateTimeoutSeconds` (maximaal 3.600).
Met `-Stats` komt vóór de selectie `profile-stats.csv`: aantallen per
documentkenmerk, met telkens één voorbeeldsleutel uit dezelfde vensters.
De statistiekpilot krijgt afzonderlijk dezelfde tijdslimiet als de selectie.
Na de selectie bevat hetzelfde bestand ook `PROFILE_REASON`-regels per
profiel voor de door de selector getoetste documenten, inclusief oudere
vensters. Oorzaken kunnen overlappen; `attribute-` markeert een observatie
die een kandidaat niet uitsluit. De telling stopt zodra een profiel niet
meer kan verbeteren; voor profiel 10 telt de pilot alle doorzochte bonnen.
Met `-OlderWindows 2` zoekt de selectie ook in de twee direct voorafgaande
vensters per reeks naar ontbrekende of betere kandidaten voor profielen
1, 2, 4 en 7–10. Dit zijn afzonderlijke, begrensde primaire-sleutelranges.
De algemene kenmerkenstatistiek beschrijft alleen het recente venster.
Voor profiel 9 controleert de pilot daarnaast
maximaal 2.000 open bonnen via de stempelindex als er nog geen open
kandidaat met kopkorting is.
Profiel 8 is niet toetsbaar op LunaNew TEST zolang
`syspara.swPrijsSamengesteld` uitstaat (bevestigd in de run van 21 december).
De selector rapporteert dan een configuratiegat en zoekt niet naar
kandidaten voor profiel 8; hij verandert de instelling niet.

- **1:** K1 met een gekoppelde bon en minstens één klantsoorttreffer.
  Meer verschillende treffers (artikel, voorzetsel, groep) krijgen
  voorrang. `maxKorting` wordt gerapporteerd, niet vereist.
- **4:** K3 met een positief vast kortingsbedrag zonder kortingsartikel.
  Twee BTW-codes hebben voorrang; bij één code meldt de pilot dat in de
  doorzochte 4500-data geen passende kandidaat met twee codes is gevonden.
- **7:** een exacte nettostaffel zonder actieve actie op de betreffende
  regel. Een offerte met gekoppelde bon heeft voorrang. Actieprijs wordt
  apart getoetst: de pilot zoekt een bestaand artikel met een niet-nul
  actieprijs die vandaag geldt, zoals V12 `ActiePrijs.p` met `TODAY`.
  Zonder zo'n actie meldt de runner een gat; gebruik dan
  `bruno/Pricing/FormulierActieprijs.bru` met een apart voorbereide
  TEST-fixture. Geen van beide checks maakt een actie aan.
- **9:** vreemde munt of geen BTW, met een bestaande klant en een
  niet-nul potentiële `klant.besteld`-mutatie, berekend vóór kopkorting
  met de `Bprijs.p`-afronding. Open status en kopkorting geven elk
  voorrang. Een gesloten bon is geen bewijs voor statusovergang of
  daadwerkelijke mutatie van `klant.besteld`.
- **10:** de laagste berekenbare marge onder de bonnen met twee
  BTW-codes in de doorzochte vensters, zonder minimum- of maximumgrens.
  De derde BTW-code blijft de afzonderlijke HTTP 400-API-test
  (`bruno/Pricing/FormulierDerdeBtwKode.bru`).

Voor losse controles: voer de opdrachten op LH-BART
uit vanuit de backend-workspace, met de bestaande testlogin. Houd de
uitvoer bij de testbewijzen; neem geen klantgegevens op in de PR.

```powershell
& .\scripts\compile.ps1
$dlc = if ($env:DLC) { $env:DLC } else { 'C:\Progress\OpenEdge' }
$pro = Join-Path $dlc 'bin\_progres.exe'
$db = @('-db','LunaNew','-H','lhdc01','-S','4500','-N','TCP','-U','ABNA','-cpstream','UTF-8','-cpinternal','UTF-8')
$pilot = (Resolve-Path .\scripts\pilots).Path
$env:PROPATH = "$pilot,$env:PROPATH"
& $pro -b -p "$pilot\53-prijs-probe.p" @db
& $pro -b -p "$pilot\53-prijs-kandidaten.p" @db
# Herhaal voor elke kandidaat, met de uitgegeven nummers.
& $pro -b -p "$pilot\53-prijs-referentie.p" -param 'offnr,versie,bonnr' @db
# Voor een offerte met opnieuw op te zoeken artikelprijzen:
& $pro -b -p "$pilot\53-prijs-referentie.p" -param 'offnr,versie,bonnr,herprijs' @db
# Vergelijk dezelfde herprijsreferentie via de zojuist gecompileerde branch.
$env:DLC = $dlc
$env:WEEK53_FORM_BUILD = (Resolve-Path .\build).Path
$env:WEEK53_PILOTS = $pilot
$env:WEEK53_REFERENCE = 'C:\pad\naar\reference-1.csv'
& $pro -b -p "$pilot\53-prijs-pariteit-start.p" -param '1,offnr,versie,bonnr,herprijs' @db
```

Gebruik `0` voor een ontbrekende offerte of bon. De selectie geeft één
kandidaat per profiel en meldt ontbrekende profielen expliciet.
Controleer koppeling, isolatie, werkelijke kortingslookup en de actieve
actie op de uitvoerdatum voordat je een kandidaat als bewijs telt. De
referentie herberekent de totalen uit de opgeslagen regels. In de expliciete
stand `herprijs` zoekt de referentie actuele artikelprijzen en K1/K2-kortingen
op; dit is geen simulatie van het openen van een document. Geef voor een
openvergelijking bij beide pilots geen `herprijs` mee. Vergelijk de
puntkomma-gescheiden regels, BTW-regels, totalen en
marge ook met het V12-formulier zonder de schrijvende print- of
bewaaracties te starten.

### Uitsplitsing van de 8235966-run

De oude runner vroeg bij elk document herprijzen aan. Bij het openen doet
V12 dat niet: `Bon.w` en `Offerte.w` kopiëren de opgeslagen regels naar hun
temp-tabellen. De actieprijsopzoeking bij die kopie markeert alleen een
bestaande actieprijs. De apart gevraagde herberekening bij offerteovername
is een ander pad. `LstBon.p` telt in de netto-modus opgeslagen
`bonlijn.bedrag`, Recupel en aankoop; `LstOff.p` gebruikt de opgeslagen
offertelijnen en rondt BTW per code af.

| Profiel | Oude DIFF | Verklaring |
| --- | ---: | --- |
| 1 | 33 | Bon 2159056: 21 groepskortingen en het groepssubtotaal waren opnieuw berekend; de overige verschillen volgden uit dat subtotaal. |
| 2 | 26 | Bon 2158360: vier opnieuw berekende groepssubtotalen en een aankoopprijs op een nulregel, met gevolgen voor BTW, totaal en marge. |
| 6 | 30 | Bon 2172135: 28 verschillen door herprijzing van groepsregels en subtotalen. Offerte: twee ongeronde grondslagen in de referentie. De V12-velden `btwbasis` hebben twee decimalen; BTW blijft uit de ongeronde grondslag berekend. |
| 7 | 8 | Bon 2177152: de twee herprijsroutes verschilden op de nettostaffel van één regel en daardoor op de totalen. De offerte had geen verschillen bij herprijzing; die check blijft apart draaien. |
| 10 | 14 | Bon 2155264: het herberekende groepssubtotaal vertekende de eerste BTW-groep en de marge/kleur. De tweede BTW-groep kwam al overeen. |

De oude CSV's bevatten geen opgeslagen regelprijzen. De verschuivingen
bewijzen dus niet dat een oude prijs handmatig is ingevoerd of welk bedrag
V12 daadwerkelijk toont. Dat moet de nieuwe openvergelijking aantonen.

## Live vergelijking

### MarcTest-venster op LH-BART

Pak `Week53-LiveWindow.zip` uit naar `C:\Users\Marc\week53\window`.
Pak de geslaagde read-only run van `2729f1f` apart uit; hieronder wijst
`$refs` naar de map die `reference-1.csv` t/m `reference-10.csv` bevat
(geen bestand voor profiel 8). Gebruik Windows PowerShell en Node 22+.

```powershell
$w = 'C:\Users\Marc\week53\window'
$refs = 'C:\Users\Marc\week53\run272'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$w\Week53-Window.ps1" -Phase Precheck
```

Vergelijk de laatste geslaagde MarcTest-deploy in CI met de afgedrukte
`origin/main`-SHA. De werkkopie-HEAD is geen deploymentbewijs: de
r-code draagt geen Git-revisie. Controleer ook rechtstreeks bij andere
sessies (lakexport, Sikta, Peppol) dat niemand het slot gebruikt. De
proceslijst detecteert bekende opdrachten, geen handmatig browserwerk.
Ga bij onduidelijkheid niet door.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$w\Week53-Window.ps1" -Phase Deploy -ConfirmMainAndIdle
```

Deploy bouwt de gecombineerde article/form-feature in een verse worktree
(article is al een voorouder van form), niet op de live build. Controleer
vlak vóór de herstart opnieuw dat MarcTest op de gecontroleerde main
draait en het slot vrij is; typ pas dan `DEPLOY`. De runner bewaart de
originele build en SHA-256-manifest, weigert configuratiewijzigingen en
gebruikt het restartscript uit een verse main-worktree. Onderbreek
`RestartMarcDev.ps1` nooit terwijl het stopt of opstart.
Voor een niet-interactieve run kun je `-Confirm DEPLOY` toevoegen
nadat je dit hebt gecontroleerd. Beide procescontroles blijven actief;
frontend-devservers worden alleen ter informatie getoond.

Start in een **tweede PowerShell-venster** de lokale frontend en wacht
op de Ready-melding. De verse worktree krijgt een eigen `npm ci`; de
gedeelde workspace-installatie mist op LH-BART `@next/env` en `.bin`.

```powershell
$w = 'C:\Users\Marc\week53\window'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$w\Start-Week53Frontend.ps1"
```

Voer in het eerste venster beide bewijzen uit voordat je herstelt:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$w\Invoke-Week53Evidence.ps1" -Mode Shots -ReferenceDir "$refs"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$w\Invoke-Week53Evidence.ps1" -Mode Bruno
```

De browser maakt 14 PNG's (offerte én gekoppelde bon waar opgegeven) en
`shots\values.csv` in de afgedrukte backend-runmap. Bedragen met twee
zichtbare decimalen worden op die schermprecisie vergeleken. Velden die
het formulier niet toont krijgen `NOT_SHOWN`, geen geslaagde
vergelijking: o.a. Recupel per regel, BTW-code per regel, bon-aankoop per
regel en bedragen op titelregels. De totaal- en BTW-groepvergelijking
blijft wel verplicht. Review de screenshots; de CSV is geen visuele
controle. Browser en Bruno gebruiken de lokale pilot-credential zonder
die af te drukken en melden de sessie af. Browser-POST is uitsluitend
toegestaan voor login, logout en de exacte read-only formulierberekening.
Bruno vereist een HTTP 400 voor `FormulierDerdeBtwKode.bru` en meldt
`WEEK53_ACTION_GAP` tenzij een actieve TEST-fixture via
`-ActionArticle ... -ActionPrice ...` is opgegeven.

Stop daarna alleen de Next-devserver met Ctrl+C. Herstel ook als bewijs
faalt, zodra een eventuele restart volledig is afgelopen en het slot
vrij is:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$w\Week53-Window.ps1" -Phase Restore -ConfirmRestoreIdle
```

Restore overschrijft geen ondertussen gewijzigde build en controleert
bestanden, mappen, SHA-256, configuratiehash en
`GET /web/test` met `databaseConnected=true`. Bewaar het originele
manifest en `restored-window.json` bij het bewijs. Een verandering van
de live build of configuratie buiten dit venster is een blokkade: niet
handmatig overschrijven, maar afstemmen met de andere sessie.

1. Compileer eerst. Controleer vlak vóór de herstart op LH-BART dat
   MarcTest op main draait en dat lakexport, Sikta, Peppol of niemand
   anders al herstart. Wacht zo nodig tot hun werk klaar is. Gebruik de
   bestaande `/pricing`-mapping en controleer na de herstart
   `GET /web/test` op `databaseConnected:true`.
2. Open V12 en de webformulieren op dezelfde testrecords. Leg per
   profiel offerte/versie en bon, peildatum, BTW-regime en relevante
   `syspara`-vlaggen vast. Vergelijk regelprijzen, kortingen, Recupel,
   grondslag en BTW per code, netto, inclusief BTW, KVK, kost en marge.
3. Bewaar per profiel een screenshot van de webuitkomst en de
   corresponderende V12-uitkomst; noteer ook afwijkingen. Test DB-12 met
   de read-only POST van `bruno/Pricing/FormulierDerdeBtwKode.bru`.
   Test bewaring, omzetten en statusovergangen alleen op geïsoleerde
   testkopieën tijdens het goedgekeurde schrijfvenster.
4. Zet writes uit, log uit, herstel MarcTest naar `main`, en controleer
   de testverbinding opnieuw. Open pas PR's als alle tien profielen zijn
   aangetoond; zet de gekozen V12-defaults en niet-gekopieerde bugs in de
   PR-beschrijving.
