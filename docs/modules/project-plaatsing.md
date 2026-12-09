# Deel 4 — Project en plaatsing

- `GET /web/project?projectnr=&klnr=&page=`: 25 projecten per pagina, nieuwste eerst.
- `GET /web/project/{projectnr}`: kop, contacten, interne uren en versie.
- `GET /web/plaatsing[/{planr}]`: bestaande contract blijft beschikbaar.
- `GET /web/plaatsing/{planr}/dossier`: kop, contactnotities en versie; `project` is een `vrtgw.kode`, geen dossiernummer.
- `GET /web/{project|plaatsing}/config`: `writesEnabled`, project-timingdefault en status van de klantcontactselector.
- `POST /web/{project|plaatsing}`: nieuw dossier; geen zelfgekozen dossiernummer.
- `PUT /web/{project|plaatsing}/{nr}`: wijzigingen in `kop` en optionele kindsets bij actuele `version`. Project vereist stempel O.

**Registratie:** `Luna.Web.ProjectPlaatsingHandler: /project` in `[MarcTest.ROOT.WEB]`, via de MarcTest-deploy. Bestaande `Luna.Web.PlaatsingHandler: /plaatsing` behouden.

Writes vereisen een geldig `X-Auth-Token` en `PROJECT_PLAATSING_WRITES_ENABLED=true` (standaard uit: 403). `kop` is een veldpatch. Weggelaten kindset blijft ongewijzigd; `[]` verwijdert de set. Bestaande kindrijen hebben hun eigen `lijnnr`; nieuwe rijen hebben geen lijnnummer. Commit van kop en kinderen is atomair, met kop-eerst lockvolgorde en 409 bij conflict. Geen automatische retry bij onduidelijke commit. Nieuw dossier gebruikt dezelfde V12-reeks (hoogste + 1, anders 1), met een `NO-WAIT`-lock op de hoogste rij. Dat blokkeert de V12-lezing zonder lock niet; een unieke-sleutelbotsing wordt 409. Geen gap- of racevrije garantie. De versie is een toestandstoken, geen audittrail.

## Legacy en uitstel

- 4-1/4-5 volgen V12 voor kopdefaults, afzonderlijke timingdatums/vlaggen, aparte klantrollen, snapshotadressen, de land+werfstad-lookup en optionele aanmaak van buitenlandse post, plaatsingswijze en facturatievlag. Zonder bekende landcode of werfstad geen blanco postrij. Zonder unieke postindex is gelijktijdige invoer niet gegarandeerd uniek.
- Een bestaande contactdatum kan bij opslaan alleen stijgen, ook als de notities niet worden meegestuurd. Verwijderen of verouderen van een notitie verlaagt de datum niet. Een onbekende contactdatum krijgt de kopdatum, ook als er gedateerde notities zijn (`Plaatsing.w:2449–2453`). Geen nieuwe statussen, velduren of soft-delete.
- Bestaande bon-/factuurnummers, mappen en afsluitdatum worden niet overschreven. Geen N-op-M, nieuw project-ID, rolbeleid voor herlinken of audittrail. Geen fase-/besteldactie, offerte- of orderconversie, verwijderactie, afsluiten, heropenen, mail, bestandssysteem, voorraad of kruiswrites. Geen nieuw deelorder-, BTW-, sluitbewijs- of bellijstbeleid.
- Marc bevestigde dat Plaatsing.w nog in gebruik is. Marc bevestigde ook dat lichtstudiecheques met de EUR 500-splitsing niet meer in gebruik zijn; dit gedeelte van 4-3 wordt niet herbouwd. Andere lichtstudie-/betaalacties vallen eveneens buiten dit stuk.
- DB-fase: DB-02 Unicode-schema/codepagemigratie, DB-09 audit/workflow, DB-10 DB-sequences, DB-11 referentiële integriteit en unieke buitenlandse post, DB-16 relationele plaatsingskoppelingen/factuurhistorie. Geen schemawijziging.

Zie Bruno `Project` en `Plaatsing` voor lees-, flag-off- en geïsoleerde schrijffixtures. Contractfixtures F01/F02/F05/F08 vereisen echte testdata voor V12-pariteit, locks, rollback en codepage; geen van de echte testwrites hoort op productie of zonder expliciet akkoord.
