USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.KlantorderOverzichtBE:

    DEFINE PRIVATE VARIABLE aItems AS JsonArray NO-UNDO.
    DEFINE PRIVATE VARIABLE aGroepen AS JsonArray NO-UNDO.
    DEFINE PRIVATE VARIABLE iAantal AS INTEGER NO-UNDO.
    DEFINE PRIVATE VARIABLE dTotaal AS DECIMAL NO-UNDO.
    DEFINE PRIVATE VARIABLE iSkip AS INT64 NO-UNDO.
    DEFINE PRIVATE VARIABLE iSize AS INTEGER NO-UNDO.
    DEFINE PRIVATE VARIABLE lAlles AS LOGICAL NO-UNDO.

    METHOD PUBLIC JsonObject GetOverzicht(INPUT pcMode AS CHARACTER, INPUT piKlnr AS INTEGER,
        INPUT pdVan AS DATE, INPUT pdTot AS DATE, INPUT pcWijze AS CHARACTER,
        INPUT pcVoorzetsel AS CHARACTER, INPUT plGevalideerd AS LOGICAL,
        INPUT piPage AS INTEGER, INPUT piSize AS INTEGER, INPUT plAlles AS LOGICAL):

        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        ASSIGN
            aItems = NEW JsonArray()
            aGroepen = NEW JsonArray()
            iAantal = 0
            dTotaal = 0
            iSkip = INT64(piPage - 1) * piSize
            iSize = piSize
            lAlles = plAlles.

        CASE pcMode:
            WHEN "open":u THEN LeesOpen(piKlnr, pcWijze, pcVoorzetsel).
            WHEN "levertijden":u THEN LeesLevertijden(piKlnr, pdTot, pcWijze).
            WHEN "nog-af-te-halen":u THEN LeesAfhalen(piKlnr, pdVan, pdTot).
            WHEN "te-factureren":u THEN LeesFactureren(piKlnr, pdVan, pdTot, plGevalideerd).
        END CASE.

        oResult = NEW JsonObject().
        oResult:Add("items":u, aItems).
        oResult:Add("groepen":u, aGroepen).
        oResult:Add("aantal":u, iAantal).
        IF pcMode EQ "levertijden":u THEN oResult:AddNull("totaal":u).
        ELSE oResult:Add("totaal":u, dTotaal).
        oResult:Add("hasMore":u, NOT lAlles AND iAantal GT iSkip + iSize).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE LOGICAL NeemRij():
        iAantal = iAantal + 1.
        RETURN lAlles OR (iAantal GT iSkip AND iAantal LE iSkip + iSize).
    END METHOD.

    METHOD PRIVATE DECIMAL Lijnbedrag(INPUT pdAantal AS DECIMAL, INPUT pdPrijs AS DECIMAL,
        INPUT pdKorting AS DECIMAL):
        RETURN pdAantal * (pdPrijs * (1 - pdKorting / 100)).
    END METHOD.

    METHOD PRIVATE JsonObject Rij(INPUT pcGroep AS CHARACTER, INPUT piKlnr AS INTEGER, INPUT pcNaam AS CHARACTER):
        DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
        oRij = NEW JsonObject().
        oRij:Add("groep":u, pcGroep).
        oRij:Add("klnr":u, piKlnr).
        oRij:Add("naam":u, pcNaam).
        RETURN oRij.
    END METHOD.

    METHOD PRIVATE VOID VoegGroepToe(INPUT pcGroep AS CHARACTER, INPUT pdBedrag AS DECIMAL):
        DEFINE VARIABLE oGroep AS JsonObject NO-UNDO.
        oGroep = NEW JsonObject().
        oGroep:Add("groep":u, pcGroep).
        oGroep:Add("totaal":u, pdBedrag).
        aGroepen:Add(oGroep).
        dTotaal = dTotaal + pdBedrag.
    END METHOD.

    METHOD PRIVATE VOID LeesOpen(INPUT piKlnr AS INTEGER, INPUT pcWijze AS CHARACTER,
        INPUT pcVoorzetsel AS CHARACTER):
        DEFINE BUFFER bPrefix FOR bonlijn.
        DEFINE BUFFER bInkoop FOR ordlijn.
        DEFINE BUFFER bBestelling FOR order.
        DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
        DEFINE VARIABLE cGroep AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dBedrag AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dGroep AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iBegin AS INTEGER NO-UNDO.

        FOR EACH bon NO-LOCK
            WHERE (bon.stempel EQ "V":u OR bon.stempel EQ "B":u)
              AND (piKlnr EQ 0 OR bon.klnr EQ piKlnr)
              AND (pcWijze EQ "":u OR bon.plaatsing-wijze EQ pcWijze)
            BY bon.bonnr:

            IF pcVoorzetsel NE "":u AND NOT CAN-FIND(FIRST bPrefix
                WHERE bPrefix.bonnr EQ bon.bonnr AND bPrefix.artnr BEGINS pcVoorzetsel) THEN NEXT.

            ASSIGN cGroep = STRING(bon.bonnr) dGroep = 0 iBegin = iAantal.
            FOR EACH bonlijn NO-LOCK WHERE bonlijn.bonnr EQ bon.bonnr
                AND bonlijn.te-leveren NE 0 AND bonlijn.stempel NE "D":u
                AND bonlijn.artnr NE "":u AND bonlijn.kolomtitel EQ FALSE
                AND bonlijn.infolijn EQ FALSE AND bonlijn.subtotaal EQ FALSE
                USE-INDEX bonlijn-x1:

                dBedrag = Lijnbedrag(bonlijn.te-leveren, bonlijn.vprijs, bonlijn.korting).
                dGroep = dGroep + dBedrag.
                IF NOT NeemRij() THEN NEXT.

                oRij = Rij(cGroep, bon.klnr, bon.naam).
                oRij:Add("bonnr":u, bon.bonnr).
                oRij:Add("lijnnr":u, bonlijn.lijnnr).
                oRij:Add("datum":u, bon.datum).
                oRij:Add("levDatum":u, bonlijn.lev-dat).
                oRij:Add("artnr":u, bonlijn.artnr).
                oRij:Add("omschrijving":u, bonlijn.omschr).
                oRij:Add("teLeveren":u, bonlijn.te-leveren).
                oRij:Add("prijs":u, bonlijn.vprijs).
                oRij:Add("bedrag":u, dBedrag).
                IF bonlijn.besteld GT 0 THEN DO:
                    FIND FIRST bInkoop NO-LOCK WHERE bInkoop.bonnr EQ bon.bonnr
                        AND bInkoop.blijnnr EQ bonlijn.lijnnr USE-INDEX ordlijn-x4 NO-ERROR.
                    IF AVAILABLE bInkoop THEN DO:
                        FIND FIRST bBestelling NO-LOCK WHERE bBestelling.ordnr EQ bInkoop.ordnr NO-ERROR.
                        IF AVAILABLE bBestelling THEN DO:
                            oRij:Add("ordnr":u, bBestelling.ordnr).
                            oRij:Add("referentie":u, bBestelling.u-ref).
                        END.
                    END.
                END.
                aItems:Add(oRij).
            END.
            IF iAantal GT iBegin THEN VoegGroepToe(cGroep, dGroep).
        END.
    END METHOD.

    METHOD PRIVATE VOID LeesLevertijden(INPUT piKlnr AS INTEGER, INPUT pdTot AS DATE, INPUT pcWijze AS CHARACTER):
        DEFINE BUFFER bBestelling FOR order.
        DEFINE QUERY qLevertijden FOR bonlijn, bon, artikel, ordlijn.
        DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
        DEFINE VARIABLE cGroep AS CHARACTER NO-UNDO.

        OPEN QUERY qLevertijden FOR EACH bonlijn WHERE bonlijn.besteld NE 0
                AND (pdTot EQ ? OR bonlijn.lev-dat LE pdTot) NO-LOCK,
            FIRST bon WHERE bon.bonnr EQ bonlijn.bonnr
                AND (piKlnr EQ 0 OR bon.klnr EQ piKlnr)
                AND (pcWijze EQ "":u OR bon.plaatsing-wijze EQ pcWijze) NO-LOCK,
            FIRST artikel WHERE artikel.artnr EQ bonlijn.artnr OUTER-JOIN NO-LOCK,
            FIRST ordlijn WHERE ordlijn.bonnr EQ bonlijn.bonnr
                AND ordlijn.blijnnr EQ bonlijn.lijnnr OUTER-JOIN NO-LOCK
            BY artikel.levnr BY ordlijn.ordnr BY bonlijn.bonnr BY bonlijn.lijnnr.

        REPEAT:
            GET NEXT qLevertijden.
            IF QUERY-OFF-END("qLevertijden":u) THEN LEAVE.
            IF NOT NeemRij() THEN NEXT.
            cGroep = IF AVAILABLE artikel THEN STRING(artikel.levnr) ELSE "":u.
            oRij = Rij(cGroep, bon.klnr, bon.naam).
            oRij:Add("bonnr":u, bon.bonnr).
            oRij:Add("lijnnr":u, bonlijn.lijnnr).
            oRij:Add("levDatum":u, bonlijn.lev-dat).
            oRij:Add("artnr":u, bonlijn.artnr).
            oRij:Add("omschrijving":u, bonlijn.omschr).
            oRij:Add("teLeveren":u, bonlijn.te-leveren).
            oRij:Add("besteld":u, bonlijn.besteld).
            oRij:Add("opvolging":u, bonlijn.opvolging).
            IF AVAILABLE artikel THEN oRij:Add("levnr":u, artikel.levnr).
            IF AVAILABLE ordlijn THEN DO:
                oRij:Add("ordnr":u, ordlijn.ordnr).
                FIND FIRST bBestelling NO-LOCK WHERE bBestelling.ordnr EQ ordlijn.ordnr NO-ERROR.
                IF AVAILABLE bBestelling THEN oRij:Add("referentie":u, bBestelling.u-ref).
            END.
            aItems:Add(oRij).
        END.
        CLOSE QUERY qLevertijden.
    END METHOD.

    METHOD PRIVATE VOID LeesAfhalen(INPUT piKlnr AS INTEGER, INPUT pdVan AS DATE, INPUT pdTot AS DATE):
        DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
        DEFINE VARIABLE aBonnen AS JsonArray NO-UNDO.
        DEFINE VARIABLE cGroep AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dGroep AS DECIMAL NO-UNDO.

        FOR EACH pakbon NO-LOCK WHERE pakbon.afgehaald EQ FALSE AND pakbon.stempel NE "D":u
            AND (piKlnr EQ 0 OR pakbon.klnr EQ piKlnr)
            AND (pdVan EQ ? OR pakbon.datum GE pdVan)
            AND (pdTot EQ ? OR pakbon.datum LE pdTot)
            BREAK BY pakbon.klnr BY pakbon.paknr:

            cGroep = STRING(pakbon.klnr).
            IF FIRST-OF(pakbon.klnr) THEN dGroep = 0.
            dGroep = dGroep + pakbon.b-bedrag.
            IF NeemRij() THEN DO:
                oRij = Rij(cGroep, pakbon.klnr, pakbon.naam).
                oRij:Add("paknr":u, pakbon.paknr).
                oRij:Add("datum":u, pakbon.datum).
                oRij:Add("referentie":u, pakbon.u-ref).
                oRij:Add("bedrag":u, pakbon.b-bedrag).
                aBonnen = NEW JsonArray().
                FOR EACH paklijn NO-LOCK WHERE paklijn.paknr EQ pakbon.paknr
                    AND paklijn.stempel NE "D":u AND paklijn.bonnr GT 0
                    BREAK BY paklijn.bonnr:
                    IF FIRST-OF(paklijn.bonnr) THEN aBonnen:Add(paklijn.bonnr).
                END.
                oRij:Add("bonnrs":u, aBonnen).
                aItems:Add(oRij).
            END.
            IF LAST-OF(pakbon.klnr) THEN VoegGroepToe(cGroep, dGroep).
        END.
    END METHOD.

    METHOD PRIVATE VOID LeesFactureren(INPUT piKlnr AS INTEGER, INPUT pdVan AS DATE, INPUT pdTot AS DATE,
        INPUT plGevalideerd AS LOGICAL):
        DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
        DEFINE VARIABLE cGroep AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dGroep AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dBedrag AS DECIMAL NO-UNDO.

        /* LstTeFact.w spells the optional dynamic predicate "validate"; the schema field is "validatie". */
        FOR EACH pakbon NO-LOCK WHERE (pakbon.stempel EQ "V":u OR pakbon.stempel EQ "B":u)
            AND (NOT plGevalideerd OR pakbon.validatie EQ TRUE)
            AND (piKlnr EQ 0 OR pakbon.klnr EQ piKlnr)
            AND (pdVan EQ ? OR pakbon.datum GE pdVan)
            AND (pdTot EQ ? OR pakbon.datum LE pdTot)
            BREAK BY pakbon.naam BY pakbon.paknr:

            IF FIRST-OF(pakbon.naam) THEN
                ASSIGN cGroep = IF pakbon.naam EQ ? THEN "":u ELSE pakbon.naam
                       dGroep = 0.
            FOR EACH paklijn NO-LOCK WHERE paklijn.paknr EQ pakbon.paknr
                AND paklijn.stempel NE "D":u AND paklijn.subtotaal EQ FALSE:

                dBedrag = Lijnbedrag(paklijn.te-leveren, paklijn.vprijs, paklijn.korting).
                dGroep = dGroep + dBedrag.
                IF NOT NeemRij() THEN NEXT.

                oRij = Rij(cGroep, pakbon.klnr, pakbon.naam).
                oRij:Add("paknr":u, pakbon.paknr).
                IF paklijn.bonnr GT 0 THEN oRij:Add("bonnr":u, paklijn.bonnr).
                oRij:Add("lijnnr":u, paklijn.lijnnr).
                oRij:Add("datum":u, pakbon.datum).
                oRij:Add("artnr":u, paklijn.artnr).
                oRij:Add("omschrijving":u, paklijn.omschr).
                oRij:Add("teLeveren":u, paklijn.te-leveren).
                oRij:Add("prijs":u, paklijn.vprijs).
                oRij:Add("bedrag":u, dBedrag).
                aItems:Add(oRij).
            END.
            IF LAST-OF(pakbon.naam) THEN VoegGroepToe(cGroep, dGroep).
        END.
    END METHOD.
END CLASS.
