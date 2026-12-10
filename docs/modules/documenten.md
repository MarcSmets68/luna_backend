# Documenten afdrukken (deel 7)

Voorbeeld, PDF en herdruk lezen de huidige
LunaNew-gegevens zonder statusguard, schrijftransactie, printer-, mail- of
PEPPOL-aanroep. Herdruk genereert opnieuw dezelfde PDF bij ongewijzigde bron
en opties; het is geen juridisch archief en verzendt of boekt niets. Ook een
verlopen toegangstoken geeft alleen 401 (geen opruimwrite in deze handler).

| Type | Sleutel | Bron van de regels | V12-bron |
| --- | --- | --- | --- |
| offerte | offnr + versie | offlijn van die versie | LstOff.i (VSView); Word-register niet aangeroepen |
| orderbevestiging | bonnr | bonlijn | LstBon1.w (Report Builder) |
| verzendnota | paknr | paklijn | LstPak1.w / LstPak.i (VSView) |
| proforma | facnr | proflijn | LstProf1.w (Report Builder) |
| factuur (ook creditnota) | facnr | faclijn | LstFac1.w (VSView) |
| leveranciersbestelling | ordnr | ordlijn | LstOrd1.w / LstOrd.i (VSView) |
| aflevernota | levering.bonnr | leverlijn: PRO, VZN of FAC | LstLev1.w (Report Builder) |
| aanmaning | klnr | onbetaalde betaalregels, inclusief nog niet vervallen, zoals het V12-rapportfilter | LstAanm.w (Report Builder) |
| afkeurrapport | rapnr | artnr, omschrijving, aantal, lot, probleem en actie uit afkeur | LstAfkeur.w (Report Builder) |

De werklijst volgt LstNT.w: OFF (met versie), BON, VZN, FAC/CRE en ORD,
uitsluitend stempel O. Geen datumgrens. Pagineer per type in sleutelvolgorde;
neem nummer en versie van de laatste regel als volgende cursor.

## Opmaak en beperkingen

De webopmaak gebruikt één documentmodel met merk (Lichthuis of Nomaled),
documenttaal (N/F/E/D vertaald naar nl/fr/en/de), en een prijsoptie. Merk gaat
standaard uit van de opgeslagen document-/klantvlag of het bedrijfsprofiel.
Bon, pakbon, proforma en leveranciersbestelling gebruiken de bestaande
`sysprint.swPrijs` als die aanwezig en bekend is. De optie 'zonder' laat de
gestructureerde prijsvelden helemaal weg, maar redigeert geen vrije tekst.
De optie 'inclusief-btw' toont alleen het bestaande incl.-btw-koptotaal;
regelprijzen blijven zoals opgeslagen. Er wordt niet herberekend met
actuele tarieven: open documenten kunnen nog niet-geactualiseerde
bedragen bevatten en worden als niet definitief aangeduid.

Bij een orderbevestiging leest LunaWeb `bonlijn.vprijs` en `bonlijn.bedrag`
afzonderlijk en komen de kopbedragen uit `bon`. V12 Standaard toont
in `Lijst/LstBon.i:873-911` het opgeslagen regelbedrag en laat de
prijs, korting en het bedrag leeg als dat bedrag nul is. V12 leest voor die
opmaak de koptotalen in `Lijst/LstBon.i:454-487`, maar
`Lijst/LstBon1.w:881-895` werkt die eerst bij via `LstBon.p`. Voor
Standaard/Netto telt `Lijst/LstBon.p:181-200,285-329` de opgeslagen
regelbedragen en recupel op en schrijft daarna de totalen; het berekent
geen nieuw regelbedrag via `Prijs.i`. Open V12 Scherm niet om dit op 4500 te
vergelijken: dit pad kan ook de stempel en besteltellers wijzigen.

**Ontbrekende V12-layouts uit de contractanalyse:**
- Orderbevestiging: `bon-kort (prijs)`, `bon-zonder-kort (prijs)`,
  `bon_2-kort`, `bon_2-zonder-kort`, `bon leverdata*`.
- Proforma: `proforma-prijs*` en `proforma1-prijs*`.

Die namen staan expliciet in de betrokken previews/PDF's; die varianten
worden niet nagebouwd. De geleverde bron-ZIP bevat de ABL-aanroepers maar
niet de Report Builder-bibliotheek of Word-sjablonen. De webopmaak claimt
daarom geen visuele pariteit met Report Builder, noch reproductie van
`_2/_3`, `noref`, logo-afbeeldingen of juridische briefteksten. Laat
ontbrekende of actief gebruikte uitzonderingen bevestigen voordat ze
extern worden gebruikt. PDF bevat WinAnsi-tekst; tekens buiten die
tekenset kunnen als vraagteken verschijnen.

## Orderbevestiging definitief maken (actie 7-3)

De afzonderlijke POST zet een open bon O → V, B als er een D-regel is, of
D als alle regels D zijn en het geen HERSTELLING is. Dit boekt in één
transactie V12-besteltellers en totalen (LstBon.p en LstBon2.p). De berekening
volgt Standaard/Netto van LstBon1.w, ongeacht de gekozen weergave. Subtotaal-
`brutoprijs` is alleen voor de bruto-opmaak en wordt niet opgeslagen. Drie of
meer BTW-codes passen niet in de twee BTW-velden en worden geweigerd.

`klant.besteld` gebruikt V12's valutaconversie op de som van de opgeslagen
regelbedragen vóór bonkorting (FE/BE-06 blijft open). Bij een ontbrekende
muntcode in de munttabel (ook een lege code zonder muntrecord) geeft V12
`bPrijs.p` een melding en houdt de boeking op nul; de webactie gebruikt
eveneens nul, zonder EUR in te vullen. De V12-tegenboeking
bij annulering gebruikt een andere grondslag. Web-bonlijnaanmaak boekt op
een open bon geen `besteld-kl` of `pbesteld-kl`; de finalisatie boekt
die tellers. Op een niet-open bon blijft de bestaande directe autoreservering.
Open bons met reserveringssignalen van vóór de wijziging worden alleen
gerapporteerd voor cutoverreconciliatie; houd finalisatiewrites breed uit
tot dit is beoordeeld. De bestaande annulering en lijnverwijdering van
verwerkte bons gebruiken `bonlijn.gereserv`, niet de door deze actie
geboekte `te-leveren`. Daarom is hun tegenboeking niet gegarandeerd
symmetrisch voor een via deze actie verwerkte bon. Generieke
`PUT /web/bon/{bonnr}` weigert O → V/B/D met HTTP 409 en verwijst naar
`POST /web/documenten/orderbevestiging/{bonnr}/definitief`.
Gebruik V12 Scherm nooit op gedeelde 4500-fixtures. Labels, dispatch en
opslag maken geen deel uit van deze actie.
