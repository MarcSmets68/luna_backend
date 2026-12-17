USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE cArgs AS CHARACTER NO-UNDO.
DEFINE VARIABLE cMode AS CHARACTER NO-UNDO.
DEFINE VARIABLE iRap AS INTEGER NO-UNDO.
DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.
DEFINE VARIABLE oMeta AS JsonObject NO-UNDO.
DEFINE VARIABLE cJson AS LONGCHAR NO-UNDO.
DEFINE VARIABLE iLogs AS INTEGER NO-UNDO.
DEFINE VARIABLE iLast AS INTEGER NO-UNDO.
DEFINE VARIABLE i AS INTEGER NO-UNDO.
DEFINE BUFFER bLastRap FOR afkeur.
DEFINE BUFFER bLastLog FOR artlog.

IF NOT SESSION:BATCH-MODE OR TRANSACTION OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew" THEN
    UNDO, THROW NEW AppError("Requires an independent LunaNew batch session.").
cArgs = DBPARAM(1).
IF cArgs EQ ? OR LOOKUP("-H lhdc01", cArgs) EQ 0 OR LOOKUP("-S 4500", cArgs) EQ 0 THEN
    UNDO, THROW NEW AppError("Requires LunaNew on lhdc01:4500.").
DO i = 1 TO NUM-ENTRIES(cArgs):
    IF (ENTRY(i, cArgs) BEGINS "-S " AND ENTRY(i, cArgs) NE "-S 4500")
        OR (ENTRY(i, cArgs) BEGINS "-H " AND ENTRY(i, cArgs) NE "-H lhdc01") THEN
        UNDO, THROW NEW AppError("Conflicting connection parameters.").
END.
cMode = ENTRY(1, SESSION:PARAMETER, "|").

FIND klant WHERE klant.klnr EQ 11790 NO-LOCK NO-ERROR.
IF NOT AVAILABLE klant OR (CAPS(klant.naam) MATCHES "*TEST*") NE TRUE THEN
    UNDO, THROW NEW AppError("Customer 11790 is not a test customer.").
FIND artikel WHERE artikel.artnr EQ "123.206227" NO-LOCK NO-ERROR.
IF NOT AVAILABLE artikel OR artikel.stock NE TRUE OR artikel.aantal EQ ? THEN
    UNDO, THROW NEW AppError("Pilot stock article is unavailable.").

IF cMode EQ "create" THEN DO:
    IF SESSION:PARAMETER NE "create|Marc-11790-123.206227-1" OR artikel.aantal LT 1 THEN
        UNDO, THROW NEW AppError("Standing approval or minimum pilot stock is missing.").
    IF CAN-FIND(FIRST afkeur WHERE afkeur.klnr EQ 11790 AND afkeur.artnr EQ "123.206227"
        AND afkeur.probleem EQ "ZTEST stuk 7 afkeur boeken") THEN
        UNDO, THROW NEW AppError("Pilot fixture already exists. Inspect the evidence; do not retry.").
    IF artikel.levnr EQ ? OR artikel.levnr LE 0 THEN
        UNDO, THROW NEW AppError("Pilot article has no supplier.").
    FIND lever WHERE lever.levnr EQ artikel.levnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE lever THEN UNDO, THROW NEW AppError("Pilot article supplier is unavailable.").
    FIND LAST bLastRap NO-LOCK USE-INDEX afkeur-x1 NO-ERROR.
    iRap = IF AVAILABLE bLastRap THEN bLastRap.rapnr + 1 ELSE 1.
    IF iRap LT 1 OR iRap GT 9999999 THEN UNDO, THROW NEW AppError("Invalid pilot report number.").
    PUT UNFORMATTED "FIXTURE_RAP=" iRap SKIP.
    RUN RowValues(INPUT (BUFFER artikel:HANDLE)).
    DO TRANSACTION:
        CREATE afkeur.
        ASSIGN afkeur.rapnr = iRap afkeur.klnr = 11790 afkeur.artnr = artikel.artnr
               afkeur.omschr = artikel.omschr-n afkeur.aantal = 1 afkeur.stock = TRUE
               afkeur.stempel = "O" afkeur.datum = TODAY afkeur.datum-afsluiting = ?
               afkeur.levnr = lever.levnr afkeur.naam = lever.naam afkeur.land = lever.land
               afkeur.opgesteld = USERID("LunaNew") afkeur.probleem = "ZTEST stuk 7 afkeur boeken".
        RELEASE afkeur.
    END.
    PUT UNFORMATTED "FIXTURE_COMMITTED" SKIP.
END.
ELSE IF cMode EQ "snapshot" THEN
    iRap = INTEGER(ENTRY(2, SESSION:PARAMETER, "|")).
ELSE UNDO, THROW NEW AppError("Unknown pilot mode.").

FIND afkeur WHERE afkeur.rapnr EQ iRap NO-LOCK NO-ERROR.
IF NOT AVAILABLE afkeur OR (afkeur.klnr EQ 11790 AND afkeur.artnr EQ artikel.artnr
    AND afkeur.aantal EQ 1 AND afkeur.stock AND afkeur.probleem EQ "ZTEST stuk 7 afkeur boeken") NE TRUE THEN
    UNDO, THROW NEW AppError("Not the bounded synthetic pilot report.").
cDoc = "RAP" + REPLACE(STRING(iRap, "999,9999"), SESSION:NUMERIC-SEPARATOR, ".").
RUN RowValues(INPUT (BUFFER afkeur:HANDLE)).
IF cMode EQ "snapshot" THEN RUN RowValues(INPUT (BUFFER artikel:HANDLE)).
FIND LAST bLastLog WHERE bLastLog.artnr EQ artikel.artnr NO-LOCK USE-INDEX artlog-x1 NO-ERROR.
iLast = IF AVAILABLE bLastLog THEN bLastLog.lijnnr ELSE 0.
oMeta = NEW JsonObject().
FOR EACH artlog NO-LOCK WHERE artlog.artnr EQ artikel.artnr AND artlog.docnr EQ cDoc BY artlog.lijnnr:
    iLogs = iLogs + 1.
    RUN RowValues(INPUT (BUFFER artlog:HANDLE)).
    IF iLogs EQ 1 THEN DO:
        oMeta:Add("logLijnnr", artlog.lijnnr).
        oMeta:Add("logAantal", artlog.aantal).
        oMeta:Add("logStock", artlog.stock).
        oMeta:Add("logBeweging", artlog.beweging).
        oMeta:Add("logLeverancier", artlog.kllev).
        oMeta:Add("logId", artlog.id).
    END.
END.
oMeta:Add("rapnr", iRap).
oMeta:Add("levnr", afkeur.levnr).
oMeta:Add("stempel", afkeur.stempel).
oMeta:Add("stock", artikel.aantal).
oMeta:Add("gereserveerd", artikel.gereserveerd).
oMeta:Add("winkel", artikel.winkel).
oMeta:Add("besteldKl", artikel.besteld-kl).
oMeta:Add("lastLijnnr", iLast).
oMeta:Add("logCount", iLogs).
oMeta:Write(OUTPUT cJson, FALSE).
PUT UNFORMATTED "META=" STRING(cJson) SKIP "SNAPSHOT_OK" SKIP.

PROCEDURE RowValues:
    DEFINE INPUT PARAMETER phBuffer AS HANDLE NO-UNDO.
    DEFINE VARIABLE hField AS HANDLE NO-UNDO.
    DEFINE VARIABLE iField AS INTEGER NO-UNDO.
    DEFINE VARIABLE j AS INTEGER NO-UNDO.
    PUT UNFORMATTED "[" phBuffer:TABLE "]" SKIP.
    DO iField = 1 TO phBuffer:NUM-FIELDS:
        hField = phBuffer:BUFFER-FIELD(iField).
        IF hField:EXTENT EQ 0 THEN EXPORT DELIMITER "|" hField:NAME hField:BUFFER-VALUE.
        ELSE DO j = 1 TO hField:EXTENT:
            EXPORT DELIMITER "|" hField:NAME j hField:BUFFER-VALUE(j).
        END.
    END.
    PUT SKIP.
END PROCEDURE.
