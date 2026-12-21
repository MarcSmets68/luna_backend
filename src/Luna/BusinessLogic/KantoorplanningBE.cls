/*------------------------------------------------------------------------
    File        : KantoorplanningBE.cls
    Purpose     : Read-only Business Entity for GET /web/rapportage/kantoorplanning.
                  Combines the Week 3 LunaV12 office planning sources for a
                  period without merging distinct date kinds or blocking on
                  V12 conditions:
                    - Actie 3-1: klantorders (bon.lev-dat, bon_led lijn 30
                      gewenste deadline, bon_led lijn 70 / bonlijn tekeningakkoord)
                    - Actie 3-2: inkoop (Zoek/WijzOrd.w ordlijn.lev-dat + order/lak impact)
                    - Actie 3-3: productie (Productie.w samengestelde artikelen)
                    - Actie 3-4: leveringen (open pakbon + afleveringsnota levering)
                    - Actie 3-5: plaatsingen (plaatsing dossier + LstTePlaatsen.w)
    Syntax      : Called from Luna.Web.RapportageHandler
                  (GET /web/rapportage/kantoorplanning?datumVan=...&datumTot=...)
    Author(s)   : Devin
    Created     : 2026-12-21
  ----------------------------------------------------------------------*/

USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.KantoorplanningBE:

    METHOD PRIVATE CHARACTER CleanText( INPUT pcValue AS CHARACTER ):
        IF pcValue EQ ? THEN RETURN "":u.
        RETURN TRIM(pcValue).
    END METHOD.

    METHOD PRIVATE LOGICAL InBereik( INPUT pdDatum AS DATE, INPUT pdVan AS DATE, INPUT pdTot AS DATE ):
        IF pdDatum EQ ? THEN
            RETURN (pdVan EQ ? AND pdTot EQ ?).
        IF pdVan NE ? AND pdDatum LT pdVan THEN RETURN FALSE.
        IF pdTot NE ? AND pdDatum GT pdTot THEN RETURN FALSE.
        RETURN TRUE.
    END METHOD.

    METHOD PRIVATE VOID AddDateOrNull( INPUT poObj AS JsonObject, INPUT pcKey AS CHARACTER, INPUT pdVal AS DATE ):
        IF pdVal EQ ? THEN poObj:AddNull(pcKey).
        ELSE poObj:Add(pcKey, pdVal).
    END METHOD.

    METHOD PRIVATE VOID AddIntOrNull( INPUT poObj AS JsonObject, INPUT pcKey AS CHARACTER, INPUT piVal AS INTEGER ):
        IF piVal EQ ? OR piVal LE 0 THEN poObj:AddNull(pcKey).
        ELSE poObj:Add(pcKey, piVal).
    END METHOD.

    METHOD PRIVATE VOID LeesKlantordersProductieEnTePlaatsen(
        INPUT pdVan         AS DATE,
        INPUT pdTot         AS DATE,
        INPUT paKlantorders AS JsonArray,
        INPUT paProductie   AS JsonArray,
        INPUT paPlaatsingen AS JsonArray ):

        DEFINE BUFFER bBon     FOR bon.
        DEFINE BUFFER bLijn    FOR bonlijn.
        DEFINE BUFFER bLed     FOR bon_led.
        DEFINE BUFFER bLedTek  FOR bon_led.
        DEFINE BUFFER bOrdLijn FOR ordlijn.
        DEFINE BUFFER bArt     FOR artikel.

        DEFINE VARIABLE oItem              AS JsonObject NO-UNDO.
        DEFINE VARIABLE dGewensteDatum     AS DATE       NO-UNDO.
        DEFINE VARIABLE cTekeningStatus    AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE lTekeningAkkoord   AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE dTekeningVerstuurd AS DATE       NO-UNDO.
        DEFINE VARIABLE iOvertijdInkoop    AS INTEGER    NO-UNDO.
        DEFINE VARIABLE cGroepTekStatus    AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE lGroepTekAkkoord   AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE dGroepTekVerstuurd AS DATE       NO-UNDO.

        FOR EACH bBon NO-LOCK
            WHERE bBon.stempel EQ "O":u
               OR bBon.stempel EQ "V":u
               OR bBon.stempel EQ "B":u
            BY bBon.bonnr:

            /* Actie 3-5a: Overzicht 'Te plaatsen' (Lijst/LstTePlaatsen.w:572-574) */
            IF bBon.plaatsing-wijze EQ "Te plaatsen":u
               AND InBereik(bBon.datum, pdVan, pdTot) THEN
            DO:
                oItem = NEW JsonObject().
                oItem:Add("subBron":u, "te-plaatsen":u).
                AddIntOrNull(oItem, "planr":u, bBon.planr).
                oItem:Add("bonnr":u, bBon.bonnr).
                oItem:Add("klnr":u, bBon.klnr).
                oItem:Add("klant":u, CleanText(bBon.naam)).
                oItem:Add("referentie":u, CleanText(bBon.u-ref)).
                AddDateOrNull(oItem, "datum":u, bBon.datum).
                oItem:Add("datumSoort":u, "te-plaatsen-bondatum":u).
                oItem:Add("plaatsingswijze":u, CleanText(bBon.plaatsing-wijze)).
                oItem:Add("vrtgw":u, "":u).
                oItem:Add("medewerker":u, "":u).
                oItem:Add("afgesloten":u, FALSE).
                paPlaatsingen:Add(oItem).
            END.

            /* Gather bon-level drawing approval, requested deadline, overdue purchase lines,
               and Actie 3-3 composite production lines in one pass over bonlijn/bon_led. */
            ASSIGN
                dGewensteDatum     = ?
                cTekeningStatus    = "":u
                lTekeningAkkoord   = FALSE
                dTekeningVerstuurd = ?
                iOvertijdInkoop    = 0.

            FOR EACH bOrdLijn NO-LOCK
                WHERE bOrdLijn.bonnr   EQ bBon.bonnr
                  AND bOrdLijn.stempel NE "D":u:
                IF bOrdLijn.te-leveren GT 0
                   AND bOrdLijn.lev-dat NE ?
                   AND bOrdLijn.lev-dat LT TODAY THEN
                    iOvertijdInkoop = iOvertijdInkoop + 1.
            END.

            FOR EACH bLed NO-LOCK
                WHERE bLed.bonnr    EQ bBon.bonnr
                  AND bLed.led_lijn EQ 0:
                IF bLed.lijnnr EQ 30 AND bLed.artnr EQ "K00":u AND bLed.datum NE ? THEN
                DO:
                    IF dGewensteDatum EQ ? OR bLed.datum LT dGewensteDatum THEN
                        dGewensteDatum = bLed.datum.

                    /* Emit separate requested-deadline item if in period (never merged with bon.lev-dat) */
                    IF InBereik(bLed.datum, pdVan, pdTot) THEN
                    DO:
                        ASSIGN
                            cGroepTekStatus    = "":u
                            lGroepTekAkkoord   = FALSE
                            dGroepTekVerstuurd = ?.
                        FIND FIRST bLedTek NO-LOCK
                            WHERE bLedTek.bonnr    EQ bBon.bonnr
                              AND bLedTek.groepnr  EQ bLed.groepnr
                              AND bLedTek.led_lijn EQ 0
                              AND bLedTek.lijnnr   EQ 70 NO-ERROR.
                        IF AVAILABLE bLedTek THEN
                            ASSIGN
                                cGroepTekStatus    = CleanText(bLedTek.artnr)
                                lGroepTekAkkoord   = (bLedTek.switch1 EQ TRUE)
                                dGroepTekVerstuurd = bLedTek.datum.

                        oItem = NEW JsonObject().
                        oItem:Add("bonnr":u, bBon.bonnr).
                        AddIntOrNull(oItem, "groepnr":u, bLed.groepnr).
                        oItem:Add("klnr":u, bBon.klnr).
                        oItem:Add("klant":u, CleanText(bBon.naam)).
                        oItem:Add("referentie":u, CleanText(bBon.u-ref)).
                        oItem:Add("stempel":u, CleanText(bBon.stempel)).
                        AddDateOrNull(oItem, "datum":u, bLed.datum).
                        oItem:Add("datumSoort":u, "gewenste-deadline":u).
                        AddDateOrNull(oItem, "leverdatum":u, bBon.lev-dat).
                        AddDateOrNull(oItem, "gewensteDatum":u, bLed.datum).
                        oItem:Add("tekeningStatus":u, cGroepTekStatus).
                        oItem:Add("tekeningAkkoord":u, lGroepTekAkkoord).
                        AddDateOrNull(oItem, "tekeningVerstuurd":u, dGroepTekVerstuurd).
                        oItem:Add("overtijdInkoopRegels":u, iOvertijdInkoop).
                        paKlantorders:Add(oItem).
                    END.
                END.

                IF bLed.lijnnr EQ 70 THEN
                DO:
                    IF cTekeningStatus EQ "":u THEN
                        cTekeningStatus = CleanText(bLed.artnr).
                    IF bLed.switch1 EQ TRUE THEN
                        lTekeningAkkoord = TRUE.
                    IF dTekeningVerstuurd EQ ? AND bLed.datum NE ? THEN
                        dTekeningVerstuurd = bLed.datum.
                END.
            END.

            FOR EACH bLijn NO-LOCK
                WHERE bLijn.bonnr EQ bBon.bonnr:

                IF cTekeningStatus EQ "":u AND CleanText(bLijn.productietekening) NE "":u THEN
                    cTekeningStatus = CleanText(bLijn.productietekening).
                IF NOT lTekeningAkkoord AND bLijn.swAkkoordKlant EQ TRUE THEN
                    lTekeningAkkoord = TRUE.
                IF dTekeningVerstuurd EQ ? AND bLijn.datumVerstuurd NE ? THEN
                    dTekeningVerstuurd = bLijn.datumVerstuurd.

                /* Actie 3-3: Productiewerklijst samengestelde artikelen (Productie.w:2692-2751) */
                IF bLijn.kolomtitel EQ FALSE
                   AND bLijn.infolijn EQ FALSE
                   AND bLijn.subtotaal EQ FALSE
                   AND bLijn.te-leveren GT 0
                   AND bLijn.gereserv LT bLijn.te-leveren
                   AND InBereik(bBon.lev-dat, pdVan, pdTot) THEN
                DO:
                    FIND FIRST bArt NO-LOCK
                        WHERE bArt.artnr EQ bLijn.artnr
                          AND bArt.soort EQ TRUE NO-ERROR.
                    IF AVAILABLE bArt THEN
                    DO:
                        oItem = NEW JsonObject().
                        oItem:Add("bonnr":u, bBon.bonnr).
                        oItem:Add("lijnnr":u, bLijn.lijnnr).
                        AddIntOrNull(oItem, "groepnr":u, bLijn.groepnr).
                        oItem:Add("klnr":u, bBon.klnr).
                        oItem:Add("klant":u, CleanText(bBon.naam)).
                        oItem:Add("artnr":u, CleanText(bLijn.artnr)).
                        oItem:Add("omschrijving":u, CleanText(bLijn.omschr)).
                        oItem:Add("teLeveren":u, bLijn.te-leveren - bLijn.gereserv).
                        AddDateOrNull(oItem, "datum":u, bBon.lev-dat).
                        oItem:Add("datumSoort":u, "productie-leverdatum":u).
                        oItem:Add("stempel":u, CleanText(bBon.stempel)).
                        oItem:Add("lockId":u, CleanText(bBon.LockID)).
                        oItem:Add("voorbewerking":u, bArt.swVoorbewerking EQ TRUE).
                        paProductie:Add(oItem).
                    END.
                END.
            END.

            /* Actie 3-1: Klantorder leverdatum */
            IF InBereik(bBon.lev-dat, pdVan, pdTot) THEN
            DO:
                oItem = NEW JsonObject().
                oItem:Add("bonnr":u, bBon.bonnr).
                oItem:AddNull("groepnr":u).
                oItem:Add("klnr":u, bBon.klnr).
                oItem:Add("klant":u, CleanText(bBon.naam)).
                oItem:Add("referentie":u, CleanText(bBon.u-ref)).
                oItem:Add("stempel":u, CleanText(bBon.stempel)).
                AddDateOrNull(oItem, "datum":u, bBon.lev-dat).
                oItem:Add("datumSoort":u, "leverdatum":u).
                AddDateOrNull(oItem, "leverdatum":u, bBon.lev-dat).
                AddDateOrNull(oItem, "gewensteDatum":u, dGewensteDatum).
                oItem:Add("tekeningStatus":u, cTekeningStatus).
                oItem:Add("tekeningAkkoord":u, lTekeningAkkoord).
                AddDateOrNull(oItem, "tekeningVerstuurd":u, dTekeningVerstuurd).
                oItem:Add("overtijdInkoopRegels":u, iOvertijdInkoop).
                paKlantorders:Add(oItem).
            END.
        END.

    END METHOD.

    /* Actie 3-2: Inkoop overtijd & impact op klantorder en lak (Zoek/WijzOrd.w:516-527) */
    METHOD PRIVATE VOID LeesInkoop(
        INPUT pdVan    AS DATE,
        INPUT pdTot    AS DATE,
        INPUT paInkoop AS JsonArray ):

        DEFINE BUFFER bOrder   FOR order.
        DEFINE BUFFER bOrdLijn FOR ordlijn.
        DEFINE BUFFER bDupLijn FOR ordlijn.
        DEFINE BUFFER bLever   FOR lever.
        DEFINE BUFFER bBon     FOR bon.
        DEFINE BUFFER bBonLijn FOR bonlijn.
        DEFINE BUFFER bArt     FOR artikel.

        DEFINE VARIABLE oItem               AS JsonObject NO-UNDO.
        DEFINE VARIABLE cLeverancier        AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cKlant              AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE dProjectDatum       AS DATE       NO-UNDO.
        DEFINE VARIABLE lOverschrijdtProj   AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE lAmbigue            AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE lLakImpact          AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE cLakBehandeling     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE iMatchCount         AS INTEGER    NO-UNDO.

        FOR EACH bOrder NO-LOCK
            WHERE bOrder.stempel EQ "O":u
               OR bOrder.stempel EQ "V":u
               OR bOrder.stempel EQ "B":u
            BY bOrder.ordnr:

            FIND FIRST bLever NO-LOCK WHERE bLever.levnr EQ bOrder.levnr NO-ERROR.
            cLeverancier = (IF AVAILABLE bLever THEN CleanText(bLever.naam) ELSE "":u).

            FOR EACH bOrdLijn NO-LOCK
                WHERE bOrdLijn.ordnr   EQ bOrder.ordnr
                  AND bOrdLijn.stempel NE "D":u
                BY bOrdLijn.lijnnr:

                IF NOT InBereik(bOrdLijn.lev-dat, pdVan, pdTot) THEN NEXT.

                ASSIGN
                    cKlant            = "":u
                    dProjectDatum     = ?
                    lOverschrijdtProj = FALSE
                    lAmbigue          = FALSE
                    lLakImpact        = FALSE
                    cLakBehandeling   = "":u
                    iMatchCount       = 0.

                IF bOrdLijn.bonnr GT 0 THEN
                DO:
                    FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ bOrdLijn.bonnr NO-ERROR.
                    IF AVAILABLE bBon THEN cKlant = CleanText(bBon.naam).

                    FIND FIRST bBonLijn NO-LOCK
                        WHERE bBonLijn.bonnr  EQ bOrdLijn.bonnr
                          AND bBonLijn.lijnnr EQ bOrdLijn.blijnnr NO-ERROR.
                    IF AVAILABLE bBonLijn THEN
                    DO:
                        dProjectDatum = bBonLijn.project-dat.
                        IF bBonLijn.te-leveren GT 0
                           AND bBonLijn.project-dat NE ?
                           AND bOrdLijn.lev-dat NE ?
                           AND bBonLijn.project-dat LT bOrdLijn.lev-dat THEN
                            lOverschrijdtProj = TRUE.
                    END.

                    /* Check non-unique ordlijn-x4 (DB-03/05) */
                    FOR EACH bDupLijn NO-LOCK
                        WHERE bDupLijn.bonnr   EQ bOrdLijn.bonnr
                          AND bDupLijn.blijnnr EQ bOrdLijn.blijnnr
                          AND bDupLijn.stempel NE "D":u:
                        iMatchCount = iMatchCount + 1.
                        IF iMatchCount GT 1 THEN LEAVE.
                    END.
                    lAmbigue = (iMatchCount GT 1).
                END.

                IF CleanText(bOrdLijn.artnr) NE "":u THEN
                DO:
                    FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bOrdLijn.artnr NO-ERROR.
                    IF AVAILABLE bArt THEN
                    DO:
                        cLakBehandeling = CleanText(bArt.led-coating).
                        lLakImpact = (CleanText(bArt.led-alu) NE "":u OR cLakBehandeling NE "":u).
                    END.
                END.

                oItem = NEW JsonObject().
                oItem:Add("ordnr":u, bOrdLijn.ordnr).
                oItem:Add("lijnnr":u, bOrdLijn.lijnnr).
                oItem:Add("levnr":u, bOrder.levnr).
                oItem:Add("leverancier":u, cLeverancier).
                oItem:Add("artnr":u, CleanText(bOrdLijn.artnr)).
                oItem:Add("omschrijving":u, CleanText(bOrdLijn.omschr)).
                AddDateOrNull(oItem, "datum":u, bOrdLijn.lev-dat).
                oItem:Add("datumSoort":u, "inkoop-leverdatum":u).
                oItem:Add("teLeveren":u, bOrdLijn.te-leveren).
                oItem:Add("gewijzigd":u, bOrdLijn.gewijzigd EQ TRUE).
                oItem:Add("overtijd":u, bOrdLijn.lev-dat NE ? AND bOrdLijn.lev-dat LT TODAY).
                AddIntOrNull(oItem, "bonnr":u, bOrdLijn.bonnr).
                AddIntOrNull(oItem, "blijnnr":u, bOrdLijn.blijnnr).
                oItem:Add("klant":u, cKlant).
                AddDateOrNull(oItem, "projectDatum":u, dProjectDatum).
                oItem:Add("overschrijdtProject":u, lOverschrijdtProj).
                oItem:Add("ambigueKoppeling":u, lAmbigue).
                oItem:Add("lakImpact":u, lLakImpact).
                oItem:Add("lakBehandeling":u, cLakBehandeling).
                paInkoop:Add(oItem).
            END.
        END.

    END METHOD.

    /* Actie 3-4: Leveringen (open pakbonnen + afleveringsnota's) */
    METHOD PRIVATE VOID LeesLeveringen(
        INPUT pdVan        AS DATE,
        INPUT pdTot        AS DATE,
        INPUT paLeveringen AS JsonArray ):

        DEFINE BUFFER bPakbon    FOR pakbon.
        DEFINE BUFFER bPaklijn   FOR paklijn.
        DEFINE BUFFER bLevering  FOR levering.
        DEFINE BUFFER bLeverlijn FOR leverlijn.
        DEFINE BUFFER bKlant     FOR klant.

        DEFINE VARIABLE oItem      AS JsonObject NO-UNDO.
        DEFINE VARIABLE dPlanDatum AS DATE       NO-UNDO.
        DEFINE VARIABLE cSoort     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE iBonnr     AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iPaknr     AS INTEGER    NO-UNDO.
        DEFINE VARIABLE cKlant     AS CHARACTER  NO-UNDO.

        FOR EACH bPakbon NO-LOCK
            WHERE bPakbon.stempel EQ "O":u
               OR bPakbon.stempel EQ "V":u
               OR bPakbon.stempel EQ "B":u
            BY bPakbon.paknr:

            IF bPakbon.verzending NE ? THEN
                ASSIGN dPlanDatum = bPakbon.verzending
                       cSoort     = "verzending-datum":u.
            ELSE
                ASSIGN dPlanDatum = bPakbon.datum
                       cSoort     = "pakbon-datum":u.

            IF NOT InBereik(dPlanDatum, pdVan, pdTot) THEN NEXT.

            iBonnr = 0.
            FIND FIRST bPaklijn NO-LOCK
                WHERE bPaklijn.paknr EQ bPakbon.paknr
                  AND bPaklijn.bonnr GT 0 NO-ERROR.
            IF AVAILABLE bPaklijn THEN iBonnr = bPaklijn.bonnr.

            oItem = NEW JsonObject().
            oItem:Add("subBron":u, "pakbon":u).
            oItem:Add("paknr":u, bPakbon.paknr).
            oItem:AddNull("leveringNr":u).
            AddIntOrNull(oItem, "bonnr":u, iBonnr).
            oItem:Add("klnr":u, bPakbon.klnr).
            oItem:Add("klant":u, CleanText(bPakbon.naam)).
            oItem:Add("referentie":u, CleanText(bPakbon.u-ref)).
            AddDateOrNull(oItem, "datum":u, dPlanDatum).
            oItem:Add("datumSoort":u, cSoort).
            oItem:Add("stempel":u, CleanText(bPakbon.stempel)).
            oItem:Add("validatie":u, bPakbon.validatie EQ TRUE).
            oItem:Add("afgehaald":u, bPakbon.afgehaald EQ TRUE).
            AddDateOrNull(oItem, "afgehaaldDatum":u, bPakbon.afgehaald-datum).
            oItem:Add("compleet":u, bPakbon.compleet EQ TRUE).
            oItem:Add("plaatsingWijze":u, CleanText(bPakbon.plaatsing-wijze)).
            oItem:Add("opm":u, "":u).
            paLeveringen:Add(oItem).
        END.

        FOR EACH bLevering NO-LOCK
            WHERE (pdVan EQ ? OR bLevering.datum GE pdVan)
              AND (pdTot EQ ? OR bLevering.datum LE pdTot)
              AND bLevering.stempel NE "D":u
            BY bLevering.datum BY bLevering.bonnr:

            IF NOT InBereik(bLevering.datum, pdVan, pdTot) THEN NEXT.

            FIND FIRST bKlant NO-LOCK WHERE bKlant.klnr EQ bLevering.klnr NO-ERROR.
            cKlant = (IF AVAILABLE bKlant THEN CleanText(bKlant.naam) ELSE "":u).

            iPaknr = 0.
            FIND FIRST bLeverlijn NO-LOCK
                WHERE bLeverlijn.bonnr EQ bLevering.bonnr
                  AND bLeverlijn.paknr GT 0 NO-ERROR.
            IF AVAILABLE bLeverlijn THEN iPaknr = bLeverlijn.paknr.

            oItem = NEW JsonObject().
            oItem:Add("subBron":u, "afleveringsnota":u).
            AddIntOrNull(oItem, "paknr":u, iPaknr).
            oItem:Add("leveringNr":u, bLevering.bonnr).
            oItem:AddNull("bonnr":u).
            oItem:Add("klnr":u, bLevering.klnr).
            oItem:Add("klant":u, cKlant).
            oItem:Add("referentie":u, "":u).
            AddDateOrNull(oItem, "datum":u, bLevering.datum).
            oItem:Add("datumSoort":u, "afleveringsnota-datum":u).
            oItem:Add("stempel":u, CleanText(bLevering.stempel)).
            oItem:Add("validatie":u, bLevering.stempel EQ "V":u).
            oItem:Add("afgehaald":u, FALSE).
            oItem:AddNull("afgehaaldDatum":u).
            oItem:Add("compleet":u, FALSE).
            oItem:Add("plaatsingWijze":u, "":u).
            oItem:Add("opm":u, CleanText(bLevering.opm)).
            paLeveringen:Add(oItem).
        END.

    END METHOD.

    /* Actie 3-5b: Plaatsingsdossiers (Plaatsing.w) */
    METHOD PRIVATE VOID LeesPlaatsingen(
        INPUT pdVan         AS DATE,
        INPUT pdTot         AS DATE,
        INPUT paPlaatsingen AS JsonArray ):

        DEFINE BUFFER bPlaatsing FOR plaatsing.
        DEFINE BUFFER bKlant     FOR klant.

        DEFINE VARIABLE oItem      AS JsonObject NO-UNDO.
        DEFINE VARIABLE dPlanDatum AS DATE       NO-UNDO.
        DEFINE VARIABLE cSoort     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cKlant     AS CHARACTER  NO-UNDO.

        FOR EACH bPlaatsing NO-LOCK BY bPlaatsing.planr:

            IF bPlaatsing.plaatsingsdatum NE ? THEN
                ASSIGN dPlanDatum = bPlaatsing.plaatsingsdatum
                       cSoort     = "plaatsingsdatum":u.
            ELSE IF bPlaatsing.datum-afsluiting EQ ? THEN
                ASSIGN dPlanDatum = bPlaatsing.datum
                       cSoort     = "plaatsing-dossierdatum":u.
            ELSE
                NEXT.

            IF NOT InBereik(dPlanDatum, pdVan, pdTot) THEN NEXT.

            FIND FIRST bKlant NO-LOCK WHERE bKlant.klnr EQ bPlaatsing.klnr NO-ERROR.
            cKlant = (IF AVAILABLE bKlant AND CleanText(bKlant.naam) NE "":u
                      THEN CleanText(bKlant.naam)
                      ELSE CleanText(bPlaatsing.naam)).

            oItem = NEW JsonObject().
            oItem:Add("subBron":u, "dossier":u).
            oItem:Add("planr":u, bPlaatsing.planr).
            AddIntOrNull(oItem, "bonnr":u, bPlaatsing.bonnr).
            oItem:Add("klnr":u, bPlaatsing.klnr).
            oItem:Add("klant":u, cKlant).
            oItem:Add("referentie":u, "":u).
            AddDateOrNull(oItem, "datum":u, dPlanDatum).
            oItem:Add("datumSoort":u, cSoort).
            oItem:Add("plaatsingswijze":u, CleanText(bPlaatsing.plaatsing)).
            oItem:Add("vrtgw":u, CleanText(bPlaatsing.vrtgw)).
            /* DB-16: plaatsing.project is gevuld uit vrtgw.kode, nooit als project-ID presenteren. */
            oItem:Add("medewerker":u, CleanText(bPlaatsing.project)).
            oItem:Add("afgesloten":u, bPlaatsing.datum-afsluiting NE ?).
            paPlaatsingen:Add(oItem).
        END.

    END METHOD.

    METHOD PUBLIC JsonObject GetOverzicht( INPUT pdVan AS DATE, INPUT pdTot AS DATE ):

        DEFINE VARIABLE oResult       AS JsonObject NO-UNDO.
        DEFINE VARIABLE aKlantorders  AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aInkoop       AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aProductie    AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aLeveringen   AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aPlaatsingen  AS JsonArray  NO-UNDO.

        ASSIGN
            aKlantorders = NEW JsonArray()
            aInkoop      = NEW JsonArray()
            aProductie   = NEW JsonArray()
            aLeveringen  = NEW JsonArray()
            aPlaatsingen = NEW JsonArray().

        LeesKlantordersProductieEnTePlaatsen(pdVan, pdTot, aKlantorders, aProductie, aPlaatsingen).
        LeesInkoop(pdVan, pdTot, aInkoop).
        LeesLeveringen(pdVan, pdTot, aLeveringen).
        LeesPlaatsingen(pdVan, pdTot, aPlaatsingen).

        oResult = NEW JsonObject().
        AddDateOrNull(oResult, "datumVan":u, pdVan).
        AddDateOrNull(oResult, "datumTot":u, pdTot).
        oResult:Add("klantorders":u, aKlantorders).
        oResult:Add("inkoop":u, aInkoop).
        oResult:Add("productie":u, aProductie).
        oResult:Add("leveringen":u, aLeveringen).
        oResult:Add("plaatsingen":u, aPlaatsingen).

        RETURN oResult.

    END METHOD.

END CLASS.
