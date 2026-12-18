# Omzet en marge

`GET /web/rapportage/omzet-marge` gebruikt de bestaande `/rapportage`-mapping en vereist een geldig token. Het rapport leest live met NO-LOCK en schrijft niets, ook niet bij tokenvalidatie.

- `datumVan` en `datumTot`: inclusieve factuurdatums (`YYYY-MM-DD`), verplicht, maximaal 366 dagen per selectie.
- Optioneel: `klnr`, `vrtgw` (exacte code), `voorzetsel` (artikelnummer begint met), `groepen` (kommagescheiden artikelgroepcodes) en `margeOpAankoop` (`false` standaard).
- Decimalen zijn decimale strings, met een punt en zonder groepering. Het eindtotaal geldt voor alle geretourneerde regels; export is alleen toegestaan bij `exactTotaal: true`.
- Bij onbekende noodzakelijke bronwaarden, ontbrekende artikelrelatie, dubbele subtotalen of onbekende/gemengde valuta: `exactTotaal: false`, `totalen: null`, geen regels en een blokkerende melding. Een opgeslagen nul is een nul, geen schatting.

## V12-bron

Dit overzicht volgt de factuurregelbasis van **Statistieklijst** (`Menu.w:4090–4095`, `Lijst/LstOmzet.w`). De optelling op factuurkopbasis uit `LstOmzetKl.w` en de bestelbasis uit `LstOmzetBon.w` zijn andere rapporten.

- `LstOmzet.w:888–928`: periode op `factuur.datum`, klant, vertegenwoordiger, voorvoegsel en artikelgroepen; sluit stempel **cijfer 0** uit, geen extra uitsluiting op letter O; geen lege artikelnummers, kolomtitels of infolijnen. Een ontbrekend artikel werd overgeslagen in V12 en blokkeert hier expliciet.
- `LstOmzet.w:930–940`: factuur, klant en artikel zichtbaar; hier zijn ze aanklikbaar. Subtotaalregels zelf dragen niet bij.
- `LstOmzet.w:950–977`: documenttype bepaalt het teken (factuur positief, creditnota negatief, geen `ABS`). Een groepssubtotaal bepaalt de aantalvermenigvuldiger en vervangt de regelkorting alleen als zijn korting niet nul is. Zonder subtotaal gebruikt V12 factor 1 en regelkorting. Aankoop komt uit `faclijn.aprijs`, verkoop uit `faclijn.vprijs` na korting, geen BTW en geen factuurkopbedragen.
- V12 slaat onbekende regelaanduidingen over; dit rapport blokkeert als een geselecteerde regel door een onbekende aanduiding mogelijk meetelt, of als een onbekende subtotaalaanduiding de berekening van een geselecteerde groep kan veranderen.
- `LstOmzet.w:1016–1019,1031–1054,1066–1069`: regelmarge op omzet of kost; voor het eindtotaal rekent V12 altijd op kost. Bij basis nul toont V12 0%. We bewaren decimale precisie voor optelling en CSV, V12 toont geld en margepercentages afgerond op twee decimalen.
