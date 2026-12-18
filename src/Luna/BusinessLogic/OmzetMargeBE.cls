USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.OmzetMargeBE:

    METHOD PRIVATE CHARACTER DecimalText(INPUT pdValue AS DECIMAL):
        RETURN REPLACE(TRIM(STRING(pdValue, "->>>>>>>>>>>>>>>>>>>>>>>>9.9999999999":u)),
                       SESSION:NUMERIC-DECIMAL-POINT, ".":u).
    END METHOD.

    METHOD PRIVATE VOID AddBedragen(INPUT poObject AS JsonObject,
                                   INPUT pdAantal AS DECIMAL,
                                   INPUT pdOmzet AS DECIMAL,
                                   INPUT pdKost AS DECIMAL,
                                   INPUT plMargeOpAankoop AS LOGICAL):
        DEFINE VARIABLE dBasis AS DECIMAL NO-UNDO.

        dBasis = IF plMargeOpAankoop THEN pdKost ELSE pdOmzet.
        poObject:Add("aantal":u, DecimalText(pdAantal)).
        poObject:Add("omzet":u, DecimalText(pdOmzet)).
        poObject:Add("kost":u, DecimalText(pdKost)).
        poObject:Add("marge":u, DecimalText(pdOmzet - pdKost)).
        poObject:Add("margePct":u, DecimalText(
            IF dBasis EQ 0 THEN 0
            ELSE IF plMargeOpAankoop THEN (pdOmzet / pdKost) * 100 - 100
            ELSE ((pdOmzet - pdKost) / pdOmzet) * 100)).
    END METHOD.

    METHOD PUBLIC JsonObject GetOverzicht(INPUT pdVan AS DATE, INPUT pdTot AS DATE,
                                          INPUT piKlnr AS INTEGER, INPUT pcVrtgw AS CHARACTER,
                                          INPUT pcVoorzetsel AS CHARACTER, INPUT pcGroepen AS CHARACTER,
                                          INPUT plMargeOpAankoop AS LOGICAL):
        DEFINE BUFFER bFactuur FOR factuur.
        DEFINE BUFFER bLijn FOR faclijn.
        DEFINE BUFFER bSub FOR faclijn.
        DEFINE BUFFER bDubbel FOR faclijn.
        DEFINE BUFFER bArtikel FOR artikel.

        DEFINE VARIABLE oResponse AS JsonObject NO-UNDO.
        DEFINE VARIABLE oTotals AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE aRows AS JsonArray NO-UNDO.
        DEFINE VARIABLE aWarnings AS JsonArray NO-UNDO.
        DEFINE VARIABLE cWarning AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cMunt AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iSign AS INTEGER NO-UNDO.
        DEFINE VARIABLE dFactor AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKorting AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dOmzet AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKost AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaalAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaalOmzet AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaalKost AS DECIMAL NO-UNDO.

        IF pdVan EQ ? OR pdTot EQ ? OR pdVan GT pdTot OR pdTot - pdVan GE 366 THEN
            UNDO, THROW NEW AppError("Kies een geldige periode van maximaal 366 dagen.":u, 400).

        aRows = NEW JsonArray().
        aWarnings = NEW JsonArray().

        Facturen:
        FOR EACH bFactuur FIELDS(facnr datum stempel klnr vrtgw type naam munt)
            WHERE bFactuur.datum GE pdVan AND bFactuur.datum LE pdTot
              AND bFactuur.stempel NE "0":u
              AND (piKlnr EQ 0 OR bFactuur.klnr EQ piKlnr)
              AND (pcVrtgw EQ "":u OR bFactuur.vrtgw EQ pcVrtgw)
            NO-LOCK USE-INDEX factuur-x4:

            FOR EACH bLijn FIELDS(lijnnr artnr omschr kolomtitel infolijn subtotaal groepnr aantal aprijs vprijs korting)
                WHERE bLijn.facnr EQ bFactuur.facnr
                  AND bLijn.artnr NE "":u AND bLijn.kolomtitel NE TRUE
                  AND bLijn.infolijn NE TRUE AND bLijn.subtotaal NE TRUE
                  AND (pcVoorzetsel EQ "":u OR bLijn.artnr BEGINS pcVoorzetsel)
                NO-LOCK:

                FIND bArtikel WHERE bArtikel.artnr EQ bLijn.artnr NO-LOCK NO-ERROR.
                IF NOT AVAILABLE bArtikel OR bArtikel.groep EQ ? THEN
                    cWarning = "Artikel of artikelgroep ontbreekt":u.
                IF cWarning EQ "":u AND pcGroepen NE "":u AND LOOKUP(bArtikel.groep, pcGroepen) EQ 0 THEN NEXT.

                IF cWarning EQ "":u THEN DO:
                    IF bLijn.kolomtitel EQ ? OR bLijn.infolijn EQ ? OR bLijn.subtotaal EQ ? THEN
                        cWarning = "Onbekend regeltype (kolomtitel, infolijn of subtotaal)":u.
                    ELSE IF bFactuur.type EQ ? OR bFactuur.stempel EQ ? OR bLijn.groepnr EQ ?
                        OR bLijn.aantal EQ ? OR bLijn.aprijs EQ ? OR bLijn.vprijs EQ ? THEN
                        cWarning = "Onbekende bronwaarde voor omzet of kost":u.
                    ELSE IF bFactuur.munt EQ ? OR TRIM(bFactuur.munt) EQ "":u
                        OR (cMunt NE "":u AND cMunt NE bFactuur.munt) THEN
                        cWarning = "Onbekende of gemengde valuta":u.
                END.

                IF cWarning EQ "":u THEN DO:
                    ASSIGN dFactor = 1 dKorting = bLijn.korting.
                    IF bLijn.groepnr NE 0 THEN DO:
                        FIND FIRST bSub
                            WHERE bSub.facnr EQ bFactuur.facnr
                              AND bSub.groepnr EQ bLijn.groepnr AND bSub.subtotaal EQ TRUE NO-LOCK NO-ERROR.
                        IF CAN-FIND(FIRST bDubbel WHERE bDubbel.facnr EQ bFactuur.facnr
                            AND bDubbel.groepnr EQ bLijn.groepnr AND bDubbel.subtotaal EQ ?) THEN
                            cWarning = "Onbekende subtotaalaanduiding voor dezelfde groep":u.
                        ELSE IF AVAILABLE bSub THEN DO:
                            IF CAN-FIND(FIRST bDubbel WHERE bDubbel.facnr EQ bFactuur.facnr
                                AND bDubbel.groepnr EQ bLijn.groepnr AND bDubbel.subtotaal EQ TRUE
                                AND bDubbel.lijnnr NE bSub.lijnnr) THEN
                                cWarning = "Meerdere subtotalen voor dezelfde groep":u.
                            ELSE
                                ASSIGN dFactor = bSub.aantal
                                       dKorting = IF bSub.korting NE 0 THEN bSub.korting ELSE bLijn.korting.
                        END.
                    END.
                    IF cWarning EQ "":u AND (dFactor EQ ? OR dKorting EQ ?) THEN
                        cWarning = "Onbekend aantal of korting":u.
                END.

                IF cWarning NE "":u THEN DO:
                    aWarnings:Add(SUBSTITUTE("&1 (document &2, regel &3).":u,
                        cWarning, bFactuur.facnr, bLijn.lijnnr)).
                    LEAVE Facturen.
                END.

                ASSIGN
                    cMunt = bFactuur.munt
                    iSign = IF bFactuur.type THEN 1 ELSE -1
                    dAantal = (bLijn.aantal * dFactor) * iSign
                    dOmzet = ((bLijn.aantal * dFactor) * (bLijn.vprijs * (1 - (dKorting / 100)))) * iSign
                    dKost = ((bLijn.aantal * dFactor) * bLijn.aprijs) * iSign
                    dTotaalAantal = dTotaalAantal + dAantal
                    dTotaalOmzet = dTotaalOmzet + dOmzet
                    dTotaalKost = dTotaalKost + dKost.

                oRow = NEW JsonObject().
                oRow:Add("facnr":u, bFactuur.facnr).
                oRow:Add("lijnnr":u, bLijn.lijnnr).
                oRow:Add("datum":u, bFactuur.datum).
                oRow:Add("creditnota":u, NOT bFactuur.type).
                oRow:Add("klnr":u, bFactuur.klnr).
                oRow:Add("naam":u, bFactuur.naam).
                oRow:Add("vrtgw":u, bFactuur.vrtgw).
                oRow:Add("artnr":u, bLijn.artnr).
                oRow:Add("omschrijving":u, bLijn.omschr).
                oRow:Add("groep":u, bArtikel.groep).
                AddBedragen(oRow, dAantal, dOmzet, dKost, plMargeOpAankoop).
                aRows:Add(oRow).
            END.
        END.

        oResponse = NEW JsonObject().
        oResponse:Add("exactTotaal":u, aWarnings:Length EQ 0).
        oResponse:Add("waarschuwingen":u, aWarnings).
        IF aWarnings:Length EQ 0 THEN DO:
            oTotals = NEW JsonObject().
            AddBedragen(oTotals, dTotaalAantal, dTotaalOmzet, dTotaalKost, TRUE).
            oResponse:Add("totalen":u, oTotals).
            oResponse:Add("regels":u, aRows).
            oResponse:Add("munt":u, cMunt).
        END.
        ELSE DO:
            oResponse:AddNull("totalen":u).
            oResponse:Add("regels":u, NEW JsonArray()).
            oResponse:AddNull("munt":u).
        END.
        RETURN oResponse.
    END METHOD.

END CLASS.
