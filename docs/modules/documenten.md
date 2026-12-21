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
De optie 'inclusief-btw' toont alleen het incl.-btw-totaal. Regelprijzen en
regelbedragen blijven zoals opgeslagen. Voor open orderbevestigingen
berekent LunaWeb de totalen in geheugen zoals V12 `LstBon.p` voor
Standaard/Netto: het telt de opgeslagen regelbedragen en Recupel op,
past de bonkorting toe op de regelbasis en rondt BTW af per BTW-code
volgens het BTW-regime. Regelkorting en `meer_min` worden niet opnieuw
toegepast op het reeds opgeslagen regelbedrag. Netto is na bonkorting
en exclusief Recupel. De berekening schrijft niet naar de bon.
Afgesloten orderbevestigingen en andere documenten blijven opgeslagen
totalen gebruiken. Open documenten worden als niet definitief aangeduid.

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

## Pakbon en factuur definitief maken (acties 7-4 en 7-5)

- **Pakbon:** rekent de opgeslagen netto-regels, korting, Recupel, BTW,
  subtotalen en gekoppelde voorschotten door; stempel wordt V, B bij een
  D-regel of D als alle regels D zijn. Dezelfde transactie hergebruikt de
  2B-leveringsboeking als `validatie=FALSE`. Daarbij horen ook de
  V12-reservatieverwijdering, afhaalhoeveelheid en uitverkoopvlag. Is een
  open pakbon al gevalideerd, dan volgt alleen documentfinalisatie, zonder
  een tweede voorraad- of klantboeking. Een losse PDF verandert
  `afgedrukt` niet.
- **Factuur:** hergebruikt de 3B-berekening en betaalboeking; verbruikt
  geen pakbonregels opnieuw, wijzigt geen nummers en behoudt merk en
  referentievoorkeur. Alleen voorraadregels zonder pakbon geven een
  voorraadmutatie en artlog (tegengesteld teken voor een creditnota).
  Automatische productie op directe regels boekt ook de stuklijst en
  de bijbehorende P-bewegingen.
  De aanmaandatum wordt voor een bestaande toepasselijke bellijstrij
  alleen ingevuld als die leeg is. Facturatie, export naar boekhouding,
  verzending en proformaverwerking blijven aparte acties.

Beide schrijfvlaggen staan standaard uit en de acties vereisen een geldige
sessie. Preview, PDF en herdruk wijzigen niets. Gebruik na een onbekende
uitkomst eerst opnieuw de preview, niet automatisch dezelfde POST.
Generieke PUT weigert de overgang van O naar V/B/D.

Nog niet aangetoond op 4500: retouren, montages en samengestelde/LED-regels,
groepen en commissie, automatische productie, tenantvarianten (waaronder
INTI), en fiscale voorschotten. Fiscale verrekening wordt geweigerd;
bestaande 2B-validaties worden niet gereconcilieerd. Geen
uitbreiding van de twee BTW-slots, kredietkoppeling, verzendbewijs of
Peppol-status (DB-09/12/14). `artlog` houdt de bestaande 2B-nummering
aan. Herdruk wijzigt merk of aanmaandatum niet.

De offline contracttest gebruikt uitsluitend een lokale HTTP-fixture:
`node scripts/Test-DocumentFinalisatieBruno.mjs` (Bruno CLI 4.4.0 moet
in de npm-cache zitten). Deze test draait geen ABL en bewijst geen
databaseboekingen.

## Aanmaning, bel- en afhaallijst (actie 7-8)

De bellijst gebruikt de zeven fasefilters en de afhaallijst de drie
fasefilters uit de V12-`OPEN QUERY BROWSER-1`-paden. Beide zijn lees-only:
de V12-lussen die contactvelden, notities en blokkering bijwerken worden
niet uitgevoerd. Afhaallijsten lezen de bestaande rijen op pakbonnummer.
De bellijst leest het actuele saldo uit `betaal` (met het V12-teken voor
creditnota's) of `proforma.totaal`; zonder passende bron is het saldo leeg.

Fase 4 (AN1) en 5 (AN2) tonen alleen verwerkte facturen met een
bijbehorende `betaal`-post van dezelfde klant met `swBetaald = FALSE`,
zoals de aanmaningsselectie in V12 `Lijst/LstAanm.w`. Het V12-bellistscherm
zelf filtert niet op die betaalstatus. Het saldo is geen filter.
De datum-, vervolg- en afhandelingsfilters gelden vóór paginering; de
factuurcursor blijft oplopend. Geplande posten komen alleen met
`alles=true` mee en bieden dan nog geen registratiepad. De aparte voorbereidings-GET
legt de geselecteerde bron en de open posten vast. De POST verwacht de
ongewijzigde selectie en bevestiging dat de aanmaning al verzonden is:
de API verzendt, print en exporteert zelf niets. Bij conflict, duplicaat
of onbekende uitkomst eerst opnieuw lezen, niet automatisch herhalen.

De registratie verwerkt de onbetaalde posten van de klant in één transactie
volgens `Lijst/LstAanm.w:645–742,847–884`. Ze zet `klant.aanmaning`,
past uitsluitend de toepasselijke factuurregels in `bellijst` aan
(`aanm-datum2` voor AN1 of `aanm-datum3` voor AN2 op vandaag + 14)
en berekent `betaal.markering` opnieuw (leeg, `***` of `###`).
De impliciete +7/terugzetting van BelLijst4–5 en de dialoogwrites worden
niet overgenomen. Los klantvoorbeeld, PDF en herdruk zijn lees-only.

`AANMANING_WRITES_ENABLED` staat standaard uit. De aparte
`LUNA_MARCTEST_AANMANING_PILOT`-map overschrijft de gewone vlag en vereist
kortlevende enable- en klantbestanden; zie de pilotinstructies. Geautomatiseerde
dispatch, verzendbewijs/-historiek en duurzame deduplicatie per dispatch
zijn niet inbegrepen (DB-09). De offline Bruno-fixture draait geen ABL:
`node scripts/Test-AanmaningBruno.mjs`.

## Afkeurrapport en rappel (7-9)

V12 `Lijst/LstAfkeur2.w:439,633–639` toont standaard rapporten vanaf
14 dagen oud: stempel V, geen afsluitdatum, rapportdatum t.e.m.
vandaag min de gekozen dagen. Luna Web biedt een gepagineerde
rappellijst met een apart gemarkeerde preview/PDF per rapport. Alle
GETs blijven lees-only, ook bij een open rapport.

`POST /web/documenten/afkeurrapport/{rapnr}/boeken` zet de stempel O → V
onder een exclusieve lock. Zoals in V12 `Lijst/LstAfkeur.w:440–480`
wordt uitsluitend voorraad geboekt als zowel het rapport als het
bestaande artikel voorraad aangeven. Voorraad wordt één keer verlaagd
en in dezelfde transactie krijgt `artlog` een regel met beweging V,
leverancier, koers, negatief aantal en het V12-documentnummer RAP.
Het webgebruikers-ID vervangt de V12-databasesessie-ID. Een ontbrekend
of niet-voorraadartikel geeft alleen de stempelwijziging. Ongeldige
voorraadaantallen, een lock of herhaling geven 409; die transacties
boeken niets.

Afkeur boeken staat standaard uit. MarcTest gebruikt het bestaande
pilotgate met een permit per rapport; zie
[4500-proef](../../scripts/pilots/README.md#afkeurrapport-boeken--marctest-pilot-7-9).
Niet meegenomen: Report Builder-opmaak of batchdruk, fysieke afdruk en
e-mail. Een duurzaam reden-/goedkeuringsspoor en verzendhistoriek
vereisen opslag buiten de bestaande rapport- en journaalvelden (DB-09);
de webactie vraagt alleen om expliciete bevestiging.
