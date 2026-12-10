/* Read-only fixture finder. The caller supplies the LunaNew TEST connection:
   -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8 */
BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE iCount AS INT64 NO-UNDO.
DEFINE VARIABLE iShown AS INTEGER NO-UNDO.
DEFINE VARIABLE iPass AS INTEGER NO-UNDO.
DEFINE VARIABLE lOpen AS LOGICAL NO-UNDO.

IF NOT CONNECTED("LunaNew") OR NUM-DBS NE 1 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Expected only LunaNew TEST.", 0).

IF SESSION:PARAMETER EQ "factuur-totalen" THEN DO:
    FOR EACH factuur NO-LOCK WHERE factuur.facnr GT 0 AND factuur.TYPE EQ TRUE
        AND factuur.stempel NE "O":u AND factuur.kort-bedrag LT 0
        AND factuur.recupel-bedrag GT 0 AND factuur.voorschot GT 0
        AND factuur.b-bedrag NE ? AND factuur.munt NE ? AND factuur.munt NE ""
        BY factuur.facnr DESCENDING:
        IF NOT CAN-FIND(FIRST faclijn WHERE faclijn.facnr EQ factuur.facnr NO-LOCK) THEN NEXT.
        PUT UNFORMATTED "DOCUMENTEN_TOTALEN_FACNR=" factuur.facnr SKIP.
        LEAVE.
    END.
    PUT UNFORMATTED "DOCUMENTEN_TOTALEN_KANDIDATEN_OK" SKIP.
    RETURN.
END.

PUT UNFORMATTED "7-1 werklijst (stempel O):" SKIP.
iCount = 0.
FOR EACH offerte NO-LOCK WHERE offerte.stempel EQ "O":u
    AND (offerte.offnr GT 0 OR (offerte.offnr EQ 0 AND offerte.versie GT 0)):
    iCount = iCount + 1.
END.
PUT UNFORMATTED "offerte=" iCount SKIP.
iCount = 0.
FOR EACH bon NO-LOCK WHERE bon.stempel EQ "O":u
    AND bon.bonnr GT 0:
    iCount = iCount + 1.
END.
PUT UNFORMATTED "orderbevestiging=" iCount SKIP.
iCount = 0.
FOR EACH pakbon NO-LOCK WHERE pakbon.stempel EQ "O":u
    AND pakbon.paknr GT 0:
    iCount = iCount + 1.
END.
PUT UNFORMATTED "verzendnota=" iCount SKIP.
iCount = 0.
FOR EACH factuur NO-LOCK WHERE factuur.stempel EQ "O":u
    AND factuur.facnr GT 0:
    iCount = iCount + 1.
END.
PUT UNFORMATTED "factuur=" iCount SKIP.
iCount = 0.
FOR EACH order NO-LOCK WHERE order.stempel EQ "O":u
    AND order.ordnr GT 0:
    iCount = iCount + 1.
END.
PUT UNFORMATTED "leveranciersbestelling=" iCount SKIP.

PUT UNFORMATTED SKIP "offerte:" SKIP.
iShown = 0.
DO iPass = 1 TO 2:
    lOpen = iPass EQ 1.
    FOR EACH offerte NO-LOCK WHERE offerte.offnr GT 0 AND offerte.versie GE 0 AND offerte.versie NE ?
        AND ((offerte.stempel EQ "O":u) EQ lOpen) BY offerte.offnr DESCENDING BY offerte.versie DESCENDING:
        IF NOT CAN-FIND(FIRST offlijn WHERE offlijn.offnr EQ offerte.offnr AND offlijn.versie EQ offerte.versie
            NO-LOCK) THEN NEXT.
        PUT UNFORMATTED "-Offnr " offerte.offnr " -Versie " offerte.versie SKIP.
        iShown = iShown + 1.
        IF iShown EQ 3 THEN LEAVE.
    END.
    IF iShown EQ 3 THEN LEAVE.
END.
IF iShown LT 3 THEN PUT UNFORMATTED "Aantal geschikte kandidaten: " iShown SKIP.

PUT UNFORMATTED SKIP "orderbevestiging:" SKIP.
iShown = 0.
DO iPass = 1 TO 2:
    lOpen = iPass EQ 1.
    FOR EACH bon NO-LOCK WHERE bon.bonnr GT 0
        AND ((bon.stempel EQ "O":u) EQ lOpen) BY bon.bonnr DESCENDING:
        IF NOT CAN-FIND(FIRST bonlijn WHERE bonlijn.bonnr EQ bon.bonnr
            NO-LOCK) THEN NEXT.
        PUT UNFORMATTED "-Bonnr " bon.bonnr SKIP.
        iShown = iShown + 1.
        IF iShown EQ 3 THEN LEAVE.
    END.
    IF iShown EQ 3 THEN LEAVE.
END.
IF iShown LT 3 THEN PUT UNFORMATTED "Aantal geschikte kandidaten: " iShown SKIP.

PUT UNFORMATTED SKIP "verzendnota:" SKIP.
iShown = 0.
DO iPass = 1 TO 2:
    lOpen = iPass EQ 1.
    FOR EACH pakbon NO-LOCK WHERE pakbon.paknr GT 0
        AND ((pakbon.stempel EQ "O":u) EQ lOpen) BY pakbon.paknr DESCENDING:
        IF NOT CAN-FIND(FIRST paklijn WHERE paklijn.paknr EQ pakbon.paknr
            NO-LOCK) THEN NEXT.
        PUT UNFORMATTED "-Paknr " pakbon.paknr SKIP.
        iShown = iShown + 1.
        IF iShown EQ 3 THEN LEAVE.
    END.
    IF iShown EQ 3 THEN LEAVE.
END.
IF iShown LT 3 THEN PUT UNFORMATTED "Aantal geschikte kandidaten: " iShown SKIP.

PUT UNFORMATTED SKIP "proforma:" SKIP.
iShown = 0.
DO iPass = 1 TO 2:
    lOpen = iPass EQ 1.
    FOR EACH proforma NO-LOCK WHERE proforma.facnr GT 0
        AND ((proforma.stempel EQ "O":u) EQ lOpen) BY proforma.facnr DESCENDING:
        IF NOT CAN-FIND(FIRST proflijn WHERE proflijn.facnr EQ proforma.facnr
            NO-LOCK) THEN NEXT.
        PUT UNFORMATTED "-ProformaNr " proforma.facnr SKIP.
        iShown = iShown + 1.
        IF iShown EQ 3 THEN LEAVE.
    END.
    IF iShown EQ 3 THEN LEAVE.
END.
IF iShown LT 3 THEN PUT UNFORMATTED "Aantal geschikte kandidaten: " iShown SKIP.

PUT UNFORMATTED SKIP "factuur:" SKIP.
iShown = 0.
DO iPass = 1 TO 2:
    lOpen = iPass EQ 1.
    FOR EACH factuur NO-LOCK WHERE factuur.facnr GT 0
        AND ((factuur.stempel EQ "O":u) EQ lOpen) BY factuur.facnr DESCENDING:
        IF NOT CAN-FIND(FIRST faclijn WHERE faclijn.facnr EQ factuur.facnr
            NO-LOCK) THEN NEXT.
        PUT UNFORMATTED "-Facnr " factuur.facnr SKIP.
        iShown = iShown + 1.
        IF iShown EQ 3 THEN LEAVE.
    END.
    IF iShown EQ 3 THEN LEAVE.
END.
IF iShown LT 3 THEN PUT UNFORMATTED "Aantal geschikte kandidaten: " iShown SKIP.

PUT UNFORMATTED SKIP "leveranciersbestelling:" SKIP.
iShown = 0.
DO iPass = 1 TO 2:
    lOpen = iPass EQ 1.
    FOR EACH order NO-LOCK WHERE order.ordnr GT 0
        AND ((order.stempel EQ "O":u) EQ lOpen) BY order.ordnr DESCENDING:
        IF NOT CAN-FIND(FIRST ordlijn WHERE ordlijn.ordnr EQ order.ordnr
            NO-LOCK) THEN NEXT.
        PUT UNFORMATTED "-Ordnr " order.ordnr SKIP.
        iShown = iShown + 1.
        IF iShown EQ 3 THEN LEAVE.
    END.
    IF iShown EQ 3 THEN LEAVE.
END.
IF iShown LT 3 THEN PUT UNFORMATTED "Aantal geschikte kandidaten: " iShown SKIP.

PUT UNFORMATTED SKIP "aflevernota:" SKIP.
iShown = 0.
DO iPass = 1 TO 2:
    lOpen = iPass EQ 1.
    FOR EACH levering NO-LOCK WHERE levering.bonnr GT 0
        AND ((levering.stempel EQ "O":u) EQ lOpen) BY levering.bonnr DESCENDING:
        IF NOT CAN-FIND(FIRST leverlijn WHERE leverlijn.bonnr EQ levering.bonnr
            NO-LOCK) THEN NEXT.
        PUT UNFORMATTED "-AflevernotaNr " levering.bonnr SKIP.
        iShown = iShown + 1.
        IF iShown EQ 3 THEN LEAVE.
    END.
    IF iShown EQ 3 THEN LEAVE.
END.
IF iShown LT 3 THEN PUT UNFORMATTED "Aantal geschikte kandidaten: " iShown SKIP.

PUT UNFORMATTED SKIP "aanmaning:" SKIP.
iShown = 0.
FOR EACH klant NO-LOCK WHERE klant.klnr GT 0 BY klant.klnr DESCENDING:
    IF NOT CAN-FIND(FIRST betaal WHERE betaal.klnr EQ klant.klnr AND betaal.swBetaald EQ FALSE
        NO-LOCK) THEN NEXT.
    PUT UNFORMATTED "-AanmaningKlnr " klant.klnr SKIP.
    iShown = iShown + 1.
    IF iShown EQ 3 THEN LEAVE.
END.
IF iShown LT 3 THEN PUT UNFORMATTED "Aantal geschikte kandidaten: " iShown SKIP.

PUT UNFORMATTED SKIP "afkeurrapport:" SKIP.
iShown = 0.
DO iPass = 1 TO 2:
    lOpen = iPass EQ 1.
    FOR EACH afkeur NO-LOCK WHERE afkeur.rapnr GT 0
        AND ((afkeur.stempel EQ "O":u) EQ lOpen) BY afkeur.rapnr DESCENDING:
        PUT UNFORMATTED "-AfkeurRapnr " afkeur.rapnr SKIP.
        iShown = iShown + 1.
        IF iShown EQ 3 THEN LEAVE.
    END.
    IF iShown EQ 3 THEN LEAVE.
END.
IF iShown LT 3 THEN PUT UNFORMATTED "Aantal geschikte kandidaten: " iShown SKIP.
