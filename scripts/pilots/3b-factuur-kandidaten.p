/* Read-only F01 preview for LunaNew TEST. The caller supplies the connection.
   Eligibility mirrors the gate=F01 path in 3b-factuur-snapshot.p. */

DEFINE BUFFER bPak FOR pakbon.
DEFINE BUFFER bLijn FOR paklijn.
DEFINE BUFFER bBon FOR bon.
DEFINE BUFFER bBonLijn FOR bonlijn.
DEFINE BUFFER bArt FOR artikel.
DEFINE BUFFER bSys FOR syspara.

DEFINE TEMP-TABLE ttKandidaat NO-UNDO
    FIELD paknr AS INTEGER
    FIELD klnr AS INTEGER
    FIELD bedrag AS DECIMAL
    FIELD bedragOnbekend AS LOGICAL
    FIELD regels AS CHARACTER.

DEFINE VARIABLE iScanned AS INTEGER NO-UNDO.
DEFINE VARIABLE iShown AS INTEGER NO-UNDO.
DEFINE VARIABLE iCount AS INTEGER NO-UNDO.
DEFINE VARIABLE lEen AS LOGICAL NO-UNDO.
DEFINE VARIABLE lTwee AS LOGICAL NO-UNDO.
DEFINE VARIABLE dBedrag AS DECIMAL NO-UNDO.
DEFINE VARIABLE cRegels AS CHARACTER NO-UNDO.

SESSION:NUMERIC-FORMAT = "AMERICAN".
FIND FIRST bSys NO-LOCK NO-ERROR.
IF NOT AVAILABLE bSys THEN DO:
    PUT UNFORMATTED "Geen kandidaten: syspara ontbreekt." SKIP.
    RETURN.
END.

PUT UNFORMATTED "F01-kandidaten (max. 5 uit de 250 recentste mogelijke pakbonkoppen)" SKIP.
PakScan:
FOR EACH bPak NO-LOCK WHERE bPak.paknr GT 0 AND bPak.facnr EQ 0 AND bPak.validatie
    AND LOOKUP(bPak.stempel, "V,B") GT 0 AND NOT bPak.swProforma AND bPak.voorschot EQ 0
    AND bPak.munt EQ "EUR" AND bPak.plaatsing-wijze NE "Te plaatsen" AND bPak.projectnr EQ 0
    USE-INDEX pakbon-x1 BY bPak.paknr DESCENDING:
    iScanned = iScanned + 1.
    IF iScanned GT 250 THEN LEAVE.
    IF (NOT bSys.swAfhaallijst OR LOOKUP(bSys.klant, "Lichthuis,Reigel") GT 0 OR bPak.afgehaald) NE TRUE
        OR NOT CAN-FIND(FIRST klant WHERE klant.klnr EQ bPak.klnr NO-LOCK) THEN NEXT.

    ASSIGN iCount = 0 lEen = FALSE lTwee = FALSE dBedrag = 0 cRegels = "".
    FOR EACH bLijn NO-LOCK WHERE bLijn.paknr EQ bPak.paknr BY bLijn.lijnnr:
        IF bLijn.kolomtitel OR bLijn.infolijn OR bLijn.subtotaal OR bLijn.groepnr NE 0
            OR bLijn.stempel EQ "D" THEN NEXT PakScan.
        FIND bBon WHERE bBon.bonnr EQ bLijn.bonnr NO-LOCK NO-ERROR.
        FIND bBonLijn WHERE bBonLijn.bonnr EQ bLijn.bonnr AND bBonLijn.lijnnr EQ bLijn.blijnnr NO-LOCK NO-ERROR.
        FIND bArt WHERE bArt.artnr EQ bLijn.artnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bBon OR NOT AVAILABLE bBonLijn OR NOT AVAILABLE bArt OR bBon.klnr NE bPak.klnr THEN NEXT PakScan.
        IF bBon.commissie NE 0 OR bBon.planr NE 0 OR bLijn.swLed OR bLijn.swSikta THEN NEXT PakScan.
        ASSIGN iCount = iCount + 1 lEen = lEen OR bLijn.te-leveren EQ 1
            lTwee = lTwee OR bLijn.te-leveren EQ 2.
        IF iCount GT 2 THEN NEXT PakScan.
        ASSIGN dBedrag = dBedrag + bLijn.te-leveren * bLijn.vprijs * (1 - bLijn.korting / 100)
            cRegels = cRegels + SUBSTITUTE("  lijnnr=&1 bonnr=&2 blijnnr=&3 artnr=&4 restant=&5",
                bLijn.lijnnr, bLijn.bonnr, bLijn.blijnnr, bLijn.artnr, bLijn.te-leveren) + CHR(10).
    END.
    IF iCount NE 2 OR lEen NE TRUE OR lTwee NE TRUE THEN NEXT.
    IF CAN-FIND(FIRST faclijn WHERE faclijn.paknr EQ bPak.paknr NO-LOCK)
        OR CAN-FIND(FIRST voorschot WHERE voorschot.klnr EQ bPak.klnr AND voorschot.paknr EQ bPak.paknr NO-LOCK)
        OR CAN-FIND(FIRST proflijn WHERE proflijn.paknr EQ bPak.paknr NO-LOCK) THEN NEXT.

    CREATE ttKandidaat.
    ASSIGN ttKandidaat.paknr = bPak.paknr ttKandidaat.klnr = bPak.klnr
        ttKandidaat.bedrag = dBedrag ttKandidaat.bedragOnbekend = dBedrag EQ ?
        ttKandidaat.regels = cRegels.
END.

FOR EACH ttKandidaat BY ttKandidaat.bedragOnbekend BY ttKandidaat.bedrag BY ttKandidaat.paknr DESCENDING:
    PUT UNFORMATTED "paknr=" ttKandidaat.paknr " klnr=" ttKandidaat.klnr
        " geschatNettoEUR=" ttKandidaat.bedrag SKIP ttKandidaat.regels.
    iShown = iShown + 1.
    IF iShown EQ 5 THEN LEAVE.
END.
IF iShown EQ 0 THEN PUT UNFORMATTED "Geen kandidaten in dit bereik." SKIP.
