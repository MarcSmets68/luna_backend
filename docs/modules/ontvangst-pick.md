# 2B — ontvangst, artikelverzending en pick

`ONTVANGST_PICK_WRITES_ENABLED=true` in de PASOE-omgeving schakelt 2B-schrijfacties in; alle andere waarden (ook ontbrekend) betekenen uit. De 2A-vlag staat hier los van. GET blijft beschikbaar. Nieuwe POST-acties vereisen een geldige sessie en geven 403 terug als 2B uit staat.

| Methode | Pad | Contract |
| --- | --- | --- |
| GET | `/web/bestelorder/ontvangst-pick-config` | `{writesEnabled}` |
| GET | `/web/bestelorder/{ordnr}/lijn/{lijnnr}/ontvangst` | `{teLeveren,ontvangbaar,wachtOpVerzending}` |
| POST | `/web/bestelorder/{ordnr}/lijn/{lijnnr}/ontvangst` | `{aantal,verwachtTeLeveren,refLev?,opmerking?,magazijn?,doos?}` → geboekt aantal, resterend saldo, `levDatum` (boekingsdatum), beide stempels, verdeling en print-/mailvlaggen |
| GET | `/web/bestelorder/verzending?levnr={levnr}` | `{items}` met de samengestelde sleutel, aantal en koppelingen naar bestel- en verkoopregels |
| POST | `/web/bestelorder/verzending` | `{levnr,artnr,datum,lijnnr}` → `{aantal,printVerzending}`; één beweging per transactie |
| POST | `/web/pakbon/{paknr}/validatie` | `{paknr,validatie,afgedrukt,compleet,printBijlage}`; herhaling is 409 |

Bestaande PASOE-mounts `/bestelorder` en `/pakbon` verwerken de subroutes zonder extra handler-mapping. Bruno-voorbeelden staan in `bruno/Bestelorder` en `bruno/Pakbon`.

Een gedeeltelijke ontvangst zet de regel en bestelling op B zolang er saldo openstaat; sluiten zet de betreffende status op D. De voorraadverdeling gebeurt volgens de gekoppelde order-/productieregel. Een nog uit te voeren artikelverzending vermindert het ontvangbare saldo. De beweging zelf is geen klantlevering, leest/schrijft geen UI-selectie in de DB en maakt geen artlog aan. Pick valideert een **bestaande** pakbon; de bestaande pakbon-aanmaak blijft beschikbaar. Afhalen is een aparte actie. Print-/mailvlaggen zijn informatief: de transacties voeren zelf geen print of mail uit.

Niet inbegrepen: scan-/werkbonvarianten, de interactieve herverdeling na voorraadontvangst en batch-pakbon-aanmaak conform V12. Zie ook de [DB-geblokkeerde lijst](../db-blocked-bugs-lunav12.md). Geen schemawijziging.

Een ontvangst boven het actuele open saldo geeft 400 (`Geleverd aantal is te groot!`). Is het saldo intussen gewijzigd of blokkeert een nog uit te voeren verzending de hoeveelheid, dan geeft de API 409.

Live alleen op LunaNew test 4500 via MarcTest. Geen live schrijfproef zonder akkoord op de concrete sleutels en aantallen.
