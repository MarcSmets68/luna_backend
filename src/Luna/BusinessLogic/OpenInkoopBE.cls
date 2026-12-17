USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.OpenInkoopBE:

    METHOD PUBLIC JsonObject GetOverzicht(
        INPUT pcMode AS CHARACTER, INPUT piLevnr AS INTEGER,
        INPUT pdVan AS DATE, INPUT pdTot AS DATE, INPUT pcArtnr AS CHARACTER):

        DEFINE BUFFER bOrder FOR order.
        DEFINE BUFFER bLijn FOR ordlijn.
        DEFINE BUFFER bLever FOR lever.
        DEFINE VARIABLE lOpen AS LOGICAL NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE aLeveranciers AS JsonArray NO-UNDO.
        DEFINE VARIABLE oLeverancier AS JsonObject NO-UNDO.
        DEFINE VARIABLE aRegels AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRegel AS JsonObject NO-UNDO.
        DEFINE VARIABLE dBedrag AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE cMunt AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lGemengdeMunt AS LOGICAL NO-UNDO.

        ASSIGN lOpen = (pcMode EQ "open":u)
               aLeveranciers = NEW JsonArray().

        FOR EACH bOrder NO-LOCK
            WHERE (bOrder.stempel EQ "V":u OR bOrder.stempel EQ "B":u)
              AND (piLevnr EQ 0 OR bOrder.levnr EQ piLevnr)
              AND (pdVan EQ ? OR bOrder.datum GE pdVan)
              AND (pdTot EQ ? OR bOrder.datum LE pdTot)
            BREAK BY bOrder.levnr BY bOrder.ordnr:

            IF FIRST-OF(bOrder.levnr) THEN
            DO:
                FIND FIRST bLever NO-LOCK WHERE bLever.levnr EQ bOrder.levnr NO-ERROR.
                ASSIGN oLeverancier = NEW JsonObject()
                       aRegels = NEW JsonArray()
                       dTotaal = 0
                       cMunt = ?
                       lGemengdeMunt = FALSE.
                oLeverancier:Add("levnr":u, bOrder.levnr).
                oLeverancier:Add("naam":u, IF AVAILABLE bLever THEN TRIM(bLever.naam) ELSE ?).
                oLeverancier:Add("regels":u, aRegels).
            END.

            FOR EACH bLijn NO-LOCK
                WHERE bLijn.ordnr EQ bOrder.ordnr
                  AND bLijn.stemp NE "D":u
                  AND bLijn.artnr NE "":u
                  AND (pcArtnr EQ "":u OR bLijn.artnr EQ pcArtnr)
                BY bLijn.lijnnr:

                IF NOT lOpen AND (bLijn.te-leveren GT 0) NE TRUE THEN NEXT.

                oRegel = NEW JsonObject().
                oRegel:Add("ordnr":u, bOrder.ordnr).
                oRegel:Add("lijnnr":u, bLijn.lijnnr).
                oRegel:Add("artnr":u, bLijn.artnr).
                oRegel:Add("omschrijving":u, bLijn.omschr).
                oRegel:Add("besteldatum":u, bOrder.datum).
                oRegel:Add("leverdatum":u, bLijn.lev-dat).
                oRegel:Add("teLeveren":u, bLijn.te-leveren).

                IF lOpen THEN
                DO:
                    ASSIGN dBedrag = bLijn.te-leveren * (bLijn.vprijs * (1 - (bLijn.korting / 100)))
                           dTotaal = dTotaal + dBedrag.
                    IF aRegels:Length EQ 0 THEN cMunt = bOrder.munt.
                    ELSE IF cMunt NE bOrder.munt THEN lGemengdeMunt = TRUE.
                    oRegel:Add("prijs":u, bLijn.vprijs).
                    oRegel:Add("korting":u, bLijn.korting).
                    oRegel:Add("bedrag":u, dBedrag).
                    oRegel:Add("munt":u, bOrder.munt).
                END.

                aRegels:Add(oRegel).
            END.

            IF LAST-OF(bOrder.levnr) THEN
            DO:
                IF lOpen THEN
                DO:
                    oLeverancier:Add("totaal":u, dTotaal).
                    oLeverancier:Add("munt":u, IF lGemengdeMunt THEN ? ELSE cMunt).
                    oLeverancier:Add("gemengdeMunt":u, lGemengdeMunt).
                END.
                IF lOpen OR aRegels:Length GT 0 THEN aLeveranciers:Add(oLeverancier).
            END.
        END.

        oResult = NEW JsonObject().
        oResult:Add("leveranciers":u, aLeveranciers).
        RETURN oResult.
    END METHOD.

END CLASS.
