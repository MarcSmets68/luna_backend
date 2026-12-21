USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE BUFFER bPart FOR artikel.
DEFINE BUFFER bScan FOR artikel.
DEFINE BUFFER bSame FOR artlijn.
DEFINE BUFFER bNext FOR artikel.
DEFINE BUFFER bOrdered FOR artikel.
DEFINE BUFFER bLinked FOR bonlijn.
DEFINE BUFFER bNorm FOR artlijn.
DEFINE STREAM sProgress.
DEFINE TEMP-TABLE ttPrefix NO-UNDO
    FIELD code AS CHARACTER
    INDEX ix IS PRIMARY UNIQUE code.
DEFINE TEMP-TABLE ttCandidate NO-UNDO
    FIELD artnr LIKE artikel.artnr
    INDEX ix IS PRIMARY UNIQUE artnr.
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
DEFINE VARIABLE lDifferentPart AS LOGICAL NO-UNDO.
DEFINE VARIABLE lDifferentNorm AS LOGICAL NO-UNDO.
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
DEFINE VARIABLE iArticles AS INTEGER NO-UNDO.
DEFINE VARIABLE iRows AS INTEGER NO-UNDO.
DEFINE VARIABLE iDetailStart AS INTEGER NO-UNDO.
DEFINE VARIABLE iBomRows AS INTEGER NO-UNDO.
DEFINE VARIABLE cLastParent LIKE artikel.artnr NO-UNDO.
DEFINE VARIABLE iPrefixCount AS INTEGER NO-UNDO.
DEFINE VARIABLE iPhaseStart AS INTEGER NO-UNDO.
DEFINE VARIABLE iPhaseRows AS INTEGER NO-UNDO.
DEFINE VARIABLE iSeedRows AS INTEGER NO-UNDO.
DEFINE VARIABLE cSeed AS CHARACTER NO-UNDO.
DEFINE VARIABLE iSpotCandidates AS INTEGER NO-UNDO.
DEFINE VARIABLE iSpotPrefix AS INTEGER NO-UNDO.
DEFINE VARIABLE iSpotMontage AS INTEGER NO-UNDO.
DEFINE VARIABLE iSpotUsable AS INTEGER NO-UNDO.
DEFINE VARIABLE iOrdinaryCandidates AS INTEGER NO-UNDO.
DEFINE VARIABLE iOrdinaryMixed AS INTEGER NO-UNDO.

&SCOPED-DEFINE MaxPhaseMs 60000
&SCOPED-DEFINE MaxPhaseRows 20000
&SCOPED-DEFINE MaxRowsPerCandidate 250
&SCOPED-DEFINE MaxArticlePhaseDetails 15000
&SCOPED-DEFINE MaxOrderDetails 25000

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

OUTPUT STREAM sProgress TO VALUE(cOutput + ".log":u) UNBUFFERED.
PUT STREAM sProgress UNFORMATTED "START LunaNew 4500 " STRING(NOW) SKIP.
CREATE ttPrefix.
ttPrefix.code = "NOMALED.FUR":u.
FOR EACH siktaspot NO-LOCK WHERE siktaspot.categorie EQ "Type":u USE-INDEX siktaspot-x1:
    iPrefixCount = iPrefixCount + 1.
    IF iPrefixCount GT 100 THEN LEAVE.
    IF siktaspot.waarde EQ "" OR siktaspot.waarde EQ ? THEN NEXT.
    IF NOT CAN-FIND(FIRST ttPrefix WHERE ttPrefix.code EQ siktaspot.waarde) THEN DO:
        CREATE ttPrefix.
        ttPrefix.code = siktaspot.waarde.
    END.
END.

ASSIGN iPhaseStart = ETIME iPhaseRows = 0 iDetailStart = iRows.
PUT STREAM sProgress UNFORMATTED "START articles: unused BOM article" SKIP.
FOR EACH bScan FIELDS (artnr soort led-type led-kenmerk) NO-LOCK USE-INDEX artikel-x01:
    IF iPhaseRows GE {&MaxPhaseRows} OR ETIME - iPhaseStart GE {&MaxPhaseMs} THEN LEAVE.
    iPhaseRows = iPhaseRows + 1.
    IF bScan.soort EQ TRUE OR (bScan.led-type EQ "Spot":u AND bScan.led-kenmerk EQ "SIKTA":u)
        OR CAN-FIND(FIRST artlijn WHERE artlijn.artnr EQ bScan.artnr USE-INDEX artlijn-x1)
        OR CAN-FIND(FIRST artlijn WHERE artlijn.l-artnr EQ bScan.artnr USE-INDEX artlijn-x2) THEN NEXT.
    RUN CheckArticle(INPUT bScan.artnr).
    IF LOOKUP("unused":u, cSeen) GT 0 THEN LEAVE.
END.
PUT STREAM sProgress UNFORMATTED "END articles: unused rows=" iPhaseRows SKIP.

ASSIGN iPhaseStart = ETIME iPhaseRows = 0 iDetailStart = iRows.
PUT STREAM sProgress UNFORMATTED "START articles: V12 Sikta branch" SKIP.
FOR EACH bScan FIELDS (artnr soort led-type led-kenmerk) NO-LOCK WHERE bScan.led-kenmerk EQ "SIKTA":u USE-INDEX artikel-x18:
    IF iPhaseRows GE {&MaxPhaseRows} OR ETIME - iPhaseStart GE {&MaxPhaseMs}
        OR iRows - iDetailStart GE {&MaxArticlePhaseDetails} THEN LEAVE.
    iPhaseRows = iPhaseRows + 1.
    IF iPhaseRows MODULO 1000 EQ 0 THEN
        PUT STREAM sProgress UNFORMATTED "Sikta source rows=" iPhaseRows SKIP.
    IF bScan.soort EQ TRUE OR bScan.led-type NE "Spot":u THEN NEXT.
    RUN CheckArticle(INPUT bScan.artnr).
    IF LOOKUP("sikta":u, cSeen) GT 0 AND LOOKUP("spotEmpty":u, cSeen) GT 0
        AND LOOKUP("montageMismatch":u, cSeen) GT 0 THEN LEAVE.
END.
PUT STREAM sProgress UNFORMATTED "END articles: Sikta rows=" iPhaseRows
    " V12 spot candidates=" iSpotCandidates " type-prefix=" iSpotPrefix " with montage=" iSpotMontage
    " with usable BOM=" iSpotUsable SKIP.
ASSIGN iPhaseStart = ETIME iPhaseRows = 0 iDetailStart = iRows.
FOR EACH bScan FIELDS (artnr) NO-LOCK WHERE bScan.artnr BEGINS "NOMALED.FUR":u USE-INDEX artikel-x01:
    IF iPhaseRows GE 250 OR ETIME - iPhaseStart GE {&MaxPhaseMs} THEN LEAVE.
    iPhaseRows = iPhaseRows + 1.
    RUN CheckArticle(INPUT bScan.artnr).
    IF LOOKUP("fur":u, cSeen) GT 0 THEN LEAVE.
END.
PUT STREAM sProgress UNFORMATTED "END articles: FUR rows=" iPhaseRows SKIP.

PUT STREAM sProgress UNFORMATTED "START articles: known candidates and BOM parents" SKIP.
ASSIGN iPhaseStart = ETIME iPhaseRows = 0 iDetailStart = iRows.
DO iSeedRows = 1 TO 2:
    cSeed = ENTRY(iSeedRows, "ALV.Bamboo,#CEILINGBOX or ROSETTE":u).
    RUN CheckArticle(INPUT cSeed).
END.
IF LOOKUP("ordinary":u, cSeen) EQ 0 THEN DO:
    ASSIGN iPhaseStart = ETIME iPhaseRows = 0 iDetailStart = iRows.
    PUT STREAM sProgress UNFORMATTED "START articles: ordinary parents from positive fixed stock lines" SKIP.
    FOR EACH bNorm FIELDS (artnr l-artnr swVast) NO-LOCK USE-INDEX artlijn-x1:
        IF iPhaseRows GE {&MaxPhaseRows} OR ETIME - iPhaseStart GE {&MaxPhaseMs}
            OR iRows - iDetailStart GE {&MaxArticlePhaseDetails} THEN LEAVE.
        iPhaseRows = iPhaseRows + 1.
        IF bNorm.swVast NE TRUE OR NOT CAN-FIND(FIRST bPart WHERE bPart.artnr EQ bNorm.l-artnr
            AND bPart.stock EQ TRUE AND bPart.aantal GT 0 AND bPart.aantal NE ? USE-INDEX artikel-x01) THEN NEXT.
        FIND FIRST bScan NO-LOCK WHERE bScan.artnr EQ bNorm.artnr AND bScan.soort EQ TRUE
            USE-INDEX artikel-x01 NO-ERROR.
        IF NOT AVAILABLE bScan THEN NEXT.
        RUN CheckArticle(INPUT bScan.artnr).
        IF LOOKUP("ordinary":u, cSeen) GT 0 THEN LEAVE.
    END.
    PUT STREAM sProgress UNFORMATTED "END articles: fixed BOM source rows=" iPhaseRows
        " ordinary candidates=" iOrdinaryCandidates " with fixed and non-stock=" iOrdinaryMixed SKIP.
END.
ASSIGN iPhaseStart = ETIME iPhaseRows = 0 iDetailStart = iRows.
PUT STREAM sProgress UNFORMATTED "START articles: generic BOM sample" SKIP.
FOR EACH bNorm FIELDS (artnr) NO-LOCK USE-INDEX artlijn-x1:
    IF iPhaseRows GE {&MaxPhaseRows} OR ETIME - iPhaseStart GE {&MaxPhaseMs}
        OR iRows - iDetailStart GE {&MaxArticlePhaseDetails} THEN LEAVE.
    iPhaseRows = iPhaseRows + 1.
    IF iPhaseRows MODULO 1000 EQ 0 THEN
        PUT STREAM sProgress UNFORMATTED "BOM source rows=" iPhaseRows SKIP.
    IF bNorm.artnr EQ cLastParent THEN NEXT.
    cLastParent = bNorm.artnr.
    RUN CheckArticle(INPUT bNorm.artnr).
    IF LOOKUP("ordinary":u, cSeen) GT 0 AND LOOKUP("zeroNorm":u, cSeen) GT 0
       AND LOOKUP("missingComponent":u, cSeen) GT 0 AND LOOKUP("duplicate":u, cSeen) GT 0 THEN LEAVE.
END.
PUT STREAM sProgress UNFORMATTED "END articles: BOM source rows=" iPhaseRows SKIP.
ASSIGN iPhaseStart = ETIME iPhaseRows = 0 iDetailStart = iRows.
PUT STREAM sProgress UNFORMATTED "START articles: empty and cycle sample" SKIP.
FOR EACH bScan FIELDS (artnr soort led-alu) NO-LOCK USE-INDEX artikel-x01:
    IF iPhaseRows GE {&MaxPhaseRows} OR ETIME - iPhaseStart GE {&MaxPhaseMs}
        OR iRows - iDetailStart GE {&MaxArticlePhaseDetails} THEN LEAVE.
    iPhaseRows = iPhaseRows + 1.
    IF iPhaseRows MODULO 1000 EQ 0 THEN
        PUT STREAM sProgress UNFORMATTED "Article sample rows=" iPhaseRows SKIP.
    IF NOT ((LOOKUP("empty":u, cSeen) EQ 0 AND bScan.soort EQ TRUE)
        OR (LOOKUP("ledAluCycle":u, cSeen) EQ 0 AND bScan.led-alu NE "" AND bScan.led-alu NE ?)) THEN NEXT.
    RUN CheckArticle(INPUT bScan.artnr).
    IF LOOKUP("empty":u, cSeen) GT 0 AND LOOKUP("ledAluCycle":u, cSeen) GT 0 THEN LEAVE.
END.
PUT STREAM sProgress UNFORMATTED "END articles: sample rows=" iPhaseRows " detail rows=" iRows SKIP.

DO i = 1 TO NUM-ENTRIES(cKinds):
    cKind = ENTRY(i, cKinds).
    IF LOOKUP(cKind, cSeen) EQ 0 THEN PUT STREAM sProgress UNFORMATTED "NOT FOUND article " cKind SKIP.
END.

IF NOT oCases:WriteFile(cOutput, TRUE) THEN
    UNDO, THROW NEW AppError("Could not save article fixture evidence.":u).

RUN SelectOrderFixtures (OUTPUT oOrderCases).
DO i = 1 TO oOrderCases:Length:
    oCases:Add(oOrderCases:GetJsonObject(i)).
END.
IF NOT oCases:WriteFile(cOutput, TRUE) THEN
    UNDO, THROW NEW AppError("Could not save fixture evidence.":u).
PUT STREAM sProgress UNFORMATTED "DONE fixtures=" oCases:Length " elapsed-ms=" ETIME SKIP.
OUTPUT STREAM sProgress CLOSE.

PROCEDURE CheckArticle:
    DEFINE INPUT PARAMETER pcArtnr LIKE artikel.artnr NO-UNDO.

    IF iRows - iDetailStart GE {&MaxArticlePhaseDetails} THEN RETURN.
    IF CAN-FIND(FIRST ttCandidate WHERE ttCandidate.artnr EQ pcArtnr) THEN RETURN.
    FIND FIRST artikel NO-LOCK WHERE artikel.artnr EQ pcArtnr USE-INDEX artikel-x01 NO-ERROR.
    IF NOT AVAILABLE artikel THEN RETURN.
    iArticles = iArticles + 1.
    IF iArticles MODULO 100 EQ 0 THEN
        PUT STREAM sProgress UNFORMATTED "ARTICLES candidates=" iArticles " detail rows=" iRows
            " phase rows=" iPhaseRows " elapsed-ms=" ETIME SKIP.
    ASSIGN
        lOrdinary = artikel.soort EQ TRUE
        lSpot = NOT lOrdinary AND artikel.led-type EQ "Spot":u AND artikel.led-kenmerk EQ "SIKTA":u
        cFirstPart = "":u
        iStocks = 0
        iEligible = 0
        dFirstNorm = ?
        lDifferentPart = FALSE
        lDifferentNorm = FALSE
        lFixed = FALSE
        lNonStock = FALSE
        lMount = FALSE
        lMismatch = FALSE
        lCycle = FALSE
        lMissing = FALSE
        lZero = FALSE
        lDuplicate = FALSE
        iBomRows = 0
        dRawMin = IF lOrdinary THEN 99999999 ELSE IF lSpot THEN 999999 ELSE 0
        dUnits = dRawMin
        oRows = NEW JsonArray().

    lTypePrefix = lSpot AND CAN-FIND(FIRST siktaspot WHERE siktaspot.categorie EQ "Type":u
        AND siktaspot.waarde NE "":u AND siktaspot.waarde NE ? AND artikel.artnr BEGINS siktaspot.waarde).

    IF lOrdinary OR lSpot OR artikel.artnr BEGINS "NOMALED.FUR":u THEN DO:
        FOR EACH artlijn NO-LOCK WHERE artlijn.artnr EQ artikel.artnr USE-INDEX artlijn-x1:
            IF iBomRows GE {&MaxRowsPerCandidate} OR iRows - iDetailStart GE {&MaxArticlePhaseDetails}
                OR ETIME - iPhaseStart GE {&MaxPhaseMs} THEN RETURN.
            ASSIGN iBomRows = iBomRows + 1 iRows = iRows + 1.
            FIND FIRST bPart NO-LOCK WHERE bPart.artnr EQ artlijn.l-artnr USE-INDEX artikel-x01 NO-ERROR.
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
                   lMount = lMount OR lIsMontage
                   lMismatch = lMismatch OR (lStock AND lIsMontage NE (bPart.type EQ "led_montage":u)).
            oRow:Add("stock":u, bPart.stock).
            oRow:Add("type":u, bPart.type).
            oRow:Add("ledMontage":u, lIsMontage).
            oRow:Add("vrij":u, bPart.aantal).
            oRow:Add("gereserveerd":u, bPart.gereserveerd).
            IF lStock AND artlijn.aantal NE 0 AND artlijn.aantal NE ? THEN DO:
                IF iStocks EQ 0 THEN ASSIGN cFirstPart = bPart.artnr dFirstNorm = artlijn.aantal.
                ASSIGN iStocks = iStocks + 1
                       lDifferentPart = lDifferentPart OR cFirstPart NE bPart.artnr
                       lDifferentNorm = lDifferentNorm OR dFirstNorm NE artlijn.aantal.
            END.
            lEligible = (lOrdinary OR lSpot) AND lStock
                AND NOT (lOrdinary AND artlijn.swVast EQ TRUE AND bPart.aantal NE ? AND bPart.aantal GT 0)
                AND NOT (lSpot AND lIsMontage).
            IF lEligible AND artlijn.aantal EQ 0 THEN lZero = TRUE.
            IF lEligible AND artlijn.aantal NE 0 AND artlijn.aantal NE ? AND bPart.aantal NE ? THEN DO:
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
    IF lSpot THEN DO:
        iSpotCandidates = iSpotCandidates + 1.
        IF lTypePrefix THEN DO:
            iSpotPrefix = iSpotPrefix + 1.
            IF lMount THEN DO:
                iSpotMontage = iSpotMontage + 1.
                IF iEligible GT 0 AND NOT lZero AND NOT lMissing THEN iSpotUsable = iSpotUsable + 1.
            END.
        END.
    END.
    IF lOrdinary THEN DO:
        iOrdinaryCandidates = iOrdinaryCandidates + 1.
        IF lFixed AND lNonStock THEN iOrdinaryMixed = iOrdinaryMixed + 1.
    END.

    IF LOOKUP("ledAluCycle":u, cSeen) EQ 0 AND artikel.led-alu NE "" AND artikel.led-alu NE ? THEN
        RUN CheckLedAluCycle (INPUT artikel.artnr, OUTPUT lCycle).

    CREATE ttCandidate.
    ttCandidate.artnr = artikel.artnr.
    DO i = 1 TO NUM-ENTRIES(cKinds):
        cKind = ENTRY(i, cKinds).
        IF LOOKUP(cKind, cSeen) GT 0 THEN NEXT.
        CASE cKind:
            WHEN "ordinary":u THEN IF NOT (lOrdinary AND lDifferentPart AND lDifferentNorm AND lFixed
                AND lNonStock AND iEligible GT 0 AND NOT lZero AND NOT lMissing) THEN NEXT.
            WHEN "empty":u THEN IF NOT (lOrdinary AND iEligible EQ 0 AND NOT lZero) THEN NEXT.
            WHEN "unused":u THEN IF lOrdinary OR lSpot
                OR CAN-FIND(FIRST artlijn WHERE artlijn.artnr EQ artikel.artnr USE-INDEX artlijn-x1)
                OR CAN-FIND(FIRST artlijn WHERE artlijn.l-artnr EQ artikel.artnr USE-INDEX artlijn-x2) THEN NEXT.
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
        PUT STREAM sProgress UNFORMATTED "FOUND " cKind " " artikel.artnr SKIP.
    END.
END PROCEDURE.

PROCEDURE CheckLedAluCycle:
    DEFINE INPUT PARAMETER pcArtnr AS CHARACTER NO-UNDO.
    DEFINE OUTPUT PARAMETER plCycle AS LOGICAL NO-UNDO.
    DEFINE VARIABLE cNext AS CHARACTER NO-UNDO.
    DEFINE VARIABLE iLinks AS INTEGER NO-UNDO.

    EMPTY TEMP-TABLE ttVisited.
    ASSIGN cNext = pcArtnr plCycle = FALSE.
    DO WHILE cNext NE "" AND cNext NE ?:
        IF iLinks GE {&MaxRowsPerCandidate} OR iRows - iDetailStart GE {&MaxArticlePhaseDetails}
            OR ETIME - iPhaseStart GE {&MaxPhaseMs} THEN RETURN.
        ASSIGN iLinks = iLinks + 1 iRows = iRows + 1.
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
    DEFINE VARIABLE iOrderStart AS INTEGER NO-UNDO.
    DEFINE VARIABLE iOrders AS INTEGER NO-UNDO.
    DEFINE VARIABLE iPrefixRows AS INTEGER NO-UNDO.
    DEFINE VARIABLE iDetailRows AS INTEGER NO-UNDO.
    DEFINE VARIABLE iDetail AS INTEGER NO-UNDO.

    poCases = NEW JsonArray().
    iOrderStart = ETIME.
    PUT STREAM sProgress UNFORMATTED "START orders: indexed type/FUR prefixes" SKIP.
    PrefixLoop:
    FOR EACH ttPrefix:
    iPrefixRows = 0.
    OrderLoop:
    FOR EACH bonlijn NO-LOCK WHERE bonlijn.artnr BEGINS ttPrefix.code USE-INDEX bonlijn-x2:
        IF iOrders GE 5000 OR iDetailRows GE {&MaxOrderDetails}
            OR ETIME - iOrderStart GE {&MaxPhaseMs} THEN LEAVE PrefixLoop.
        IF iPrefixRows GE 250 THEN LEAVE OrderLoop.
        ASSIGN iOrders = iOrders + 1 iPrefixRows = iPrefixRows + 1.
        IF iOrders MODULO 100 EQ 0 THEN
            PUT STREAM sProgress UNFORMATTED "ORDERS candidates=" iOrders " detail rows=" iDetailRows
                " elapsed-ms=" ETIME SKIP.
        IF bonlijn.swSikta NE TRUE AND NOT (bonlijn.artnr BEGINS "NOMALED.FUR":u) THEN NEXT.
        FIND FIRST bOrdered NO-LOCK WHERE bOrdered.artnr EQ bonlijn.artnr USE-INDEX artikel-x01 NO-ERROR.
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
        iDetail = 0.
        FOR EACH bonlijn_productie NO-LOCK WHERE bonlijn_productie.bonnr EQ bonlijn.bonnr
            AND bonlijn_productie.blijnnr EQ bonlijn.lijnnr USE-INDEX bonlijn_productie-x1:
            IF iDetailRows GE {&MaxOrderDetails} OR ETIME - iOrderStart GE {&MaxPhaseMs} THEN LEAVE PrefixLoop.
            IF iDetail GE {&MaxRowsPerCandidate} THEN NEXT OrderLoop.
            ASSIGN iDetail = iDetail + 1 iDetailRows = iDetailRows + 1.
            FIND FIRST bPart NO-LOCK WHERE bPart.artnr EQ bonlijn_productie.artnr USE-INDEX artikel-x01 NO-ERROR.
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
        iDetail = 0.
        FOR EACH productietijd NO-LOCK WHERE productietijd.bonnr EQ bonlijn.bonnr USE-INDEX productietijd-x2:
            IF iDetailRows GE {&MaxOrderDetails} OR ETIME - iOrderStart GE {&MaxPhaseMs} THEN LEAVE PrefixLoop.
            IF iDetail GE {&MaxRowsPerCandidate} THEN NEXT OrderLoop.
            ASSIGN iDetail = iDetail + 1 iDetailRows = iDetailRows + 1.
            IF productietijd.groepnr NE bonlijn.groepnr OR (productietijd.programma NE "PRODUCTIE SIKTA":u
                AND productietijd.programma NE "PRODUCTIE FUR":u) THEN NEXT.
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
                iDetail = 0.
                FOR EACH artlijn NO-LOCK WHERE artlijn.artnr EQ bOrdered.artnr USE-INDEX artlijn-x1:
                    IF iDetailRows GE {&MaxOrderDetails} OR ETIME - iOrderStart GE {&MaxPhaseMs} THEN LEAVE PrefixLoop.
                    IF iDetail GE {&MaxRowsPerCandidate} THEN NEXT OrderLoop.
                    ASSIGN iDetail = iDetail + 1 iDetailRows = iDetailRows + 1.
                    IF artlijn.aantal NE 0 THEN NEXT.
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
            PUT STREAM sProgress UNFORMATTED "FOUND " cOrderKind " " bOrdered.artnr
                " " bonlijn.bonnr "/" bonlijn.lijnnr SKIP.
        END.
        IF NUM-ENTRIES(cOrderSeen) EQ NUM-ENTRIES(cOrderKinds) THEN LEAVE PrefixLoop.
    END.
    END.
    PUT STREAM sProgress UNFORMATTED "END orders: candidate rows=" iOrders " detail rows=" iDetailRows SKIP.
    DO iKind = 1 TO NUM-ENTRIES(cOrderKinds):
        cOrderKind = ENTRY(iKind, cOrderKinds).
        IF LOOKUP(cOrderKind, cOrderSeen) EQ 0 THEN PUT STREAM sProgress UNFORMATTED "NOT FOUND order " cOrderKind SKIP.
    END.
END PROCEDURE.
