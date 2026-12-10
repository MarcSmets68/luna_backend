BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE cTables AS CHARACTER NO-UNDO INITIAL
    "artikel,btw-kode,syspara,ordlijn,bon,bonlijn,order,art-subcodes,gebruiker,authenticationToken".
DEFINE VARIABLE iTable AS INTEGER NO-UNDO.
DEFINE VARIABLE iStats AS INTEGER NO-UNDO.
DEFINE VARIABLE iCreates AS INT64 NO-UNDO.
DEFINE VARIABLE iUpdates AS INT64 NO-UNDO.
DEFINE VARIABLE iDeletes AS INT64 NO-UNDO.

PROCEDURE SnapshotTable:
    DEFINE INPUT PARAMETER pcTable AS CHARACTER NO-UNDO.
    DEFINE VARIABLE hBuffer AS HANDLE NO-UNDO.
    DEFINE VARIABLE hQuery AS HANDLE NO-UNDO.
    DEFINE VARIABLE hField AS HANDLE NO-UNDO.
    DEFINE VARIABLE iField AS INTEGER NO-UNDO.
    DEFINE VARIABLE iElement AS INTEGER NO-UNDO.
    DEFINE VARIABLE iExtent AS INTEGER NO-UNDO.
    DEFINE VARIABLE iRows AS INT64 NO-UNDO.
    DEFINE VARIABLE lcRow AS LONGCHAR NO-UNDO.
    DEFINE VARIABLE cQualifiedTable AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cHash AS CHARACTER NO-UNDO INITIAL "-".

    cQualifiedTable = "LunaNew." + pcTable.
    CREATE BUFFER hBuffer FOR TABLE cQualifiedTable.
    CREATE QUERY hQuery.
    hQuery:SET-BUFFERS(hBuffer).
    IF NOT hQuery:QUERY-PREPARE("FOR EACH " + hBuffer:NAME + " NO-LOCK") THEN
        UNDO, THROW NEW Progress.Lang.AppError("Snapshot query preparation failed: " + pcTable).
    hQuery:QUERY-OPEN().
    REPEAT:
        hQuery:GET-NEXT().
        IF hQuery:QUERY-OFF-END THEN LEAVE.
        iRows = iRows + 1.
        IF pcTable EQ "authenticationToken" THEN NEXT.

        lcRow = cHash + ":" + STRING(hBuffer:ROWID).
        DO iField = 1 TO hBuffer:NUM-FIELDS:
            hField = hBuffer:BUFFER-FIELD(iField).
            iExtent = hField:EXTENT.
            IF LOOKUP(hField:DATA-TYPE, "BLOB,CLOB,RAW,MEMPTR") GT 0 THEN
                UNDO, THROW NEW Progress.Lang.AppError("Snapshot does not support field type: " + pcTable + "." + hField:NAME).
            DO iElement = 1 TO MAXIMUM(1, iExtent):
                IF hField:DATA-TYPE EQ "DECIMAL" THEN DO:
                    IF iExtent EQ 0 THEN
                        cValue = STRING(DECIMAL(hField:BUFFER-VALUE), "->>>>>>>>>>>>>>>>>>>9.99999999999999999999").
                    ELSE
                        cValue = STRING(DECIMAL(hField:BUFFER-VALUE(iElement)), "->>>>>>>>>>>>>>>>>>>9.99999999999999999999").
                    IF INDEX(cValue, "*") GT 0 THEN
                        UNDO, THROW NEW Progress.Lang.AppError("Snapshot decimal overflow: " + pcTable + "." + hField:NAME).
                END.
                ELSE IF iExtent EQ 0 THEN cValue = STRING(hField:BUFFER-VALUE).
                ELSE cValue = STRING(hField:BUFFER-VALUE(iElement)).
                lcRow = lcRow + (IF cValue EQ ? THEN "|?" ELSE "|" + STRING(LENGTH(cValue)) + ":" + cValue).
            END.
        END.
        cHash = STRING(HEX-ENCODE(SHA1-DIGEST(lcRow))).
    END.
    PUT UNFORMATTED pcTable ".count=" iRows SKIP.
    IF pcTable NE "authenticationToken" THEN
        PUT UNFORMATTED pcTable ".sha1=" cHash SKIP.
    hQuery:QUERY-CLOSE().
    DELETE OBJECT hQuery.
    DELETE OBJECT hBuffer.
END PROCEDURE.

IF NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew" THEN
    UNDO, THROW NEW Progress.Lang.AppError("Expected only the LunaNew test connection.").

SESSION:NUMERIC-FORMAT = "AMERICAN".
DO iTable = 1 TO NUM-ENTRIES(cTables):
    RUN SnapshotTable(ENTRY(iTable, cTables)).
END.

FOR EACH _TableStat NO-LOCK:
    IF _TableStat._TableStat-Create EQ ? OR _TableStat._TableStat-Update EQ ? OR _TableStat._TableStat-Delete EQ ? THEN NEXT.
    ASSIGN
        iStats = iStats + 1
        iCreates = iCreates + _TableStat._TableStat-Create
        iUpdates = iUpdates + _TableStat._TableStat-Update
        iDeletes = iDeletes + _TableStat._TableStat-Delete.
END.
IF iStats EQ 0 THEN
    UNDO, THROW NEW Progress.Lang.AppError("No usable _TableStat rows.").
PUT UNFORMATTED
    "_TableStat.rows=" iStats SKIP
    "_TableStat.create=" iCreates SKIP
    "_TableStat.update=" iUpdates SKIP
    "_TableStat.delete=" iDeletes SKIP
    "ETIKET_SNAPSHOT_OK" SKIP.
