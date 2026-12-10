USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.EtiketBE:

    METHOD PUBLIC STATIC JsonObject GetArtikelEtiket(INPUT pcArtnr AS CHARACTER):
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE BUFFER bBtw FOR btw-kode.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE dRecupelIncl AS DECIMAL NO-UNDO INITIAL ?.
        DEFINE VARIABLE iPrijsType AS INTEGER NO-UNDO.

        IF pcArtnr EQ ? OR TRIM(pcArtnr) EQ "":u THEN
            UNDO, THROW NEW AppError("Geef een artikelnummer op.":u, 400).

        FIND FIRST bArtikel WHERE bArtikel.artnr EQ pcArtnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bArtikel THEN
            UNDO, THROW NEW AppError("Artikel niet gevonden.":u, 404).

        FIND FIRST bSys NO-LOCK NO-ERROR.
        iPrijsType = IF AVAILABLE bSys THEN bSys.prijsetiket ELSE 0.

        IF bArtikel.recupel EQ 0 THEN
            dRecupelIncl = 0.
        ELSE IF bArtikel.recupel GT 0 AND bArtikel.recupel NE ? THEN DO:
            FIND FIRST bBtw WHERE bBtw.kode EQ bArtikel.btw-kode NO-LOCK NO-ERROR.
            IF AVAILABLE bBtw AND bBtw.btw NE ? THEN
                dRecupelIncl = ROUND(bArtikel.recupel * (1 + bBtw.btw / 100), 2).
        END.

        oResult = NEW JsonObject().
        oResult:Add("artnr":u, bArtikel.artnr).
        oResult:Add("nummer":u, bArtikel.nummer).
        oResult:Add("levnr":u, bArtikel.levnr).
        oResult:Add("xRef":u, bArtikel.x-ref).
        oResult:Add("omschrijving":u, bArtikel.omschr-n).
        oResult:Add("magazijn":u, bArtikel.magazijn).
        oResult:Add("dozen":u, bArtikel.doos).
        oResult:Add("pickingKode":u, bArtikel.pickingkode).
        oResult:Add("pickingKleur":u, bArtikel.pickingkleur).
        oResult:Add("barcodeType":u, IF AVAILABLE bSys THEN bSys.barcodeetiket ELSE "":u).
        oResult:Add("prijsType":u, iPrijsType).
        oResult:Add("recupelIncl":u, dRecupelIncl).
        oResult:Add("totaalIncl":u, ROUND(bArtikel.vprijs-in + dRecupelIncl, 2)).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC STATIC JsonObject GetBestelregelEtiket(INPUT piOrdnr AS INTEGER, INPUT piLijnnr AS INTEGER):
        DEFINE BUFFER bOrder FOR order.
        DEFINE BUFFER bOrdlijn FOR ordlijn.
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bBonlijn FOR bonlijn.
        DEFINE BUFFER bTitel FOR bonlijn.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE iGroep AS INTEGER NO-UNDO.
        DEFINE VARIABLE cSubref AS CHARACTER NO-UNDO.

        FIND FIRST bOrdlijn WHERE bOrdlijn.ordnr EQ piOrdnr AND bOrdlijn.lijnnr EQ piLijnnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bOrdlijn THEN
            UNDO, THROW NEW AppError("Bestelregel niet gevonden.":u, 404).

        IF bOrdlijn.bonnr GT 0 AND bOrdlijn.bonnr NE ? THEN DO:
            FIND FIRST bBon WHERE bBon.bonnr EQ bOrdlijn.bonnr NO-LOCK NO-ERROR.
            FIND FIRST bBonlijn WHERE bBonlijn.bonnr EQ bOrdlijn.bonnr
                AND bBonlijn.lijnnr EQ bOrdlijn.blijnnr NO-LOCK NO-ERROR.
            IF AVAILABLE bBonlijn THEN DO:
                iGroep = IF bBonlijn.groepnr NE 0 AND bBonlijn.groepnr NE ?
                    THEN bBonlijn.groepnr ELSE bBonlijn.subgroepnr.
                IF iGroep GT 0 AND iGroep NE ? AND NOT bBonlijn.swLed THEN DO:
                    FIND FIRST bTitel WHERE bTitel.bonnr EQ bBonlijn.bonnr AND bTitel.groepnr EQ iGroep
                        AND bTitel.kolomtitel NO-LOCK NO-ERROR.
                    IF AVAILABLE bTitel THEN DO:
                        cSubref = bTitel.omschr.
                        IF cSubref BEGINS "*":u AND LENGTH(cSubref) GT 2 THEN
                            cSubref = TRIM(cSubref, "* ":u).
                    END.
                END.
            END.
        END.

        FIND FIRST bOrder WHERE bOrder.ordnr EQ piOrdnr NO-LOCK NO-ERROR.

        oResult = NEW JsonObject().
        oResult:Add("ordnr":u, bOrdlijn.ordnr).
        oResult:Add("lijnnr":u, bOrdlijn.lijnnr).
        oResult:Add("bonnr":u, bOrdlijn.bonnr).
        oResult:Add("groep":u, iGroep).
        oResult:Add("klantnaam":u, IF AVAILABLE bBon THEN bBon.naam ELSE "":u).
        oResult:Add("leverancier":u, IF AVAILABLE bOrder THEN bOrder.naam ELSE "":u).
        oResult:Add("referentie":u, IF AVAILABLE bBon THEN bBon.u-ref ELSE "":u).
        oResult:Add("subreferentie":u, cSubref).
        oResult:Add("locatie":u, IF AVAILABLE bBon THEN bBon.magazijn ELSE "":u).
        RETURN oResult.
    END METHOD.

END CLASS.
