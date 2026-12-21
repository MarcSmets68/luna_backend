USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.RecupelAangifteBE:

    DEFINE PRIVATE TEMP-TABLE ttLijn NO-UNDO
        FIELD richting              AS CHARACTER
        FIELD categorie             AS CHARACTER
        FIELD categorieOmschrijving AS CHARACTER
        FIELD artnr                 AS CHARACTER
        FIELD omschrijving          AS CHARACTER
        FIELD facnr                 AS INTEGER
        FIELD datum                 AS DATE
        FIELD land                  AS CHARACTER
        FIELD creditnota            AS LOGICAL
        FIELD klnr                  AS INTEGER
        FIELD naam                  AS CHARACTER
        FIELD aantal                AS DECIMAL
        FIELD recupel               AS DECIMAL
        INDEX idxKey IS PRIMARY UNIQUE richting artnr facnr
        INDEX idxCat richting categorie artnr facnr.

    METHOD PRIVATE CHARACTER DecimalText(INPUT pdValue AS DECIMAL):
        RETURN REPLACE(TRIM(STRING(pdValue, "->>>>>>>>>>>>>>>>>>>>>>>>9.9999999999":u)),
                       SESSION:NUMERIC-DECIMAL-POINT, ".":u).
    END METHOD.

    METHOD PRIVATE VOID AddWarning(INPUT paWarnings AS JsonArray, INPUT pcWarning AS CHARACTER):
        DEFINE VARIABLE iIdx AS INTEGER NO-UNDO.

        DO iIdx = 1 TO paWarnings:Length:
            IF paWarnings:GetCharacter(iIdx) EQ pcWarning THEN RETURN.
        END.
        paWarnings:Add(pcWarning).
    END METHOD.

    METHOD PRIVATE JsonObject BuildSectie(INPUT pcRichting AS CHARACTER, OUTPUT pdTotRecupel AS DECIMAL):
        DEFINE VARIABLE oSectie       AS JsonObject NO-UNDO.
        DEFINE VARIABLE oCat          AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRow          AS JsonObject NO-UNDO.
        DEFINE VARIABLE oTotaal       AS JsonObject NO-UNDO.
        DEFINE VARIABLE aCategorieen  AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aRegels       AS JsonArray  NO-UNDO.
        DEFINE VARIABLE cCatOmschr    AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE iCatRegels    AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iTotRegels    AS INTEGER    NO-UNDO.
        DEFINE VARIABLE dCatAantal    AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dCatRecupel   AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dTotAantal    AS DECIMAL    NO-UNDO.

        aCategorieen = NEW JsonArray().
        aRegels = NEW JsonArray().
        pdTotRecupel = 0.

        FOR EACH ttLijn WHERE ttLijn.richting EQ pcRichting NO-LOCK
            BREAK BY ttLijn.categorie BY ttLijn.artnr BY ttLijn.facnr:

            IF FIRST-OF(ttLijn.categorie) THEN
                ASSIGN
                    cCatOmschr  = ttLijn.categorieOmschrijving
                    iCatRegels  = 0
                    dCatAantal  = 0
                    dCatRecupel = 0.

            ASSIGN
                iCatRegels   = iCatRegels + 1
                dCatAantal   = dCatAantal + ttLijn.aantal
                dCatRecupel  = dCatRecupel + ttLijn.recupel
                iTotRegels   = iTotRegels + 1
                dTotAantal   = dTotAantal + ttLijn.aantal
                pdTotRecupel = pdTotRecupel + ttLijn.recupel.

            oRow = NEW JsonObject().
            oRow:Add("richting":u, ttLijn.richting).
            oRow:Add("categorie":u, ttLijn.categorie).
            oRow:Add("categorieOmschrijving":u, ttLijn.categorieOmschrijving).
            oRow:Add("artnr":u, ttLijn.artnr).
            oRow:Add("omschrijving":u, ttLijn.omschrijving).
            oRow:Add("facnr":u, ttLijn.facnr).
            oRow:Add("datum":u, ttLijn.datum).
            oRow:Add("land":u, ttLijn.land).
            oRow:Add("creditnota":u, ttLijn.creditnota).
            oRow:Add("klnr":u, ttLijn.klnr).
            oRow:Add("naam":u, ttLijn.naam).
            oRow:Add("aantal":u, DecimalText(ttLijn.aantal)).
            oRow:Add("recupel":u, DecimalText(ttLijn.recupel)).
            aRegels:Add(oRow).

            IF LAST-OF(ttLijn.categorie) THEN DO:
                oCat = NEW JsonObject().
                oCat:Add("categorie":u, ttLijn.categorie).
                oCat:Add("omschrijving":u, cCatOmschr).
                oCat:Add("regels":u, iCatRegels).
                oCat:Add("aantal":u, DecimalText(dCatAantal)).
                oCat:Add("recupel":u, DecimalText(dCatRecupel)).
                aCategorieen:Add(oCat).
            END.
        END.

        oTotaal = NEW JsonObject().
        oTotaal:Add("regels":u, iTotRegels).
        oTotaal:Add("aantal":u, DecimalText(dTotAantal)).
        oTotaal:Add("recupel":u, DecimalText(pdTotRecupel)).

        oSectie = NEW JsonObject().
        oSectie:Add("categorieen":u, aCategorieen).
        oSectie:Add("regels":u, aRegels).
        oSectie:Add("totaal":u, oTotaal).
        RETURN oSectie.
    END METHOD.

    METHOD PUBLIC JsonObject GetAangifte(INPUT pdVan AS DATE, INPUT pdTot AS DATE,
                                         INPUT pcRichting AS CHARACTER, INPUT pcCategorie AS CHARACTER,
                                         INPUT pcArtnr AS CHARACTER, INPUT pcLand AS CHARACTER):
        DEFINE BUFFER bFactuur FOR factuur.
        DEFINE BUFFER bLijn    FOR faclijn.
        DEFINE BUFFER bSub     FOR faclijn.
        DEFINE BUFFER bDubbel  FOR faclijn.
        DEFINE BUFFER bVoorzet FOR lever-voorzet.
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE BUFFER bRecupel FOR recupel.

        DEFINE VARIABLE oResponse        AS JsonObject NO-UNDO.
        DEFINE VARIABLE aWarnings        AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aSkippedWarnings AS JsonArray  NO-UNDO.
        DEFINE VARIABLE iSkippedCount    AS INTEGER    NO-UNDO.
        DEFINE VARIABLE cRichting      AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cCategorie     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cArtnr         AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cLand          AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cFacLand       AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cMunt          AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cLijnRichting  AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cCatOmschr     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cWarning       AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE lStorten       AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE iSign          AS INTEGER    NO-UNDO.
        DEFINE VARIABLE dFactor        AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dRawAantal     AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dRawRecupel    AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dAantal        AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dRecupel       AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dStortenTot    AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dVorderenTot   AS DECIMAL    NO-UNDO.

        IF pdVan EQ ? OR pdTot EQ ? OR pdVan GT pdTot OR pdTot - pdVan GE 366 THEN
            UNDO, THROW NEW AppError("Kies een geldige periode van maximaal 366 dagen.":u, 400).

        ASSIGN
            cRichting  = LC(TRIM(pcRichting))
            cCategorie = TRIM(pcCategorie)
            cArtnr     = TRIM(pcArtnr)
            cLand      = CAPS(TRIM(pcLand)).

        IF cRichting EQ "":u THEN cRichting = "alle":u.
        IF LOOKUP(cRichting, "alle,storten,vorderen":u) EQ 0 THEN
            UNDO, THROW NEW AppError("Ongeldige richting - verwacht alle, storten of vorderen.":u, 400).

        EMPTY TEMP-TABLE ttLijn.
        aWarnings = NEW JsonArray().
        aSkippedWarnings = NEW JsonArray().

        Facturen:
        FOR EACH bFactuur FIELDS(facnr datum land type klnr naam munt)
            WHERE bFactuur.datum GE pdVan AND bFactuur.datum LE pdTot
            NO-LOCK USE-INDEX factuur-x4:

            IF bFactuur.land EQ ? OR TRIM(bFactuur.land) EQ "":u THEN DO:
                IF CAN-FIND(FIRST bLijn
                    WHERE bLijn.facnr EQ bFactuur.facnr
                      AND bLijn.artnr NE "":u
                      AND (cArtnr EQ "":u OR bLijn.artnr BEGINS cArtnr)
                    NO-LOCK) THEN DO:
                    AddWarning(aWarnings, SUBSTITUTE("Landcode ontbreekt op document &1.":u, bFactuur.facnr)).
                    IF aWarnings:Length GE 20 THEN LEAVE Facturen.
                END.
                NEXT Facturen.
            END.

            cFacLand = CAPS(TRIM(bFactuur.land)).
            IF cLand NE "":u AND cFacLand NE cLand THEN NEXT Facturen.

            lStorten = (cFacLand EQ "BE":u).
            IF lStorten AND cRichting EQ "vorderen":u THEN NEXT Facturen.
            IF NOT lStorten AND cRichting EQ "storten":u THEN NEXT Facturen.

            FOR EACH bLijn FIELDS(lijnnr artnr omschr kolomtitel subtotaal groepnr aantal totaal-recupel)
                WHERE bLijn.facnr EQ bFactuur.facnr
                  AND bLijn.artnr NE "":u
                  AND bLijn.kolomtitel NE TRUE
                  AND bLijn.subtotaal NE TRUE
                NO-LOCK:

                cWarning = "":u.

                IF bLijn.kolomtitel EQ ? OR bLijn.subtotaal EQ ? THEN
                    cWarning = SUBSTITUTE("Onbekend regeltype (kolomtitel of subtotaal) (document &1, regel &2).":u,
                        bFactuur.facnr, bLijn.lijnnr).
                ELSE IF lStorten THEN DO:
                    IF bLijn.totaal-recupel EQ ? THEN
                        cWarning = SUBSTITUTE("Onbekend totaal-recupel (document &1, regel &2).":u,
                            bFactuur.facnr, bLijn.lijnnr).
                    ELSE IF bLijn.totaal-recupel EQ 0 THEN
                        NEXT.
                END.

                IF cWarning EQ "":u AND cArtnr NE "":u AND NOT (bLijn.artnr BEGINS cArtnr) THEN NEXT.

                IF cWarning EQ "":u THEN DO:
                    FIND FIRST bVoorzet
                        WHERE bVoorzet.voorzetsel NE "":u
                          AND bLijn.artnr BEGINS bVoorzet.voorzetsel
                        NO-LOCK NO-ERROR.
                    IF NOT AVAILABLE bVoorzet THEN DO:
                        iSkippedCount = iSkippedCount + 1.
                        IF aSkippedWarnings:Length LT 50 THEN
                            AddWarning(aSkippedWarnings,
                                SUBSTITUTE("Voorzetsel niet gevonden voor artikel &1 (document &2, regel &3) - artikel niet verwerkt (zoals V12).":u,
                                    bLijn.artnr, bFactuur.facnr, bLijn.lijnnr)).
                        NEXT.
                    END.
                    ELSE IF bVoorzet.buitenland EQ ? THEN
                        cWarning = SUBSTITUTE("Buitenland-aanduiding ontbreekt voor voorzetsel &1 (document &2, regel &3).":u,
                            bVoorzet.voorzetsel, bFactuur.facnr, bLijn.lijnnr).
                    ELSE IF lStorten AND NOT bVoorzet.buitenland THEN
                        NEXT.
                    ELSE IF NOT lStorten AND bVoorzet.buitenland THEN
                        NEXT.
                END.

                IF cWarning EQ "":u THEN DO:
                    FIND bArtikel WHERE bArtikel.artnr EQ bLijn.artnr NO-LOCK NO-ERROR.
                    IF NOT AVAILABLE bArtikel THEN
                        cWarning = SUBSTITUTE("Artikel &1 niet gevonden (document &2, regel &3).":u,
                            bLijn.artnr, bFactuur.facnr, bLijn.lijnnr).
                    ELSE IF bArtikel.recup-categorie EQ ? THEN
                        cWarning = SUBSTITUTE("Recupel-categorie onbekend voor artikel &1 (document &2, regel &3).":u,
                            bLijn.artnr, bFactuur.facnr, bLijn.lijnnr).
                    ELSE IF cCategorie NE "":u AND bArtikel.recup-categorie NE cCategorie THEN
                        NEXT.
                    ELSE IF NOT lStorten AND bArtikel.recupel EQ ? THEN
                        cWarning = SUBSTITUTE("Recupel-tarief onbekend voor artikel &1 (document &2, regel &3).":u,
                            bLijn.artnr, bFactuur.facnr, bLijn.lijnnr).
                END.

                IF cWarning EQ "":u THEN DO:
                    IF bFactuur.type EQ ? OR bLijn.groepnr EQ ? OR bLijn.aantal EQ ? THEN
                        cWarning = SUBSTITUTE("Onbekende bronwaarde voor documenttype, groep of aantal (document &1, regel &2).":u,
                            bFactuur.facnr, bLijn.lijnnr).
                    ELSE IF bFactuur.munt EQ ? OR TRIM(bFactuur.munt) EQ "":u
                        OR (cMunt NE "":u AND cMunt NE bFactuur.munt) THEN
                        cWarning = SUBSTITUTE("Onbekende of gemengde valuta (document &1, regel &2).":u,
                            bFactuur.facnr, bLijn.lijnnr).
                END.

                IF cWarning EQ "":u THEN DO:
                    dFactor = 1.
                    IF bLijn.groepnr NE 0 THEN DO:
                        FIND FIRST bSub
                            WHERE bSub.facnr EQ bFactuur.facnr
                              AND bSub.groepnr EQ bLijn.groepnr
                              AND bSub.subtotaal EQ TRUE
                            NO-LOCK NO-ERROR.
                        IF CAN-FIND(FIRST bDubbel
                            WHERE bDubbel.facnr EQ bFactuur.facnr
                              AND bDubbel.groepnr EQ bLijn.groepnr
                              AND bDubbel.subtotaal EQ ? NO-LOCK) THEN
                            cWarning = SUBSTITUTE("Onbekende subtotaalaanduiding voor dezelfde groep (document &1, regel &2).":u,
                                bFactuur.facnr, bLijn.lijnnr).
                        ELSE IF AVAILABLE bSub THEN DO:
                            IF CAN-FIND(FIRST bDubbel
                                WHERE bDubbel.facnr EQ bFactuur.facnr
                                  AND bDubbel.groepnr EQ bLijn.groepnr
                                  AND bDubbel.subtotaal EQ TRUE
                                  AND bDubbel.lijnnr NE bSub.lijnnr NO-LOCK) THEN
                                cWarning = SUBSTITUTE("Meerdere subtotalen voor dezelfde groep (document &1, regel &2).":u,
                                    bFactuur.facnr, bLijn.lijnnr).
                            ELSE
                                dFactor = bSub.aantal.
                        END.
                    END.
                    IF cWarning EQ "":u AND dFactor EQ ? THEN
                        cWarning = SUBSTITUTE("Onbekend subtotaalaantal (document &1, regel &2).":u,
                            bFactuur.facnr, bLijn.lijnnr).
                END.

                IF cWarning EQ "":u THEN DO:
                    ASSIGN
                        dRawAantal  = bLijn.aantal * dFactor
                        dRawRecupel = IF lStorten THEN bLijn.totaal-recupel ELSE dRawAantal * bArtikel.recupel.

                    IF bFactuur.type EQ FALSE THEN DO:
                        IF dRawAantal LT 0 OR dRawRecupel LT 0 THEN
                            cWarning = SUBSTITUTE("Creditnota met al negatieve bronwaarde (risico op dubbel teken, document &1, regel &2).":u,
                                bFactuur.facnr, bLijn.lijnnr).
                        ELSE
                            iSign = -1.
                    END.
                    ELSE
                        iSign = 1.
                END.

                IF cWarning NE "":u THEN DO:
                    AddWarning(aWarnings, cWarning).
                    IF aWarnings:Length GE 20 THEN LEAVE Facturen.
                    NEXT.
                END.

                ASSIGN
                    cMunt         = bFactuur.munt
                    cLijnRichting = IF lStorten THEN "storten":u ELSE "vorderen":u
                    dAantal       = dRawAantal * iSign
                    dRecupel      = dRawRecupel * iSign.

                FIND ttLijn
                    WHERE ttLijn.richting EQ cLijnRichting
                      AND ttLijn.artnr EQ bLijn.artnr
                      AND ttLijn.facnr EQ bFactuur.facnr
                    NO-ERROR.
                IF NOT AVAILABLE ttLijn THEN DO:
                    cCatOmschr = "":u.
                    IF bArtikel.recup-categorie NE "":u THEN DO:
                        FIND bRecupel WHERE bRecupel.kode EQ bArtikel.recup-categorie NO-LOCK NO-ERROR.
                        IF AVAILABLE bRecupel AND bRecupel.omschr NE ? THEN
                            cCatOmschr = bRecupel.omschr.
                    END.
                    CREATE ttLijn.
                    ASSIGN
                        ttLijn.richting              = cLijnRichting
                        ttLijn.categorie             = bArtikel.recup-categorie
                        ttLijn.categorieOmschrijving = cCatOmschr
                        ttLijn.artnr                 = bLijn.artnr
                        ttLijn.omschrijving          = IF bArtikel.omschr-n NE ? THEN bArtikel.omschr-n ELSE "":u
                        ttLijn.facnr                 = bFactuur.facnr
                        ttLijn.datum                 = bFactuur.datum
                        ttLijn.land                  = cFacLand
                        ttLijn.creditnota            = NOT bFactuur.type
                        ttLijn.klnr                  = bFactuur.klnr
                        ttLijn.naam                  = IF bFactuur.naam NE ? THEN bFactuur.naam ELSE "":u.
                END.

                ASSIGN
                    ttLijn.aantal  = ttLijn.aantal + dAantal
                    ttLijn.recupel = ttLijn.recupel + dRecupel.
            END.
        END.

        IF aWarnings:Length EQ 0 AND iSkippedCount GT 50 THEN
            aSkippedWarnings:Add(SUBSTITUTE("In totaal &1 regel(s) zonder voorzetsel overgeslagen (zoals V12).":u,
                iSkippedCount)).

        oResponse = NEW JsonObject().
        oResponse:Add("exactTotaal":u, aWarnings:Length EQ 0).
        oResponse:Add("waarschuwingen":u, IF aWarnings:Length EQ 0 THEN aSkippedWarnings ELSE aWarnings).

        IF aWarnings:Length EQ 0 THEN DO:
            oResponse:Add("munt":u, cMunt).
            oResponse:Add("storten":u, BuildSectie("storten":u, OUTPUT dStortenTot)).
            oResponse:Add("vorderen":u, BuildSectie("vorderen":u, OUTPUT dVorderenTot)).
            oResponse:Add("nettoTeStorten":u, DecimalText(dStortenTot - dVorderenTot)).
        END.
        ELSE DO:
            oResponse:AddNull("munt":u).
            oResponse:AddNull("storten":u).
            oResponse:AddNull("vorderen":u).
            oResponse:AddNull("nettoTeStorten":u).
        END.

        EMPTY TEMP-TABLE ttLijn.
        RETURN oResponse.
    END METHOD.

END CLASS.
