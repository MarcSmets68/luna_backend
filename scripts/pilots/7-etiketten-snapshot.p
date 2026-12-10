BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE BUFFER bArtikel FOR artikel.
DEFINE BUFFER bBtw FOR btw-kode.
DEFINE BUFFER bBarcode FOR art-subcodes.
DEFINE BUFFER bSys FOR syspara.
DEFINE BUFFER bOrdlijn FOR ordlijn.
DEFINE BUFFER bOrder FOR order.
DEFINE BUFFER bBon FOR bon.
DEFINE BUFFER bBonlijn FOR bonlijn.
DEFINE BUFFER bTitel FOR bonlijn.
DEFINE BUFFER bKlant FOR klant.
DEFINE VARIABLE cMet AS CHARACTER NO-UNDO.
DEFINE VARIABLE cZonder AS CHARACTER NO-UNDO.
DEFINE VARIABLE iOrdnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iLijnnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iGroep AS INTEGER NO-UNDO.
DEFINE VARIABLE iTokens AS INT64 NO-UNDO.
DEFINE VARIABLE iStats AS INTEGER NO-UNDO.
DEFINE VARIABLE iCreates AS INT64 NO-UNDO.
DEFINE VARIABLE iUpdates AS INT64 NO-UNDO.
DEFINE VARIABLE iDeletes AS INT64 NO-UNDO.
DEFINE VARIABLE hRow AS HANDLE NO-UNDO.

PROCEDURE SnapshotRow:
    DEFINE INPUT PARAMETER pcKey AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER phBuffer AS HANDLE NO-UNDO.
    DEFINE VARIABLE hField AS HANDLE NO-UNDO.
    DEFINE VARIABLE iField AS INTEGER NO-UNDO.
    DEFINE VARIABLE iElement AS INTEGER NO-UNDO.
    DEFINE VARIABLE iExtent AS INTEGER NO-UNDO.
    DEFINE VARIABLE lcRow AS LONGCHAR NO-UNDO.
    DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cHash AS CHARACTER NO-UNDO INITIAL "-".

    IF phBuffer:AVAILABLE THEN DO:
        lcRow = STRING(phBuffer:ROWID).
        DO iField = 1 TO phBuffer:NUM-FIELDS:
            hField = phBuffer:BUFFER-FIELD(iField).
            iExtent = hField:EXTENT.
            IF LOOKUP(hField:DATA-TYPE, "BLOB,CLOB,RAW,MEMPTR") GT 0 THEN
                UNDO, THROW NEW Progress.Lang.AppError("Snapshot does not support field type: " + pcKey + "." + hField:NAME).
            DO iElement = 1 TO MAXIMUM(1, iExtent):
                IF hField:DATA-TYPE EQ "DECIMAL" THEN DO:
                    IF iExtent EQ 0 THEN
                        cValue = STRING(DECIMAL(hField:BUFFER-VALUE), "->>>>>>>>>>>>>>>>>>>9.99999999999999999999").
                    ELSE
                        cValue = STRING(DECIMAL(hField:BUFFER-VALUE(iElement)), "->>>>>>>>>>>>>>>>>>>9.99999999999999999999").
                    IF INDEX(cValue, "*") GT 0 THEN
                        UNDO, THROW NEW Progress.Lang.AppError("Snapshot decimal overflow: " + pcKey + "." + hField:NAME).
                END.
                ELSE IF iExtent EQ 0 THEN cValue = STRING(hField:BUFFER-VALUE).
                ELSE cValue = STRING(hField:BUFFER-VALUE(iElement)).
                lcRow = lcRow + (IF cValue EQ ? THEN "|?" ELSE "|" + STRING(LENGTH(cValue)) + ":" + cValue).
            END.
        END.
        cHash = STRING(HEX-ENCODE(SHA1-DIGEST(lcRow))).
    END.
    PUT UNFORMATTED pcKey ".sha1=" cHash SKIP.
END PROCEDURE.

PROCEDURE SnapshotArtikel:
    DEFINE INPUT PARAMETER pcLabel AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcArtnr AS CHARACTER NO-UNDO.

    FIND FIRST bArtikel WHERE bArtikel.artnr EQ pcArtnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bArtikel THEN
        UNDO, THROW NEW Progress.Lang.AppError("Snapshot article not found: " + pcLabel).
    FIND FIRST bBtw WHERE bBtw.kode EQ bArtikel.btw-kode NO-LOCK NO-ERROR.
    FIND FIRST bBarcode WHERE bBarcode.artnr EQ bArtikel.artnr NO-LOCK NO-ERROR.
    hRow = BUFFER bArtikel:HANDLE.
    RUN SnapshotRow("artikel-" + pcLabel, hRow).
    hRow = BUFFER bBtw:HANDLE.
    RUN SnapshotRow("btw-" + pcLabel, hRow).
    hRow = BUFFER bBarcode:HANDLE.
    RUN SnapshotRow("barcode-" + pcLabel, hRow).
END PROCEDURE.

IF NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew" THEN
    UNDO, THROW NEW Progress.Lang.AppError("Expected only the LunaNew test connection.").

SESSION:NUMERIC-FORMAT = "AMERICAN".
ASSIGN
    cMet = OS-GETENV("LUNA_ETIKET_PILOT_RECUPEL")
    cZonder = OS-GETENV("LUNA_ETIKET_PILOT_ZONDER")
    iOrdnr = INTEGER(OS-GETENV("LUNA_ETIKET_PILOT_ORDNR"))
    iLijnnr = INTEGER(OS-GETENV("LUNA_ETIKET_PILOT_LIJNNR")).
IF cMet EQ ? OR cMet EQ "" OR cZonder EQ ? OR cZonder EQ "" OR cMet EQ cZonder
    OR iOrdnr EQ ? OR iOrdnr LE 0 OR iLijnnr EQ ? OR iLijnnr LE 0 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Missing snapshot fixture parameters.").

RUN SnapshotArtikel("met", cMet).
RUN SnapshotArtikel("zonder", cZonder).
FIND FIRST bSys NO-LOCK NO-ERROR.
hRow = BUFFER bSys:HANDLE.
RUN SnapshotRow("syspara", hRow).
FIND FIRST bOrdlijn WHERE bOrdlijn.ordnr EQ iOrdnr AND bOrdlijn.lijnnr EQ iLijnnr NO-LOCK NO-ERROR.
IF NOT AVAILABLE bOrdlijn THEN
    UNDO, THROW NEW Progress.Lang.AppError("Snapshot purchase order line not found.").
hRow = BUFFER bOrdlijn:HANDLE.
RUN SnapshotRow("ordlijn", hRow).
RUN SnapshotArtikel("doos", bOrdlijn.artnr).
FIND FIRST bOrder WHERE bOrder.ordnr EQ iOrdnr NO-LOCK NO-ERROR.
IF bOrdlijn.bonnr GT 0 AND bOrdlijn.bonnr NE ? THEN DO:
    FIND FIRST bBon WHERE bBon.bonnr EQ bOrdlijn.bonnr NO-LOCK NO-ERROR.
    FIND FIRST bBonlijn WHERE bBonlijn.bonnr EQ bOrdlijn.bonnr
        AND bBonlijn.lijnnr EQ bOrdlijn.blijnnr NO-LOCK NO-ERROR.
    IF AVAILABLE bBon AND bBon.klnr GT 0 AND bBon.klnr NE ? THEN
        FIND FIRST bKlant WHERE bKlant.klnr EQ bBon.klnr NO-LOCK NO-ERROR.
    IF AVAILABLE bBonlijn THEN DO:
        iGroep = IF bBonlijn.groepnr NE 0 AND bBonlijn.groepnr NE ?
            THEN bBonlijn.groepnr ELSE bBonlijn.subgroepnr.
        IF iGroep GT 0 AND iGroep NE ? AND NOT bBonlijn.swLed THEN
            FIND FIRST bTitel WHERE bTitel.bonnr EQ bBonlijn.bonnr AND bTitel.groepnr EQ iGroep
                AND bTitel.kolomtitel NO-LOCK NO-ERROR.
    END.
END.
hRow = BUFFER bOrder:HANDLE.
RUN SnapshotRow("order", hRow).
hRow = BUFFER bBon:HANDLE.
RUN SnapshotRow("bon", hRow).
hRow = BUFFER bBonlijn:HANDLE.
RUN SnapshotRow("bonlijn", hRow).
hRow = BUFFER bTitel:HANDLE.
RUN SnapshotRow("bonlijn-titel", hRow).
hRow = BUFFER bKlant:HANDLE.
RUN SnapshotRow("klant", hRow).

FOR EACH authenticationToken NO-LOCK:
    iTokens = iTokens + 1.
END.
PUT UNFORMATTED "authenticationToken.count=" iTokens SKIP.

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
FIND FIRST _ActRecord NO-LOCK NO-ERROR.
IF NOT AVAILABLE _ActRecord OR _ActRecord._Record-RecCreat EQ ?
    OR _ActRecord._Record-RecUpd EQ ? OR _ActRecord._Record-RecDel EQ ? THEN
    UNDO, THROW NEW Progress.Lang.AppError("Missing database-wide _ActRecord counters.").
PUT UNFORMATTED
    "_TableStat.rows=" iStats SKIP
    "_TableStat.create=" iCreates SKIP
    "_TableStat.update=" iUpdates SKIP
    "_TableStat.delete=" iDeletes SKIP
    "_ActRecord.create=" _ActRecord._Record-RecCreat SKIP
    "_ActRecord.update=" _ActRecord._Record-RecUpd SKIP
    "_ActRecord.delete=" _ActRecord._Record-RecDel SKIP
    "ETIKET_SNAPSHOT_OK" SKIP.
