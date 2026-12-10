USING Luna.BusinessLogic.OrderbevestigingBE.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE INPUT PARAMETER piBonnr AS INTEGER NO-UNDO.
DEFINE INPUT PARAMETER pcOutput AS CHARACTER NO-UNDO.
DEFINE VARIABLE oService AS OrderbevestigingBE NO-UNDO.
DEFINE VARIABLE oCandidate AS JsonObject NO-UNDO.
DEFINE VARIABLE oBest AS JsonObject NO-UNDO.
DEFINE VARIABLE iScore AS INTEGER NO-UNDO.
DEFINE VARIABLE iBest AS INTEGER NO-UNDO INITIAL -1.
DEFINE VARIABLE iChecked AS INTEGER NO-UNDO.

FUNCTION Geschiktheid RETURNS INTEGER (INPUT piNummer AS INTEGER, INPUT poData AS JsonObject) FORWARD.

IF piBonnr EQ -1 THEN DO:
    RUN Cutover.
    MESSAGE "SNAPSHOT_OK".
    RETURN.
END.

oService = NEW OrderbevestigingBE().
IF piBonnr GT 0 THEN DO:
    FIND bon NO-LOCK WHERE bon.bonnr EQ piBonnr.
    oBest = oService:Inspect(bon.bonnr).
    IF bon.stempel EQ "O":u THEN DO:
        iScore = Geschiktheid(bon.bonnr, oBest).
        IF iScore LT 0 THEN UNDO, THROW NEW AppError("Bon is geen kleine F03-kandidaat.":u, 1).
    END.
END.
ELSE DO:
    Candidates:
    FOR EACH bon NO-LOCK WHERE bon.stempel EQ "O":u USE-INDEX bon-x2:
        DO ON ERROR UNDO, NEXT Candidates:
            IF bon.type EQ "HERSTELLING":u OR bon.munt NE "EUR":u THEN NEXT Candidates.
            IF NOT CAN-FIND(FIRST bonlijn WHERE bonlijn.bonnr EQ bon.bonnr AND
                bonlijn.hold EQ FALSE AND bonlijn.te-leveren GT 0) THEN NEXT Candidates.
            iChecked = iChecked + 1.
            IF iChecked GT 250 THEN LEAVE Candidates.
            oCandidate = oService:Inspect(bon.bonnr).
            iScore = Geschiktheid(bon.bonnr, oCandidate).
            IF iScore GT iBest THEN ASSIGN iBest = iScore oBest = oCandidate.
            IF iBest EQ 3 THEN LEAVE Candidates.
        END.
    END.
END.
IF NOT VALID-OBJECT(oBest) THEN UNDO, THROW NEW AppError("Geen F03-kandidaat binnen de pilotgrenzen.":u, 1).
IF NOT oBest:WriteFile(pcOutput, TRUE) THEN UNDO, THROW NEW AppError("Snapshot niet opgeslagen.":u, 1).
MESSAGE "SNAPSHOT_OK".
RETURN.

PROCEDURE Cutover:
    DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
    DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
    DEFINE VARIABLE oRow AS JsonObject NO-UNDO.

    oRows = NEW JsonArray().
    FOR EACH bon NO-LOCK WHERE bon.stempel EQ "O":u USE-INDEX bon-x2:
        FOR EACH bonlijn OF bon NO-LOCK:
            IF (bonlijn.gereserv NE ? AND bonlijn.gereserv GT 0)
                OR (bonlijn.effectief-gereserv NE ? AND bonlijn.effectief-gereserv GT 0) THEN DO:
                oRow = NEW JsonObject().
                oRow:Add("bonnr":u, bon.bonnr).
                oRow:Add("lijnnr":u, bonlijn.lijnnr).
                oRow:Add("signal":u, "bonlijn":u).
                oRow:Add("artnr":u, bonlijn.artnr).
                oRow:Add("quantity":u, bonlijn.te-leveren).
                oRow:Add("gereserv":u, bonlijn.gereserv).
                oRow:Add("effectief-gereserv":u, bonlijn.effectief-gereserv).
                oRows:Add(oRow).
            END.
        END.
        FOR EACH bonlijn_productie NO-LOCK WHERE bonlijn_productie.bonnr EQ bon.bonnr
            AND bonlijn_productie.gereserv NE ? AND bonlijn_productie.gereserv GT 0:
            oRow = NEW JsonObject().
            oRow:Add("bonnr":u, bon.bonnr).
            oRow:Add("lijnnr":u, bonlijn_productie.blijnnr).
            oRow:Add("productielijnnr":u, bonlijn_productie.lijnnr).
            oRow:Add("signal":u, "bonlijn_productie":u).
            oRow:Add("artnr":u, bonlijn_productie.artnr).
            oRow:Add("quantity":u, bonlijn_productie.aantal).
            oRow:Add("gereserv":u, bonlijn_productie.gereserv).
            oRows:Add(oRow).
        END.
    END.
    oResult = NEW JsonObject().
    oResult:Add("scope":u, "Open bons with persisted reservation signals; not proof of web origin or counter ownership.":u).
    oResult:Add("rows":u, oRows).
    IF NOT oResult:WriteFile(pcOutput, TRUE) THEN UNDO, THROW NEW AppError("Cutoverrapport niet opgeslagen.":u, 1).
END PROCEDURE.

FUNCTION Geschiktheid RETURNS INTEGER (INPUT piNummer AS INTEGER, INPUT poData AS JsonObject):
    DEFINE BUFFER bBon FOR bon.
    DEFINE BUFFER bLijn FOR bonlijn.
    DEFINE BUFFER bArtikel FOR artikel.
    DEFINE VARIABLE oBefore AS JsonObject NO-UNDO.
    DEFINE VARIABLE oAfter AS JsonObject NO-UNDO.
    DEFINE VARIABLE oBeforeArt AS JsonArray NO-UNDO.
    DEFINE VARIABLE oAfterArt AS JsonArray NO-UNDO.
    DEFINE VARIABLE oStockBefore AS JsonObject NO-UNDO.
    DEFINE VARIABLE oStockAfter AS JsonObject NO-UNDO.
    DEFINE VARIABLE dDelta AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dSom AS DECIMAL NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.
    DEFINE VARIABLE iLijnen AS INTEGER NO-UNDO.
    DEFINE VARIABLE lStock AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lSamengesteld AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lHold AS LOGICAL NO-UNDO.

    FIND bBon NO-LOCK WHERE bBon.bonnr EQ piNummer.
    IF bBon.munt NE "EUR":u OR bBon.type EQ "HERSTELLING":u OR
        NOT CAN-FIND(FIRST munt WHERE munt.kode EQ bBon.munt) THEN RETURN -1.
    FOR EACH bLijn NO-LOCK WHERE bLijn.bonnr EQ piNummer:
        iLijnen = iLijnen + 1.
        IF iLijnen GT 8 OR
            bLijn.te-leveren LT 0 OR bLijn.te-leveren GT 4 OR bLijn.te-leveren EQ ? OR
            bLijn.stempel EQ "D":u THEN RETURN -1.
        FIND bArtikel NO-LOCK WHERE bArtikel.artnr EQ bLijn.artnr AND bArtikel.stock EQ TRUE NO-ERROR.
        IF NOT AVAILABLE bArtikel OR bLijn.te-leveren EQ 0 THEN NEXT.
        IF bLijn.hold EQ TRUE THEN lHold = TRUE.
        ELSE DO:
            lStock = TRUE.
            IF bArtikel.soort EQ TRUE THEN lSamengesteld = TRUE.
        END.
    END.
    IF NOT lStock THEN RETURN -1.

    ASSIGN oBefore = poData:GetJsonObject("before":u)
           oAfter = poData:GetJsonObject("expected":u)
           oBeforeArt = oBefore:GetJsonArray("artikel":u)
           oAfterArt = oAfter:GetJsonArray("artikel":u)
           dDelta = oAfter:GetDecimal("klant.besteld":u) - oBefore:GetDecimal("klant.besteld":u).
    IF dDelta EQ ? OR dDelta LE 0 OR dDelta GT 500 OR oAfterArt:Length GT 12 THEN RETURN -1.
    DO i = 1 TO oAfterArt:Length:
        ASSIGN oStockBefore = oBeforeArt:GetJsonObject(i)
               oStockAfter = oAfterArt:GetJsonObject(i)
               dDelta = oStockAfter:GetDecimal("besteld-kl":u) - oStockBefore:GetDecimal("besteld-kl":u).
        IF dDelta EQ ? OR dDelta LT 0 OR dDelta GT 8 THEN RETURN -1.
        dSom = dSom + dDelta.
        dDelta = oStockAfter:GetDecimal("pbesteld-kl":u) - oStockBefore:GetDecimal("pbesteld-kl":u).
        IF dDelta EQ ? OR dDelta LT 0 OR dDelta GT 20 THEN RETURN -1.
    END.
    IF dSom LE 0 THEN RETURN -1.
    RETURN (IF lSamengesteld THEN 2 ELSE 0) + (IF lHold THEN 1 ELSE 0).
END FUNCTION.
