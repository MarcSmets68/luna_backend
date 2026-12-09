DEFINE BUFFER bOrder FOR order.
DEFINE BUFFER bLijn FOR ordlijn.
DEFINE BUFFER bArt FOR artikel.
DEFINE BUFFER bLever FOR lever.
DEFINE BUFFER bAdres FOR lever-adr.
DEFINE BUFFER bVerz FOR verzending.
DEFINE BUFFER bMunt FOR munt.

DEFINE VARIABLE iMax AS INTEGER NO-UNDO INITIAL 2000.
DEFINE VARIABLE iOrders AS INTEGER NO-UNDO.
DEFINE VARIABLE iLines AS INTEGER NO-UNDO.
DEFINE VARIABLE iHits AS INTEGER NO-UNDO.
DEFINE VARIABLE iHeader AS INTEGER NO-UNDO.
DEFINE VARIABLE iSupplier AS INTEGER NO-UNDO.
DEFINE VARIABLE iAddress AS INTEGER NO-UNDO.
DEFINE VARIABLE iLine AS INTEGER NO-UNDO.
DEFINE VARIABLE iBon AS INTEGER NO-UNDO.
DEFINE VARIABLE iStock AS INTEGER NO-UNDO.
DEFINE VARIABLE iLed AS INTEGER NO-UNDO.
DEFINE VARIABLE iBom AS INTEGER NO-UNDO.
DEFINE VARIABLE iVerz AS INTEGER NO-UNDO.
DEFINE VARIABLE iValue AS INTEGER NO-UNDO.
DEFINE VARIABLE dEuro AS DECIMAL NO-UNDO.
DEFINE VARIABLE lSluiten AS LOGICAL NO-UNDO.

IF SESSION:PARAMETER NE "" AND SESSION:PARAMETER NE ? THEN DO:
    lSluiten = NUM-ENTRIES(SESSION:PARAMETER) EQ 2 AND ENTRY(1, SESSION:PARAMETER) EQ "sluiten".
    iMax = INTEGER(ENTRY(IF lSluiten THEN 2 ELSE 1, SESSION:PARAMETER)) NO-ERROR.
    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iMax EQ ? OR iMax LE 0 THEN DO:
        PUT UNFORMATTED "Gebruik -param met een positief aantal bestellingen." SKIP.
        RETURN.
    END.
END.

SESSION:NUMERIC-FORMAT = "AMERICAN".
PUT UNFORMATTED "Gewone ontvangst: maximaal 5 kandidaten uit de " iMax
    " recentste bestellingen; " (IF lSluiten THEN "regels met precies 1 open om te sluiten." ELSE "1 stuk met restsaldo.") SKIP.

OrderScan:
FOR EACH bOrder NO-LOCK WHERE bOrder.ordnr GE 1 USE-INDEX order-x1 BY bOrder.ordnr DESCENDING:
    IF iOrders GE iMax THEN LEAVE.
    iOrders = iOrders + 1.
    IF bOrder.ordnr GT 9999999 OR bOrder.levnr EQ ? OR bOrder.levnr LE 0 OR bOrder.geparkeerd NE FALSE
        OR bOrder.stempel EQ ? OR bOrder.stempel EQ "?"
        OR LOOKUP(bOrder.stempel, "O,D") GT 0 THEN DO:
        iHeader = iHeader + 1.
        NEXT.
    END.

    FIND FIRST bLever NO-LOCK WHERE bLever.levnr EQ bOrder.levnr NO-ERROR.
    IF NOT AVAILABLE bLever THEN DO:
        iSupplier = iSupplier + 1.
        NEXT.
    END.

    IF bOrder.levadres-lijnnr NE 0 THEN DO:
        FIND FIRST bAdres NO-LOCK WHERE bAdres.levnr EQ bOrder.levnr
            AND bAdres.lijnnr EQ bOrder.levadres-lijnnr NO-ERROR.
        IF bOrder.levadres-lijnnr EQ ? OR NOT AVAILABLE bAdres OR bAdres.extern NE FALSE THEN DO:
            iAddress = iAddress + 1.
            NEXT.
        END.
    END.

    FIND FIRST bMunt NO-LOCK WHERE bMunt.kode EQ bOrder.munt NO-ERROR.
    FOR EACH bLijn NO-LOCK WHERE bLijn.ordnr EQ bOrder.ordnr USE-INDEX ordlijn-x1:
        iLines = iLines + 1.
        IF bLijn.lijnnr EQ ? OR bLijn.lijnnr LE 0 OR bLijn.stempel EQ "D" OR bLijn.stempel EQ ?
            OR bLijn.stempel EQ "?" OR bLijn.artnr EQ "" OR bLijn.artnr EQ ? OR bLijn.artnr EQ "?"
            OR bLijn.aantal EQ 0 OR bLijn.aantal EQ ? OR bLijn.te-leveren EQ ?
            OR (IF lSluiten THEN bLijn.te-leveren NE 1 ELSE bLijn.te-leveren LE 1) THEN DO:
            iLine = iLine + 1.
            NEXT.
        END.
        IF bLijn.bonnr NE 0 THEN DO:
            iBon = iBon + 1.
            NEXT.
        END.

        FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bLijn.artnr NO-ERROR.
        IF NOT AVAILABLE bArt OR bArt.stock NE TRUE THEN DO:
            iStock = iStock + 1.
            NEXT.
        END.
        IF (bLijn.led-alu NE "" AND bLijn.led-alu NE ?) OR
            (bArt.led-alu NE "" AND bArt.led-alu NE ?) THEN DO:
            iLed = iLed + 1.
            NEXT.
        END.
        IF bArt.soort NE FALSE THEN DO:
            iBom = iBom + 1.
            NEXT.
        END.
        IF CAN-FIND(FIRST bVerz WHERE bVerz.ordnr EQ bLijn.ordnr
            AND bVerz.olijnnr EQ bLijn.lijnnr NO-LOCK) THEN DO:
            iVerz = iVerz + 1.
            NEXT.
        END.

        IF AVAILABLE bMunt AND (bMunt.koers EQ ? OR bMunt.afrond EQ ?) THEN DO:
            iValue = iValue + 1.
            NEXT.
        END.
        dEuro = bLijn.vprijs * (1 - bLijn.korting / 100).
        IF AVAILABLE bMunt THEN dEuro = ROUND(dEuro * bMunt.koers, bMunt.afrond).
        IF dEuro EQ ? OR bLever.besteld EQ ? OR bLever.omzhuibj EQ ?
            OR bArt.aantal EQ ? OR bArt.besteld-lv EQ ? OR bArt.x-aantal EQ ?
            OR bArt.gereserveerd EQ ? OR bArt.winkel EQ ? THEN DO:
            iValue = iValue + 1.
            NEXT.
        END.

        PUT UNFORMATTED "ordnr=" bLijn.ordnr " lijnnr=" bLijn.lijnnr " artnr=" bLijn.artnr
            " open=" TRIM(STRING(bLijn.te-leveren, "->>>>>>>>>>>>>>>>>9.9999999999"))
            " levnr=" bOrder.levnr " leverancier=" bLever.naam
            " artikel.aantal=" bArt.aantal " artikel.besteld-lv=" bArt.besteld-lv
            " bonnr=0 reserveert=0 proefAantal=1" SKIP.
        iHits = iHits + 1.
        IF iHits EQ 5 THEN LEAVE OrderScan.
    END.
END.

IF iHits EQ 0 THEN PUT UNFORMATTED "Geen kandidaten in dit bereik." SKIP.
PUT UNFORMATTED "GescandeBestellingen=" iOrders " getoetsteRegels=" iLines " kandidaten=" iHits SKIP
    "OvergeslagenBestellingen (eerste reden): statusOfKoppeling=" iHeader
    " leverancierOntbreekt=" iSupplier " externOfOnbekendAdres=" iAddress SKIP
    "OvergeslagenRegels (eerste reden): lijnOfSaldo=" iLine " bonKoppeling=" iBon
    " geenStockartikel=" iStock " ledAlu=" iLed " samengesteldOfOnbekend=" iBom
    " verzending=" iVerz " onbekendeBoekingsWaarde=" iValue SKIP.
