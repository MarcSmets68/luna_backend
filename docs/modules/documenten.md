# Documenten afdrukken (deel 7)

Dit is alleen uitvoer. Voorbeeld, PDF en herdruk lezen de huidige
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

Definitief maken, status O → V, labels, dispatch en opslag vallen buiten
dit stuk. Gebruik V12 Scherm nooit op gedeelde 4500-fixtures.
