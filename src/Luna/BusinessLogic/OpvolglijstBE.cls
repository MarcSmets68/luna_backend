USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.OpvolglijstBE:
    METHOD PRIVATE LOGICAL DatumPast(INPUT pdDatum AS DATE, INPUT plAlles AS LOGICAL):
        RETURN pdDatum NE ? AND (plAlles OR pdDatum LE TODAY).
    END METHOD.

    METHOD PRIVATE LOGICAL BelPast(BUFFER pbBel FOR bellijst, INPUT piFase AS INTEGER, INPUT plAlles AS LOGICAL):
        IF piFase LE 3 THEN DO:
            IF pbBel.afgehandeld-datum NE ? AND pbBel.swNogNietAfgehaald NE TRUE THEN RETURN FALSE.
            CASE piFase:
                WHEN 1 THEN RETURN (IF plAlles THEN pbBel.bel-datum1 NE ? ELSE pbBel.bel-datum1 EQ ?)
                    AND pbBel.bel-datum2 EQ ?.
                WHEN 2 THEN RETURN DatumPast(pbBel.bel-datum2, plAlles) AND pbBel.bel-datum3 EQ ?.
                WHEN 3 THEN RETURN DatumPast(pbBel.bel-datum3, plAlles) AND pbBel.aanm-datum1 EQ ?.
            END CASE.
        END.
        IF pbBel.afgehandeld-datum NE ? THEN RETURN FALSE.
        CASE piFase:
            WHEN 6 THEN RETURN DatumPast(pbBel.aanm-datum3, plAlles) AND pbBel.advoc-datum EQ ?.
            WHEN 7 THEN RETURN DatumPast(pbBel.advoc-datum, plAlles).
        END CASE.
        RETURN FALSE.
    END METHOD.

    METHOD PRIVATE JsonObject Rij(INPUT piNr AS INTEGER, INPUT piKlnr AS INTEGER,
        INPUT pcNaam AS CHARACTER, INPUT pdBedrag AS DECIMAL, INPUT pdDatum AS DATE):
        DEFINE BUFFER bKlant FOR klant.
        DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
        FIND bKlant WHERE bKlant.klnr EQ piKlnr NO-LOCK NO-ERROR.
        oRij = NEW JsonObject().
        oRij:Add("nummer":u, piNr).
        oRij:Add("klnr":u, piKlnr).
        oRij:Add("naam":u, IF AVAILABLE bKlant THEN bKlant.naam ELSE pcNaam).
        oRij:Add("bedrag":u, pdBedrag).
        oRij:Add("datum":u, ISO-DATE(pdDatum)).
        RETURN oRij.
    END METHOD.

    METHOD PRIVATE JsonObject Pagina(INPUT poItems AS JsonArray, INPUT plMeer AS LOGICAL):
        DEFINE VARIABLE oPagina AS JsonObject NO-UNDO.
        oPagina = NEW JsonObject().
        oPagina:Add("items":u, poItems).
        oPagina:Add("hasMore":u, plMeer).
        RETURN oPagina.
    END METHOD.

    METHOD PRIVATE JsonObject Aanmaningen(INPUT piFase AS INTEGER, INPUT plAlles AS LOGICAL,
        INPUT piNa AS INTEGER, INPUT piLimit AS INTEGER):
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE BUFFER bBetaal FOR betaal.
        DEFINE BUFFER bFactuur FOR factuur.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
        DEFINE VARIABLE dDatum AS DATE NO-UNDO.
        DEFINE VARIABLE dVandaag AS DATE NO-UNDO.

        ASSIGN oItems = NEW JsonArray()
               dVandaag = TODAY.
        FOR EACH bBel
            WHERE bBel.swProforma EQ FALSE AND bBel.facnr GT piNa AND bBel.afgehandeld-datum EQ ?
            AND ((piFase EQ 4 AND bBel.aanm-datum1 NE ? AND bBel.aanm-datum2 EQ ?
                    AND (plAlles OR bBel.aanm-datum1 LE dVandaag))
              OR (piFase EQ 5 AND bBel.aanm-datum2 NE ? AND bBel.aanm-datum3 EQ ?
                    AND (plAlles OR bBel.aanm-datum2 LE dVandaag)))
            USE-INDEX bellijst-x1 NO-LOCK,
            FIRST bBetaal NO-LOCK WHERE bBetaal.facnr EQ bBel.facnr AND bBetaal.klnr EQ bBel.klnr
                AND bBetaal.swBetaald EQ FALSE,
            FIRST bFactuur NO-LOCK WHERE bFactuur.facnr EQ bBel.facnr AND bFactuur.klnr EQ bBel.klnr
            BY bBel.facnr:
            IF oItems:Length GE piLimit THEN RETURN Pagina(oItems, TRUE).
            dDatum = IF piFase EQ 4 THEN bBel.aanm-datum1 ELSE bBel.aanm-datum2.
            oRij = Rij(bBel.facnr, bBel.klnr, bBel.naam, bBel.b-bedrag, dDatum).
            oRij:Add("swProforma":u, FALSE).
            oRij:Add("saldo":u, IF bFactuur.type THEN bBetaal.saldo ELSE - bBetaal.saldo).
            oRij:Add("kanRegistrerenAanmaning":u, dDatum LE TODAY
                AND (piFase EQ 4 OR bBel.aanm-datum1 NE ?)).
            oItems:Add(oRij).
        END.
        RETURN Pagina(oItems, FALSE).
    END METHOD.

    METHOD PUBLIC JsonObject Bel(INPUT piFase AS INTEGER, INPUT plAlles AS LOGICAL,
        INPUT piNa AS INTEGER, INPUT plNaProforma AS LOGICAL, INPUT piLimit AS INTEGER):
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE BUFFER bFactuur FOR factuur.
        DEFINE BUFFER bBetaal FOR betaal.
        DEFINE BUFFER bProforma FOR proforma.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
        DEFINE VARIABLE dDatum AS DATE NO-UNDO.
        DEFINE VARIABLE dSaldo AS DECIMAL NO-UNDO.

        IF piFase GT 7 THEN UNDO, THROW NEW AppError("Ongeldige fase voor de bellijst.":u, 400).
        IF piFase EQ 4 OR piFase EQ 5 THEN DO:
            IF plNaProforma THEN RETURN Pagina(NEW JsonArray(), FALSE).
            RETURN Aanmaningen(piFase, plAlles, piNa, piLimit).
        END.
        oItems = NEW JsonArray().
        FOR EACH bBel NO-LOCK
            WHERE (bBel.swProforma EQ plNaProforma AND bBel.facnr GT piNa)
               OR (NOT plNaProforma AND bBel.swProforma EQ TRUE)
            BY bBel.swProforma BY bBel.facnr:
            IF NOT BelPast(BUFFER bBel, piFase, plAlles) THEN NEXT.
            IF oItems:Length GE piLimit THEN RETURN Pagina(oItems, TRUE).
            CASE piFase:
                WHEN 1 THEN dDatum = bBel.bel-datum1.
                WHEN 2 THEN dDatum = bBel.bel-datum2.
                WHEN 3 THEN dDatum = bBel.bel-datum3.
                WHEN 6 THEN dDatum = bBel.aanm-datum3.
                WHEN 7 THEN dDatum = bBel.advoc-datum.
            END CASE.
            oRij = Rij(bBel.facnr, bBel.klnr, bBel.naam, bBel.b-bedrag, dDatum).
            oRij:Add("swProforma":u, bBel.swProforma).
            dSaldo = ?.
            IF bBel.swProforma EQ FALSE THEN DO:
                FIND bFactuur WHERE bFactuur.facnr EQ bBel.facnr AND bFactuur.klnr EQ bBel.klnr NO-LOCK NO-ERROR.
                FIND bBetaal WHERE bBetaal.facnr EQ bBel.facnr AND bBetaal.klnr EQ bBel.klnr NO-LOCK NO-ERROR.
                IF AVAILABLE bFactuur AND AVAILABLE bBetaal THEN
                    dSaldo = IF bFactuur.type THEN bBetaal.saldo ELSE - bBetaal.saldo.
            END.
            ELSE DO:
                RELEASE bFactuur.
                RELEASE bBetaal.
                FIND bProforma WHERE bProforma.facnr EQ bBel.facnr AND bProforma.klnr EQ bBel.klnr NO-LOCK NO-ERROR.
                IF AVAILABLE bProforma THEN dSaldo = bProforma.totaal.
            END.
            oRij:Add("saldo":u, dSaldo).
            oItems:Add(oRij).
        END.
        RETURN Pagina(oItems, FALSE).
    END METHOD.

    METHOD PUBLIC JsonObject Afhaal(INPUT piFase AS INTEGER, INPUT plPlaatsing AS LOGICAL,
        INPUT piNa AS INTEGER, INPUT piLimit AS INTEGER):
        DEFINE BUFFER bAfhaal FOR afhaallijst.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
        DEFINE VARIABLE dDatum AS DATE NO-UNDO.

        IF piFase GT 3 THEN UNDO, THROW NEW AppError("Ongeldige fase voor de afhaallijst.":u, 400).
        oItems = NEW JsonArray().
        FOR EACH bAfhaal NO-LOCK WHERE bAfhaal.paknr GT piNa AND bAfhaal.afgehandeld-datum EQ ?
            BY bAfhaal.paknr:
            IF piFase LT 3 AND bAfhaal.plaatsing NE plPlaatsing THEN NEXT.
            CASE piFase:
                WHEN 1 THEN DO:
                    IF DatumPast(bAfhaal.bel-datum2, FALSE) OR bAfhaal.bel-datum3 NE ? THEN NEXT.
                    dDatum = bAfhaal.bel-datum1.
                END.
                WHEN 2 THEN DO:
                    IF NOT DatumPast(bAfhaal.bel-datum2, FALSE) OR DatumPast(bAfhaal.bel-datum3, FALSE) THEN NEXT.
                    dDatum = bAfhaal.bel-datum2.
                END.
                WHEN 3 THEN DO:
                    IF NOT DatumPast(bAfhaal.bel-datum3, FALSE) THEN NEXT.
                    dDatum = bAfhaal.bel-datum3.
                END.
            END CASE.
            IF oItems:Length GE piLimit THEN RETURN Pagina(oItems, TRUE).
            oRij = Rij(bAfhaal.paknr, bAfhaal.klnr, bAfhaal.naam, bAfhaal.b-bedrag, dDatum).
            oRij:Add("plaatsing":u, bAfhaal.plaatsing).
            oItems:Add(oRij).
        END.
        RETURN Pagina(oItems, FALSE).
    END METHOD.
END CLASS.
