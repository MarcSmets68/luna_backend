USING Luna.BusinessLogic.OrderbevestigingBE.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE INPUT PARAMETER piBonnr AS INTEGER NO-UNDO.
DEFINE INPUT PARAMETER pcOutput AS CHARACTER NO-UNDO.
DEFINE VARIABLE oService AS OrderbevestigingBE NO-UNDO.
DEFINE VARIABLE oCandidate AS JsonObject NO-UNDO.
DEFINE VARIABLE oBest AS JsonObject NO-UNDO.
DEFINE VARIABLE iScore AS INTEGER NO-UNDO.
DEFINE VARIABLE iBest AS INTEGER NO-UNDO INITIAL -1.
DEFINE VARIABLE iChecked AS INTEGER NO-UNDO.
DEFINE VARIABLE iAccepted AS INTEGER NO-UNDO.
DEFINE VARIABLE iZeroDelta AS INTEGER NO-UNDO.
DEFINE VARIABLE cReason AS CHARACTER NO-UNDO.
DEFINE VARIABLE dNettofac AS DECIMAL NO-UNDO.
DEFINE TEMP-TABLE ttAfwijzing NO-UNDO
    FIELD reden AS CHARACTER
    FIELD aantal AS INTEGER
    FIELD voorbeelden AS CHARACTER
    INDEX idx IS UNIQUE PRIMARY reden.

IF piBonnr EQ -1 THEN DO:
    RUN Cutover.
    MESSAGE "SNAPSHOT_OK".
    RETURN.
END.

oService = NEW OrderbevestigingBE().
IF piBonnr GT 0 THEN DO:
    FIND bon NO-LOCK WHERE bon.bonnr EQ piBonnr.
    IF bon.stempel EQ "O":u THEN DO:
        RUN Geschiktheid(bon.bonnr, OUTPUT iScore, OUTPUT cReason, OUTPUT dNettofac, OUTPUT oBest).
        IF iScore LT 0 THEN UNDO, THROW NEW AppError(
            SUBSTITUTE("Bon is geen kleine F03-kandidaat: &1":u, cReason), 1).
    END.
    ELSE oBest = oService:Inspect(bon.bonnr).
END.
ELSE DO:
    Candidates:
    FOR EACH bon NO-LOCK WHERE bon.bonnr GE 1 AND bon.stempel EQ "O":u
        USE-INDEX bon-x1 BY bon.bonnr DESCENDING:
        IF iChecked GE 2000 THEN LEAVE Candidates.
        ASSIGN iChecked = iChecked + 1 iScore = -1 cReason = "" dNettofac = ?.
        DO ON ERROR UNDO, THROW:
            RUN Geschiktheid(bon.bonnr, OUTPUT iScore, OUTPUT cReason, OUTPUT dNettofac, OUTPUT oCandidate).
            CATCH oCandidateError AS AppError:
                ASSIGN iScore = -1 cReason = "Inspectie: " + oCandidateError:GetMessage(1).
            END CATCH.
            CATCH oUnexpected AS Progress.Lang.Error:
                ASSIGN iScore = -1 cReason = "Inspectie: onverwachte fout":u.
            END CATCH.
        END.
        IF iScore LT 0 THEN RUN TelAfwijzing(cReason, bon.bonnr, dNettofac).
        ELSE DO:
            iAccepted = iAccepted + 1.
            IF iScore LT 4 THEN iZeroDelta = iZeroDelta + 1.
            IF iScore GT iBest THEN ASSIGN iBest = iScore oBest = oCandidate.
            IF iBest EQ 7 THEN LEAVE Candidates.
        END.
    END.
    MESSAGE SUBSTITUTE("F03-scan (nieuwste eerst): &1 bekeken, &2 geschikt (&3 met nuldelta; maximum 2000).":u,
        iChecked, iAccepted, iZeroDelta).
    FOR EACH ttAfwijzing BY ttAfwijzing.aantal DESCENDING BY ttAfwijzing.reden:
        MESSAGE SUBSTITUTE("&1 x &2; bonnrs: &3":u, ttAfwijzing.aantal, ttAfwijzing.reden, ttAfwijzing.voorbeelden).
    END.
END.
IF NOT VALID-OBJECT(oBest) THEN UNDO, THROW NEW AppError("Geen F03-kandidaat binnen de pilotgrenzen.":u, 1).
IF NOT oBest:WriteFile(pcOutput, TRUE) THEN UNDO, THROW NEW AppError("Snapshot niet opgeslagen.":u, 1).
MESSAGE "SNAPSHOT_OK".
RETURN.

PROCEDURE Cutover:
    DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
    DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
    DEFINE VARIABLE oRow AS JsonObject NO-UNDO.

    oRows = NEW JsonArray().
    FOR EACH bon NO-LOCK WHERE bon.stempel EQ "O":u USE-INDEX bon-x2:
        FOR EACH bonlijn OF bon NO-LOCK:
            IF (bonlijn.gereserv NE ? AND bonlijn.gereserv GT 0)
                OR (bonlijn.effectief-gereserv NE ? AND bonlijn.effectief-gereserv GT 0) THEN DO:
                oRow = NEW JsonObject().
                oRow:Add("bonnr":u, bon.bonnr).
                oRow:Add("lijnnr":u, bonlijn.lijnnr).
                oRow:Add("signal":u, "bonlijn":u).
                oRow:Add("artnr":u, bonlijn.artnr).
                oRow:Add("quantity":u, bonlijn.te-leveren).
                oRow:Add("gereserv":u, bonlijn.gereserv).
                oRow:Add("effectief-gereserv":u, bonlijn.effectief-gereserv).
                oRows:Add(oRow).
            END.
        END.
        FOR EACH bonlijn_productie NO-LOCK WHERE bonlijn_productie.bonnr EQ bon.bonnr
            AND bonlijn_productie.gereserv NE ? AND bonlijn_productie.gereserv GT 0:
            oRow = NEW JsonObject().
            oRow:Add("bonnr":u, bon.bonnr).
            oRow:Add("lijnnr":u, bonlijn_productie.blijnnr).
            oRow:Add("productielijnnr":u, bonlijn_productie.lijnnr).
            oRow:Add("signal":u, "bonlijn_productie":u).
            oRow:Add("artnr":u, bonlijn_productie.artnr).
            oRow:Add("quantity":u, bonlijn_productie.aantal).
            oRow:Add("gereserv":u, bonlijn_productie.gereserv).
            oRows:Add(oRow).
        END.
    END.
    oResult = NEW JsonObject().
    oResult:Add("scope":u, "Open bons with persisted reservation signals; not proof of web origin or counter ownership.":u).
    oResult:Add("rows":u, oRows).
    IF NOT oResult:WriteFile(pcOutput, TRUE) THEN UNDO, THROW NEW AppError("Cutoverrapport niet opgeslagen.":u, 1).
END PROCEDURE.

PROCEDURE TelAfwijzing:
    DEFINE INPUT PARAMETER pcReden AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER piNummer AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER pdNettofac AS DECIMAL NO-UNDO.

    FIND ttAfwijzing WHERE ttAfwijzing.reden EQ pcReden NO-ERROR.
    IF NOT AVAILABLE ttAfwijzing THEN DO:
        CREATE ttAfwijzing.
        ttAfwijzing.reden = pcReden.
    END.
    ttAfwijzing.aantal = ttAfwijzing.aantal + 1.
    IF ttAfwijzing.aantal LE 3 THEN
        ttAfwijzing.voorbeelden = ttAfwijzing.voorbeelden
            + (IF ttAfwijzing.aantal EQ 1 THEN "" ELSE ", ":u) + STRING(piNummer)
            + (IF pdNettofac EQ ? THEN "" ELSE SUBSTITUTE(" (nettofac=&1)":u, pdNettofac)).
END PROCEDURE.

PROCEDURE Geschiktheid:
    DEFINE INPUT PARAMETER piNummer AS INTEGER NO-UNDO.
    DEFINE OUTPUT PARAMETER piScore AS INTEGER NO-UNDO.
    DEFINE OUTPUT PARAMETER pcReden AS CHARACTER NO-UNDO.
    DEFINE OUTPUT PARAMETER pdNettofac AS DECIMAL NO-UNDO.
    DEFINE OUTPUT PARAMETER poData AS JsonObject NO-UNDO.
    DEFINE BUFFER bBon FOR bon.
    DEFINE BUFFER bLijn FOR bonlijn.
    DEFINE BUFFER bArtikel FOR artikel.
    DEFINE VARIABLE oBefore AS JsonObject NO-UNDO.
    DEFINE VARIABLE oAfter AS JsonObject NO-UNDO.
    DEFINE VARIABLE oBeforeArt AS JsonArray NO-UNDO.
    DEFINE VARIABLE oAfterArt AS JsonArray NO-UNDO.
    DEFINE VARIABLE oStockBefore AS JsonObject NO-UNDO.
    DEFINE VARIABLE oStockAfter AS JsonObject NO-UNDO.
    DEFINE VARIABLE dDelta AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dKlantDelta AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dSom AS DECIMAL NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.
    DEFINE VARIABLE iLijnen AS INTEGER NO-UNDO.
    DEFINE VARIABLE lStock AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lSamengesteld AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lHold AS LOGICAL NO-UNDO.

    ASSIGN piScore = -1 pdNettofac = ?.
    FIND bBon NO-LOCK WHERE bBon.bonnr EQ piNummer.
    pcReden = "HERSTELLING":u.
    IF bBon.type EQ "HERSTELLING":u THEN RETURN.
    pcReden = "valuta niet EUR of niet gevonden":u.
    IF bBon.munt NE "EUR":u OR NOT CAN-FIND(FIRST munt WHERE munt.kode EQ bBon.munt) THEN RETURN.
    FOR EACH bLijn NO-LOCK WHERE bLijn.bonnr EQ piNummer:
        iLijnen = iLijnen + 1.
        pcReden = "meer dan 8 regels":u.
        IF iLijnen GT 8 THEN RETURN.
        pcReden = "te-leveren onbekend of buiten 0..4":u.
        IF bLijn.te-leveren LT 0 OR bLijn.te-leveren GT 4 OR bLijn.te-leveren EQ ? THEN RETURN.
        pcReden = "stempel D op regel":u.
        IF bLijn.stempel EQ "D":u THEN RETURN.
        FIND bArtikel NO-LOCK WHERE bArtikel.artnr EQ bLijn.artnr AND bArtikel.stock EQ TRUE NO-ERROR.
        IF NOT AVAILABLE bArtikel OR bLijn.te-leveren EQ 0 THEN NEXT.
        IF bLijn.hold EQ TRUE THEN lHold = TRUE.
        ELSE IF bLijn.hold EQ FALSE THEN DO:
            lStock = TRUE.
            IF bArtikel.soort EQ TRUE THEN lSamengesteld = TRUE.
        END.
    END.
    pcReden = "geen voorraadregel met open hoeveelheid zonder hold":u.
    IF NOT lStock THEN RETURN.

    poData = oService:Inspect(piNummer).
    pcReden = "bon is niet meer open":u.
    IF NOT poData:Has("expected":u) THEN RETURN.
    IF NOT poData:IsNull("nettofac":u) THEN pdNettofac = poData:GetDecimal("nettofac":u).
    ASSIGN oBefore = poData:GetJsonObject("before":u)
           oAfter = poData:GetJsonObject("expected":u)
           oBeforeArt = oBefore:GetJsonArray("artikel":u)
           oAfterArt = oAfter:GetJsonArray("artikel":u).
    pcReden = "meer dan 12 artikelen":u.
    IF oAfterArt:Length GT 12 THEN RETURN.
    DO i = 1 TO oAfterArt:Length:
        ASSIGN oStockBefore = oBeforeArt:GetJsonObject(i)
               oStockAfter = oAfterArt:GetJsonObject(i)
               dDelta = oStockAfter:GetDecimal("besteld-kl":u) - oStockBefore:GetDecimal("besteld-kl":u).
        pcReden = "besteld-kl delta onbekend of buiten 0..8":u.
        IF dDelta EQ ? OR dDelta LT 0 OR dDelta GT 8 THEN RETURN.
        dSom = dSom + dDelta.
        dDelta = oStockAfter:GetDecimal("pbesteld-kl":u) - oStockBefore:GetDecimal("pbesteld-kl":u).
        pcReden = "pbesteld-kl delta onbekend of buiten 0..20":u.
        IF dDelta EQ ? OR dDelta LT 0 OR dDelta GT 20 THEN RETURN.
    END.
    pcReden = "geen positieve besteld-kl delta":u.
    IF dSom LE 0 THEN RETURN.
    pcReden = "nettofac onbekend":u.
    IF pdNettofac EQ ? THEN RETURN.
    pcReden = "klant.besteld delta onbekend":u.
    IF oAfter:IsNull("klant.besteld":u) OR oBefore:IsNull("klant.besteld":u) THEN RETURN.
    dKlantDelta = oAfter:GetDecimal("klant.besteld":u) - oBefore:GetDecimal("klant.besteld":u).
    pcReden = "klant.besteld delta negatief":u.
    IF dKlantDelta LT 0 THEN RETURN.
    pcReden = "klant.besteld delta nul met nettofac niet nul":u.
    IF dKlantDelta EQ 0 AND pdNettofac NE 0 THEN RETURN.
    pcReden = "alleen klant.besteld delta boven 2500":u.
    IF dKlantDelta GT 2500 THEN RETURN.
    pcReden = "alleen klant.besteld delta boven 500 (max 2500)":u.
    IF dKlantDelta GT 500 THEN RETURN.
    ASSIGN piScore = (IF dKlantDelta GT 0 THEN 4 ELSE 0)
               + (IF lSamengesteld THEN 2 ELSE 0) + (IF lHold THEN 1 ELSE 0)
           pcReden = "".
END PROCEDURE.
