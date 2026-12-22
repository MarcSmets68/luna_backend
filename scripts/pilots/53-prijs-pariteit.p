USING Luna.BusinessLogic.FormPricingBE.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE TEMP-TABLE ttLijn NO-UNDO
    FIELD positie AS INTEGER
    FIELD lijnnr AS INTEGER
    INDEX ix IS UNIQUE positie.

DEFINE TEMP-TABLE ttMeting NO-UNDO
    FIELD document AS CHARACTER
    FIELD onderdeel AS CHARACTER
    FIELD sleutel AS CHARACTER
    FIELD veld AS CHARACTER
    FIELD verwacht AS CHARACTER
    FIELD werkelijk AS CHARACTER
    FIELD verwachtGetal AS DECIMAL
    FIELD werkelijkGetal AS DECIMAL
    FIELD numeriek AS LOGICAL
    FIELD referentie AS LOGICAL
    FIELD berekend AS LOGICAL
    INDEX ix IS UNIQUE document onderdeel sleutel veld.

DEFINE STREAM sReferentie.
DEFINE VARIABLE iProfiel AS INTEGER NO-UNDO.
DEFINE VARIABLE iOffnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iVersie AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iVerschillen AS INTEGER NO-UNDO.
DEFINE VARIABLE cReferentie AS CHARACTER NO-UNDO.
DEFINE VARIABLE cKortArt AS CHARACTER NO-UNDO.
DEFINE VARIABLE lReprice AS LOGICAL NO-UNDO.
DEFINE VARIABLE oCalculator AS FormPricingBE NO-UNDO.

FUNCTION TekstGetal RETURNS CHARACTER (INPUT pdWaarde AS DECIMAL) FORWARD.
FUNCTION LeesGetal RETURNS DECIMAL (INPUT pcWaarde AS CHARACTER) FORWARD.

{53-prijs-4500.i}

IF NUM-ENTRIES(SESSION:PARAMETER) LT 4 OR NUM-ENTRIES(SESSION:PARAMETER) GT 5 THEN
    UNDO, THROW NEW AppError("Gebruik -param profiel,offnr,versie,bonnr[,herprijs].":u).
IF NUM-ENTRIES(SESSION:PARAMETER) EQ 5 THEN DO:
    IF ENTRY(5, SESSION:PARAMETER) NE "herprijs":u THEN
        UNDO, THROW NEW AppError("Ongeldige prijsmodus.":u).
    lReprice = TRUE.
END.
ASSIGN iProfiel = INTEGER(ENTRY(1, SESSION:PARAMETER))
       iOffnr = INTEGER(ENTRY(2, SESSION:PARAMETER))
       iVersie = INTEGER(ENTRY(3, SESSION:PARAMETER))
       iBonnr = INTEGER(ENTRY(4, SESSION:PARAMETER))
       cReferentie = OS-GETENV("WEEK53_REFERENCE":u).
IF TRANSACTION THEN UNDO, THROW NEW AppError("Pariteit vereist een zelfstandige batchsessie.":u).
IF iProfiel EQ 11 AND iOffnr EQ 0 AND iVersie EQ 0 AND iBonnr EQ 0 THEN DO:
    RUN ControleerActie.
    IF NOT CAN-FIND(FIRST ttMeting) THEN RETURN.
END.
ELSE DO:
    IF iProfiel EQ ? OR iProfiel LE 0 OR iOffnr EQ ? OR iVersie EQ ? OR iBonnr EQ ?
        OR (iOffnr LE 0 AND iBonnr LE 0) OR cReferentie EQ ? OR cReferentie EQ "" THEN
        UNDO, THROW NEW AppError("Ongeldige fixture of ontbrekende WEEK53_REFERENCE.":u).

    RUN LeesReferentie.
    FIND FIRST syspara NO-LOCK.
    cKortArt = syspara.kort-artnr.
    oCalculator = NEW FormPricingBE().
    IF iOffnr GT 0 THEN RUN BerekenOfferte.
    IF iBonnr GT 0 THEN RUN BerekenBon.
    DELETE OBJECT oCalculator.
END.

EXPORT DELIMITER ";" "document" "onderdeel" "sleutel" "veld" "referentie" "server" "status".
FOR EACH ttMeting BY ttMeting.document BY ttMeting.onderdeel BY ttMeting.sleutel BY ttMeting.veld:
    IF NOT ttMeting.referentie OR NOT ttMeting.berekend OR
        (IF ttMeting.numeriek THEN ttMeting.verwachtGetal NE ttMeting.werkelijkGetal
         ELSE ttMeting.verwacht NE ttMeting.werkelijk) THEN DO:
        iVerschillen = iVerschillen + 1.
        EXPORT DELIMITER ";" ttMeting.document ttMeting.onderdeel ttMeting.sleutel ttMeting.veld
            (IF NOT ttMeting.referentie THEN "<missing>":u ELSE IF ttMeting.numeriek THEN TekstGetal(ttMeting.verwachtGetal) ELSE ttMeting.verwacht)
            (IF NOT ttMeting.berekend THEN "<missing>":u ELSE IF ttMeting.numeriek THEN TekstGetal(ttMeting.werkelijkGetal) ELSE ttMeting.werkelijk) "DIFF".
    END.
    ELSE EXPORT DELIMITER ";" ttMeting.document ttMeting.onderdeel ttMeting.sleutel ttMeting.veld
        (IF ttMeting.numeriek THEN TekstGetal(ttMeting.verwachtGetal) ELSE ttMeting.verwacht)
        (IF ttMeting.numeriek THEN TekstGetal(ttMeting.werkelijkGetal) ELSE ttMeting.werkelijk) "OK".
END.
PUT UNFORMATTED "PARITY " iProfiel " " (IF iVerschillen EQ 0 THEN "OK":u ELSE "DIFF":u) " " iVerschillen SKIP.

FUNCTION TekstGetal RETURNS CHARACTER (INPUT pdWaarde AS DECIMAL):
    RETURN IF pdWaarde EQ ? THEN "?":u ELSE STRING(pdWaarde).
END FUNCTION.

PROCEDURE ControleerActie:
    DEFINE VARIABLE oRequest AS JsonObject NO-UNDO.
    DEFINE VARIABLE oRegels AS JsonArray NO-UNDO.
    DEFINE VARIABLE oRegel AS JsonObject NO-UNDO.

    FOR EACH actie NO-LOCK USE-INDEX actie-x1 WHERE actie.vdatum LE TODAY AND actie.tdatum GE TODAY
        AND actie.vprijs NE 0 AND actie.vprijs NE ?:
        FIND FIRST artikel NO-LOCK USE-INDEX artikel-x01 WHERE artikel.artnr EQ actie.artnr NO-ERROR.
        IF NOT AVAILABLE artikel THEN NEXT.
        ASSIGN oRequest = NEW JsonObject() oRegels = NEW JsonArray().
        oRequest:Add("document":u, "offerte":u).
        oRequest:Add("typeKorting":u, "K1":u).
        oRequest:Add("swRegime":u, FALSE).
        RUN MaakRegel(oRegels, 1, artikel.artnr, artikel.btw-kode, 1, artikel.vprijs,
            artikel.aprijs, 0, 0, 0, 0, 0, FALSE, FALSE, FALSE, FALSE, OUTPUT oRegel).
        oRegel:Add("herprijs":u, TRUE).
        oRequest:Add("regels":u, oRegels).
        PUT UNFORMATTED "WEEK53 profile 7 action fixture: " actie.artnr " as of " TODAY SKIP.
        RUN MeetGetal("actie":u, "lijn":u, "1":u, "vprijs":u, actie.vprijs, TRUE).
        RUN MeetGetal("actie":u, "lijn":u, "1":u, "korting":u, 0, TRUE).
        oCalculator = NEW FormPricingBE().
        RUN Vergelijk("actie":u, oRequest).
        DELETE OBJECT oCalculator.
        RETURN.
    END.
    PUT UNFORMATTED "WEEK53_ACTION_GAP" SKIP.
END PROCEDURE.

FUNCTION LeesGetal RETURNS DECIMAL (INPUT pcWaarde AS CHARACTER):
    IF pcWaarde EQ "?":u THEN RETURN ?.
    IF pcWaarde EQ "" THEN UNDO, THROW NEW AppError("Ontbrekend getal in referentie.":u).
    RETURN DECIMAL(pcWaarde).
END FUNCTION.

PROCEDURE LeesReferentie:
    DEFINE VARIABLE cRij AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cDocument AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cSleutel AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cVelden AS CHARACTER EXTENT 11 NO-UNDO.
    DEFINE VARIABLE cNamen AS CHARACTER NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.
    DEFINE VARIABLE lModus AS LOGICAL NO-UNDO.

    INPUT STREAM sReferentie FROM VALUE(cReferentie) NO-ECHO.
    REPEAT ON ENDKEY UNDO, LEAVE:
        IMPORT STREAM sReferentie UNFORMATTED cRij.
        IF NOT (cRij BEGINS '"offerte";':u OR cRij BEGINS '"bon";':u OR cRij BEGINS '"lijn";':u
            OR cRij BEGINS '"btw";':u OR cRij BEGINS '"netto-korting-recupel-btw-incl-kvk-aankoop-marge-kleur";':u
            OR cRij BEGINS '"besteld-in-basismunt";':u OR cRij BEGINS '"prijsmodus";':u) THEN NEXT.
        RUN SplitsCsv(cRij, OUTPUT cVelden).
        CASE cVelden[1]:
            WHEN "prijsmodus":u THEN DO:
                IF cVelden[2] NE (IF lReprice THEN "herprijs":u ELSE "openen":u) THEN
                    UNDO, THROW NEW AppError("Referentie en pariteit gebruiken verschillende prijsmodi.":u).
                lModus = TRUE.
            END.
            WHEN "offerte":u OR WHEN "bon":u THEN DO:
                cDocument = cVelden[1].
                RUN Meet(cDocument, "document":u, "", "nummer":u, STRING(INTEGER(cVelden[2])), TRUE).
                IF cDocument EQ "offerte":u THEN
                    RUN Meet(cDocument, "document":u, "", "versie":u, STRING(INTEGER(cVelden[3])), TRUE).
            END.
            WHEN "lijn":u THEN DO:
                cSleutel = STRING(INTEGER(cVelden[2])).
                RUN Meet(cDocument, "lijn":u, cSleutel, "artnr":u, cVelden[3], TRUE).
                RUN Meet(cDocument, "lijn":u, cSleutel, "btwKode":u, cVelden[8], TRUE).
                cNamen = "aantal,vprijs,aprijs,korting,btwKode,bedrag,totaalRecupel":u.
                DO i = 1 TO NUM-ENTRIES(cNamen):
                    IF i EQ 5 THEN NEXT.
                    RUN MeetGetal(cDocument, "lijn":u, cSleutel, ENTRY(i, cNamen), LeesGetal(cVelden[i + 3]), TRUE).
                END.
            END.
            WHEN "btw":u THEN DO:
                cNamen = "percentage,basis,btwBedrag":u.
                DO i = 1 TO NUM-ENTRIES(cNamen):
                    RUN MeetGetal(cDocument, "btw":u, cVelden[2], ENTRY(i, cNamen), LeesGetal(cVelden[i + 2]), TRUE).
                END.
            END.
            WHEN "besteld-in-basismunt":u THEN
                RUN MeetGetal(cDocument, "totaal":u, "", "besteldInBasismunt":u, LeesGetal(cVelden[2]), TRUE).
            OTHERWISE DO:
                cNamen = "netto,kortingBedrag,recupel,btw,inclBtw,kvk,aankoop,marge,margeKleur":u.
                DO i = 1 TO NUM-ENTRIES(cNamen):
                    RUN MeetGetal(cDocument, "totaal":u, "", ENTRY(i, cNamen), LeesGetal(cVelden[i + 1]), TRUE).
                END.
                RUN MeetGetal(cDocument, "totaal":u, "", "nettoVoorKorting":u,
                    LeesGetal(cVelden[2]) + LeesGetal(cVelden[3]), TRUE).
            END.
        END CASE.
    END.
    INPUT STREAM sReferentie CLOSE.
    IF NOT lModus THEN UNDO, THROW NEW AppError("Prijsmodus ontbreekt in de referentie.":u).
END PROCEDURE.

PROCEDURE SplitsCsv:
    DEFINE INPUT PARAMETER pcRij AS CHARACTER NO-UNDO.
    DEFINE OUTPUT PARAMETER pcVelden AS CHARACTER EXTENT 11 NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.
    DEFINE VARIABLE iVeld AS INTEGER NO-UNDO INITIAL 1.
    DEFINE VARIABLE cTeken AS CHARACTER NO-UNDO.
    DEFINE VARIABLE lQuote AS LOGICAL NO-UNDO.

    DO i = 1 TO EXTENT(pcVelden):
        pcVelden[i] = "".
    END.
    DO i = 1 TO LENGTH(pcRij):
        cTeken = SUBSTRING(pcRij, i, 1).
        IF cTeken EQ '"':u THEN DO:
            IF lQuote AND i LT LENGTH(pcRij) AND SUBSTRING(pcRij, i + 1, 1) EQ '"':u THEN DO:
                pcVelden[iVeld] = pcVelden[iVeld] + cTeken.
                i = i + 1.
            END.
            ELSE lQuote = NOT lQuote.
        END.
        ELSE IF NOT lQuote AND cTeken EQ ";":u THEN DO:
            iVeld = iVeld + 1.
            IF iVeld GT EXTENT(pcVelden) THEN UNDO, THROW NEW AppError("Ongeldige referentierij.":u).
        END.
        ELSE pcVelden[iVeld] = pcVelden[iVeld] + cTeken.
    END.
    IF lQuote THEN UNDO, THROW NEW AppError("Onvolledige referentierij.":u).
END PROCEDURE.

PROCEDURE BerekenOfferte:
    DEFINE VARIABLE oRequest AS JsonObject NO-UNDO.
    DEFINE VARIABLE oRegels AS JsonArray NO-UNDO.
    DEFINE VARIABLE oRegel AS JsonObject NO-UNDO.
    DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
    DEFINE VARIABLE lKorting AS LOGICAL NO-UNDO.

    FIND FIRST offerte NO-LOCK USE-INDEX offerte-x1 WHERE offerte.offnr EQ iOffnr AND offerte.versie EQ iVersie.
    ASSIGN oRequest = NEW JsonObject() oRegels = NEW JsonArray() cType = offerte.type-korting.
    oRequest:Add("document":u, "offerte":u).
    oRequest:Add("klnr":u, offerte.klnr).
    oRequest:Add("btwReg":u, offerte.btw-reg).
    oRequest:Add("soort":u, offerte.soort).
    oRequest:Add("typeKorting":u, cType).
    oRequest:Add("korting":u, offerte.korting).
    oRequest:Add("kortBedrag":u, offerte.kort-bedrag).
    oRequest:Add("kortKont":u, offerte.kort-kont).
    EMPTY TEMP-TABLE ttLijn.
    FOR EACH offlijn NO-LOCK USE-INDEX offlijn-x1
        WHERE offlijn.offnr EQ iOffnr AND offlijn.versie EQ iVersie AND NOT offlijn.variante BY offlijn.lijnnr:
        IF cType EQ "K3":u AND cKortArt NE "" AND offlijn.artnr EQ cKortArt THEN lKorting = TRUE.
        RUN MaakRegel(oRegels, offlijn.lijnnr, offlijn.artnr, offlijn.btw-kode, offlijn.aantal, offlijn.vprijs,
            offlijn.aprijs, offlijn.korting, offlijn.meer_min, offlijn.recupel, offlijn.totaal-recupel,
            offlijn.groepnr, offlijn.subtotaal, offlijn.kolomtitel, offlijn.infolijn, offlijn.swStdPrijs,
            OUTPUT oRegel).
        IF lReprice THEN DO:
            oRegel:Add("herprijs":u, offlijn.artnr NE "" AND offlijn.artnr NE cKortArt AND NOT offlijn.subtotaal).
            oRegel:Add("uitverkoop":u, offlijn.uitverkoop).
        END.
        ELSE DO:
            oRegel:Add("vastBedrag":u, TRUE).
            oRegel:Add("bedrag":u, offlijn.bedrag).
        END.
        oRegel:Add("handmatigeKorting":u, cType EQ "K4":u AND NOT offlijn.subtotaal AND offlijn.korting NE offerte.korting).
    END.
    oRequest:Add("kortingsregel":u, lReprice AND lKorting).
    oRequest:Add("regels":u, oRegels).
    RUN Meet("offerte":u, "document":u, "", "nummer":u, STRING(iOffnr), FALSE).
    RUN Meet("offerte":u, "document":u, "", "versie":u, STRING(iVersie), FALSE).
    RUN Vergelijk("offerte":u, oRequest).
END PROCEDURE.

PROCEDURE BerekenBon:
    DEFINE VARIABLE oRequest AS JsonObject NO-UNDO.
    DEFINE VARIABLE oRegels AS JsonArray NO-UNDO.
    DEFINE VARIABLE oRegel AS JsonObject NO-UNDO.

    FIND FIRST bon NO-LOCK USE-INDEX bon-x1 WHERE bon.bonnr EQ iBonnr.
    ASSIGN oRequest = NEW JsonObject() oRegels = NEW JsonArray().
    oRequest:Add("document":u, "bon":u).
    oRequest:Add("klnr":u, bon.klnr).
    oRequest:Add("btwReg":u, bon.btw-reg).
    oRequest:Add("munt":u, bon.munt).
    oRequest:Add("soort":u, bon.soort).
    oRequest:Add("typeKorting":u, "K1":u).
    oRequest:Add("korting":u, bon.korting).
    oRequest:Add("kortKont":u, bon.kort-kont).
    EMPTY TEMP-TABLE ttLijn.
    FOR EACH bonlijn NO-LOCK USE-INDEX bonlijn-x1 WHERE bonlijn.bonnr EQ iBonnr BY bonlijn.lijnnr:
        RUN MaakRegel(oRegels, bonlijn.lijnnr, bonlijn.artnr, bonlijn.btw-kode, bonlijn.aantal, bonlijn.vprijs,
            bonlijn.aprijs, bonlijn.korting, bonlijn.meer_min, bonlijn.recupel,
            (IF lReprice THEN ROUND(bonlijn.aantal * bonlijn.recupel, 2) ELSE bonlijn.totaal-recupel),
            bonlijn.groepnr, bonlijn.subtotaal, bonlijn.kolomtitel, bonlijn.infolijn, bonlijn.swStdPrijs, OUTPUT oRegel).
        IF lReprice THEN DO:
            oRegel:Add("herprijs":u, bonlijn.artnr NE "" AND bonlijn.artnr NE cKortArt AND NOT bonlijn.subtotaal).
            oRegel:Add("uitverkoop":u, bonlijn.uitverkoop).
        END.
        ELSE DO:
            oRegel:Add("vastBedrag":u, TRUE).
            oRegel:Add("bedrag":u, bonlijn.bedrag).
        END.
    END.
    oRequest:Add("regels":u, oRegels).
    RUN Meet("bon":u, "document":u, "", "nummer":u, STRING(iBonnr), FALSE).
    RUN Vergelijk("bon":u, oRequest).
END PROCEDURE.

PROCEDURE MaakRegel:
    DEFINE INPUT PARAMETER poRegels AS JsonArray NO-UNDO.
    DEFINE INPUT PARAMETER piLijnnr AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER pcArt AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcBtw AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pdAantal AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pdPrijs AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pdKost AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pdKorting AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pdMeerMin AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pdRec AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pdTotRec AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER piGroep AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER plSub AS LOGICAL NO-UNDO.
    DEFINE INPUT PARAMETER plTitel AS LOGICAL NO-UNDO.
    DEFINE INPUT PARAMETER plInfo AS LOGICAL NO-UNDO.
    DEFINE INPUT PARAMETER plStd AS LOGICAL NO-UNDO.
    DEFINE OUTPUT PARAMETER poRegel AS JsonObject NO-UNDO.

    poRegel = NEW JsonObject().
    poRegel:Add("artnr":u, pcArt).
    poRegel:Add("btwKode":u, pcBtw).
    poRegel:Add("aantal":u, pdAantal).
    poRegel:Add("vprijs":u, pdPrijs).
    poRegel:Add("aprijs":u, pdKost).
    poRegel:Add("korting":u, pdKorting).
    poRegel:Add("meerMin":u, pdMeerMin).
    poRegel:Add("recupel":u, pdRec).
    poRegel:Add("totaalRecupel":u, pdTotRec).
    poRegel:Add("groepnr":u, piGroep).
    poRegel:Add("groep":u, piGroep NE 0).
    poRegel:Add("subtotaal":u, plSub).
    poRegel:Add("kolomtitel":u, plTitel).
    poRegel:Add("infolijn":u, plInfo).
    poRegel:Add("swStdPrijs":u, plStd).
    poRegels:Add(poRegel).
    CREATE ttLijn.
    ASSIGN ttLijn.positie = poRegels:Length ttLijn.lijnnr = piLijnnr.
END PROCEDURE.

PROCEDURE Vergelijk:
    DEFINE INPUT PARAMETER pcDocument AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER poRequest AS JsonObject NO-UNDO.
    DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
    DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
    DEFINE VARIABLE oRijen AS JsonArray NO-UNDO.
    DEFINE VARIABLE cSleutel AS CHARACTER NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.

    DO ON ERROR UNDO, THROW:
        Terugdraaien:
        DO TRANSACTION ON ERROR UNDO, THROW:
            oResult = oCalculator:Calculate(poRequest).
            UNDO Terugdraaien, LEAVE Terugdraaien.
        END.
        CATCH oError AS Progress.Lang.Error:
            RUN Meet(pcDocument, "document":u, "", "calculation-error":u, oError:GetMessage(1), FALSE).
            RETURN.
        END CATCH.
    END.
    oRijen = oResult:GetJsonArray("regels":u).
    IF pcDocument EQ "actie":u THEN DO:
        oRij = oRijen:GetJsonObject(1).
        RUN MeetGetallen(pcDocument, "lijn":u, "1":u, oRij, "vprijs,korting":u).
        RETURN.
    END.
    DO i = 1 TO oRijen:Length:
        FIND ttLijn WHERE ttLijn.positie EQ i NO-ERROR.
        cSleutel = IF AVAILABLE ttLijn THEN STRING(ttLijn.lijnnr) ELSE SUBSTITUTE("extra-&1":u, i).
        oRij = oRijen:GetJsonObject(i).
        RUN Meet(pcDocument, "lijn":u, cSleutel, "artnr":u, oRij:GetCharacter("artnr":u), FALSE).
        RUN Meet(pcDocument, "lijn":u, cSleutel, "btwKode":u, oRij:GetCharacter("btwKode":u), FALSE).
        RUN MeetGetallen(pcDocument, "lijn":u, cSleutel, oRij, "aantal,vprijs,aprijs,korting,bedrag,totaalRecupel":u).
    END.
    oRijen = oResult:GetJsonArray("btwGroepen":u).
    DO i = 1 TO oRijen:Length:
        oRij = oRijen:GetJsonObject(i).
        RUN MeetGetallen(pcDocument, "btw":u, oRij:GetCharacter("btwKode":u), oRij, "percentage,basis,btwBedrag":u).
    END.
    RUN MeetGetallen(pcDocument, "totaal":u, "", oResult,
        "netto,nettoVoorKorting,kortingBedrag,recupel,btw,inclBtw,kvk,aankoop,marge,margeKleur":u).
    IF oResult:Has("besteldInBasismunt":u) THEN
        RUN MeetGetallen(pcDocument, "totaal":u, "", oResult, "besteldInBasismunt":u).
END PROCEDURE.

PROCEDURE MeetGetallen:
    DEFINE INPUT PARAMETER pcDocument AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcOnderdeel AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcSleutel AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER poRij AS JsonObject NO-UNDO.
    DEFINE INPUT PARAMETER pcNamen AS CHARACTER NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.
    DEFINE VARIABLE cVeld AS CHARACTER NO-UNDO.
    DEFINE VARIABLE dWaarde AS DECIMAL NO-UNDO.

    DO i = 1 TO NUM-ENTRIES(pcNamen):
        cVeld = ENTRY(i, pcNamen).
        IF NOT poRij:Has(cVeld) THEN NEXT.
        dWaarde = IF poRij:IsNull(cVeld) THEN ? ELSE poRij:GetDecimal(cVeld).
        RUN MeetGetal(pcDocument, pcOnderdeel, pcSleutel, cVeld, dWaarde, FALSE).
    END.
END PROCEDURE.

PROCEDURE MeetGetal:
    DEFINE INPUT PARAMETER pcDocument AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcOnderdeel AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcSleutel AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcVeld AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pdWaarde AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER plReferentie AS LOGICAL NO-UNDO.

    RUN Meet(pcDocument, pcOnderdeel, pcSleutel, pcVeld, "", plReferentie).
    FIND ttMeting WHERE ttMeting.document EQ pcDocument AND ttMeting.onderdeel EQ pcOnderdeel
        AND ttMeting.sleutel EQ pcSleutel AND ttMeting.veld EQ pcVeld.
    ttMeting.numeriek = TRUE.
    IF plReferentie THEN ttMeting.verwachtGetal = pdWaarde.
    ELSE ttMeting.werkelijkGetal = pdWaarde.
END PROCEDURE.

PROCEDURE Meet:
    DEFINE INPUT PARAMETER pcDocument AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcOnderdeel AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcSleutel AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcVeld AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcWaarde AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER plReferentie AS LOGICAL NO-UNDO.

    FIND ttMeting WHERE ttMeting.document EQ pcDocument AND ttMeting.onderdeel EQ pcOnderdeel
        AND ttMeting.sleutel EQ pcSleutel AND ttMeting.veld EQ pcVeld NO-ERROR.
    IF NOT AVAILABLE ttMeting THEN DO:
        CREATE ttMeting.
        ASSIGN ttMeting.document = pcDocument ttMeting.onderdeel = pcOnderdeel
            ttMeting.sleutel = pcSleutel ttMeting.veld = pcVeld.
    END.
    IF (plReferentie AND ttMeting.referentie) OR (NOT plReferentie AND ttMeting.berekend) THEN
        UNDO, THROW NEW AppError("Dubbele pariteitswaarde.":u).
    IF plReferentie THEN ASSIGN ttMeting.referentie = TRUE ttMeting.verwacht = pcWaarde.
    ELSE ASSIGN ttMeting.berekend = TRUE ttMeting.werkelijk = pcWaarde.
END PROCEDURE.
