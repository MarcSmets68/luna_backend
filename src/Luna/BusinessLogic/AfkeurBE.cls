USING Progress.Lang.AppError.
USING Progress.Lang.SysError.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.ArtlogDocnr.
USING Luna.BusinessLogic.HandelsdocumentFinalisatieGate.
USING Luna.BusinessLogic.HerstelBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.AfkeurBE:
    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled(INPUT piRapnr AS INTEGER):
        RETURN HandelsdocumentFinalisatieGate:Toegestaan(
            "afkeurrapport":u, "AFKEUR_BOEKEN_WRITES_ENABLED":u, piRapnr).
    END METHOD.

    METHOD PUBLIC JsonObject Rappel(INPUT piDagen AS INTEGER, INPUT piNaNummer AS INTEGER,
        INPUT piLimit AS INTEGER):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE dTot AS DATE NO-UNDO.
        DEFINE VARIABLE lMeer AS LOGICAL NO-UNDO.

        ASSIGN dTot = TODAY - piDagen oItems = NEW JsonArray().
        FOR EACH afkeur NO-LOCK WHERE afkeur.rapnr GT piNaNummer AND afkeur.stempel EQ "V":u
            AND afkeur.datum-afsluiting EQ ? AND afkeur.datum NE ? AND afkeur.datum LE dTot BY afkeur.rapnr:
            IF oItems:Length GE piLimit THEN DO:
                lMeer = TRUE.
                LEAVE.
            END.
            oItem = NEW JsonObject().
            oItem:Add("rapnr":u, afkeur.rapnr).
            oItem:Add("datum":u, ISO-DATE(afkeur.datum)).
            oItem:Add("leverancier":u, afkeur.naam).
            oItem:Add("artnr":u, afkeur.artnr).
            oItems:Add(oItem).
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, oItems).
        oResult:Add("hasMore":u, lMeer).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE LOGICAL BookStock(BUFFER bRap FOR afkeur, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bArt FOR artikel.
        DEFINE BUFFER bCurrency FOR munt.
        DEFINE BUFFER bLog FOR artlog.
        DEFINE BUFFER bLast FOR artlog.
        DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLijn AS INTEGER NO-UNDO.

        IF bRap.stock NE TRUE OR bRap.artnr EQ ? OR bRap.artnr EQ "" THEN RETURN FALSE.
        FIND bArt WHERE bArt.artnr EQ bRap.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bArt THEN UNDO, THROW NEW AppError("Artikel is in gebruik.":u, 409).
        IF NOT AVAILABLE bArt OR bArt.stock NE TRUE THEN RETURN FALSE.
        IF bRap.aantal EQ ? OR bRap.aantal LE 0 OR bArt.aantal EQ ? THEN
            UNDO, THROW NEW AppError("Ongeldig voorraadaantal voor afkeur.":u, 409).

        cDoc = ArtlogDocnr:Format("RAP":u, bRap.rapnr).
        IF INDEX(cDoc, "*":u) GT 0 THEN
            UNDO, THROW NEW AppError("Rapportnummer past niet in het RAP-journaal.":u, 409).
        IF CAN-FIND(FIRST bLog WHERE bLog.artnr EQ bRap.artnr
            AND (bLog.docnr EQ cDoc OR bLog.docnr EQ REPLACE(cDoc, ".":u, ",":u))
            AND bLog.beweging EQ "V":u) THEN
            UNDO, THROW NEW AppError("Er bestaat al een RAP-boeking voor dit rapport.":u, 409).
        FIND LAST bLast WHERE bLast.artnr EQ bRap.artnr NO-LOCK USE-INDEX artlog-x1 NO-ERROR.
        FIND FIRST bCurrency WHERE bCurrency.kode EQ bArt.munt NO-LOCK NO-ERROR.
        iLijn = IF AVAILABLE bLast THEN bLast.lijnnr + 1 ELSE 1.
        bArt.aantal = bArt.aantal - bRap.aantal.
        CREATE bLog.
        ASSIGN bLog.artnr = bRap.artnr bLog.lijnnr = iLijn
               bLog.datum = TODAY bLog.uur = STRING(TIME, "HH:MM:SS":u)
               bLog.omschr = bRap.omschr bLog.kllev = bRap.levnr bLog.naam = bRap.naam
               bLog.beweging = "V":u bLog.aprijs = bArt.aprijs bLog.munt = bArt.munt
               bLog.koers = (IF AVAILABLE bCurrency THEN bCurrency.koers ELSE 1)
               bLog.opm = (IF bArt.soort EQ FALSE THEN "":u ELSE "GEMENGD":u)
               bLog.id = pcUser bLog.docnr = cDoc bLog.aantal = - bRap.aantal
               bLog.stock = bArt.aantal + bArt.gereserveerd + bArt.winkel.
        RELEASE bLog.
        RELEASE bArt.
        RETURN TRUE.
    END METHOD.

    METHOD PUBLIC JsonObject Boek(INPUT piRapnr AS INTEGER, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bRap FOR afkeur.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE lStock AS LOGICAL NO-UNDO.

        IF NOT IsWritesEnabled(piRapnr) THEN
            UNDO, THROW NEW AppError("Afkeur boeken is uitgeschakeld.":u, 403).
        DO TRANSACTION:
            FIND bRap WHERE bRap.rapnr EQ piRapnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bRap THEN UNDO, THROW NEW AppError("Afkeurrapport is in gebruik.":u, 409).
            IF NOT AVAILABLE bRap THEN UNDO, THROW NEW AppError("Afkeurrapport niet gevonden.":u, 404).
            IF bRap.stempel EQ ? OR bRap.stempel NE "O":u THEN
                UNDO, THROW NEW AppError("Afkeurrapport is niet meer open.":u, 409).
            lStock = BookStock(BUFFER bRap, pcUser).
            bRap.stempel = "V":u.
            RELEASE bRap.
        END.
        oResult = NEW JsonObject().
        oResult:Add("rapnr":u, piRapnr).
        oResult:Add("stempel":u, "V":u).
        oResult:Add("stockGeboekt":u, lStock).
        RETURN oResult.

        CATCH oError AS SysError:
            HerstelBE:TranslateDuplicate(oError).
        END CATCH.
    END METHOD.
END CLASS.
