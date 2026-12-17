USING Progress.Lang.AppError.
USING Progress.Lang.SysError.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Luna.BusinessLogic.ArtlogDocnr.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.HerstelBE:

    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        cFlag = OS-GETENV("HERSTEL_WRITES_ENABLED":u).
        RETURN cFlag NE ? AND CAPS(TRIM(cFlag)) EQ "TRUE":u.
    END METHOD.

    METHOD PUBLIC STATIC VOID RequireWrite():
        IF NOT IsWritesEnabled() THEN
            UNDO, THROW NEW AppError("Herstelschrijven is uitgeschakeld.":u, 403).
    END METHOD.

    METHOD PUBLIC JsonObject Config():
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oCaps AS JsonObject NO-UNDO.
        DEFINE VARIABLE lEnabled AS LOGICAL NO-UNDO.
        ASSIGN oResult = NEW JsonObject() oCaps = NEW JsonObject()
               lEnabled = IsWritesEnabled().
        oResult:Add("writesEnabled":u, lEnabled).
        oCaps:Add("herstelRapportWrite":u, lEnabled).
        oCaps:Add("herstelRapportStockWrite":u, lEnabled).
        oCaps:Add("herstelBonWrite":u, lEnabled).
        oCaps:Add("herstelRmaWrite":u, lEnabled).
        oResult:Add("capabilities":u, oCaps).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC STATIC VOID TranslateDuplicate(INPUT poError AS SysError):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DO i = 1 TO poError:NumMessages:
            IF poError:GetMessageNum(i) EQ 132 THEN
                UNDO, THROW NEW AppError("Nummer gelijktijdig in gebruik genomen. Vernieuw het dossier.":u, 409).
        END.
        UNDO, THROW poError.
    END METHOD.

    METHOD PRIVATE JsonObject BuildPage(INPUT poItems AS JsonArray, INPUT piLimit AS INTEGER,
                                   INPUT piOffset AS INTEGER, INPUT plMore AS LOGICAL):
        DEFINE VARIABLE oPage AS JsonObject NO-UNDO.
        oPage = NEW JsonObject().
        oPage:Add("items":u, poItems).
        oPage:Add("limit":u, piLimit).
        oPage:Add("offset":u, piOffset).
        oPage:Add("hasMore":u, plMore).
        RETURN oPage.
    END METHOD.

    METHOD PUBLIC JsonObject Statussen():
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        oItems = NEW JsonArray().
        FOR EACH herstelstatus NO-LOCK BY herstelstatus.volgnr BY herstelstatus.stempel:
            oRow = NEW JsonObject().
            oRow:Add("stempel":u, herstelstatus.stempel).
            oRow:Add("controletijd":u, herstelstatus.controletijd).
            oRow:Add("swVast":u, herstelstatus.swVast).
            oRow:Add("swMagazijn":u, herstelstatus.swMagazijn).
            oRow:Add("swTerPlaatse":u, herstelstatus.swTerPlaatse).
            oRow:Add("volgnr":u, herstelstatus.volgnr).
            oItems:Add(oRow).
        END.
        RETURN BuildPage(oItems, oItems:Length, 0, FALSE).
    END METHOD.

    METHOD PRIVATE LOGICAL ContainsText(INPUT pcText AS CHARACTER, INPUT pcFind AS CHARACTER):
        RETURN pcText NE ? AND INDEX(CAPS(pcText), pcFind) GT 0.
    END METHOD.

    METHOD PUBLIC JsonObject Bonnen(INPUT pcStempel AS CHARACTER, INPUT pcLocatie AS CHARACTER,
            INPUT pcTechnieker AS CHARACTER, INPUT pcArtnr AS CHARACTER, INPUT piKlnr AS INTEGER,
            INPUT pcQ AS CHARACTER, INPUT piLimit AS INTEGER, INPUT piOffset AS INTEGER):
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE iSkipped AS INTEGER NO-UNDO.
        oItems = NEW JsonArray().
        FOR EACH bon_herstel NO-LOCK WHERE
            (pcStempel EQ "ALLES":u
             OR (pcStempel EQ "ALLES BEHALVE HERSTELD":u AND bon_herstel.stempel NE "HERSTELD":u)
             OR bon_herstel.stempel EQ pcStempel)
            AND (pcLocatie EQ "":u OR bon_herstel.locatie EQ pcLocatie)
            AND (pcTechnieker EQ "":u OR bon_herstel.technieker EQ pcTechnieker)
            AND (pcArtnr EQ "":u OR bon_herstel.artnr EQ pcArtnr),
            FIRST bon NO-LOCK WHERE bon.bonnr EQ bon_herstel.bonnr AND bon.type EQ "HERSTELLING":u
                AND (piKlnr EQ 0 OR bon.klnr EQ piKlnr)
            BY bon_herstel.datum DESCENDING BY bon_herstel.bonnr DESCENDING:
            IF pcQ NE "":u AND NOT (STRING(bon.bonnr) BEGINS pcQ
                OR ContainsText(bon.naam, pcQ) OR ContainsText(bon_herstel.artnr, pcQ)
                OR ContainsText(bon_herstel.omschr, pcQ) OR ContainsText(bon_herstel.probleem, pcQ)) THEN NEXT.
            IF iSkipped LT piOffset THEN DO:
                iSkipped = iSkipped + 1.
                NEXT.
            END.
            IF oItems:Length EQ piLimit THEN RETURN BuildPage(oItems, piLimit, piOffset, TRUE).
            oRow = NEW JsonObject().
            oRow:Add("bonnr":u, bon.bonnr).
            oRow:Add("klnr":u, bon.klnr).
            oRow:Add("klantNaam":u, bon.naam).
            oRow:Add("artnr":u, bon_herstel.artnr).
            oRow:Add("omschr":u, bon_herstel.omschr).
            oRow:Add("probleem":u, bon_herstel.probleem).
            oRow:Add("stempel":u, bon_herstel.stempel).
            oRow:Add("locatie":u, bon_herstel.locatie).
            oRow:Add("datum":u, bon_herstel.datum).
            oRow:Add("herstelDatum":u, bon_herstel.herstel-datum).
            oRow:Add("herstelLocatieDatum":u, bon_herstel.herstel-locatie-datum).
            oRow:Add("technieker":u, bon_herstel.technieker).
            oRow:Add("prior":u, bon_herstel.prior).
            oRow:Add("garantie":u, bon_herstel.garantie).
            oRow:Add("bestek":u, bon_herstel.bestek).
            oRow:Add("rapnr":u, bon_herstel.rapnr).
            oRow:Add("facnr":u, bon_herstel.facnr).
            oRow:Add("ordnr":u, bon_herstel.ordnr).
            oItems:Add(oRow).
        END.
        RETURN BuildPage(oItems, piLimit, piOffset, FALSE).
    END METHOD.

    METHOD PRIVATE JsonObject RapportJson(BUFFER bRap FOR herstel):
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        oRow = NEW JsonObject().
        oRow:Add("rapnr":u, bRap.rapnr).
        oRow:Add("datum":u, bRap.datum).
        oRow:Add("stempel":u, bRap.stempel).
        oRow:Add("naam":u, bRap.naam).
        oRow:Add("land":u, bRap.land).
        oRow:Add("netFax":u, bRap.net-fax).
        oRow:Add("fax":u, bRap.fax).
        oRow:Add("benaming":u, bRap.benaming).
        oRow:Add("artnr":u, bRap.artnr).
        oRow:Add("omschr":u, bRap.omschr).
        oRow:Add("lot":u, bRap.lot).
        oRow:Add("levDatum":u, bRap.lev-datum).
        oRow:Add("verzendnota":u, bRap.verzendnota).
        oRow:Add("aantal":u, bRap.aantal).
        oRow:Add("probleem":u, bRap.probleem).
        oRow:Add("actie":u, bRap.actie).
        oRow:Add("actieOpm":u, bRap.actie-opm).
        oRow:Add("maatregelen":u, bRap.maatregelen).
        oRow:Add("nummer":u, bRap.nummer).
        oRow:Add("opgesteld":u, bRap.opgesteld).
        oRow:Add("goedgekeurd":u, bRap.goedgekeurd).
        oRow:Add("datumAfsluiting":u, bRap.datum-afsluiting).
        oRow:Add("afsluitOpm":u, bRap.afsluit-opm).
        oRow:Add("stock":u, bRap.stock).
        oRow:Add("klassementmap":u, bRap.klassementmap).
        oRow:Add("klnr":u, bRap.klnr).
        RETURN oRow.
    END METHOD.

    METHOD PUBLIC JsonObject Rapporten(INPUT pcStempel AS CHARACTER, INPUT piKlnr AS INTEGER,
            INPUT pcArtnr AS CHARACTER, INPUT pdVan AS DATE, INPUT pdTot AS DATE,
            INPUT pcQ AS CHARACTER, INPUT piLimit AS INTEGER, INPUT piOffset AS INTEGER):
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE iSkipped AS INTEGER NO-UNDO.
        IF pdVan NE ? AND pdTot NE ? AND pdVan GT pdTot THEN
            UNDO, THROW NEW AppError("vanDatum ligt na totDatum.":u, 400).
        oItems = NEW JsonArray().
        FOR EACH herstel NO-LOCK WHERE
            (pcStempel EQ "":u OR herstel.stempel EQ pcStempel)
            AND (piKlnr EQ 0 OR herstel.klnr EQ piKlnr)
            AND (pcArtnr EQ "":u OR herstel.artnr EQ pcArtnr)
            AND (pdVan EQ ? OR (herstel.datum NE ? AND herstel.datum GE pdVan))
            AND (pdTot EQ ? OR (herstel.datum NE ? AND herstel.datum LE pdTot))
            BY herstel.datum DESCENDING BY herstel.rapnr DESCENDING:
            IF pcQ NE "":u AND NOT (STRING(herstel.rapnr) BEGINS pcQ
                OR ContainsText(herstel.naam, pcQ) OR ContainsText(herstel.artnr, pcQ)
                OR ContainsText(herstel.omschr, pcQ) OR ContainsText(herstel.probleem, pcQ)) THEN NEXT.
            IF iSkipped LT piOffset THEN DO:
                iSkipped = iSkipped + 1.
                NEXT.
            END.
            IF oItems:Length EQ piLimit THEN RETURN BuildPage(oItems, piLimit, piOffset, TRUE).
            oItems:Add(RapportJson(BUFFER herstel)).
        END.
        RETURN BuildPage(oItems, piLimit, piOffset, FALSE).
    END METHOD.

    METHOD PUBLIC JsonObject GetRapport(INPUT piRapnr AS INTEGER):
        FIND herstel WHERE herstel.rapnr EQ piRapnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE herstel THEN UNDO, THROW NEW AppError("Herstelrapport niet gevonden.":u, 404).
        RETURN RapportJson(BUFFER herstel).
    END METHOD.

    METHOD PRIVATE VOID FindForWrite(INPUT piRapnr AS INTEGER, BUFFER bRap FOR herstel):
        FIND bRap WHERE bRap.rapnr EQ piRapnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bRap THEN UNDO, THROW NEW AppError("Herstelrapport is in gebruik.":u, 409).
        IF NOT AVAILABLE bRap THEN UNDO, THROW NEW AppError("Herstelrapport niet gevonden.":u, 404).
    END METHOD.

    METHOD PRIVATE VOID ApplyFields(INPUT poBody AS JsonObject, BUFFER bRap FOR herstel):
        IF poBody:Has("datum":u) THEN bRap.datum = poBody:GetDate("datum":u).
        IF poBody:Has("naam":u) THEN bRap.naam = poBody:GetCharacter("naam":u).
        IF poBody:Has("land":u) THEN bRap.land = poBody:GetCharacter("land":u).
        IF poBody:Has("netFax":u) THEN bRap.net-fax = poBody:GetCharacter("netFax":u).
        IF poBody:Has("fax":u) THEN bRap.fax = poBody:GetCharacter("fax":u).
        IF poBody:Has("benaming":u) THEN bRap.benaming = poBody:GetCharacter("benaming":u).
        IF poBody:Has("artnr":u) THEN bRap.artnr = poBody:GetCharacter("artnr":u).
        IF poBody:Has("omschr":u) THEN bRap.omschr = poBody:GetCharacter("omschr":u).
        IF poBody:Has("lot":u) THEN bRap.lot = poBody:GetCharacter("lot":u).
        IF poBody:Has("levDatum":u) THEN bRap.lev-datum = poBody:GetCharacter("levDatum":u).
        IF poBody:Has("verzendnota":u) THEN bRap.verzendnota = poBody:GetCharacter("verzendnota":u).
        IF poBody:Has("aantal":u) THEN bRap.aantal = poBody:GetDecimal("aantal":u).
        IF poBody:Has("probleem":u) THEN bRap.probleem = poBody:GetCharacter("probleem":u).
        IF poBody:Has("actie":u) THEN bRap.actie = poBody:GetLogical("actie":u).
        IF poBody:Has("actieOpm":u) THEN bRap.actie-opm = poBody:GetCharacter("actieOpm":u).
        IF poBody:Has("maatregelen":u) THEN bRap.maatregelen = poBody:GetLogical("maatregelen":u).
        IF poBody:Has("nummer":u) THEN bRap.nummer = poBody:GetInteger("nummer":u).
        IF poBody:Has("opgesteld":u) THEN bRap.opgesteld = poBody:GetCharacter("opgesteld":u).
        IF poBody:Has("goedgekeurd":u) THEN bRap.goedgekeurd = poBody:GetCharacter("goedgekeurd":u).
        IF poBody:Has("stock":u) THEN bRap.stock = poBody:GetLogical("stock":u).
        IF poBody:Has("klassementmap":u) THEN bRap.klassementmap = poBody:GetCharacter("klassementmap":u).
        IF poBody:Has("klnr":u) THEN bRap.klnr = poBody:GetInteger("klnr":u).
        IF bRap.naam EQ ? OR TRIM(bRap.naam) EQ "":u THEN
            UNDO, THROW NEW AppError("Naam is verplicht.":u, 400).
        IF bRap.datum EQ ? THEN
            UNDO, THROW NEW AppError("Datum is verplicht.":u, 400).
    END METHOD.

    METHOD PUBLIC JsonObject SaveRapport(INPUT piRapnr AS INTEGER, INPUT poBody AS JsonObject):
        DEFINE BUFFER bLast FOR herstel.
        DEFINE BUFFER bRap FOR herstel.
        DEFINE VARIABLE iNext AS INTEGER NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        RequireWrite().
        DO TRANSACTION:
            IF piRapnr EQ 0 THEN DO:
                FIND LAST bLast NO-LOCK USE-INDEX herstel-x1 NO-ERROR.
                iNext = IF AVAILABLE bLast THEN bLast.rapnr + 1 ELSE 1.
                CREATE bRap.
                ASSIGN bRap.rapnr = iNext bRap.stempel = "O":u bRap.datum = TODAY.
            END.
            ELSE DO:
                FindForWrite(piRapnr, BUFFER bRap).
                IF bRap.stempel NE "O":u THEN
                    UNDO, THROW NEW AppError("Alleen een open rapport kan worden gewijzigd.":u, 409).
            END.
            ApplyFields(poBody, BUFFER bRap).
            oResult = RapportJson(BUFFER bRap).
            RELEASE bRap.
        END.
        RETURN oResult.

        CATCH oError AS SysError:
            TranslateDuplicate(oError).
        END CATCH.
    END METHOD.

    METHOD PRIVATE VOID BookStock(BUFFER bRap FOR herstel, INPUT plRelease AS LOGICAL, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bArt FOR artikel.
        DEFINE BUFFER bCurrency FOR munt.
        DEFINE BUFFER bLog FOR artlog.
        DEFINE BUFFER bLast FOR artlog.
        DEFINE BUFFER bPrevious FOR artlog.
        DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dDelta AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iLijn AS INTEGER NO-UNDO.
        IF bRap.stock NE TRUE OR bRap.artnr EQ "" OR bRap.artnr EQ ? THEN RETURN.
        cDoc = ArtlogDocnr:Format("HER":u, bRap.rapnr).
        IF INDEX(cDoc, "*":u) GT 0 THEN UNDO, THROW NEW AppError("Rapportnummer past niet in het HER-journaal.":u, 409).
        FIND LAST bPrevious WHERE bPrevious.artnr EQ bRap.artnr
            AND (bPrevious.docnr EQ cDoc OR bPrevious.docnr EQ REPLACE(cDoc, ".":u, ",":u))
            AND (bPrevious.beweging EQ "V":u OR bPrevious.beweging EQ "A":u) NO-LOCK USE-INDEX artlog-x1 NO-ERROR.
        IF NOT plRelease AND (NOT AVAILABLE bPrevious OR bPrevious.beweging NE "V":u) THEN RETURN.
        FIND bArt WHERE bArt.artnr EQ bRap.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bArt THEN UNDO, THROW NEW AppError("Artikel is in gebruik.":u, 409).
        IF plRelease AND (NOT AVAILABLE bArt OR bArt.stock NE TRUE) THEN RETURN.
        IF NOT AVAILABLE bArt THEN
            UNDO, THROW NEW AppError("Het artikel van de oorspronkelijke HER-boeking bestaat niet meer.":u, 409).
        IF plRelease AND AVAILABLE bPrevious AND bPrevious.beweging EQ "V":u THEN
            UNDO, THROW NEW AppError("Er bestaat al een niet-gecompenseerde HER-boeking voor dit rapport.":u, 409).
        IF plRelease AND (bRap.aantal EQ ? OR bRap.aantal LE 0 OR bArt.aantal EQ ?) THEN
            UNDO, THROW NEW AppError("Ongeldig voorraadaantal voor vrijgave.":u, 409).
        IF NOT plRelease AND (bPrevious.aantal EQ ? OR bPrevious.aantal GE 0 OR bArt.aantal EQ ?) THEN
            UNDO, THROW NEW AppError("De oorspronkelijke HER-boeking kan niet worden gecompenseerd.":u, 409).
        dDelta = IF plRelease THEN - bRap.aantal ELSE - bPrevious.aantal.

        FIND LAST bLast WHERE bLast.artnr EQ bRap.artnr NO-LOCK USE-INDEX artlog-x1 NO-ERROR.
        FIND bCurrency WHERE bCurrency.kode EQ bArt.munt NO-LOCK NO-ERROR.
        iLijn = IF AVAILABLE bLast THEN bLast.lijnnr + 1 ELSE 1.
        bArt.aantal = bArt.aantal + dDelta.
        CREATE bLog.
        ASSIGN bLog.artnr = bRap.artnr bLog.lijnnr = iLijn
               bLog.datum = TODAY bLog.uur = STRING(TIME, "HH:MM:SS":u)
               bLog.omschr = bRap.omschr bLog.kllev = bRap.klnr bLog.naam = bRap.naam
               bLog.beweging = (IF plRelease THEN "V":u ELSE "A":u)
               bLog.aprijs = bArt.aprijs bLog.munt = bArt.munt
               bLog.koers = (IF AVAILABLE bCurrency THEN bCurrency.koers ELSE 1)
               bLog.id = pcUser bLog.docnr = cDoc bLog.aantal = dDelta
               bLog.stock = bArt.aantal + bArt.gereserveerd + bArt.winkel
               bLog.opm = (IF plRelease THEN "":u ELSE "ANNULATIE":u).
        RELEASE bLog.
        RELEASE bArt.
    END METHOD.

    METHOD PUBLIC JsonObject RapportActie(INPUT piRapnr AS INTEGER, INPUT pcAction AS CHARACTER,
            INPUT poBody AS JsonObject, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bRap FOR herstel.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        RequireWrite().
        DO TRANSACTION:
            FindForWrite(piRapnr, BUFFER bRap).
            CASE pcAction:
                WHEN "vrijgeven":u THEN DO:
                    IF bRap.stempel NE "O":u THEN
                        UNDO, THROW NEW AppError("Alleen een open rapport kan worden vrijgegeven.":u, 409).
                    BookStock(BUFFER bRap, TRUE, pcUser).
                    bRap.stempel = "V":u.
                END.
                WHEN "annuleren":u THEN DO:
                    IF bRap.stempel NE "V":u THEN
                        UNDO, THROW NEW AppError("Alleen een vrijgegeven rapport kan worden geannuleerd.":u, 409).
                    BookStock(BUFFER bRap, FALSE, pcUser).
                    bRap.stempel = "O":u.
                END.
                WHEN "sluiten":u THEN DO:
                    IF bRap.stempel NE "O":u AND bRap.stempel NE "V":u THEN
                        UNDO, THROW NEW AppError("Alleen een open of vrijgegeven rapport kan worden gesloten.":u, 409).
                    ASSIGN bRap.stempel = "D":u bRap.datum-afsluiting = TODAY.
                    IF poBody:Has("datumAfsluiting":u) THEN bRap.datum-afsluiting = poBody:GetDate("datumAfsluiting":u).
                    IF bRap.datum-afsluiting EQ ? THEN bRap.datum-afsluiting = TODAY.
                    IF poBody:Has("afsluitOpm":u) THEN bRap.afsluit-opm = poBody:GetCharacter("afsluitOpm":u).
                END.
                WHEN "heropenen":u THEN DO:
                    IF bRap.stempel NE "D":u THEN
                        UNDO, THROW NEW AppError("Alleen een gesloten rapport kan worden heropend.":u, 409).
                    ASSIGN bRap.stempel = "V":u bRap.datum-afsluiting = ?.
                END.
                OTHERWISE UNDO, THROW NEW AppError("Onbekende herstelactie.":u, 404).
            END CASE.
            oResult = RapportJson(BUFFER bRap).
            RELEASE bRap.
        END.
        RETURN oResult.

        CATCH oError AS SysError:
            TranslateDuplicate(oError).
        END CATCH.
    END METHOD.

    METHOD PUBLIC VOID DeleteRapport(INPUT piRapnr AS INTEGER):
        DEFINE BUFFER bRap FOR herstel.
        DEFINE BUFFER bLog FOR artlog.
        DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.
        RequireWrite().
        DO TRANSACTION:
            FindForWrite(piRapnr, BUFFER bRap).
            IF bRap.stempel NE "O":u AND bRap.stempel NE "D":u THEN
                UNDO, THROW NEW AppError("Alleen een open of gesloten rapport kan worden verwijderd.":u, 409).
            cDoc = ArtlogDocnr:Format("HER":u, piRapnr).
            IF CAN-FIND(FIRST bLog WHERE bLog.docnr EQ cDoc OR bLog.docnr EQ REPLACE(cDoc, ".":u, ",":u)) THEN
                UNDO, THROW NEW AppError("Een rapport met HER-voorraadhistoriek kan niet worden verwijderd.":u, 409).
            DELETE bRap.
        END.
    END METHOD.

END CLASS.
