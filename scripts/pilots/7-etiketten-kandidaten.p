BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE BUFFER bArtikel FOR artikel.
DEFINE BUFFER bBtw FOR btw-kode.
DEFINE BUFFER bLijn FOR ordlijn.
DEFINE BUFFER bOrder FOR order.
DEFINE BUFFER bBon FOR bon.
DEFINE BUFFER bBonlijn FOR bonlijn.
DEFINE VARIABLE lMetRecupel AS LOGICAL NO-UNDO.
DEFINE VARIABLE lZonderRecupel AS LOGICAL NO-UNDO.
DEFINE VARIABLE iChecked AS INTEGER NO-UNDO.

IF NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew" THEN
    UNDO, THROW NEW Progress.Lang.AppError("Expected only the LunaNew test connection.").

SESSION:NUMERIC-FORMAT = "AMERICAN".
FOR EACH bArtikel NO-LOCK WHERE bArtikel.stock AND bArtikel.blokkeren EQ FALSE
    AND bArtikel.nummer GT 0 AND bArtikel.nummer LE 99999999 AND bArtikel.nummer NE ?
    AND bArtikel.vprijs-in GT 0 AND bArtikel.vprijs-in NE ?
    AND bArtikel.winkel GT 0 AND bArtikel.winkel NE ?
    AND bArtikel.levnr GT 0 AND bArtikel.levnr NE ?:
    IF iChecked GE 10000 THEN LEAVE.
    iChecked = iChecked + 1.
    IF NOT lMetRecupel AND bArtikel.recupel GT 0 AND bArtikel.recupel NE ? THEN DO:
        FIND FIRST bBtw WHERE bBtw.kode EQ bArtikel.btw-kode NO-LOCK NO-ERROR.
        IF AVAILABLE bBtw AND bBtw.btw NE ? THEN DO:
            PUT UNFORMATTED "RecupelArtnr=" bArtikel.artnr SKIP
                "Recupel.VprijsIncl=" bArtikel.vprijs-in SKIP
                "Recupel.Excl=" bArtikel.recupel SKIP
                "Recupel.BtwPct=" bBtw.btw SKIP
                "Recupel.VerwachtTotaal=" ROUND(bArtikel.vprijs-in +
                    ROUND(bArtikel.recupel * (1 + bBtw.btw / 100), 2), 2) SKIP.
            lMetRecupel = TRUE.
        END.
    END.
    IF NOT lZonderRecupel AND bArtikel.recupel EQ 0 THEN DO:
        PUT UNFORMATTED "ZonderRecupelArtnr=" bArtikel.artnr SKIP
            "ZonderRecupel.VerwachtTotaal=" ROUND(bArtikel.vprijs-in, 2) SKIP.
        lZonderRecupel = TRUE.
    END.
    IF lMetRecupel AND lZonderRecupel THEN LEAVE.
END.

iChecked = 0.
FOR EACH bLijn NO-LOCK WHERE bLijn.bonnr GT 0 AND bLijn.bonnr NE ?
    AND bLijn.blijnnr GT 0 AND bLijn.blijnnr NE ? AND bLijn.aantal GT 0 AND bLijn.aantal NE ?
    AND bLijn.stempel NE "D" AND bLijn.te-leveren GT 0 AND bLijn.te-leveren NE ?
    BY bLijn.ordnr DESCENDING BY bLijn.lijnnr DESCENDING:
    IF iChecked GE 2000 THEN LEAVE.
    iChecked = iChecked + 1.
    FIND FIRST bOrder WHERE bOrder.ordnr EQ bLijn.ordnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bOrder OR bOrder.levnr LE 0 OR bOrder.geparkeerd
        OR LOOKUP(bOrder.stempel, "O,D") GT 0 THEN NEXT.
    FIND FIRST bBon WHERE bBon.bonnr EQ bLijn.bonnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bBon OR bBon.magazijn EQ "" OR bBon.magazijn EQ ? THEN NEXT.
    FIND FIRST bBonlijn WHERE bBonlijn.bonnr EQ bLijn.bonnr AND bBonlijn.lijnnr EQ bLijn.blijnnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bBonlijn OR bBonlijn.swLed NE FALSE THEN NEXT.
    FIND FIRST bArtikel WHERE bArtikel.artnr EQ bLijn.artnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bArtikel OR bArtikel.nummer LE 0 OR bArtikel.nummer GT 99999999 OR bArtikel.nummer EQ ?
        OR bArtikel.doos LE 0 OR bArtikel.doos EQ ? THEN NEXT.
    PUT UNFORMATTED "Ordnr=" bLijn.ordnr SKIP "Lijnnr=" bLijn.lijnnr SKIP
        "DoosArtnr=" bArtikel.artnr SKIP "Dozen=" bArtikel.doos SKIP "Bonnr=" bBon.bonnr SKIP.
    RETURN.
END.
PUT UNFORMATTED "Geen geschikte bestelregel in het onderzochte bereik." SKIP.
