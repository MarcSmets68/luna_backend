DEFINE BUFFER bVerz FOR verzending.
DEFINE BUFFER bWacht FOR verzending.
DEFINE BUFFER bOrder FOR order.
DEFINE BUFFER bLijn FOR ordlijn.
DEFINE BUFFER bBron FOR artikel.
DEFINE BUFFER bDoel FOR artikel.
DEFINE BUFFER bLog FOR artlog.
DEFINE BUFFER bSys FOR syspara.
DEFINE VARIABLE iLevnr AS INTEGER NO-UNDO.
DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
DEFINE VARIABLE cDatum AS CHARACTER NO-UNDO.
DEFINE VARIABLE dtDatum AS DATE NO-UNDO.
DEFINE VARIABLE iLijnnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iOrdnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iOlijnnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iRows AS INTEGER NO-UNDO.
DEFINE VARIABLE dWacht AS DECIMAL NO-UNDO.

FUNCTION DecText RETURNS CHARACTER (INPUT dValue AS DECIMAL):
    RETURN IF dValue EQ ? THEN "?" ELSE TRIM(STRING(dValue, "->>>>>>>>>>>>>>>>>9.9999999999")).
END FUNCTION.

FUNCTION BoolText RETURNS CHARACTER (INPUT lValue AS LOGICAL):
    RETURN IF lValue EQ ? THEN "?" ELSE STRING(lValue, "true/false").
END FUNCTION.

PROCEDURE PrintLog:
    DEFINE INPUT PARAMETER pcArtnr AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcPrefix AS CHARACTER NO-UNDO.
    DEFINE VARIABLE iLogs AS INTEGER NO-UNDO.
    DEFINE VARIABLE iLast AS INTEGER NO-UNDO.

    FOR EACH bLog NO-LOCK WHERE bLog.artnr EQ pcArtnr USE-INDEX artlog-x1 BY bLog.lijnnr DESCENDING:
        IF iLogs EQ 0 THEN iLast = bLog.lijnnr.
        PUT UNFORMATTED pcPrefix "." bLog.lijnnr "=" bLog.beweging "|" DecText(bLog.aantal) "|"
            bLog.docnr "|" ISO-DATE(bLog.datum) "|" DecText(bLog.stock) SKIP.
        iLogs = iLogs + 1.
        IF iLogs EQ 3 THEN LEAVE.
    END.
    PUT UNFORMATTED pcPrefix ".last=" iLast SKIP.
END PROCEDURE.

IF NUM-ENTRIES(SESSION:PARAMETER, "|") NE 6 THEN RETURN.
ASSIGN
    iLevnr = INTEGER(ENTRY(1, SESSION:PARAMETER, "|"))
    cDatum = ENTRY(2, SESSION:PARAMETER, "|")
    iLijnnr = INTEGER(ENTRY(3, SESSION:PARAMETER, "|"))
    cArtnr = ENTRY(4, SESSION:PARAMETER, "|")
    iOrdnr = INTEGER(ENTRY(5, SESSION:PARAMETER, "|"))
    iOlijnnr = INTEGER(ENTRY(6, SESSION:PARAMETER, "|"))
    dtDatum = DATE(INTEGER(SUBSTRING(cDatum, 6, 2)), INTEGER(SUBSTRING(cDatum, 9, 2)),
        INTEGER(SUBSTRING(cDatum, 1, 4)))
    NO-ERROR.
IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iLevnr EQ ? OR iLevnr LE 0 OR dtDatum EQ ? OR ISO-DATE(dtDatum) NE cDatum
    OR cArtnr EQ ? OR cArtnr EQ "" OR iLijnnr EQ ? OR iLijnnr LE 0 THEN RETURN.
SESSION:NUMERIC-FORMAT = "AMERICAN".

FIND FIRST bVerz NO-LOCK WHERE bVerz.artnr EQ cArtnr AND bVerz.datum EQ dtDatum AND bVerz.lijnnr EQ iLijnnr
    USE-INDEX verzending-x1 NO-ERROR.
PUT UNFORMATTED "verz.found=" BoolText(AVAILABLE bVerz) SKIP.
IF AVAILABLE bVerz THEN DO:
    PUT UNFORMATTED
        "verz.levnr=" bVerz.levnr SKIP
        "verz.artnr=" bVerz.artnr SKIP
        "verz.datum=" ISO-DATE(bVerz.datum) SKIP
        "verz.lijnnr=" bVerz.lijnnr SKIP
        "verz.ordnr=" bVerz.ordnr SKIP
        "verz.olijnnr=" bVerz.olijnnr SKIP
        "verz.bonnr=" bVerz.bonnr SKIP
        "verz.blijnnr=" bVerz.blijnnr SKIP
        "verz.aantal=" DecText(bVerz.aantal) SKIP
        "verz.swExtern=" BoolText(bVerz.swExtern) SKIP
        "verz.swSelect=" BoolText(bVerz.swSelect) SKIP.
    ASSIGN iOrdnr = bVerz.ordnr iOlijnnr = bVerz.olijnnr.
END.
IF iOrdnr EQ ? OR iOrdnr LE 0 OR iOlijnnr EQ ? OR iOlijnnr LE 0 THEN DO:
    PUT UNFORMATTED "gate.issue=Verzending missing or has no valid order/line." SKIP "SNAPSHOT_OK" SKIP.
    RETURN.
END.

FIND FIRST bOrder NO-LOCK WHERE bOrder.ordnr EQ iOrdnr USE-INDEX order-x1 NO-ERROR.
FIND FIRST bLijn NO-LOCK WHERE bLijn.ordnr EQ iOrdnr AND bLijn.lijnnr EQ iOlijnnr USE-INDEX ordlijn-x1 NO-ERROR.
IF NOT AVAILABLE bOrder OR NOT AVAILABLE bLijn OR bLijn.artnr EQ ? OR bLijn.artnr EQ "" THEN DO:
    PUT UNFORMATTED "gate.issue=Purchase order or article line missing." SKIP "SNAPSHOT_OK" SKIP.
    RETURN.
END.
FIND FIRST bBron NO-LOCK WHERE bBron.artnr EQ cArtnr NO-ERROR.
FIND FIRST bDoel NO-LOCK WHERE bDoel.artnr EQ bLijn.artnr NO-ERROR.
IF NOT AVAILABLE bBron OR NOT AVAILABLE bDoel THEN DO:
    PUT UNFORMATTED "gate.issue=Source or destination article missing." SKIP "SNAPSHOT_OK" SKIP.
    RETURN.
END.

FOR EACH bWacht NO-LOCK WHERE bWacht.ordnr EQ iOrdnr AND bWacht.olijnnr EQ iOlijnnr:
    ASSIGN iRows = iRows + 1 dWacht = dWacht + bWacht.aantal.
END.
FIND FIRST bSys NO-LOCK NO-ERROR.

PUT UNFORMATTED
    "gate.swExterneStock=" (IF AVAILABLE bSys THEN BoolText(bSys.swExterneStock) ELSE "?") SKIP
    "order.nr=" bOrder.ordnr SKIP
    "order.levnr=" bOrder.levnr SKIP
    "order.stempel=" bOrder.stempel SKIP
    "order.geparkeerd=" BoolText(bOrder.geparkeerd) SKIP
    "order.levAdres=" bOrder.levadres-lijnnr SKIP
    "ordlijn.nr=" bLijn.lijnnr SKIP
    "ordlijn.artnr=" bLijn.artnr SKIP
    "ordlijn.stempel=" bLijn.stempel SKIP
    "ordlijn.levDat=" ISO-DATE(bLijn.lev-dat) SKIP
    "ordlijn.open=" DecText(bLijn.te-leveren) SKIP
    "ordlijn.aantal=" DecText(bLijn.aantal) SKIP
    "ordlijn.bonnr=" bLijn.bonnr SKIP
    "ordlijn.blijnnr=" bLijn.blijnnr SKIP
    "ordlijn.ledAlu=" bLijn.led-alu SKIP
    "ordlijn.wachtRows=" iRows SKIP
    "ordlijn.wachtAantal=" DecText(dWacht) SKIP
    "bron.artnr=" bBron.artnr SKIP
    "bron.stock=" BoolText(bBron.stock) SKIP
    "bron.soort=" BoolText(bBron.soort) SKIP
    "bron.ledAlu=" bBron.led-alu SKIP
    "bron.swExProductie=" BoolText(bBron.swExProductie) SKIP
    "bron.magazijn=" bBron.magazijn SKIP
    "bron.nomacurveLengte=" DecText(bBron.NomacurveLengte) SKIP
    "bron.aantal=" DecText(bBron.aantal) SKIP
    "bron.xAantal=" DecText(bBron.x-aantal) SKIP
    "bron.xGereserveerd=" DecText(bBron.x-gereserveerd) SKIP
    "bron.gereserveerd=" DecText(bBron.gereserveerd) SKIP
    "bron.besteldLv=" DecText(bBron.besteld-lv) SKIP
    "doel.artnr=" bDoel.artnr SKIP
    "doel.stock=" BoolText(bDoel.stock) SKIP
    "doel.soort=" BoolText(bDoel.soort) SKIP
    "doel.ledAlu=" bDoel.led-alu SKIP
    "doel.swExProductie=" BoolText(bDoel.swExProductie) SKIP
    "doel.magazijn=" bDoel.magazijn SKIP
    "doel.nomacurveLengte=" DecText(bDoel.NomacurveLengte) SKIP
    "doel.ontvangstFactor=" DecText(IF bDoel.NomacurveLengte EQ 0 OR bDoel.NomacurveLengte EQ ?
        THEN 1 ELSE bDoel.NomacurveLengte) SKIP
    "doel.aantal=" DecText(bDoel.aantal) SKIP
    "doel.xAantal=" DecText(bDoel.x-aantal) SKIP
    "doel.xGereserveerd=" DecText(bDoel.x-gereserveerd) SKIP
    "doel.gereserveerd=" DecText(bDoel.gereserveerd) SKIP
    "doel.besteldLv=" DecText(bDoel.besteld-lv) SKIP.
RUN PrintLog(bBron.artnr, "bronLog").
RUN PrintLog(bDoel.artnr, "doelLog").
PUT UNFORMATTED "SNAPSHOT_OK" SKIP.
