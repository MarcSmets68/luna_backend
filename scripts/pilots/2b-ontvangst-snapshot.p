DEFINE BUFFER bOrder FOR order.
DEFINE BUFFER bLijn FOR ordlijn.
DEFINE BUFFER bOverig FOR ordlijn.
DEFINE BUFFER bArt FOR artikel.
DEFINE BUFFER bLog FOR artlog.
DEFINE BUFFER bLever FOR lever.
DEFINE BUFFER bAdres FOR lever-adr.
DEFINE BUFFER bSys FOR syspara.
DEFINE BUFFER bVerz FOR verzending.
DEFINE BUFFER bMunt FOR munt.
DEFINE VARIABLE lExternAdres AS LOGICAL NO-UNDO.
DEFINE VARIABLE lAdresGevonden AS LOGICAL NO-UNDO.
DEFINE VARIABLE lExterneStock AS LOGICAL NO-UNDO.
DEFINE VARIABLE cAlu AS CHARACTER NO-UNDO.
DEFINE VARIABLE dWacht AS DECIMAL NO-UNDO.
DEFINE VARIABLE dEuro AS DECIMAL NO-UNDO.
DEFINE VARIABLE dBoeking AS DECIMAL NO-UNDO.
DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO INITIAL 1.
DEFINE VARIABLE iVerz AS INTEGER NO-UNDO.
DEFINE VARIABLE iLogs AS INTEGER NO-UNDO.
DEFINE VARIABLE iLast AS INTEGER NO-UNDO.
DEFINE VARIABLE iOrdnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iLijnnr AS INTEGER NO-UNDO.

FUNCTION DecText RETURNS CHARACTER (INPUT dValue AS DECIMAL):
    RETURN IF dValue EQ ? THEN "?" ELSE TRIM(STRING(dValue, "->>>>>>>>>>>>>>>>>9.9999999999")).
END FUNCTION.

SESSION:NUMERIC-FORMAT = "AMERICAN".
IF NUM-ENTRIES(SESSION:PARAMETER) LT 2 OR NUM-ENTRIES(SESSION:PARAMETER) GT 3 THEN RETURN.
ASSIGN iOrdnr = INTEGER(ENTRY(1, SESSION:PARAMETER))
       iLijnnr = INTEGER(ENTRY(2, SESSION:PARAMETER)) NO-ERROR.
IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iOrdnr EQ ? OR iLijnnr EQ ?
    OR iOrdnr LE 0 OR iLijnnr LE 0 THEN RETURN.
IF NUM-ENTRIES(SESSION:PARAMETER) EQ 3 THEN DO:
    dAantal = DECIMAL(ENTRY(3, SESSION:PARAMETER)) NO-ERROR.
    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR dAantal EQ ? OR dAantal LE 0 THEN RETURN.
END.

FIND FIRST bOrder NO-LOCK WHERE bOrder.ordnr EQ iOrdnr USE-INDEX order-x1 NO-ERROR.
FIND FIRST bLijn NO-LOCK WHERE bLijn.ordnr EQ iOrdnr AND bLijn.lijnnr EQ iLijnnr
    USE-INDEX ordlijn-x1 NO-ERROR.
IF AVAILABLE bLijn AND bLijn.artnr NE "" AND bLijn.artnr NE ? THEN
    FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bLijn.artnr NO-ERROR.
IF AVAILABLE bOrder THEN
    FIND FIRST bLever NO-LOCK WHERE bLever.levnr EQ bOrder.levnr NO-ERROR.
IF NOT AVAILABLE bOrder OR NOT AVAILABLE bLijn OR NOT AVAILABLE bArt OR NOT AVAILABLE bLever THEN DO:
    PUT UNFORMATTED "Missing order, line, article or supplier" SKIP.
    RETURN.
END.

IF bOrder.levadres-lijnnr NE 0 THEN DO:
    FIND FIRST bAdres NO-LOCK WHERE bAdres.levnr EQ bOrder.levnr
        AND bAdres.lijnnr EQ bOrder.levadres-lijnnr NO-ERROR.
    lAdresGevonden = AVAILABLE bAdres.
    IF lAdresGevonden THEN lExternAdres = bAdres.extern.
END.
FIND FIRST bSys NO-LOCK NO-ERROR.
IF AVAILABLE bSys THEN lExterneStock = bSys.swExterneStock EQ TRUE.
cAlu = IF bLijn.led-alu NE "" AND bLijn.led-alu NE ? THEN bLijn.led-alu ELSE bArt.led-alu.

FOR EACH bVerz NO-LOCK WHERE bVerz.ordnr EQ bLijn.ordnr AND bVerz.olijnnr EQ bLijn.lijnnr:
    ASSIGN iVerz = iVerz + 1 dWacht = dWacht + bVerz.aantal.
END.

dEuro = bLijn.vprijs * (1 - bLijn.korting / 100).
dBoeking = dAantal * bLijn.vprijs * (1 - bLijn.korting / 100).
FIND FIRST bMunt NO-LOCK WHERE bMunt.kode EQ bOrder.munt NO-ERROR.
IF AVAILABLE bMunt THEN ASSIGN dEuro = ROUND(dEuro * bMunt.koers, bMunt.afrond)
    dBoeking = ROUND(dBoeking * bMunt.koers, bMunt.afrond).

PUT UNFORMATTED
    "today=" ISO-DATE(TODAY) SKIP
    "order.ordnr=" bOrder.ordnr SKIP
    "order.stempel=" bOrder.stempel SKIP
    "order.geparkeerd=" STRING(bOrder.geparkeerd, "true/false") SKIP
    "order.levnr=" bOrder.levnr SKIP
    "order.munt=" bOrder.munt SKIP
    "order.levadres=" bOrder.levadres-lijnnr SKIP
    "order.levadresGevonden=" STRING(lAdresGevonden, "true/false") SKIP
    "order.externAdres=" STRING(lExternAdres, "true/false") SKIP
    "order.doc=" "ORD" REPLACE(STRING(bOrder.ordnr, "999,9999"), SESSION:NUMERIC-SEPARATOR, ".") SKIP
    "order.andereOpen=" STRING(CAN-FIND(FIRST bOverig WHERE bOverig.ordnr EQ iOrdnr
        AND bOverig.lijnnr NE iLijnnr AND bOverig.stempel NE "D" AND bOverig.aantal NE 0 NO-LOCK), "true/false") SKIP
    "order.probeAbsent=" STRING(NOT CAN-FIND(FIRST bOverig WHERE bOverig.ordnr EQ iOrdnr
        AND bOverig.lijnnr EQ 9999999 NO-LOCK), "true/false") SKIP
    "ordlijn.lijnnr=" bLijn.lijnnr SKIP
    "ordlijn.artnr=" bLijn.artnr SKIP
    "ordlijn.aantal=" DecText(bLijn.aantal) SKIP
    "ordlijn.teLeveren=" DecText(bLijn.te-leveren) SKIP
    "ordlijn.levDat=" (IF bLijn.lev-dat EQ ? THEN "?" ELSE ISO-DATE(bLijn.lev-dat)) SKIP
    "ordlijn.stempel=" bLijn.stempel SKIP
    "ordlijn.bonnr=" bLijn.bonnr SKIP
    "ordlijn.vprijs=" DecText(bLijn.vprijs) SKIP
    "ordlijn.korting=" DecText(bLijn.korting) SKIP
    "ordlijn.ledAlu=" bLijn.led-alu SKIP
    "artikel.ledAlu=" bArt.led-alu SKIP
    "artikel.effectiveLedAlu=" cAlu SKIP
    "artikel.stock=" STRING(bArt.stock, "true/false") SKIP
    "artikel.soort=" STRING(bArt.soort, "true/false") SKIP
    "artikel.aantal=" DecText(bArt.aantal) SKIP
    "artikel.xAantal=" DecText(bArt.x-aantal) SKIP
    "artikel.gereserveerd=" DecText(bArt.gereserveerd) SKIP
    "artikel.besteldLv=" DecText(bArt.besteld-lv) SKIP
    "artikel.winkel=" DecText(bArt.winkel) SKIP
    "artikel.magazijn=" bArt.magazijn SKIP
    "artikel.doos=" bArt.doos SKIP
    "lever.besteld=" DecText(bLever.besteld) SKIP
    "lever.naam=" bLever.naam SKIP
    "lever.omzhuibj=" DecText(bLever.omzhuibj) SKIP
    "lever.euroEenheid=" DecText(dEuro) SKIP
    "lever.euroBoeking=" DecText(dBoeking) SKIP
    "sys.swExterneStock=" STRING(lExterneStock, "true/false") SKIP
    "verzending.rows=" iVerz SKIP
    "verzending.wacht=" DecText(dWacht) SKIP.

FOR EACH bLog NO-LOCK WHERE bLog.artnr EQ bArt.artnr USE-INDEX artlog-x1
    BY bLog.lijnnr DESCENDING:
    IF iLogs EQ 0 THEN iLast = bLog.lijnnr.
    PUT UNFORMATTED "artlog." bLog.lijnnr "=" bLog.beweging "|" DecText(bLog.aantal) "|"
        bLog.docnr "|" bLog.kllev "|" ISO-DATE(bLog.datum) "|" DecText(bLog.stock) SKIP.
    iLogs = iLogs + 1.
    IF iLogs EQ 3 THEN LEAVE.
END.
PUT UNFORMATTED "artlog.last=" iLast SKIP "SNAPSHOT_OK" SKIP.
