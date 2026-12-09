DEFINE BUFFER bPak FOR pakbon.
DEFINE BUFFER bPakLijn FOR paklijn.
DEFINE BUFFER bBon FOR bon.
DEFINE BUFFER bBonLijn FOR bonlijn.
DEFINE BUFFER bRest FOR bonlijn.
DEFINE BUFFER bTitel FOR bonlijn.
DEFINE BUFFER bArt FOR artikel.
DEFINE BUFFER bLog FOR artlog.
DEFINE BUFFER bKlant FOR klant.
DEFINE BUFFER bSys FOR syspara.
DEFINE BUFFER bMunt FOR munt.

DEFINE VARIABLE iPaknr AS INTEGER NO-UNDO.
DEFINE VARIABLE iBookable AS INTEGER NO-UNDO.
DEFINE VARIABLE iPakLijnnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonLijnnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iLast AS INTEGER NO-UNDO.
DEFINE VARIABLE iLogs AS INTEGER NO-UNDO.
DEFINE VARIABLE iClosures AS INTEGER NO-UNDO.
DEFINE VARIABLE iBegin AS INTEGER NO-UNDO.
DEFINE VARIABLE iEnd AS INTEGER NO-UNDO.
DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.
DEFINE VARIABLE dTotaal AS DECIMAL NO-UNDO.
DEFINE VARIABLE lSkip AS LOGICAL NO-UNDO.
DEFINE VARIABLE lOpen AS LOGICAL NO-UNDO.
DEFINE VARIABLE lComplete AS LOGICAL NO-UNDO INITIAL TRUE.
DEFINE VARIABLE iOpenText AS INTEGER NO-UNDO.
DEFINE VARIABLE lBijlage AS LOGICAL NO-UNDO.
DEFINE VARIABLE cArt AS CHARACTER NO-UNDO.
DEFINE VARIABLE cWerkbon AS CHARACTER NO-UNDO.
DEFINE VARIABLE cPrefix AS CHARACTER NO-UNDO.

FUNCTION DecText RETURNS CHARACTER (INPUT dValue AS DECIMAL):
    RETURN IF dValue EQ ? THEN "?" ELSE TRIM(STRING(dValue, "->>>>>>>>>>>>>>>>>9.9999999999")).
END FUNCTION.

FUNCTION BoolText RETURNS CHARACTER (INPUT lValue AS LOGICAL):
    RETURN IF lValue EQ ? THEN "?" ELSE STRING(lValue, "true/false").
END FUNCTION.

iPaknr = INTEGER(SESSION:PARAMETER) NO-ERROR.
IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iPaknr EQ ? OR iPaknr LE 0 THEN RETURN.
SESSION:NUMERIC-FORMAT = "AMERICAN".
FIND FIRST bPak NO-LOCK WHERE bPak.paknr EQ iPaknr NO-ERROR.
IF NOT AVAILABLE bPak THEN RETURN.
FIND FIRST bSys NO-LOCK NO-ERROR.
IF AVAILABLE bSys THEN ASSIGN lBijlage = bSys.swBijlage EQ TRUE cWerkbon = bSys.artnr-WBmontage.

PUT UNFORMATTED
    "today=" ISO-DATE(TODAY) SKIP
    "pak.nr=" bPak.paknr SKIP
    "pak.klnr=" bPak.klnr SKIP
    "pak.facnr=" bPak.facnr SKIP
    "pak.validatie=" BoolText(bPak.validatie) SKIP
    "pak.afgedrukt=" BoolText(bPak.afgedrukt) SKIP
    "pak.compleet=" BoolText(bPak.compleet) SKIP
    "pak.afgehaald=" BoolText(bPak.afgehaald) SKIP
    "gate.probeAbsent=" BoolText(NOT CAN-FIND(FIRST bPak WHERE bPak.paknr EQ 2147483647 NO-LOCK)) SKIP
    "sys.bijlage=" BoolText(lBijlage) SKIP.

FOR EACH bPakLijn NO-LOCK WHERE bPakLijn.paknr EQ iPaknr USE-INDEX paklijn-x1 BY bPakLijn.lijnnr:
    lSkip = bPakLijn.kolomtitel OR bPakLijn.infolijn OR bPakLijn.subtotaal OR bPakLijn.te-leveren EQ 0.
    PUT UNFORMATTED "paklijn." bPakLijn.lijnnr "=" bPakLijn.bonnr "|" bPakLijn.blijnnr "|"
        bPakLijn.artnr "|" DecText(bPakLijn.te-leveren) "|" BoolText(lSkip) SKIP.
    IF lSkip THEN NEXT.
    iBookable = iBookable + 1.
    ASSIGN iPakLijnnr = bPakLijn.lijnnr iBonnr = bPakLijn.bonnr iBonLijnnr = bPakLijn.blijnnr
        cArt = bPakLijn.artnr dAantal = bPakLijn.te-leveren.
END.
PUT UNFORMATTED "gate.bookable=" iBookable SKIP.
IF iBookable NE 1 OR iBonnr EQ ? OR iBonnr LE 0 OR iBonLijnnr EQ ? OR iBonLijnnr LE 0
    OR dAantal EQ ? OR cArt EQ ? OR cArt EQ "" THEN DO:
    PUT UNFORMATTED "gate.issue=Expected exactly one bookable article line with a valid order link." SKIP "SNAPSHOT_OK" SKIP.
    RETURN.
END.

FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ iBonnr NO-ERROR.
FIND FIRST bBonLijn NO-LOCK WHERE bBonLijn.bonnr EQ iBonnr AND bBonLijn.lijnnr EQ iBonLijnnr NO-ERROR.
FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ cArt NO-ERROR.
FIND FIRST bKlant NO-LOCK WHERE bKlant.klnr EQ bPak.klnr NO-ERROR.
IF NOT AVAILABLE bBon OR NOT AVAILABLE bBonLijn OR NOT AVAILABLE bArt OR NOT AVAILABLE bKlant THEN DO:
    PUT UNFORMATTED "gate.issue=Missing linked order, order line, article or customer." SKIP "SNAPSHOT_OK" SKIP.
    RETURN.
END.

dTotaal = MINIMUM(dAantal, bBonLijn.te-leveren) * bBonLijn.vprijs * (1 - bBonLijn.korting / 100).
FIND FIRST bMunt NO-LOCK WHERE bMunt.kode EQ bBon.munt NO-ERROR.
IF AVAILABLE bMunt THEN dTotaal = ROUND(dTotaal * bMunt.koers, bMunt.afrond).
PUT UNFORMATTED
    "line.paklijnnr=" iPakLijnnr SKIP
    "line.bonnr=" iBonnr SKIP
    "line.bonlijnnr=" iBonLijnnr SKIP
    "line.artnr=" cArt SKIP
    "line.aantal=" DecText(dAantal) SKIP
    "bon.nr=" bBon.bonnr SKIP
    "bon.klnr=" bBon.klnr SKIP
    "bon.status=" bBon.stempel SKIP
    "bon.verzonden=" BoolText(bBon.verzonden) SKIP
    "bon.munt=" bBon.munt SKIP
    "target.artnr=" bBonLijn.artnr SKIP
    "target.open=" DecText(bBonLijn.te-leveren) SKIP
    "target.gereserv=" DecText(bBonLijn.gereserv) SKIP
    "target.effectief=" DecText(bBonLijn.effectief-gereserv) SKIP
    "target.swEffectief=" BoolText(bBonLijn.swEffectief) SKIP
    "target.afgehaald=" DecText(bBonLijn.afgehaald) SKIP
    "target.status=" bBonLijn.stempel SKIP
    "target.kolomtitel=" BoolText(bBonLijn.kolomtitel) SKIP
    "target.infolijn=" BoolText(bBonLijn.infolijn) SKIP
    "target.subtotaal=" BoolText(bBonLijn.subtotaal) SKIP
    "artikel.nr=" bArt.artnr SKIP
    "artikel.stock=" BoolText(bArt.stock) SKIP
    "artikel.soort=" BoolText(bArt.soort) SKIP
    "artikel.ledAlu=" bArt.led-alu SKIP
    "artikel.aantal=" DecText(bArt.aantal) SKIP
    "artikel.gereserveerd=" DecText(bArt.gereserveerd) SKIP
    "artikel.winkel=" DecText(bArt.winkel) SKIP
    "artikel.xAantal=" DecText(bArt.x-aantal) SKIP
    "artikel.xGereserveerd=" DecText(bArt.x-gereserveerd) SKIP
    "artikel.besteldKl=" DecText(bArt.besteld-kl) SKIP
    "artikel.pbesteldKl=" DecText(bArt.pbesteld-kl) SKIP
    "klant.nr=" bKlant.klnr SKIP
    "klant.besteld=" DecText(bKlant.besteld) SKIP
    "gate.klantDeltaBasis=" DecText(dTotaal) SKIP.

FOR EACH bBonLijn NO-LOCK WHERE bBonLijn.bonnr EQ iBonnr BY bBonLijn.lijnnr:
    cPrefix = "bonlijn." + TRIM(STRING(bBonLijn.lijnnr)).
    PUT UNFORMATTED cPrefix "=" bBonLijn.artnr "|" DecText(bBonLijn.te-leveren) "|"
        DecText(bBonLijn.gereserv) "|" DecText(bBonLijn.effectief-gereserv) "|"
        BoolText(bBonLijn.kolomtitel) "|" BoolText(bBonLijn.infolijn) SKIP
        cPrefix ".status=" bBonLijn.stempel SKIP
        cPrefix ".afgehaald=" DecText(bBonLijn.afgehaald) SKIP.
    IF bBonLijn.stempel EQ "D" OR bBonLijn.lijnnr EQ iBonLijnnr THEN NEXT.
    IF bBonLijn.kolomtitel OR bBonLijn.infolijn THEN iOpenText = iOpenText + 1.
    IF NOT bBonLijn.kolomtitel AND NOT bBonLijn.infolijn THEN lComplete = FALSE.
    IF NOT (bBonLijn.kolomtitel OR (bBonLijn.infolijn AND NOT bBonLijn.swLed
        AND (cWerkbon EQ "" OR bBonLijn.artnr NE cWerkbon))) THEN NEXT.

    IF bBonLijn.subgroepnr NE 0 THEN
        lOpen = CAN-FIND(FIRST bRest WHERE bRest.bonnr EQ iBonnr AND bRest.groepnr EQ bBonLijn.groepnr
            AND bRest.subgroepnr EQ bBonLijn.subgroepnr AND bRest.artnr NE ""
            AND NOT bRest.kolomtitel AND NOT bRest.infolijn AND bRest.te-leveren NE 0 NO-LOCK).
    ELSE IF bBonLijn.groepnr NE 0 THEN
        lOpen = CAN-FIND(FIRST bRest WHERE bRest.bonnr EQ iBonnr AND bRest.groepnr EQ bBonLijn.groepnr
            AND bRest.artnr NE "" AND NOT bRest.kolomtitel AND NOT bRest.infolijn AND bRest.te-leveren NE 0 NO-LOCK).
    ELSE DO:
        ASSIGN iBegin = bBonLijn.lijnnr iEnd = ?.
        IF NOT bBonLijn.kolomtitel THEN
            FOR EACH bTitel NO-LOCK WHERE bTitel.bonnr EQ iBonnr AND bTitel.kolomtitel
                AND bTitel.lijnnr LT bBonLijn.lijnnr BY bTitel.lijnnr DESCENDING:
                iBegin = bTitel.lijnnr.
                LEAVE.
            END.
        FOR EACH bTitel NO-LOCK WHERE bTitel.bonnr EQ iBonnr AND bTitel.kolomtitel
            AND bTitel.lijnnr GT iBegin BY bTitel.lijnnr:
            iEnd = bTitel.lijnnr.
            LEAVE.
        END.
        lOpen = CAN-FIND(FIRST bRest WHERE bRest.bonnr EQ iBonnr AND bRest.lijnnr GT iBegin
            AND (iEnd EQ ? OR bRest.lijnnr LT iEnd) AND bRest.artnr NE ""
            AND NOT bRest.kolomtitel AND NOT bRest.infolijn AND bRest.te-leveren NE 0 NO-LOCK).
    END.
    IF NOT lOpen THEN iClosures = iClosures + 1.
END.
PUT UNFORMATTED "gate.structureClosures=" iClosures SKIP "gate.expectedComplete=" BoolText(lComplete) SKIP
    "gate.openText=" iOpenText SKIP.

FOR EACH bLog NO-LOCK WHERE bLog.artnr EQ cArt USE-INDEX artlog-x1 BY bLog.lijnnr DESCENDING:
    IF iLogs EQ 0 THEN iLast = bLog.lijnnr.
    PUT UNFORMATTED "artlog." bLog.lijnnr "=" bLog.beweging "|" DecText(bLog.aantal) "|"
        bLog.docnr "|" bLog.kllev "|" ISO-DATE(bLog.datum) "|" DecText(bLog.stock) SKIP.
    iLogs = iLogs + 1.
    IF iLogs EQ 3 THEN LEAVE.
END.
PUT UNFORMATTED "artlog.last=" iLast SKIP "SNAPSHOT_OK" SKIP.
