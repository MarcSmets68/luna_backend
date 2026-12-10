# Etiketten: artikel, prijs en order/doos

Beide routes gebruiken de bestaande handlers met `AuthGuard` en lezen uitsluitend met `NO-LOCK` via `EtiketBE`. PDF-generatie gebeurt in de browser. De routes boeken geen ontvangst of verzending en koppelen geen barcode.

- `GET /web/artikel?mode=etiket&artnr={artnr}`: artikelnummer, intern numeriek nummer, leveranciernummer, referentie, omschrijving, magazijn, dozen, pickcode/-kleur en prijsgegevens. Gebruik query-encoding voor artikelnummers met onder meer spaties, procenttekens of slashes. V12 `LstBarcode.p`, `LstEtiket.p` en `LstEtiket2.p` drukken voor dit traject het interne nummer in Code 39 af, niet het veld `artikel.barcode` dat `LstLabel.w` stil kon overschrijven.
- `GET /web/bestelorder/{ordnr}/lijn/{lijnnr}/etiket`: bestelregelcontext, klantorder, groep, klant, referentie, subreferentie (niet-LED), locatie en leverancier. De verzendregel bepaalt het bronartikel; de ontvangstregel kan een ander artikel zijn. Bestaande boekingen bepalen of een PDF na ontvangst/verwerking wordt aangeboden via `printEtiket` en `printVerzending`. `Verzending.w` roept voor de aparte verzendingsbon `LstVerzending.p` aan; die documentuitvoer wordt hier niet herbouwd.
- `LstPrijsEtiket.w`: `artikel.vprijs-in` is de basis inclusief BTW. Bij positieve `artikel.recupel` wordt `ROUND(recupel × (1 + btw / 100), 2)` toegevoegd met het BTW-percentage van het artikel. Beide bedragen zijn JSON `null` als positieve Recupel niet kan worden berekend; ook een ontbrekende basisprijs geeft geen totaal. Het hoofdprijsbedrag bevat altijd beide componenten. `prijsType` komt uit `syspara.prijsetiket`.

Zie de GET-requests in Bruno voor het responscontract. NPP/LED-productie, promotie-/uitverkoopetiketten en documentuitvoer vallen buiten dit traject.
