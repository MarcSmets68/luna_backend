# Kantoorplanning (Week 3, alleen-lezen)

`GET /web/rapportage/kantoorplanning?datumVan=YYYY-MM-DD&datumTot=YYYY-MM-DD`

Alleen-lezen aggregatie van de Week 3-kantoorplanningsbronnen uit LunaV12 (`NO-LOCK`, geen schemawijziging, geen boeking, geen blokkering op V12-condities). Combineert met de bestaande routes `GET /web/npp/planning` (LED-montage) en `GET /web/lakproductie` (ordergebonden lak) in de weekweergave op `/planning`.

## Bronnen en datumsoorten (nooit gemengd)

| Bron | V12-herkomst | `datumSoort` | Labels (niet blokkerend) |
| --- | --- | --- | --- |
| `klantorders` | `Bon.w`, `Zoek/WijzBon.w`, `bon_led` lijn 30 (`K00`) & 70 | `leverdatum` (`bon.lev-dat`), `gewenste-deadline` (`bon_led.datum`) | `tekeningStatus`, `tekeningAkkoord`, `tekeningVerstuurd`, `gewensteDatum`, `overtijdInkoopRegels` |
| `inkoop` | `Zoek/WijzOrd.w` (`ordlijn.stempel <> 'D'`) | `inkoop-leverdatum` (`ordlijn.lev-dat`) | `overtijd`, `gewijzigd`, `bonnr`/`blijnnr`, `projectDatum`, `overschrijdtProject`, `ambigueKoppeling` (DB-03/05), `lakImpact`, `lakBehandeling` |
| `productie` | `Productie.w` (`artikel.soort = TRUE`, `te-leveren > gereserv`) | `productie-leverdatum` (`bon.lev-dat`) | `stempel`, `lockId` (`bon.LockID`), `voorbewerking` (`artikel.swVoorbewerking`) |
| `leveringen` | Open `pakbon` (`stempel <> 'D'`) en `levering` (`stempel <> 'D'`) | `verzending-datum` (`pakbon.verzending`), `pakbon-datum` (`pakbon.datum`), `afleveringsnota-datum` (`levering.datum`) | `validatie`, `afgehaald`, `afgehaaldDatum`, `compleet`, `plaatsingWijze` |
| `plaatsingen` | `Plaatsing.w` en `Lijst/LstTePlaatsen.w` | `plaatsingsdatum`, `plaatsing-dossierdatum`, `te-plaatsen-bondatum` | `plaatsingswijze`, `vrtgw`, `medewerker` (`plaatsing.project`, conform DB-16 nooit project-ID), `afgesloten` |

## Pariteitscheck

`scripts/pilots/3-kantoorplanning-v12.p` en `scripts/pilots/Run-KantoorplanningLiveCheck.ps1` vergelijken alle bronnen en weektotalen rechtstreeks tegen LunaNew TEST 4500.
