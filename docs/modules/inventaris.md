# Deel 5 — Inventaris en voorraadcorrectie

| V12 | Business Entity | Schrijft |
| --- | --- | --- |
| Invent.w:295–470,591–640; ImportScanner.p:25–62; CheckScan.p | PreviewCounts / SaveCounts | Per tellerlabel en SKU: bestaande `inventaris.aantal` optellen of een rij aanmaken. |
| Invent2.w:583–676; LstVgl.w:474–532; LstInvent.w:927–1055 | CompareCounts / ApplyCount (hertelling) / StockList | Alleen bij bevestigde hertelling: staging voor de gekozen SKU vervangen door één rij met lege teller. |
| InventStock.w:188–251 | ApplyCount (verwerking) | Vrije `artikel.aantal` uit staging; één `artlog` I bij delta, staging blijft staan. |
| ArtStock.w:730–864; ArtStock2.w:488–595 | CorrectStock | Vrije `artikel.aantal`, optioneel magazijn, één `artlog` S met acteur, reden en actuele leveranciers- en kostgegevens. |

Tellen vereist een geldige gebruiker; hertellen, verwerken en correctie zijn beperkt tot beheerders (LunaV12-niveau 1 of 2). De afzonderlijke actie-rechten komen uit dezelfde config. Geen reset-, opschoon-, prijs-, BOM-, mail- of etiketpad. De browser leest een upload lokaal en stuurt telregels; geen toegang tot V12-spoolbestanden of verwijdermarkeringen. Scans ondersteunen een exact artikelnummer en de CheckScan-vormen (barcode, nummer of nummer-aantal in duizendsten); meerdere matches worden geweigerd. Telling gebruikt per scan het maximum van bestandshoeveelheid en gedecodeerd aantal.

Een telbevestiging is atomair voor maximaal 50 SKU's; hertelling, verwerking en correctie zijn atomair **per SKU**. Afwezige staging telt niet als nul; expliciete nul wel. De vergelijking gebruikt de twee V12-percentages met AND; een ongedefinieerde nulbasis blijft zichtbaar voor controle. Verwerking laat reserveringen, winkel- en externe voorraad ongemoeid; `artlog.stock` telt alle vier buckets. De lijsten tonen levende voorraad, niet de telling; oude artikelen tellen voor nul mee in de waarde. Actuele `aprijs` is een indicatie in artikelmunt, geen wettelijke waardering of FX-conversie.

Schrijvers nemen locks in de volgorde artikel → staging (waar van toepassing) → laatste artlog. De versies vergelijken de relevante per-teller staging, of de volledige geselecteerde telset, vrije voorraad en overige artikelvelden plus laatste artlognummer. Nummering volgt V12 (laatste + 1); een indexbotsing geeft 409 en rollback. V12 neemt niet dezelfde locks en kan staging toevoegen zonder de artikellock: gebruik één schrijvende route per selectie en sluit V12-telling voor de betrokken SKU's af vóór verwerking. Een versie is geen duurzame telronde, cutoff of exact-once sleutel. Nooit automatisch opnieuw sturen na onbekende uitkomst; controleer eerst.

Een exact artikelnummer of opgeslagen barcode krijgt voorrang op de interpretatie als nummer-aantal. Anders kan een opgeslagen barcode met koppelteken naar een ander artikel verwijzen.

`GET /web/inventaris/stocklijst` leest in één doorgang alle artikelen met een positieve som van vrije, gereserveerde, winkel- en externe voorraad. Het exportpad gebruikt geen schrijfbevoegdheid of sessie-opruiming en staat los van de gepagineerde inventarislijst.
Naast de totale voorraad (`lijstAantal`) geeft het exportpad `pickingkode`, `pickingkleur`, `extern` (`artikel.x-aantal`, vóór aftrek van externe reserveringen) en `winkel` (`artikel.winkel`) terug.

`telstock` volgt de LunaV12-stocklijst (`Lijst/LstTotStock.w`): vrije voorraad plus artikelreserveringen, min de gemonteerde en effectief gereserveerde aantallen bepaald uit open bonlijnen (`te-lev <> 0`). Bij gegroepeerde LED-lijnen bepaalt de eerste montagelijn van dezelfde bon en groep de aftrek als die bestaat. Dit is voorraad op de stocklocatie, zonder transit of inventaristellingen. De exportfilter blijft gebaseerd op totale voorraad, niet op telstock.

Bruno: `Inventaris/` bevat lezen, read-only preview, vlag-uit en afzonderlijke testfixtures. Vul `inventarisArtnr`, `inventarisScan`, `telVersion`, `inventarisVersion` en `artikelVersion` uitsluitend met geverifieerde testwaarden. Voor `ScanBarcodeFixture`: gebruik als `inventarisScan` een bestaande barcode in de vorm nummer-aantal waarvan het nummer naar een ander testartikel verwijst, en als `inventarisArtnr` het artikel van de opgeslagen barcode. Voer geen collectiebrede run met actieve writes uit.
