DEFINE BUFFER bPak FOR pakbon.
DEFINE BUFFER bLijn FOR paklijn.
DEFINE BUFFER bBon FOR bon.
DEFINE BUFFER bBonLijn FOR bonlijn.
DEFINE BUFFER bArt FOR artikel.
DEFINE BUFFER bFac FOR factuur.
DEFINE BUFFER bFacLijn FOR faclijn.
DEFINE BUFFER bBetaal FOR betaal.
DEFINE BUFFER bBel FOR bellijst.
DEFINE BUFFER bSys FOR syspara.
DEFINE BUFFER bKlant FOR klant.

DEFINE VARIABLE iPaknr AS INTEGER NO-UNDO.
DEFINE VARIABLE iCount AS INTEGER NO-UNDO.
DEFINE VARIABLE lEen AS LOGICAL NO-UNDO.
DEFINE VARIABLE lTwee AS LOGICAL NO-UNDO.

iPaknr = INTEGER(SESSION:PARAMETER) NO-ERROR.
IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iPaknr EQ ? OR iPaknr LE 0 THEN RETURN.
SESSION:NUMERIC-FORMAT = "AMERICAN".
FIND bPak WHERE bPak.paknr EQ iPaknr NO-LOCK NO-ERROR.
IF NOT AVAILABLE bPak THEN RETURN.
FIND FIRST bSys NO-LOCK NO-ERROR.
FIND bKlant WHERE bKlant.klnr EQ bPak.klnr NO-LOCK NO-ERROR.
IF NOT AVAILABLE bSys OR NOT AVAILABLE bKlant THEN RETURN.

PUT UNFORMATTED "paknr=" bPak.paknr SKIP "klnr=" bPak.klnr SKIP
    "pak.status=" bPak.stempel SKIP "pak.facnr=" bPak.facnr SKIP
    "klant.omzet=" bKlant.omzhuibj SKIP "klant.saldo=" bKlant.saldo SKIP.
FOR EACH bLijn NO-LOCK WHERE bLijn.paknr EQ iPaknr BY bLijn.lijnnr:
    IF bLijn.kolomtitel OR bLijn.infolijn OR bLijn.subtotaal OR bLijn.groepnr NE 0 THEN RETURN.
    IF bPak.facnr EQ 0 AND bLijn.stempel EQ "D" THEN RETURN.
    FIND bBon WHERE bBon.bonnr EQ bLijn.bonnr NO-LOCK NO-ERROR.
    FIND bBonLijn WHERE bBonLijn.bonnr EQ bLijn.bonnr AND bBonLijn.lijnnr EQ bLijn.blijnnr NO-LOCK NO-ERROR.
    FIND bArt WHERE bArt.artnr EQ bLijn.artnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bBon OR NOT AVAILABLE bBonLijn OR NOT AVAILABLE bArt OR bBon.klnr NE bPak.klnr THEN RETURN.
    IF bBon.commissie NE 0 OR bBon.planr NE 0 OR bLijn.swLed OR bLijn.swSikta THEN RETURN.
    ASSIGN iCount = iCount + 1 lEen = lEen OR bLijn.te-leveren EQ 1
        lTwee = lTwee OR bLijn.te-leveren EQ 2.
    PUT UNFORMATTED "lijn." iCount "=" bLijn.lijnnr SKIP "rest." iCount "=" bLijn.te-leveren SKIP
        "order." iCount "=" bBon.bonnr SKIP "order.facnr." iCount "=" bBon.facnr SKIP
        "order.status." iCount "=" bBon.stempel SKIP "order.open." iCount "=" bBonLijn.te-leveren SKIP
        "order.reserv." iCount "=" bBonLijn.gereserv SKIP "artikel.stock." iCount "=" bArt.aantal SKIP
        "artikel.winkel." iCount "=" bArt.winkel SKIP "artikel.reserv." iCount "=" bArt.gereserveerd SKIP.
END.
IF iCount NE 2 THEN RETURN.
IF bPak.facnr EQ 0 THEN DO:
    IF lEen AND lTwee AND bPak.validatie AND LOOKUP(bPak.stempel, "V,B") GT 0
        AND (NOT bSys.swAfhaallijst OR LOOKUP(bSys.klant, "Lichthuis,Reigel") GT 0 OR bPak.afgehaald)
        AND NOT bPak.swProforma AND bPak.voorschot EQ 0 AND bPak.munt EQ "EUR"
        AND bPak.plaatsing-wijze NE "Te plaatsen" AND bPak.projectnr EQ 0
        AND NOT CAN-FIND(FIRST bFacLijn WHERE bFacLijn.paknr EQ iPaknr)
        AND NOT CAN-FIND(FIRST voorschot WHERE voorschot.klnr EQ bPak.klnr AND voorschot.paknr EQ iPaknr)
        AND NOT CAN-FIND(FIRST proflijn WHERE proflijn.paknr EQ iPaknr) THEN
        PUT UNFORMATTED "gate=F01" SKIP.
END.
ELSE DO:
    FIND bFac WHERE bFac.facnr EQ bPak.facnr NO-LOCK NO-ERROR.
    FIND bBetaal WHERE bBetaal.facnr EQ bPak.facnr NO-LOCK NO-ERROR.
    FIND bBel WHERE NOT bBel.swProforma AND bBel.facnr EQ bPak.facnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bFac OR NOT AVAILABLE bBetaal OR NOT AVAILABLE bBel THEN RETURN.
    PUT UNFORMATTED "fac.status=" bFac.stempel SKIP "fac.bedrag=" bFac.b-bedrag SKIP
        "betaal.saldo=" bBetaal.saldo SKIP "bel.klant=" bBel.klnr SKIP.
    iCount = 0.
    FOR EACH bFacLijn NO-LOCK WHERE bFacLijn.facnr EQ bFac.facnr BY bFacLijn.plijnnr:
        IF bFacLijn.paknr NE iPaknr OR bFacLijn.type NE "P" THEN RETURN.
        iCount = iCount + 1.
        PUT UNFORMATTED "fac.lijn." iCount "=" bFacLijn.plijnnr SKIP
            "fac.aantal." iCount "=" bFacLijn.aantal SKIP.
    END.
    IF iCount EQ 2 THEN PUT UNFORMATTED "gate=AFTER" SKIP.
END.
