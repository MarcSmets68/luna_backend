USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE BUFFER bPart FOR artikel.
DEFINE BUFFER bSame FOR artlijn.
DEFINE BUFFER bNext FOR artikel.
DEFINE BUFFER bOrdered FOR artikel.
DEFINE BUFFER bLinked FOR bonlijn.
DEFINE BUFFER bNorm FOR artlijn.
DEFINE TEMP-TABLE ttVisited NO-UNDO
    FIELD artnr LIKE artikel.artnr
    INDEX ix IS PRIMARY UNIQUE artnr.
DEFINE VARIABLE oCases AS JsonArray NO-UNDO.
DEFINE VARIABLE oCase AS JsonObject NO-UNDO.
DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
DEFINE VARIABLE cV12 AS CHARACTER NO-UNDO.
DEFINE VARIABLE cOutput AS CHARACTER NO-UNDO.
DEFINE VARIABLE cKinds AS CHARACTER NO-UNDO.
DEFINE VARIABLE cSeen AS CHARACTER NO-UNDO.
DEFINE VARIABLE cKind AS CHARACTER NO-UNDO.
DEFINE VARIABLE cFirstPart AS CHARACTER NO-UNDO.
DEFINE VARIABLE i AS INTEGER NO-UNDO.
DEFINE VARIABLE iStocks AS INTEGER NO-UNDO.
DEFINE VARIABLE iEligible AS INTEGER NO-UNDO.
DEFINE VARIABLE dFirstNorm AS DECIMAL NO-UNDO.
DEFINE VARIABLE dRawMin AS DECIMAL NO-UNDO.
DEFINE VARIABLE dUnits AS DECIMAL NO-UNDO.
DEFINE VARIABLE dRatio AS DECIMAL NO-UNDO.
DEFINE VARIABLE dWebValue AS DECIMAL NO-UNDO.
DEFINE VARIABLE dV12 LIKE artikel.aantal NO-UNDO.
DEFINE VARIABLE lSpot AS LOGICAL NO-UNDO.
DEFINE VARIABLE lOrdinary AS LOGICAL NO-UNDO.
DEFINE VARIABLE lStock AS LOGICAL NO-UNDO.
DEFINE VARIABLE lDifferent AS LOGICAL NO-UNDO.
DEFINE VARIABLE lFixed AS LOGICAL NO-UNDO.
DEFINE VARIABLE lNonStock AS LOGICAL NO-UNDO.
DEFINE VARIABLE lMount AS LOGICAL NO-UNDO.
DEFINE VARIABLE lMissing AS LOGICAL NO-UNDO.
DEFINE VARIABLE lZero AS LOGICAL NO-UNDO.
DEFINE VARIABLE lDuplicate AS LOGICAL NO-UNDO.
DEFINE VARIABLE lEligible AS LOGICAL NO-UNDO.
DEFINE VARIABLE lTypePrefix AS LOGICAL NO-UNDO.
DEFINE VARIABLE lIsMontage AS LOGICAL NO-UNDO.
DEFINE VARIABLE lMismatch AS LOGICAL NO-UNDO.
DEFINE VARIABLE lCycle AS LOGICAL NO-UNDO.
DEFINE VARIABLE oOrderCases AS JsonArray NO-UNDO.
DEFINE VARIABLE oOrderCase AS JsonObject NO-UNDO.

IF NOT SESSION:BATCH-MODE OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew":u OR DBPARAM(1) EQ ?
    OR LOOKUP("-H lhdc01":u, DBPARAM(1)) EQ 0 OR LOOKUP("-S 4500":u, DBPARAM(1)) EQ 0 THEN
    UNDO, THROW NEW AppError("LunaNew test lhdc01:4500 is required.":u).
IF LOOKUP("-NL":u, SESSION:STARTUP-PARAMETERS) EQ 0 THEN
    UNDO, THROW NEW AppError("Start with -NL: V12's Sikta artlijn read has no explicit lock mode.":u).
IF SESSION:PARAMETER EQ ? OR NUM-ENTRIES(SESSION:PARAMETER, "|":u) NE 2 THEN
    UNDO, THROW NEW AppError("Supply the absolute V12 CheckStock.p path and JSON output path via -param, separated by |.":u).

ASSIGN cV12 = ENTRY(1, SESSION:PARAMETER, "|":u)
       cOutput = ENTRY(2, SESSION:PARAMETER, "|":u)
       oCases = NEW JsonArray()
       cKinds = "ordinary,empty,unused,sikta,fur,spotEmpty,montageMismatch,zeroNorm,missingComponent,duplicate,ledAluCycle":u.
IF cV12 EQ "":u OR cOutput EQ "":u OR SEARCH(cV12) EQ ? THEN
    UNDO, THROW NEW AppError("V12 CheckStock.p and a non-empty JSON output path are required.":u).

FOR EACH artikel NO-LOCK USE-INDEX artikel-x01:
    ASSIGN
        lOrdinary = artikel.soort EQ TRUE
        lSpot = NOT lOrdinary AND artikel.led-type EQ "Spot":u AND artikel.led-kenmerk EQ "SIKTA":u
        cFirstPart = "":u
        iStocks = 0
        iEligible = 0
        dFirstNorm = ?
        lDifferent = FALSE
        lFixed = FALSE
        lNonStock = FALSE
        lMount = FALSE
        lMismatch = FALSE
        lCycle = FALSE
        lMissing = FALSE
        lZero = FALSE
        lDuplicate = FALSE
        dRawMin = IF lOrdinary THEN 99999999 ELSE IF lSpot THEN 999999 ELSE 0
        dUnits = dRawMin
        oRows = NEW JsonArray().

    IF lOrdinary OR lSpot OR artikel.artnr BEGINS "NOMALED.FUR":u THEN DO:
        FOR EACH artlijn NO-LOCK WHERE artlijn.artnr EQ artikel.artnr:
            FIND FIRST bPart NO-LOCK WHERE bPart.artnr EQ artlijn.l-artnr NO-ERROR.
            lDuplicate = lDuplicate OR CAN-FIND(FIRST bSame WHERE
                bSame.artnr EQ artlijn.artnr AND bSame.l-artnr EQ artlijn.l-artnr
                AND bSame.lijnnr LT artlijn.lijnnr).
            oRow = NEW JsonObject().
            oRow:Add("artnr":u, artlijn.l-artnr).
            oRow:Add("lijnnr":u, artlijn.lijnnr).
            oRow:Add("norm":u, artlijn.aantal).
            oRow:Add("vast":u, artlijn.swVast).
            IF NOT AVAILABLE bPart THEN DO:
                lMissing = TRUE.
                oRow:Add("missing":u, TRUE).
                oRows:Add(oRow).
                NEXT.
            END.
            ASSIGN lStock = bPart.stock EQ TRUE
                   lIsMontage = CAN-FIND(FIRST led_montage WHERE led_montage.artnr EQ bPart.artnr)
                   lNonStock = lNonStock OR NOT lStock
                   lFixed = lFixed OR (lStock AND artlijn.swVast EQ TRUE AND bPart.aantal GT 0 AND bPart.aantal NE ?)
                   lMount = lMount OR (lStock AND lIsMontage)
                   lMismatch = lMismatch OR (lStock AND lIsMontage NE (bPart.type EQ "led_montage":u)).
            oRow:Add("stock":u, bPart.stock).
            oRow:Add("type":u, bPart.type).
            oRow:Add("ledMontage":u, lIsMontage).
            oRow:Add("vrij":u, bPart.aantal).
            oRow:Add("gereserveerd":u, bPart.gereserveerd).
            IF lStock THEN DO:
                iStocks = iStocks + 1.
            END.
            lEligible = (lOrdinary OR lSpot) AND lStock
                AND NOT (lOrdinary AND artlijn.swVast EQ TRUE AND bPart.aantal NE ? AND bPart.aantal GT 0)
                AND NOT (lSpot AND lIsMontage).
            IF lEligible AND artlijn.aantal EQ 0 THEN lZero = TRUE.
            IF lEligible AND artlijn.aantal NE 0 AND artlijn.aantal NE ? AND bPart.aantal NE ? THEN DO:
                IF cFirstPart EQ "":u THEN ASSIGN cFirstPart = bPart.artnr dFirstNorm = artlijn.aantal.
                IF cFirstPart NE bPart.artnr AND artlijn.aantal NE dFirstNorm THEN lDifferent = TRUE.
                ASSIGN dRatio = TRUNCATE(bPart.aantal / artlijn.aantal, 3)
                       dRawMin = MINIMUM(dRawMin, dRatio)
                       iEligible = iEligible + 1.
                oRow:Add("ratio":u, dRatio).
            END.
            oRows:Add(oRow).
        END.
    END.
    dUnits = IF dRawMin LT 0 OR dRawMin EQ 99999999 THEN 0 ELSE dRawMin.
    dWebValue = IF NOT lOrdinary AND NOT lSpot THEN ? ELSE dUnits.
    lTypePrefix = lSpot AND CAN-FIND(FIRST siktaspot WHERE siktaspot.categorie EQ "Type":u
        AND siktaspot.waarde NE "":u AND artikel.artnr BEGINS siktaspot.waarde).

    IF LOOKUP("ledAluCycle":u, cSeen) EQ 0 AND artikel.led-alu NE "" AND artikel.led-alu NE ? THEN
        RUN CheckLedAluCycle (INPUT artikel.artnr, OUTPUT lCycle).

    DO i = 1 TO NUM-ENTRIES(cKinds):
        cKind = ENTRY(i, cKinds).
        IF LOOKUP(cKind, cSeen) GT 0 THEN NEXT.
        CASE cKind:
            WHEN "ordinary":u THEN IF NOT (lOrdinary AND iStocks GE 2 AND lDifferent AND lFixed AND lNonStock AND iEligible GE 2 AND NOT lZero AND NOT lMissing) THEN NEXT.
            WHEN "empty":u THEN IF NOT (lOrdinary AND iEligible EQ 0 AND NOT lZero) THEN NEXT.
            WHEN "unused":u THEN IF lOrdinary OR lSpot OR NOT artikel.stock OR CAN-FIND(FIRST artlijn WHERE artlijn.artnr EQ artikel.artnr)
                    OR CAN-FIND(FIRST artlijn WHERE artlijn.l-artnr EQ artikel.artnr) THEN NEXT.
            WHEN "sikta":u THEN IF NOT (lSpot AND lTypePrefix AND lMount AND iEligible GT 0 AND NOT lZero AND NOT lMissing) THEN NEXT.
            WHEN "fur":u THEN IF NOT (artikel.artnr BEGINS "NOMALED.FUR":u AND oRows:Length GT 0 AND NOT lZero AND NOT lMissing) THEN NEXT.
            WHEN "spotEmpty":u THEN IF NOT (lSpot AND iEligible EQ 0 AND NOT lZero) THEN NEXT.
            WHEN "montageMismatch":u THEN IF NOT (lSpot AND lMismatch AND NOT lZero) THEN NEXT.
            WHEN "zeroNorm":u THEN IF NOT lZero THEN NEXT.
            WHEN "missingComponent":u THEN IF NOT (lMissing AND (lOrdinary OR lSpot)) THEN NEXT.
            WHEN "duplicate":u THEN IF NOT (lDuplicate AND (lOrdinary OR lSpot) AND NOT lZero) THEN NEXT.
            WHEN "ledAluCycle":u THEN IF NOT (lCycle AND NOT lZero) THEN NEXT.
        END CASE.
        ASSIGN
            cSeen = IF cSeen EQ "":u THEN cKind ELSE cSeen + ",":u + cKind
            oCase = NEW JsonObject().
        oCase:Add("kind":u, cKind).
        oCase:Add("artnr":u, artikel.artnr).
        oCase:Add("isSamengesteld":u, lOrdinary OR lSpot).
        oCase:Add("siktaUitzonderingToegepast":u, lSpot).
        oCase:Add("v12Contract":u, IF lZero THEN ? ELSE dUnits).
        IF lZero THEN
            oCase:Add("v12Status":u, "skipped-zero-norm":u).
        ELSE DO:
            dV12 = ?.
            RUN VALUE(cV12) (INPUT artikel.artnr, OUTPUT dV12).
            oCase:Add("v12Status":u, "ran":u).
        END.
        oCase:Add("v12Actual":u, IF lZero THEN ? ELSE dV12).
        oCase:Add("expectedWeb":u, dWebValue).
        oCase:Add("rawMinimum":u, dRawMin).
        oCase:Add("lines":u, oRows).
        oCases:Add(oCase).
        PUT UNFORMATTED cKind " " artikel.artnr SKIP.
    END.
    IF NUM-ENTRIES(cSeen) EQ NUM-ENTRIES(cKinds) THEN LEAVE.
END.

DO i = 1 TO NUM-ENTRIES(cKinds):
    cKind = ENTRY(i, cKinds).
    IF LOOKUP(cKind, cSeen) EQ 0 THEN PUT UNFORMATTED "NOT FOUND " cKind SKIP.
END.

RUN SelectOrderFixtures (OUTPUT oOrderCases).
DO i = 1 TO oOrderCases:Length:
    oCases:Add(oOrderCases:GetJsonObject(i)).
END.

IF NOT oCases:WriteFile(cOutput, TRUE) THEN
    UNDO, THROW NEW AppError("Could not save fixture evidence.":u).

PROCEDURE CheckLedAluCycle:
    DEFINE INPUT PARAMETER pcArtnr AS CHARACTER NO-UNDO.
    DEFINE OUTPUT PARAMETER plCycle AS LOGICAL NO-UNDO.
    DEFINE VARIABLE cNext AS CHARACTER NO-UNDO.

    EMPTY TEMP-TABLE ttVisited.
    ASSIGN cNext = pcArtnr plCycle = FALSE.
    DO WHILE cNext NE "" AND cNext NE ?:
        IF CAN-FIND(FIRST ttVisited WHERE ttVisited.artnr EQ cNext) THEN DO:
            plCycle = TRUE.
            RETURN.
        END.
        FIND FIRST bNext NO-LOCK WHERE bNext.artnr EQ cNext NO-ERROR.
        IF NOT AVAILABLE bNext THEN RETURN.
        CREATE ttVisited.
        ttVisited.artnr = cNext.
        cNext = bNext.led-alu.
    END.
END PROCEDURE.

PROCEDURE SelectOrderFixtures:
    DEFINE OUTPUT PARAMETER poCases AS JsonArray NO-UNDO.
    DEFINE VARIABLE cOrderKinds AS CHARACTER NO-UNDO INITIAL
        "openEffective,openShort,statusD,statusO,groupPair,differentClaims,stockSpot,linkedLoose,return,label30,noLabel30,color80,otherColor,wrongBomLine,finished,aborted,completeTrace,incompleteTrace".
    DEFINE VARIABLE cOrderSeen AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cOrderKind AS CHARACTER NO-UNDO.
    DEFINE VARIABLE iKind AS INTEGER NO-UNDO.
    DEFINE VARIABLE iParts AS INTEGER NO-UNDO.
    DEFINE VARIABLE lOrderSpot AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lOpen AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lShort AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lWrongLine AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lLabel AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lColor80 AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lOtherColor AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lStart AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lStop AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lFinished AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lAborted AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lZeroNorm AS LOGICAL NO-UNDO.
    DEFINE VARIABLE dLegacy LIKE artikel.aantal NO-UNDO.
    DEFINE VARIABLE oParts AS JsonArray NO-UNDO.
    DEFINE VARIABLE oEvents AS JsonArray NO-UNDO.
    DEFINE VARIABLE oPartRow AS JsonObject NO-UNDO.
    DEFINE VARIABLE oEvent AS JsonObject NO-UNDO.
    DEFINE VARIABLE oFixture AS JsonObject NO-UNDO.

    poCases = NEW JsonArray().
    FOR EACH bonlijn NO-LOCK WHERE bonlijn.swSikta EQ TRUE OR bonlijn.artnr BEGINS "NOMALED.FUR":u:
        FIND FIRST bOrdered NO-LOCK WHERE bOrdered.artnr EQ bonlijn.artnr NO-ERROR.
        IF NOT AVAILABLE bOrdered THEN NEXT.
        ASSIGN
            lOrderSpot = bOrdered.led-type EQ "Spot":u AND bOrdered.led-kenmerk EQ "SIKTA":u
            lOpen = bonlijn.te-leveren GT 0 AND bonlijn.gereserv NE bonlijn.te-leveren AND bonlijn.stempel NE "D":u
            lShort = FALSE
            lWrongLine = FALSE
            lStart = FALSE
            lStop = FALSE
            lFinished = FALSE
            lAborted = FALSE
            iParts = 0
            oParts = NEW JsonArray()
            oEvents = NEW JsonArray()
            lLabel = CAN-FIND(FIRST bon_led WHERE bon_led.bonnr EQ bonlijn.bonnr
                AND bon_led.groepnr EQ bonlijn.groepnr AND bon_led.lijnnr EQ 30)
            lColor80 = FALSE
            lOtherColor = FALSE.
        DO iKind = 1 TO EXTENT(bonlijn.SiktaKleurKodes):
            IF bonlijn.SiktaKleurKodes[iKind] EQ "80":u THEN lColor80 = TRUE.
            ELSE IF bonlijn.SiktaKleurKodes[iKind] NE "" AND bonlijn.SiktaKleurKodes[iKind] NE ? THEN
                lOtherColor = TRUE.
        END.
        FOR EACH bonlijn_productie NO-LOCK WHERE bonlijn_productie.bonnr EQ bonlijn.bonnr
            AND bonlijn_productie.blijnnr EQ bonlijn.lijnnr:
            FIND FIRST bPart NO-LOCK WHERE bPart.artnr EQ bonlijn_productie.artnr NO-ERROR.
            IF NOT AVAILABLE bPart THEN NEXT.
            IF bPart.stock NE TRUE OR CAN-FIND(FIRST led_montage WHERE led_montage.artnr EQ bPart.artnr) THEN NEXT.
            ASSIGN iParts = iParts + 1
                lShort = lShort OR bonlijn_productie.swEffectief NE TRUE
                    OR bonlijn_productie.effectief-gereserv LT bonlijn_productie.aantal
                lWrongLine = lWrongLine OR CAN-FIND(FIRST bNorm WHERE bNorm.artnr EQ bonlijn.artnr
                    AND bNorm.lijnnr EQ bonlijn_productie.blijnnr AND bNorm.l-artnr NE bonlijn_productie.artnr).
            oPartRow = NEW JsonObject().
            oPartRow:Add("artnr", bPart.artnr).
            oPartRow:Add("lijnnr", bonlijn_productie.lijnnr).
            oPartRow:Add("vrij", bPart.aantal).
            oPartRow:Add("artikelGereserveerd", bPart.gereserveerd).
            oPartRow:Add("gereserv", bonlijn_productie.gereserv).
            oPartRow:Add("effectiefGereserv", bonlijn_productie.effectief-gereserv).
            oPartRow:Add("swEffectief", bonlijn_productie.swEffectief).
            oPartRow:Add("aantal", bonlijn_productie.aantal).
            oParts:Add(oPartRow).
        END.
        FOR EACH productietijd NO-LOCK WHERE productietijd.bonnr EQ bonlijn.bonnr
            AND productietijd.groepnr EQ bonlijn.groepnr
            AND (productietijd.programma EQ "PRODUCTIE SIKTA":u OR productietijd.programma EQ "PRODUCTIE FUR":u)
            BY productietijd.datum BY productietijd.uur BY productietijd.volgnr:
            ASSIGN lStart = lStart OR productietijd.actie EQ "Start":u
                lStop = lStop OR productietijd.actie EQ "Stop":u
                lFinished = lFinished OR productietijd.actie EQ "Afgewerkt":u
                lAborted = lAborted OR productietijd.actie EQ "Afgebroken":u.
            oEvent = NEW JsonObject().
            oEvent:Add("datum", productietijd.datum).
            oEvent:Add("uur", productietijd.uur).
            oEvent:Add("actie", productietijd.actie).
            oEvents:Add(oEvent).
        END.

        DO iKind = 1 TO NUM-ENTRIES(cOrderKinds):
            cOrderKind = ENTRY(iKind, cOrderKinds).
            IF LOOKUP(cOrderKind, cOrderSeen) GT 0 THEN NEXT.
            CASE cOrderKind:
                WHEN "openEffective":u THEN IF NOT (lOpen AND iParts GT 0 AND NOT lShort) THEN NEXT.
                WHEN "openShort":u THEN IF NOT (lOpen AND iParts GT 0 AND lShort) THEN NEXT.
                WHEN "statusD":u THEN IF bonlijn.stempel NE "D":u THEN NEXT.
                WHEN "statusO":u THEN IF bonlijn.stempel NE "O":u THEN NEXT.
                WHEN "groupPair":u THEN IF NOT CAN-FIND(FIRST bLinked WHERE bLinked.bonnr EQ bonlijn.bonnr
                    AND bLinked.groepnr EQ bonlijn.groepnr AND bLinked.subgroepnr EQ bonlijn.subgroepnr
                    AND bLinked.lijnnr NE bonlijn.lijnnr AND bLinked.te-leveren NE 0) THEN NEXT.
                WHEN "differentClaims":u THEN IF bonlijn.LockID EQ "" OR bonlijn.LockID EQ ?
                    OR NOT CAN-FIND(FIRST bLinked WHERE bLinked.bonnr EQ bonlijn.bonnr
                    AND bLinked.groepnr EQ bonlijn.groepnr AND bLinked.lijnnr NE bonlijn.lijnnr
                    AND bLinked.LockID NE bonlijn.LockID AND bLinked.LockID NE "" AND bLinked.LockID NE ?) THEN NEXT.
                WHEN "stockSpot":u THEN IF NOT (lOrderSpot AND bOrdered.stock EQ TRUE
                    AND NOT CAN-FIND(FIRST artlijn WHERE artlijn.artnr EQ bOrdered.artnr)) THEN NEXT.
                WHEN "linkedLoose":u THEN IF NOT CAN-FIND(FIRST bLinked WHERE bLinked.bonnr EQ bonlijn.bonnr
                    AND bLinked.subgroepnr EQ bonlijn.subgroepnr AND bLinked.lijnnr NE bonlijn.lijnnr
                    AND bLinked.swSikta EQ TRUE AND bLinked.te-leveren NE 0
                    AND NOT CAN-FIND(FIRST artlijn WHERE artlijn.artnr EQ bLinked.artnr)) THEN NEXT.
                WHEN "return":u THEN IF NOT (bonlijn.aantal LT 0 OR bonlijn.te-leveren LT 0) THEN NEXT.
                WHEN "label30":u THEN IF NOT lLabel THEN NEXT.
                WHEN "noLabel30":u THEN IF lLabel THEN NEXT.
                WHEN "color80":u THEN IF NOT lColor80 THEN NEXT.
                WHEN "otherColor":u THEN IF NOT (lOtherColor AND NOT lColor80) THEN NEXT.
                WHEN "wrongBomLine":u THEN IF NOT lWrongLine THEN NEXT.
                WHEN "finished":u THEN IF NOT lFinished THEN NEXT.
                WHEN "aborted":u THEN IF NOT lAborted THEN NEXT.
                WHEN "completeTrace":u THEN IF NOT (lStart AND lStop) THEN NEXT.
                WHEN "incompleteTrace":u THEN IF NOT (lStart AND NOT lStop) THEN NEXT.
            END CASE.

            lZeroNorm = FALSE.
            IF bOrdered.soort EQ TRUE OR lOrderSpot THEN DO:
                FOR EACH artlijn NO-LOCK WHERE artlijn.artnr EQ bOrdered.artnr AND artlijn.aantal EQ 0:
                    FIND FIRST bPart NO-LOCK WHERE bPart.artnr EQ artlijn.l-artnr AND bPart.stock EQ TRUE NO-ERROR.
                    IF NOT AVAILABLE bPart THEN NEXT.
                    IF bOrdered.soort EQ TRUE THEN DO:
                        IF artlijn.swVast AND bPart.aantal GT 0 THEN NEXT.
                    END.
                    ELSE IF CAN-FIND(FIRST led_montage WHERE led_montage.artnr EQ bPart.artnr) THEN NEXT.
                    lZeroNorm = TRUE.
                    LEAVE.
                END.
            END.
            IF lZeroNorm THEN NEXT.

            RUN VALUE(cV12) (INPUT bOrdered.artnr, OUTPUT dLegacy).
            oFixture = NEW JsonObject().
            oFixture:Add("kind", cOrderKind).
            oFixture:Add("artnr", bOrdered.artnr).
            oFixture:Add("orderContext", TRUE).
            oFixture:Add("isSamengesteld", bOrdered.soort EQ TRUE OR lOrderSpot).
            oFixture:Add("siktaUitzonderingToegepast", bOrdered.soort NE TRUE AND lOrderSpot).
            oFixture:Add("v12Status", "ran").
            oFixture:Add("v12Actual", dLegacy).
            oFixture:Add("bonnr", bonlijn.bonnr).
            oFixture:Add("lijnnr", bonlijn.lijnnr).
            oFixture:Add("groepnr", bonlijn.groepnr).
            oFixture:Add("subgroepnr", bonlijn.subgroepnr).
            oFixture:Add("status", bonlijn.stempel).
            oFixture:Add("teLeveren", bonlijn.te-leveren).
            oFixture:Add("gereserv", bonlijn.gereserv).
            oFixture:Add("effectiefGereserv", bonlijn.effectief-gereserv).
            oFixture:Add("artikelGereserveerd", bOrdered.gereserveerd).
            oFixture:Add("montageDatum", bonlijn.montage-datum).
            oFixture:Add("productieDatum", bonlijn.productie-datum).
            oFixture:Add("etiketten", bonlijn.swSiktaEtiketten).
            oFixture:Add("claimed", bonlijn.LockID NE "" AND bonlijn.LockID NE ?).
            oFixture:Add("parts", oParts).
            oFixture:Add("events", oEvents).
            poCases:Add(oFixture).
            cOrderSeen = IF cOrderSeen EQ "" THEN cOrderKind ELSE cOrderSeen + ",":u + cOrderKind.
            PUT UNFORMATTED cOrderKind " " bOrdered.artnr " " bonlijn.bonnr "/" bonlijn.lijnnr SKIP.
        END.
        IF NUM-ENTRIES(cOrderSeen) EQ NUM-ENTRIES(cOrderKinds) THEN LEAVE.
    END.
    DO iKind = 1 TO NUM-ENTRIES(cOrderKinds):
        cOrderKind = ENTRY(iKind, cOrderKinds).
        IF LOOKUP(cOrderKind, cOrderSeen) EQ 0 THEN PUT UNFORMATTED "NOT FOUND " cOrderKind SKIP.
    END.
END PROCEDURE.
