USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE BUFFER bStock FOR artikel.
DEFINE VARIABLE cMode AS CHARACTER NO-UNDO.
DEFINE VARIABLE dStock AS DECIMAL NO-UNDO.
DEFINE VARIABLE iScanRows AS INT64 NO-UNDO.
DEFINE VARIABLE iScanPositive AS INT64 NO-UNDO.
DEFINE VARIABLE iWhereRows AS INT64 NO-UNDO.
DEFINE VARIABLE iElapsed AS INT64 NO-UNDO.

IF NOT SESSION:BATCH-MODE OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew":u OR DBPARAM(1) EQ ?
    OR LOOKUP("-H lhdc01":u, DBPARAM(1)) EQ 0 OR LOOKUP("-S 4500":u, DBPARAM(1)) EQ 0 THEN
    UNDO, THROW NEW AppError("LunaNew test lhdc01:4500 is vereist.":u).

cMode = SESSION:PARAMETER.
IF cMode EQ ? OR cMode EQ "":u THEN cMode = "both":u.
IF LOOKUP(cMode, "both,scan,where":u) EQ 0 THEN
    UNDO, THROW NEW AppError("Gebruik -param both, scan of where.":u).

IF cMode EQ "both":u OR cMode EQ "scan":u THEN DO:
    iElapsed = ETIME(YES).
    FOR EACH bStock FIELDS (artnr omschr-n groep magazijn aantal gereserveerd winkel x-aantal)
        USE-INDEX artikel-x01 NO-LOCK BY bStock.artnr:
        iScanRows = iScanRows + 1.
        dStock = bStock.aantal + bStock.gereserveerd + bStock.winkel + bStock.x-aantal.
        IF dStock EQ ? OR dStock LE 0 THEN NEXT.
        iScanPositive = iScanPositive + 1.
    END.
    iElapsed = ETIME.
    PUT UNFORMATTED "mode=scan elapsedMs=" iElapsed " loopRows=" iScanRows
        " positiveRows=" iScanPositive SKIP.
END.

IF cMode EQ "both":u OR cMode EQ "where":u THEN DO:
    iElapsed = ETIME(YES).
    FOR EACH bStock FIELDS (artnr omschr-n groep magazijn aantal gereserveerd winkel x-aantal)
        WHERE (bStock.aantal + bStock.gereserveerd + bStock.winkel + bStock.x-aantal) GT 0
        USE-INDEX artikel-x01 NO-LOCK BY bStock.artnr:
        iWhereRows = iWhereRows + 1.
    END.
    iElapsed = ETIME.
    PUT UNFORMATTED "mode=where elapsedMs=" iElapsed " loopRows=" iWhereRows
        " positiveRows=" iWhereRows SKIP.
END.
