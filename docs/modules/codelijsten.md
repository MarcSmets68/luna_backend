# Beheer · Codelijsten (P1–P3)

P1 ontsluit de eerste elf commerciële lijsten uit V12. Latere pakketten
kunnen dezelfde route, metadata en rechtencontrole hergebruiken. Geen schemawijziging.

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
