DEFINE BUFFER bOrder FOR order.
DEFINE BUFFER bLijn FOR ordlijn.
DEFINE BUFFER bArt FOR artikel.
DEFINE BUFFER bVerz FOR verzending.
DEFINE VARIABLE iMax AS INTEGER NO-UNDO INITIAL 2000.
DEFINE VARIABLE iMaxLines AS INTEGER NO-UNDO INITIAL 50000.
DEFINE VARIABLE iOrders AS INTEGER NO-UNDO.
DEFINE VARIABLE iLines AS INTEGER NO-UNDO.
DEFINE VARIABLE iHits AS INTEGER NO-UNDO.
DEFINE VARIABLE iOrderSkip AS INTEGER NO-UNDO.
DEFINE VARIABLE iLineSkip AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonSkip AS INTEGER NO-UNDO.
DEFINE VARIABLE iMissingArt AS INTEGER NO-UNDO.
DEFINE VARIABLE iNonStock AS INTEGER NO-UNDO.
DEFINE VARIABLE iBomSkip AS INTEGER NO-UNDO.
DEFINE VARIABLE iLedSkip AS INTEGER NO-UNDO.
DEFINE VARIABLE iStockSkip AS INTEGER NO-UNDO.
DEFINE VARIABLE iWaitingSkip AS INTEGER NO-UNDO.

FUNCTION DecText RETURNS CHARACTER (INPUT dValue AS DECIMAL):
    RETURN IF dValue EQ ? THEN "?" ELSE TRIM(STRING(dValue, "->>>>>>>>>>>>>>>>>9.9999999999")).
END FUNCTION.

IF SESSION:PARAMETER NE "" AND SESSION:PARAMETER NE ? THEN DO:
    iMax = INTEGER(SESSION:PARAMETER) NO-ERROR.
    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iMax EQ ? OR iMax LE 0 THEN DO:
        PUT UNFORMATTED "Gebruik -param met een positief maximum aantal bestellingen." SKIP.
        RETURN.
    END.
END.
SESSION:NUMERIC-FORMAT = "AMERICAN".
PUT UNFORMATTED "Bronkandidaten voor 1 stuk (max 5; maximaal " iMax " bestellingen en "
    iMaxLines " regels)" SKIP.
PUT UNFORMATTED "Voorraadscreening; geen bewijs dat V12 op deze bestaande regel een verzending kan aanmaken." SKIP.

OrderScan:
FOR EACH bOrder NO-LOCK WHERE bOrder.ordnr GE 1 USE-INDEX order-x1 BY bOrder.ordnr DESCENDING:
    IF iOrders GE iMax THEN LEAVE.
    iOrders = iOrders + 1.
    IF bOrder.ordnr EQ ? OR bOrder.levnr EQ ? OR bOrder.levnr LE 0 OR bOrder.geparkeerd NE FALSE
        OR bOrder.stempel EQ ? OR bOrder.stempel EQ "?" OR LOOKUP(bOrder.stempel, "O,D") GT 0 THEN DO:
        iOrderSkip = iOrderSkip + 1.
        NEXT.
    END.
    FOR EACH bLijn NO-LOCK WHERE bLijn.ordnr EQ bOrder.ordnr USE-INDEX ordlijn-x1:
        IF iLines GE iMaxLines THEN LEAVE OrderScan.
        iLines = iLines + 1.
        IF bLijn.lijnnr EQ ? OR bLijn.lijnnr LE 0 OR bLijn.artnr EQ "" OR bLijn.artnr EQ ? OR bLijn.artnr EQ "?"
            OR bLijn.stempel EQ ? OR bLijn.stempel EQ "?" OR bLijn.stempel EQ "D"
            OR bLijn.te-leveren EQ ? OR bLijn.te-leveren LT 1 THEN DO:
            iLineSkip = iLineSkip + 1.
            NEXT.
        END.
        IF bLijn.bonnr NE 0 THEN DO:
            iBonSkip = iBonSkip + 1.
            NEXT.
        END.
        FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bLijn.artnr NO-ERROR.
        IF NOT AVAILABLE bArt THEN DO:
            iMissingArt = iMissingArt + 1.
            NEXT.
        END.
        IF bArt.stock NE TRUE THEN DO:
            iNonStock = iNonStock + 1.
            NEXT.
        END.
        IF bArt.soort NE FALSE THEN DO:
            iBomSkip = iBomSkip + 1.
            NEXT.
        END.
        IF (bLijn.led-alu NE "" AND bLijn.led-alu NE ?) OR (bArt.led-alu NE "" AND bArt.led-alu NE ?) THEN DO:
            iLedSkip = iLedSkip + 1.
            NEXT.
        END.
        IF bArt.x-aantal EQ ? OR bArt.x-aantal LT 1 OR bArt.x-gereserveerd EQ ? THEN DO:
            iStockSkip = iStockSkip + 1.
            NEXT.
        END.
        IF CAN-FIND(FIRST bVerz WHERE bVerz.ordnr EQ bLijn.ordnr AND bVerz.olijnnr EQ bLijn.lijnnr NO-LOCK) THEN DO:
            iWaitingSkip = iWaitingSkip + 1.
            NEXT.
        END.

        PUT UNFORMATTED "bron=[" bArt.artnr "] doel=[" bLijn.artnr "] ordnr=" bLijn.ordnr " lijnnr=" bLijn.lijnnr
            " levnr=" bOrder.levnr " x-aantal=" DecText(bArt.x-aantal)
            " x-gereserveerd=" DecText(bArt.x-gereserveerd) " te-leveren=" DecText(bLijn.te-leveren)
            " swExProductie=" STRING(bArt.swExProductie, "true/false") " voorgesteldAantal=1" SKIP.
        iHits = iHits + 1.
        IF iHits EQ 5 THEN LEAVE OrderScan.
    END.
END.
IF iHits EQ 0 THEN PUT UNFORMATTED "Geen bronkandidaten in dit bereik." SKIP.
PUT UNFORMATTED "GescandeBestellingen=" iOrders " getoetsteRegels=" iLines " kandidaten=" iHits SKIP
    "Overgeslagen (eerste reden): order=" iOrderSkip " regel=" iLineSkip " bonKoppeling=" iBonSkip
    " artikelOntbreekt=" iMissingArt " geenStock=" iNonStock " soort=" iBomSkip " ledAlu=" iLedSkip
    " externeVoorraad=" iStockSkip " verzendingBestaat=" iWaitingSkip SKIP.
