USING Luna.BusinessLogic.OpvolglijstBE.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE oService AS OpvolglijstBE NO-UNDO.
DEFINE BUFFER bBetaal FOR betaal.
DEFINE BUFFER bFactuur FOR factuur.

IF NOT SESSION:BATCH-MODE OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew":u OR DBPARAM(1) EQ ?
    OR LOOKUP("-H lhdc01":u, DBPARAM(1)) EQ 0 OR LOOKUP("-S 4500":u, DBPARAM(1)) EQ 0 THEN
    UNDO, THROW NEW AppError("Expected LunaNew on lhdc01:4500.":u).

oService = NEW OpvolglijstBE().
RUN Meet (4, FALSE, 0, 50).
RUN Meet (5, FALSE, 0, 50).
IF ENTRY(3, SESSION:PARAMETER, ";":u) EQ "after":u THEN DO:
    RUN Meet (4, TRUE, 0, 50).
    RUN Meet (5, TRUE, 0, 50).
END.
PUT UNFORMATTED "bellijst-probe-complete" SKIP.

PROCEDURE Meet:
    DEFINE INPUT PARAMETER piFase AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER plAlles AS LOGICAL NO-UNDO.
    DEFINE INPUT PARAMETER piNa AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER piLimit AS INTEGER NO-UNDO.
    DEFINE VARIABLE oPagina AS JsonObject NO-UNDO.
    DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
    DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
    DEFINE VARIABLE iMs AS INTEGER NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.
    DEFINE VARIABLE iZero AS INTEGER NO-UNDO.
    DEFINE VARIABLE iNietOpen AS INTEGER NO-UNDO.
    DEFINE VARIABLE iNr AS INTEGER NO-UNDO.
    DEFINE VARIABLE iVorige AS INTEGER NO-UNDO.
    DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
    DEFINE VARIABLE lVoorbeeld AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lNa AS LOGICAL NO-UNDO.

    ASSIGN iMs = ETIME(YES)
           oPagina = oService:Bel(piFase, plAlles, piNa, FALSE, piLimit)
           iMs = ETIME
           oItems = oPagina:GetJsonArray("items":u)
           iVorige = piNa.
    DO i = 1 TO oItems:Length:
        ASSIGN oRij = oItems:GetJsonObject(i)
               iNr = oRij:GetInteger("nummer":u)
               iKlnr = oRij:GetInteger("klnr":u).
        IF NOT oRij:IsNull("saldo":u) THEN DO:
            IF oRij:GetDecimal("saldo":u) EQ 0 THEN iZero = iZero + 1.
        END.
        IF iNr EQ 140697 AND iKlnr EQ 11435 THEN lVoorbeeld = TRUE.
        IF oRij:GetLogical("swProforma":u)
            OR NOT CAN-FIND(FIRST bBetaal WHERE bBetaal.facnr EQ iNr AND bBetaal.klnr EQ iKlnr
                AND bBetaal.swBetaald EQ FALSE NO-LOCK)
            OR NOT CAN-FIND(FIRST bFactuur WHERE bFactuur.facnr EQ iNr AND bFactuur.klnr EQ iKlnr NO-LOCK) THEN
            iNietOpen = iNietOpen + 1.
        IF iNr LE iVorige THEN lNa = TRUE.
        iVorige = iNr.
    END.
    PUT UNFORMATTED "fase=" piFase " alles=" plAlles " cursor=" piNa " rows=" oItems:Length
        " zeroSaldo=" iZero " ineligible=" iNietOpen " examplePresent=" lVoorbeeld
        " hasMore=" oPagina:GetLogical("hasMore":u) " elapsedMs=" iMs SKIP.
    IF ENTRY(3, SESSION:PARAMETER, ";":u) EQ "after":u THEN DO:
        IF iNietOpen NE 0 OR lNa OR oItems:Length GT piLimit OR
            (piNa GT 0 AND oItems:Length EQ 0) THEN
            UNDO, THROW NEW AppError("Unexpected reminder rows or cursor order on 4500.":u).
        IF piNa EQ 0 AND NOT plAlles AND oPagina:GetLogical("hasMore":u) THEN
            RUN Meet (piFase, plAlles, iVorige, piLimit).
    END.
END PROCEDURE.
