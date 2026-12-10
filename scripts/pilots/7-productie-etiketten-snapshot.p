/* Strictly read-only fixture selector and DB snapshot for action 7-11
   (production labels + montagebon) on LunaNew test 4500.
   Zero EXCLUSIVE-LOCK, zero writes. */

DEFINE BUFFER bBon FOR bon.
DEFINE BUFFER bLijn FOR bonlijn.
DEFINE BUFFER bLed FOR bon_led.
DEFINE BUFFER bLedCheck FOR bon_led.
DEFINE BUFFER bArt FOR artikel.
DEFINE BUFFER bSpot FOR siktaspot.

DEFINE VARIABLE cParam AS CHARACTER NO-UNDO.
DEFINE VARIABLE iLedBon AS INTEGER NO-UNDO.
DEFINE VARIABLE iLedGroep AS INTEGER NO-UNDO.
DEFINE VARIABLE iSiktaBon AS INTEGER NO-UNDO.
DEFINE VARIABLE iSiktaGroep AS INTEGER NO-UNDO.
DEFINE VARIABLE iSiktaLijn AS INTEGER NO-UNDO.

cParam = TRIM(SESSION:PARAMETER).

/* Optional param format: "ledBon,ledGroep,siktaBon,siktaGroep,siktaLijn" */
IF cParam NE "":u AND NUM-ENTRIES(cParam, ",":u) EQ 5 THEN DO:
    iLedBon = INTEGER(ENTRY(1, cParam, ",":u)) NO-ERROR.
    iLedGroep = INTEGER(ENTRY(2, cParam, ",":u)) NO-ERROR.
    iSiktaBon = INTEGER(ENTRY(3, cParam, ",":u)) NO-ERROR.
    iSiktaGroep = INTEGER(ENTRY(4, cParam, ",":u)) NO-ERROR.
    iSiktaLijn = INTEGER(ENTRY(5, cParam, ",":u)) NO-ERROR.
END.

/* Auto-discover latest LED production bon/groep with bon_led led_lijn = 3 */
IF iLedBon EQ 0 THEN DO:
    FOR EACH bLed NO-LOCK WHERE bLed.led_lijn EQ 3 AND bLed.lijnnr GT 0 AND bLed.bonnr GT 0
        BY bLed.bonnr DESCENDING BY bLed.groepnr:
        IF CAN-FIND(FIRST bBon NO-LOCK WHERE bBon.bonnr EQ bLed.bonnr)
           AND CAN-FIND(FIRST bLedCheck NO-LOCK WHERE bLedCheck.bonnr EQ bLed.bonnr AND bLedCheck.groepnr EQ bLed.groepnr AND bLedCheck.led_lijn EQ 1) THEN DO:
            iLedBon = bLed.bonnr.
            iLedGroep = bLed.groepnr.
            LEAVE.
        END.
    END.
END.

/* Auto-discover latest SIKTA/FUR spot bonlijn */
IF iSiktaBon EQ 0 THEN DO:
    FOR EACH bLijn NO-LOCK WHERE bLijn.artnr NE "":u AND bLijn.bonnr GT 0
        BY bLijn.bonnr DESCENDING BY bLijn.lijnnr:
        IF bLijn.artnr BEGINS "NOMALED.FUR":u
           OR CAN-FIND(FIRST bSpot NO-LOCK WHERE bSpot.categorie EQ "Type":u
                AND bSpot.waarde NE "":u AND bLijn.artnr BEGINS bSpot.waarde) THEN DO:
            IF CAN-FIND(FIRST bBon NO-LOCK WHERE bBon.bonnr EQ bLijn.bonnr) THEN DO:
                iSiktaBon = bLijn.bonnr.
                iSiktaGroep = IF bLijn.groepnr NE ? THEN bLijn.groepnr ELSE 0.
                iSiktaLijn = bLijn.lijnnr.
                LEAVE.
            END.
        END.
    END.
END.

PUT UNFORMATTED "FIXTURE.LED=" STRING(iLedBon) "," STRING(iLedGroep) SKIP.
PUT UNFORMATTED "FIXTURE.SIKTA=" STRING(iSiktaBon) "," STRING(iSiktaGroep) "," STRING(iSiktaLijn) SKIP.

/* Snapshot LED bon + bonlijn + ALL bon_led rows (including opm, voorraad, gereserv) */
IF iLedBon GT 0 THEN DO:
    FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ iLedBon NO-ERROR.
    IF AVAILABLE bBon THEN
        PUT UNFORMATTED "LED.BON=" STRING(bBon.bonnr) "|" bBon.stempel "|" STRING(bBon.datum) "|" TRIM(bBon.naam) "|" TRIM(bBon.u-ref) SKIP.

    FOR EACH bLijn NO-LOCK WHERE bLijn.bonnr EQ iLedBon AND bLijn.groepnr EQ iLedGroep BY bLijn.lijnnr:
        PUT UNFORMATTED "LED.BONLIJN." STRING(bLijn.lijnnr) "=" TRIM(bLijn.artnr) "|" STRING(bLijn.aantal) "|" STRING(bLijn.gereserv) "|" STRING(bLijn.montage-datum) SKIP.
    END.

    FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ iLedBon AND bLed.groepnr EQ iLedGroep
        BY bLed.led_lijn BY bLed.lijnnr:
        PUT UNFORMATTED "LED.BON_LED." STRING(bLed.led_lijn) "." STRING(bLed.lijnnr) "="
            TRIM(bLed.artnr) "|" STRING(bLed.aantal) "|" STRING(bLed.lengte) "|"
            STRING(bLed.voorraad) "|" STRING(bLed.gereserv) "|" REPLACE(TRIM(bLed.opm), CHR(10), " ") SKIP.
        IF TRIM(bLed.artnr) NE "":u THEN DO:
            FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bLed.artnr NO-ERROR.
            IF AVAILABLE bArt THEN
                PUT UNFORMATTED "LED.ARTIKEL." TRIM(bArt.artnr) "=" STRING(bArt.aantal) SKIP.
        END.
    END.
END.

/* Snapshot SIKTA bon + bonlijn */
IF iSiktaBon GT 0 THEN DO:
    FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ iSiktaBon NO-ERROR.
    IF AVAILABLE bBon THEN
        PUT UNFORMATTED "SIKTA.BON=" STRING(bBon.bonnr) "|" bBon.stempel "|" STRING(bBon.datum) "|" TRIM(bBon.naam) SKIP.

    FIND FIRST bLijn NO-LOCK WHERE bLijn.bonnr EQ iSiktaBon AND bLijn.lijnnr EQ iSiktaLijn NO-ERROR.
    IF AVAILABLE bLijn THEN
        PUT UNFORMATTED "SIKTA.BONLIJN." STRING(bLijn.lijnnr) "=" TRIM(bLijn.artnr) "|" STRING(bLijn.aantal) "|" STRING(bLijn.gereserv) "|" STRING(bLijn.subgroepnr) SKIP.
END.

PUT UNFORMATTED "PRODUCTIE_ETIKETTEN_SNAPSHOT_OK" SKIP.
QUIT.
