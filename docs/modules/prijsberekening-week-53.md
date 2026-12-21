# Week 53 — prijspariteit op LunaNew TEST

De pilot schrijft niet naar de database. Voer de opdrachten op LH-BART
uit vanuit de backend-workspace, met de bestaande testlogin. Houd de
uitvoer bij de testbewijzen; neem geen klantgegevens op in de PR.

```powershell
& .\scripts\compile.ps1
$dlc = if ($env:DLC) { $env:DLC } else { 'C:\Progress\OpenEdge' }
$pro = Join-Path $dlc 'bin\_progres.exe'
$db = @('-db','LunaNew','-H','lhdc01','-S','4500','-N','TCP','-U','ABNA','-cpstream','UTF-8','-cpinternal','UTF-8')
$pilot = (Resolve-Path .\scripts\pilots).Path
$env:PROPATH = "$pilot,$env:PROPATH"
& $pro -b -p "$pilot\53-prijs-kandidaten.p" @db
# Herhaal voor elke kandidaat, met de uitgegeven nummers.
& $pro -b -p "$pilot\53-prijs-referentie.p" -param 'offnr,versie,bonnr' @db
```

Gebruik `0` voor een ontbrekende offerte of bon. De selectie geeft de
eerste kandidaat per profiel en meldt ontbrekende profielen expliciet.
Controleer koppeling, isolatie, werkelijke kortingslookup en de actieve
actie op de peildatum voordat je een kandidaat als bewijs telt. De
referentie gebruikt opgeslagen regelbedragen als invoer voor de
rapporttotalen; dat is geen onafhankelijke herprijstest van `Prijs.i`.
Gebruik daarvoor ook het V12-formulier op de testomgeving, zonder de
schrijvende print- of bewaaracties te starten.

## Live vergelijking

1. Stem het MarcTest-venster af met lakexport en Sikta. Compileer eerst,
   gebruik de bestaande `/pricing`-mapping, herstart niet gelijktijdig en
   controleer `GET /web/test` op `databaseConnected:true`.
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
