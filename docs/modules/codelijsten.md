# Beheer · Codelijsten (P1–P5)

P1 ontsluit de eerste elf commerciële lijsten uit V12. Latere pakketten
kunnen dezelfde route, metadata en rechtencontrole hergebruiken. Geen schemawijziging.

## P5 · Fiscale en financiële parameters

De categorie `financieel` bevat `btw-kode`, `btw-regime`, `recupel`,
`munt`, `rekening` en `bank`. Lezen: Directie/Beheer of Facturatie.
Schrijven: alleen de sessievlag `admin`, niet alleen op basis van niveau, en
niet bij `LUNA_READ_ONLY=TRUE`. PASOE logt actie, lijst, sleutel en gebruiker
na elke geslaagde wijziging. Er zijn geen schemawijzigingen.

V12-pariteit: primaire sleutels blijven vast. `standaard=true` wist de
standaardvlag van andere rijen voor BTW-code, BTW-regime en munt, maar niet
voor rekening. De vier BTW-regimeteksten blijven meerregelig. De
BTW-rekeningnummers zijn, net als in V12, geen gevalideerde lookups.
`bank.volgnr` is niet bewerkbaar in V12 en wordt niet opgenomen in de API.
De P5-validatie begrenst het BTW-percentage en vereist een positieve koers.
Een wijziging van een Recupel-categorie wijzigt geen artikelen; de aparte
V12-bulkactie `RecupArtikel` valt buiten deze CRUD.

| Lijst | Verwijderen |
|---|---|
| `btw-kode` | 405 tot de databasefase: historische BTW-regels zijn ongeïndexeerd. |
| `btw-regime` | 409 bij `btw-reg` in klant, lever, bon, factuur, offerte, order, pakbon, proforma of project. |
| `recupel` | 409 bij `artikel.recup-categorie`. |
| `munt` | 409 bij `munt` in klant, lever, artikel, bon, factuur, offerte, order, pakbon, proforma, betaal, voorschot, artlog of leverlijn. |
| `rekening` | 409 bij `reknr`/`reknr-recup` in BTW-code of BTW-regime, of `klant.reknr`. |
| `bank` | 409 als een niet-lege `bicnr` voorkomt in `lever.bicnr`. `syspara.bank` is het eigen IBAN, geen bankcode; `syspara.bicnr` is de eigen BIC, geen lookup naar de banklijst. |

Zie [het P5-contract](../../README.md#p5--fiscale-en-financiële-parameters) en
[`bruno/Codelijsten`](../../bruno/Codelijsten). Schrijfproef alleen in een
bevestigd schrijfslot op TEST 4500 met rollback van alle wijzigingen.

## P4 · Kleur-, lak- en productie-/QC-codes

P4 volgt inventaris §4: acht lijsten in categorie `kleur-lak` op
`/web/codes` en vier samengestelde lijsten op `/web/kleur-lak`.
Zie [het P4-contract](../../README.md#p4--kleur-lak-productie-en-qc)
voor sleutels, veldtypes en JSON-voorbeelden.

| V12 (`Update/`) | Gedrag in Beheer |
|---|---|
| `Led_KleurSoort.w`, `Led_SpecialPowder.w`, `Led_Special.w`, `Led_Kleurkode.w`, `Led_ProfKleur.w` | Onderhoud via `CodeLijstBE`; bestaande sleutels blijven ongewijzigd. `Led_Special` en `Led_ProfKleur` valideren een ingevulde kabelkleur via `led_kabel`. |
| `Led_RAL.w`, `Led_NCS.w` | In Beheer alleen lezen; schrijfpogingen geven 403. |
| `Led_ProfielGroep.w:403–422` | Alleen `dagen_productie` is wijzigbaar; portaalvelden blijven ongewijzigd. |
| `Led_KleurAfwerking.w:435–462` | Controle op bestaande kleursoort; standaardreset binnen dezelfde kleursoort in één transactie. |
| `Led_LakTechniek.w:424–432,489–492` | `kleursoort` is de kommagescheiden tekst van de V12-selectielijst. Ingevulde tokens moeten bestaande kleursoorten zijn. |
| `Led_TechniekLever.w:189,541–561` | Sleutel op techniekcode, kleursoort, LED-type en leverancier. `instelkost` en `vprijs` worden zonder ondergrens bewaard; `kleursupplement` blijft ongewijzigd. |
| `Led_QCcontrolepunten.w:473–530` | Server genereert het lijnnummer per groep/complex; append in stappen van 100 of invoegen op het afgeronde midden. Alleen `omschr` en `swInfo` zijn wijzigbaar. |

Waar verwijderen is toegestaan, geeft Beheer 409 bij gevonden referenties.
Een laktechniek die door een leverancier op techniekcode wordt gebruikt,
blijft beschermd wanneer die korte code over meerdere samengestelde
sleutels voorkomt. De controles lezen zonder locks; ze
introduceren geen database-FK of garantie tegen gelijktijdig schrijven vanuit V12.

De volgende controles zijn hersteld op basis van alleen-lezen metingen
op TEST 4500:

| Lijst | Gemeten controle per tabel |
|---|---|
| `QC_controlepunten` | `art_profiel` 1 ms; `bon_led` 2.382 ms; `bon_led_qc` 1 ms. De verwijdercontrole zoekt profielartikelen per groep op en loopt `bon_led` hoogstens eenmaal door, ook als de groep meerdere artikelen heeft. |
| `led_profielgroep` | `bonlijn.profielgroep` 2.000 ms; `weborder.profielgroep` 18 ms. |
| `led_profkleur` | `bonlijn.profielkleur` 2.689 ms; `weborder.profielkleur` 174 ms. |

De ongeïndexeerde `SiktaKleurKodes`-arrays blijven uitgesloten. De zeven
grote scans namen op TEST 4500 samen **88,3 s voor 4,95 miljoen rijen**:

| Tabel | Gemeten duur |
|---|---:|
| `offlijn` | 25,7 s |
| `off_led` | 15,4 s |
| `bonlijn` | 11,9 s |
| `paklijn` | 11,6 s |
| `faclijn` | 10,2 s |
| `bon_led` | 7,3 s |
| `fac_led` | 6,3 s |

Ook de arrays in `proflijn` en `tmp-lijn` blijven uitgesloten; ze zijn niet
in de bovenstaande meetcijfers opgenomen. Voor `led_sp` en `led_sc` zijn
de arrays de enige bekende verwijderreferenties.

Om verwijdering van gebruikte codes zonder deze scans te voorkomen, is
DELETE tot de databasefase uitgeschakeld voor `led_kleursoort`, `led_sp`,
`led_sc` en `led_kleurafwerking` (`/web/kleur-lak/afwerkingen`).
Deze lijsten melden `canDelete: false` en Beheer verbergt Verwijderen.
Een geldig DELETE-verzoek van een bevoegde gebruiker geeft HTTP 405,
ook op de bestaande route `/web/led-kleurafwerking/{kleursoort}/{kode}`
en als de code niet in gebruik is. Toevoegen en wijzigen blijven
beschikbaar volgens de bestaande schrijfrechten.

Schrijven vereist niveau 1–2 en respecteert `LUNA_READ_ONLY`.
`NO-WAIT`-locks geven 409; geslaagde mutaties worden met gebruiker
in de PASOE-log vastgelegd. De bestaande RAL-, NCS- en afwerkinghandlers
blijven staan voor bestaande afnemers. Voer schrijvende Bruno-verzoeken
alleen uit in een goedgekeurd TEST 4500-slot, met volledige rollback.
Voor nieuwe fixtures in de vier geblokkeerde lijsten is API-DELETE geen
rollbackoptie; voer de aanmaakproeven alleen uit met vooraf geregelde
opruiming buiten die API.

## P1 · V12-pariteit

Alle lijsten hebben een unieke primaire index op `kode`; de gebruiker voert
de code zelf in (geen nummering, teller of sequence). Een bestaande code kan
niet worden hernoemd. `proj_type` heeft alleen toevoegen en verwijderen.
Alleen `vrtgw` heeft een passiefvlag. `soort.pct` is geen wijzigbaar veld in V12
en is niet opgenomen. De beide `vomschr`-velden zijn arrays van vier teksten,
zoals op de V12-schermen (geen enkele losse Franse omschrijving).

| Lijst | V12 (onder `Update/`; toevoegen/wijzigen en verwijderen) | V12-neveneffect bij bewaren |
|---|---|---|
| `vrtgw` | `UpdVrtgw.w:620,305` | Geen bijkomende tabelmutatie |
| `groep` | `UpdGroep.w:585,287` | Geen |
| `soort` | `UpdSoort.w:605–616,294` | Andere standaardcodes terugzetten |
| `type` | `UpdType.w:617,315` | Geen |
| `type_onderdeel` | `UpdTypeOnderdeel.w:599–610,289` | Andere standaardcodes terugzetten |
| `aktiviteit` | `UpdAkt.w:605–616,294` | Andere standaardcodes terugzetten |
| `aanspreking` | `UpdAanspr.w:649–660,334` | Andere standaardcodes terugzetten |
| `proj_type` | `UpdProjType.w:562,281` | Geen |
| `bemiddeling` | `UpdBemid.w:577,283` | Geen |
| `eindklant` | `UpdEind.w:577,283` | Geen |
| `verkoop` | `UpdVerk.w:577,283` | Geen |

`CodeLijstBE.SaveItem` voert de V12-mutatie uit; alleen bij
`standaard: true` zet `ResetStandard` de andere standaarden terug.
`DeleteItem` wijkt bewust af van V12: een gebruikte code geeft HTTP 409 in
plaats van een verwijdering. De referenties in `Referenties` zijn gebaseerd op
`Databases/LunaNew.df` en de V12-lookups. Let o.a. op `afkeur.type` (Type),
`artikel.type` (Type onderdelen, x(15)) en `project.type` (Projecttype,
x(20)); gelijknamige velden in andere domeinen zijn niet automatisch
referenties. Bij kortingen staat de groepscode in `artnr` wanneer `swGroep`
aan staat; de soortcode kan in `klnr` staan. Referenties worden zonder
locks gelezen. Ook V12 kan zonder een database-FK gelijktijdig een
referentie toevoegen; de controle maakt bestaande referenties zichtbaar,
maar creëert geen nieuwe schema- of cross-client-lockgarantie.

Schrijfacties vereisen een geldige sessie op niveau 1 of 2 en volgen het
bestaande `LUNA_READ_ONLY`-beleid. Locks geven 409; de wijziging en eventuele
standaardreset zitten in één transactie. Na een geslaagde mutatie vermeldt
de PASOE-log de actie, lijst, code en gebruiker (`CodeLijst`).

## Contract en verificatie

Zie [README](../../README.md#beheer--codelijsten-webcodes) en
[`bruno/Codelijsten`](../../bruno/Codelijsten). De schrijvende Bruno-verzoeken
zijn handmatige voorbeelden; gebruik ze niet tegen productie of met een
bestaande code. Voor schrijfproef op TEST (4500) moeten vooraf toestand,
conflicten en herstel worden vastgelegd; bij testen via HTTP zijn create,
update en delete aparte transacties en vereist de proef expliciete cleanup.

## P2 · Voorwaarden & Statussen

Categorie `voorwaarden` hergebruikt hetzelfde contract en dezelfde rechten
(niveau 1–2). Alle sleutels worden ingevoerd door de gebruiker en zijn
uniek en onveranderlijk. `keyField` is `kode` behalve bij `herstelstatus`
(`stempel`); de lijstvolgorde van die laatste is `volgnr`, dan `stempel`.

| Lijst | Onderhoud in V12 (`Update/`) → `CodeLijstBE.SaveItem` / `DeleteItem` | Velden naast de sleutel |
|---|---|---|
| `btermijn` (3 tekens) | `UpdBTerm.w:621–655,316–335` | `omschr` (35), `vomschr` (4 × 1500), `termijn` (decimaal, minimaal 0), `boekhouding` (4), `standaard` |
| `bwijze` (5 tekens) | `UpdBwze.w:586–620,275–294` | `omschr` (35), `standaard` |
| `transport` (5 tekens) | `UpdTransport.w:618–652,303–322` | `omschr` (35), `vomschr` (4 × 60), `standaard` |
| `vwde` (5 tekens) | `UpdVwde.w:642–676,312–331` | `opm` (4 × 2000, meerregelig volgens de V12-editor), `standaard` |
| `herstelstatus` (30 tekens) | `UpdStatus.w:602–631,280–305,535–548` | `volgnr` (geheel getal), `swVast`, `swMagazijn`, `swTerPlaatse`, `controletijd` (decimaal) |

De vier vertalingen staan in volgorde NL, FR, EN, DE. Een aangevraagde
`standaard: true` zet de andere standaarden terug in dezelfde transactie.
`termijn` blijft decimaal: het gedeelte na de komma heeft in
`VervalDat.p` een betekenis voor de vervaldatum. Bij `herstelstatus`
blijft `swVast` na inschakelen vast: uitschakelen geeft 400, verwijderen
geeft 409. Beide guards controleren de actuele rij onder
`EXCLUSIVE-LOCK NO-WAIT`.

`Referenties` weigert verwijderen met 409 wanneer de code voorkomt in:

| Lijst | Referenties |
|---|---|
| `btermijn` | `klant.btermijn`, `lever.btermijn`; `vperiode` in `bon`, `factuur`, `offerte`, `order`, `pakbon`, `proforma`, `project`, `syspara` |
| `bwijze` | `betlijn.bwijze`, `levering.bwijze`, `voorschot.bwijze`, `project.calculatie_bwijze` |
| `transport` | `transport` in `bon`, `offerte`, `pakbon`, `lever`, `order`, `proforma`, `factuur` |
| `vwde` | `offerte.vwde` |
| `herstelstatus` | `bon_herstel.stempel` (niet het afzonderlijke documentstempel `herstel.stempel`) |

## P3 · Kortingen & Acties

| Functie | V12-bron | Gedrag in Luna Web |
|---|---|---|
| Basiskortingen | `Update/UpdBasisKort.w:395–398,744–773`, `Update/GetVoorz.w:213–230` | Maak een set aan met standaardkorting 0. Korting 0–100; regels zijn bestaande voorzetsels uit `lever-voorzet`, zonder dubbels. Bewaren vervangt de regels; verwijderen verwijdert de eigen regels mee. |
| Basiskorting toepassen | `Update/UpdBasisKort.w:464–479` | Preview, dan bevestigen. Maak ontbrekende kortingsregels aan met `swGroep = false`; sla bestaande regels voor hetzelfde klantnummer en voorzetsel over, ook als `swGroep = true`. |
| Actieprijzen | `Update/UpdActie.w:656–675`, `ActiePrijs.p:8–14` | Maximaal één actie per artikel. Beide datums tellen mee in het actieve venster. V12 had in `UpdActie.w` geen UI-guard op niet-negatieve prijzen, ingevulde datums of de volgorde van datums; de web-API valideert die bij bewaren. Bestaande rijen met ontbrekende datums blijven leesbaar en zijn niet actief. |
| Globaal overzicht | `Update/UpdKort.w` | Alleen lezen, met filters op klant/soort, artikel/voorzetsel, tekst en groepsvlag. De klantfiche blijft de plaats voor individueel onderhoud; de bulkhernoeming uit `ChangeKort.w` hoort niet bij P3. |
| Klantkortingen kopiëren | `Update/CopieKort.w:244–267` | De preview telt bron- en doelregels. Na bevestiging eerst alle doelregels wissen en dan alle bronregels kopiëren, inclusief groepskortingen. Een lege bron maakt het doel leeg. Bron en doel mogen niet dezelfde klant zijn. |

De primaire sleutels `basis.kode` en `actie.artnr` staan vast.
`basis-lijn` is eigendom van de basiskorting; toegepaste
`korting`-regels bevatten geen verwijzing naar de basiskortingscode en
blijven na verwijdering behouden. Een actieprijs is geen stamcode waar
orders naar verwijzen; verwijderen beëindigt alleen het gebruik als
actieprijs bij nieuwe berekeningen. De prijsberekening en het schema
zijn niet gewijzigd.

Beide preview-acties schrijven niets. Bevestigen herberekent de selectie
op dat moment; een preview reserveert geen records. Schrijven vereist
niveau 1 of 2, respecteert `LUNA_READ_ONLY` en gebruikt de bestaande
codelijstaudit. Elke mutatie is transactioneel; locks geven 409. De
NO-LOCK-selecties en controles maken geen nieuwe FK- of
cross-client-lockgaranties tegenover V12.

Zie [het API-contract](../../README.md#beheer--kortingen--acties) en
[`bruno/Codelijsten`](../../bruno/Codelijsten). Schrijfproef alleen binnen
een goedgekeurd TEST 4500-slot, met volledige rollback; gebruik
uitsluitend gecontroleerde testfixtures voor de bevestigde kopie.
