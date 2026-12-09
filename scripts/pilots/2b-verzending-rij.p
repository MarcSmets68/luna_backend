DEFINE BUFFER bVerz FOR verzending.
DEFINE BUFFER bOrder FOR order.
DEFINE BUFFER bLijn FOR ordlijn.
DEFINE BUFFER bArt FOR artikel.
DEFINE BUFFER bSys FOR syspara.
DEFINE VARIABLE iRole AS INTEGER NO-UNDO.
DEFINE VARIABLE iReject AS INTEGER NO-UNDO.
DEFINE VARIABLE cRole AS CHARACTER NO-UNDO.
DEFINE VARIABLE cArt AS CHARACTER NO-UNDO.
DEFINE VARIABLE cAlu AS CHARACTER NO-UNDO.
DEFINE VARIABLE dBron AS DECIMAL NO-UNDO.
DEFINE VARIABLE dDoel AS DECIMAL NO-UNDO.
DEFINE VARIABLE lBron AS LOGICAL NO-UNDO.
DEFINE VARIABLE lDoel AS LOGICAL NO-UNDO.

FUNCTION DecText RETURNS CHARACTER (INPUT dValue AS DECIMAL):
    RETURN IF dValue EQ ? THEN "?" ELSE TRIM(STRING(dValue, "->>>>>>>>>>>>>>>>>9.9999999999")).
END FUNCTION.

FUNCTION BoolText RETURNS CHARACTER (INPUT lValue AS LOGICAL):
    RETURN IF lValue EQ ? THEN "?" ELSE STRING(lValue, "true/false").
END FUNCTION.

SESSION:NUMERIC-FORMAT = "AMERICAN".
FIND FIRST bVerz NO-LOCK USE-INDEX verzending-x1 NO-ERROR.
IF NOT AVAILABLE bVerz THEN DO:
    PUT UNFORMATTED "Geen verzendingrij." SKIP.
    RETURN.
END.
IF CAN-FIND(FIRST verzending WHERE ROWID(verzending) NE ROWID(bVerz) NO-LOCK) THEN DO:
    PUT UNFORMATTED "Meer dan een verzendingrij; geen rij geselecteerd." SKIP.
    RETURN.
END.

PUT UNFORMATTED "verzending: levnr=" bVerz.levnr " artnr=[" bVerz.artnr "] datum=" ISO-DATE(bVerz.datum)
    " lijnnr=" bVerz.lijnnr " aantal=" DecText(bVerz.aantal)
    " ordnr=" bVerz.ordnr " olijnnr=" bVerz.olijnnr " bonnr=" bVerz.bonnr " blijnnr=" bVerz.blijnnr
    " swExtern=" BoolText(bVerz.swExtern) " swSelect=" BoolText(bVerz.swSelect) SKIP.
FIND FIRST bSys NO-LOCK NO-ERROR.
IF AVAILABLE bSys THEN PUT UNFORMATTED "sys.swExterneStock=" BoolText(bSys.swExterneStock) SKIP.
ELSE PUT UNFORMATTED "sys.swExterneStock=? (syspara ontbreekt)" SKIP.

FIND FIRST bOrder NO-LOCK WHERE bOrder.ordnr EQ bVerz.ordnr USE-INDEX order-x1 NO-ERROR.
FIND FIRST bLijn NO-LOCK WHERE bLijn.ordnr EQ bVerz.ordnr AND bLijn.lijnnr EQ bVerz.olijnnr
    USE-INDEX ordlijn-x1 NO-ERROR.
IF AVAILABLE bOrder THEN
    PUT UNFORMATTED "order: ordnr=" bOrder.ordnr " stempel=[" bOrder.stempel "] levnr=" bOrder.levnr
        " geparkeerd=" BoolText(bOrder.geparkeerd) " levadres-lijnnr=" bOrder.levadres-lijnnr SKIP.
ELSE PUT UNFORMATTED "order ontbreekt" SKIP.
IF AVAILABLE bLijn THEN
    PUT UNFORMATTED "ordlijn: ordnr=" bLijn.ordnr " lijnnr=" bLijn.lijnnr
        " artnr=[" bLijn.artnr "] stempel=[" bLijn.stempel "]"
        " te-leveren=" DecText(bLijn.te-leveren) " aantal=" DecText(bLijn.aantal)
        " bonnr=" bLijn.bonnr " blijnnr=" bLijn.blijnnr " led-alu=[" bLijn.led-alu "]" SKIP.
ELSE PUT UNFORMATTED "ordlijn ontbreekt" SKIP.

DO iRole = 1 TO 2:
    IF iRole EQ 1 THEN ASSIGN cRole = "bron" cArt = bVerz.artnr.
    ELSE DO:
        IF NOT AVAILABLE bLijn THEN NEXT.
        ASSIGN cRole = "doel" cArt = bLijn.artnr.
    END.
    FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ cArt NO-ERROR.
    IF NOT AVAILABLE bArt THEN DO:
        PUT UNFORMATTED cRole " artikel ontbreekt: [" cArt "]" SKIP.
        NEXT.
    END.
    IF iRole EQ 1 THEN ASSIGN lBron = TRUE dBron = bArt.x-aantal.
    ELSE ASSIGN lDoel = TRUE dDoel = bArt.x-gereserveerd.

    PUT UNFORMATTED cRole ": artnr=[" bArt.artnr "] stock=" BoolText(bArt.stock)
        " soort=" BoolText(bArt.soort) " led-alu=[" bArt.led-alu "]"
        " swExProductie=" BoolText(bArt.swExProductie)
        " x-aantal=" DecText(bArt.x-aantal) " x-gereserveerd=" DecText(bArt.x-gereserveerd)
        " aantal=" DecText(bArt.aantal) " gereserveerd=" DecText(bArt.gereserveerd)
        " magazijn=[" bArt.magazijn "]" SKIP.
    IF iRole EQ 2 THEN DO:
        cAlu = IF bLijn.led-alu NE "" AND bLijn.led-alu NE ? THEN bLijn.led-alu ELSE bArt.led-alu.
        PUT UNFORMATTED "ordlijn/doel effectieve led-alu (ontvangst)=[" cAlu "]" SKIP.
    END.
    IF bArt.stock NE TRUE THEN DO:
        iReject = iReject + 1.
        PUT UNFORMATTED "geenGewoneStockvariant: " cRole ".stock is niet true" SKIP.
    END.
    IF bArt.soort NE FALSE THEN DO:
        iReject = iReject + 1.
        PUT UNFORMATTED "geenGewoneStockvariant: " cRole ".soort is niet false" SKIP.
    END.
    IF bArt.led-alu NE "" AND bArt.led-alu NE ? THEN DO:
        iReject = iReject + 1.
        PUT UNFORMATTED "geenGewoneStockvariant: " cRole ".led-alu is ingevuld" SKIP.
    END.
END.
IF AVAILABLE bLijn AND bLijn.led-alu NE "" AND bLijn.led-alu NE ? THEN DO:
    iReject = iReject + 1.
    PUT UNFORMATTED "geenGewoneStockvariant: ordlijn.led-alu is ingevuld" SKIP.
END.
PUT UNFORMATTED "variantRedenen=" iReject SKIP.
IF AVAILABLE bOrder AND bOrder.levnr NE bVerz.levnr THEN
    PUT UNFORMATTED "Finder: leverancier op bestelling wijkt af; de BE vergelijkt de aanvraag met verzending.levnr." SKIP.
PUT UNFORMATTED "BE: stock, soort, led-alu, swExtern en sys.swExterneStock bepalen geen verzendvariant." SKIP.

IF bVerz.artnr EQ "" OR bVerz.artnr EQ ? OR bVerz.datum EQ ? OR bVerz.lijnnr EQ ? OR bVerz.lijnnr LE 0
    OR bVerz.levnr EQ ? OR bVerz.levnr LE 0 THEN
    PUT UNFORMATTED "BE: HTTP 400, ongeldige sleutel." SKIP.
ELSE IF NOT AVAILABLE bOrder OR NOT AVAILABLE bLijn OR NOT lBron OR NOT lDoel THEN
    PUT UNFORMATTED "BE: HTTP 409, bestelling, bestelregel of artikel ontbreekt." SKIP.
ELSE IF bVerz.aantal EQ ? OR bVerz.aantal LE 0 OR dBron EQ ? OR dBron LT bVerz.aantal THEN
    PUT UNFORMATTED "BE: HTTP 409, ongeldig aantal of onvoldoende externe bronvoorraad." SKIP.
ELSE DO:
    PUT UNFORMATTED "BE bij writesEnabled en ongewijzigde, niet-vergrendelde records: HTTP 200, aantal="
        DecText(bVerz.aantal) " printVerzending=true" SKIP
        "  Route: " (IF bVerz.artnr EQ bLijn.artnr THEN "een artikel (bron = doel)"
            ELSE "twee artikelen (bron en doel)") SKIP
        "  bron.x-aantal: " DecText(dBron) " -> " DecText(dBron - bVerz.aantal) SKIP
        "  doel.x-gereserveerd: " DecText(dDoel) " -> " DecText(dDoel + bVerz.aantal) SKIP
        "  Rij verdwijnt; wachtend verzendsaldo daalt met " DecText(bVerz.aantal) "." SKIP
        "  Geen artlog of wijziging van gewone voorraad, order, regel of te-leveren. Identieke herhaling: HTTP 409." SKIP.
    IF dDoel EQ ? THEN
        PUT UNFORMATTED "  Waarschuwing: doel.x-gereserveerd is onbekend; de BE controleert dit niet apart." SKIP.
END.
