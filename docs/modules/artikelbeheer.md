# Artikelbeheer — stuk 5, actie 5-6

Afgebakend stamdatabeheer naast `LunaV12/Update/UpdArtikel.w`. Deze pilot is
alleen-lezen tenzij `ARTIKEL_BEHEER_WRITES_ENABLED=true`; writes vereisen ook
een geldig sessietoken, onafhankelijk van `AUTH_ENFORCE`. Zet de vlag niet
aan voor productie of zolang hetzelfde artikel ook in V12 beheerd wordt.
Geen schemawijziging.

| Methode | Pad | Contract |
| --- | --- | --- |
| GET | `/web/artikelbeheer/config` | `{ "writesEnabled": false }` |
| GET | `/web/artikelbeheer?artnr=...` | Exacte sleutel; `{ artnr, nummer, revision, velden }`; encodeer sleutel als de enige querywaarde, ook bij een letterlijk procentteken |
| POST | `/web/artikelbeheer` | `{ artnr, velden }`; 201 met nieuw detail |
| POST | `/web/artikelbeheer/kopie` | `{ artnr, bronArtnr, revision, velden }`; 201 met nieuw detail. `revision` komt van het bronartikel; `velden` overschrijft de standaardkopie |
| PUT | `/web/artikelbeheer?artnr=...` | `{ revision, velden }`; 200 met nieuw detail. Ontbrekende velden blijven behouden. |

**Veldset:** `x-ref, merk, type, omschr-n, omschr-f, groep, levnr, magazijn,
doos, pickingkode, pickingkleur, barcode, omschr-off, tekst, info, gewicht,
minv, maxv, verpakking, nomaverpakking`. Onbekende velden, incompatibele
tekens/veldlengtes en ongeldige getallen worden geweigerd (400).
Een positieve leverancier moet bestaan. Nul is een waarde, geen bewijs
dat een grens bewust is ingesteld. Bij aanmaak/kopie moet een sleutel met
punt een bestaand `lever-voorzet` t/m de eerste punt hebben en mag ze geen
underscore bevatten (V12 4249–4273); wijzigen verandert de sleutel niet.

**Coexistentie.** Aanmaak/kopie gebruiken `artikel-x09` hoogste
`nummer + 1` (1 bij een lege tabel, V12 8494–8505). PASOE neemt een
NO-WAIT-lock op de laatste rij en hercontroleert de top vóór toekenning.
De index is niet uniek en V12 neemt deze allocatielock niet: dit biedt
geen cross-client garantie wanneer V12/import gelijktijdig nieuwe nummers
toekennen. Houd aanmaak/kopie tijdens de pilot bij één schrijvende route.
Bestaande records worden onder NO-WAIT-lock herlezen; lock, duplicaat of
afwijkend revisiebewijs geeft 409. Revisies betreffen de beheerde velden,
niet de boekvoorraad. Beschouw een netwerkfout niet als bewijs dat de
transactie is teruggedraaid; controleer eerst op exacte sleutel.

**Kopie** (V12 3585–3628): nieuw artikel, geen voorraad- of besteltransfer.
Alleen beschrijvende/lokale stamdata worden overgenomen. Referentie,
barcode, advertentietekst en pickingcodes beginnen leeg om
identiteitsconflicten te vermijden. Levenscyclus- en voorraadclassificatie
blijven op de DB-defaults. Dit is geen kopie van prijsprofiel of stuklijst.

**Bewust niet in deze schrijfroutes.** V12 8518–8537 en 8561–8659
vervangen staffel/netto- en BOM/subregels en schrijven afgeleide bedragen,
mogelijk ook bij parentartikelen. Die prijsprofielen, BOM-onderhoud,
prijsherberekening/propagatie en gefilterde Recupel-bulk ontbreken in deze
pilot; gebruik V12 hiervoor tot afzonderlijke begrensde contracten hun
prijs- en neveneffecten vastleggen. Onbekende arrays worden dus niet als
lege kindset geïnterpreteerd. Geen losse wijzigingen van prijzen, BTW,
Recupel, voorraad/classificatie, bestellingen, lifecycle, LED of portaal,
noch Sikta-omschrijving, rapport, export of e-mail. Generieke artikel-CRUD
is ongewijzigd en wordt niet vanuit dit scherm gebruikt.

**MarcTest (LunaNew test 4500):** voeg in `[MarcTest.ROOT.WEB]` met het eerst
vrije nummer toe: `handlerN=Luna.Web.ArtikelBeheerHandler: /artikelbeheer`.
Read-only preflight: `Test Endpoint.bru`, `Artikel/BeheerConfigUit.bru`,
`Artikel/BeheerDetail.bru`, `Artikel/BeheerOntbreekt.bru`. Controleer niet
alleen statussen maar ook de JSON-asserts (de CI-read-onlyrunner controleert
geen Bruno-bodyasserts). Gebruik voor een writepilot uitsluitend de
goedgekeurde 4500-pilotprocedure en verifieer nadien opnieuw dat de vlag
uit staat.
