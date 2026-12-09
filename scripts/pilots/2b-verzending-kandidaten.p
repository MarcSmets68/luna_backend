DEFINE BUFFER bVerz FOR verzending.
DEFINE BUFFER bWacht FOR verzending.
DEFINE BUFFER bOrder FOR order.
DEFINE BUFFER bLijn FOR ordlijn.
DEFINE BUFFER bBron FOR artikel.
DEFINE BUFFER bDoel FOR artikel.
DEFINE VARIABLE iMax AS INTEGER NO-UNDO INITIAL 5000.
DEFINE VARIABLE iScanned AS INTEGER NO-UNDO.
DEFINE VARIABLE iHits AS INTEGER NO-UNDO.
DEFINE VARIABLE iKey AS INTEGER NO-UNDO.
DEFINE VARIABLE iLink AS INTEGER NO-UNDO.
DEFINE VARIABLE iArt AS INTEGER NO-UNDO.
DEFINE VARIABLE iVariant AS INTEGER NO-UNDO.
DEFINE VARIABLE iStock AS INTEGER NO-UNDO.
DEFINE VARIABLE iSaldo AS INTEGER NO-UNDO.
DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.
DEFINE VARIABLE dWacht AS DECIMAL NO-UNDO.

FUNCTION DecText RETURNS CHARACTER (INPUT dValue AS DECIMAL):
    RETURN IF dValue EQ ? THEN "?" ELSE TRIM(STRING(dValue, "->>>>>>>>>>>>>>>>>9.9999999999")).
END FUNCTION.

IF SESSION:PARAMETER NE "" AND SESSION:PARAMETER NE ? THEN DO:
    iMax = INTEGER(SESSION:PARAMETER) NO-ERROR.
    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iMax EQ ? OR iMax LE 0 THEN DO:
        PUT UNFORMATTED "Gebruik -param met een positief maximum aantal rijen." SKIP.
        RETURN.
    END.
END.
SESSION:NUMERIC-FORMAT = "AMERICAN".
PUT UNFORMATTED "Verzendkandidaten (max 5; maximaal " iMax " rijen in verzending-x1-volgorde)" SKIP.

FOR EACH bVerz NO-LOCK USE-INDEX verzending-x1:
    IF iScanned GE iMax THEN LEAVE.
    iScanned = iScanned + 1.
    IF bVerz.artnr EQ "" OR bVerz.artnr EQ ? OR bVerz.datum EQ ? OR bVerz.levnr EQ ? OR bVerz.levnr LE 0
        OR bVerz.lijnnr EQ ? OR bVerz.lijnnr LE 0 OR bVerz.ordnr EQ ? OR bVerz.ordnr LE 0
        OR bVerz.olijnnr EQ ? OR bVerz.olijnnr LE 0 THEN DO:
        iKey = iKey + 1.
        NEXT.
    END.
    FIND FIRST bOrder NO-LOCK WHERE bOrder.ordnr EQ bVerz.ordnr USE-INDEX order-x1 NO-ERROR.
    FIND FIRST bLijn NO-LOCK WHERE bLijn.ordnr EQ bVerz.ordnr AND bLijn.lijnnr EQ bVerz.olijnnr
        USE-INDEX ordlijn-x1 NO-ERROR.
    IF NOT AVAILABLE bOrder OR NOT AVAILABLE bLijn OR bOrder.levnr NE bVerz.levnr
        OR bLijn.artnr EQ "" OR bLijn.artnr EQ ? OR bLijn.te-leveren EQ ? THEN DO:
        iLink = iLink + 1.
        NEXT.
    END.
    FIND FIRST bBron NO-LOCK WHERE bBron.artnr EQ bVerz.artnr NO-ERROR.
    FIND FIRST bDoel NO-LOCK WHERE bDoel.artnr EQ bLijn.artnr NO-ERROR.
    IF NOT AVAILABLE bBron OR NOT AVAILABLE bDoel THEN DO:
        iArt = iArt + 1.
        NEXT.
    END.
    IF bBron.stock NE TRUE OR bDoel.stock NE TRUE OR bBron.soort NE FALSE OR bDoel.soort NE FALSE
        OR (bBron.led-alu NE "" AND bBron.led-alu NE ?) OR (bDoel.led-alu NE "" AND bDoel.led-alu NE ?)
        OR (bLijn.led-alu NE "" AND bLijn.led-alu NE ?) THEN DO:
        iVariant = iVariant + 1.
        NEXT.
    END.
    dAantal = bVerz.aantal.
    IF dAantal EQ ? OR dAantal LE 0 OR bBron.x-aantal EQ ? OR bBron.x-aantal LT dAantal
        OR bDoel.x-gereserveerd EQ ? THEN DO:
        iStock = iStock + 1.
        NEXT.
    END.
    dWacht = 0.
    FOR EACH bWacht NO-LOCK WHERE bWacht.ordnr EQ bVerz.ordnr AND bWacht.olijnnr EQ bVerz.olijnnr:
        dWacht = dWacht + bWacht.aantal.
    END.
    IF dWacht EQ ? THEN DO:
        iSaldo = iSaldo + 1.
        NEXT.
    END.
    PUT UNFORMATTED "levnr=" bVerz.levnr " artnr=[" bVerz.artnr "] datum=" ISO-DATE(bVerz.datum)
        " lijnnr=" bVerz.lijnnr " aantal=" DecText(dAantal)
        " ordnr=" bVerz.ordnr " olijnnr=" bVerz.olijnnr " doel=[" bLijn.artnr "]"
        " bonnr=" bVerz.bonnr " blijnnr=" bVerz.blijnnr SKIP
        "  bron.x-aantal=" DecText(bBron.x-aantal) " -> " DecText(bBron.x-aantal - dAantal)
        " doel.x-gereserveerd=" DecText(bDoel.x-gereserveerd) " -> " DecText(bDoel.x-gereserveerd + dAantal)
        " order.stempel=" bOrder.stempel " ordlijn.stempel=" bLijn.stempel
        " ordlijn.te-leveren=" DecText(bLijn.te-leveren) " (ongewijzigd)"
        " wachtOpVerzending=" DecText(dWacht) " -> " DecText(dWacht - dAantal) SKIP.
    iHits = iHits + 1.
    IF iHits EQ 5 THEN LEAVE.
END.
IF iHits EQ 0 THEN PUT UNFORMATTED "Geen kandidaten in dit bereik." SKIP.
PUT UNFORMATTED "Gescand=" iScanned " kandidaten=" iHits " ongeldigeSleutel=" iKey
    " orderOfRegelOnverifieerbaar=" iLink " artikelOntbreekt=" iArt
    " geenGewoneStockvariant=" iVariant " aantalOfVoorraadOnvoldoende=" iStock " onbekendWachtsaldo=" iSaldo SKIP.
