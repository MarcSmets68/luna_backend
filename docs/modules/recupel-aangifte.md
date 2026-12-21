# Recupel-aangifte

`GET /web/rapportage/recupel-aangifte` gebruikt de bestaande `/rapportage`-mapping en vereist een geldig token (`AuthGuard:CheckReadOnly`). Het rapport leest live met `NO-LOCK` en schrijft niets, ook niet bij tokenvalidatie.

- `datumVan` en `datumTot`: inclusieve factuurdatums (`YYYY-MM-DD`), verplicht, maximaal 366 dagen per selectie.
- Optioneel: `richting` (`alle` standaard, `storten` of `vorderen`), `categorie` (exacte `artikel.recup-categorie`), `artnr` (artikelnummer begint met) en `land` (exacte landcode, bv. `BE`, `NL`).
- Decimalen zijn decimale strings met 10 decimalen, punt als decimaalteken en zonder groepering. Regels worden per `(richting, artnr, facnr)` samengevoegd en per `categorie` gesubtotaliseerd (`recupel.kode`/`omschr`), met sectietotalen voor **Te storten** en **Terug te vorderen** en `nettoTeStorten = storten - vorderen`.
- Exact of blokkeren (contract Week 52 §3.1, §5 DB-12, §7.1 punt 4 en 6): ontbrekende landcode, ontbrekend artikel, onbekende `recup-categorie`/tarief/regeltype/subtotaal/valuta, gemengde valuta of dubbele subtotalen → `exactTotaal: false`, `storten: null`, `vorderen: null`, `nettoTeStorten: null` en blokkerende meldingen. Export is enkel toegestaan bij `exactTotaal: true`.
- Ontbrekend `lever-voorzet` volgt V12 (`LstRecupelAangifte.w` regels 525 en 655): het artikel wordt niet verwerkt en gemeld in `waarschuwingen` met artikel-, document- en regelnummer, terwijl `exactTotaal: true` en alle totalen/CSV voor de verwerkte regels wél worden berekend.

## V12-bron (`Lijst/LstRecupelAangifte.w`)

- **Te storten** (`LstRecupelAangifte.w:470–529`): `factuur.land = "BE"`, `faclijn.totaal-recupel <> 0`, `artnr <> ""`, `kolomtitel = FALSE`, `subtotaal = FALSE`, `lever-voorzet.buitenland = TRUE`. Aantal vermenigvuldigd met groepssubtotaal (`altlijn.aantal` bij `groepnr <> 0`, anders 1); Recupel uit `faclijn.totaal-recupel`.
- **Terug te vorderen** (`LstRecupelAangifte.w:602–659`): `factuur.land <> "BE"`, `artnr <> ""`, `kolomtitel = FALSE`, `subtotaal = FALSE`, `lever-voorzet.buitenland = FALSE`. Aantal met groepssubtotaal; Recupel uit `(faclijn.aantal * subtotaal) * artikel.recupel`.
- **Bewuste afwijkingen t.o.v. V12-bugs** (week 52-contract):
  - Creditnota’s (`factuur.type = FALSE`) krijgen negatieve aantallen en bedragen (`* -1`); als een bronwaarde op een creditnota al negatief is, blokkeert het rapport i.p.v. een dubbel teken te vormen (DB-12).
  - Ontbrekend `artikel` of onbekende numerieke/categorie-/valuta-/subtotaalwaarden blokkeren het totaal i.p.v. stil te benaderen.
