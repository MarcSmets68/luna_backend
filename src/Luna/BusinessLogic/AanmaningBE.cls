USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.
USING Luna.BusinessLogic.HandelsdocumentFinalisatieGate.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.AanmaningBE:
    DEFINE TEMP-TABLE ttWijzig NO-UNDO
        FIELD facnr LIKE betaal.facnr
        FIELD markering LIKE betaal.markering
        FIELD volgendeDatum AS DATE
        INDEX idx IS PRIMARY UNIQUE facnr.

    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled(INPUT piKlnr AS INTEGER):
        RETURN HandelsdocumentFinalisatieGate:Toegestaan("aanmaning":u,
            "AANMANING_WRITES_ENABLED":u, piKlnr, "LUNA_MARCTEST_AANMANING_PILOT":u).
    END METHOD.

    METHOD PRIVATE STATIC VOID Conflict():
        UNDO, THROW NEW AppError("De selectie is gewijzigd, verwerkt of in gebruik. Lees de bellijst opnieuw.":u, 409).
    END METHOD.

    METHOD PRIVATE LOGICAL Vervallen(INPUT pdDatum AS DATE):
        RETURN pdDatum NE ? AND pdDatum LE TODAY.
    END METHOD.

    METHOD PRIVATE JsonObject Selectie(INPUT piKlnr AS INTEGER, INPUT piFacnr AS INTEGER,
        INPUT piNiveau AS INTEGER, INPUT plLock AS LOGICAL):
        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bFactuur FOR factuur.
        DEFINE BUFFER bBetaal FOR betaal.
        DEFINE BUFFER bSlot FOR betaal.
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE VARIABLE oData AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRijen AS JsonArray NO-UNDO.
        DEFINE VARIABLE lcState AS LONGCHAR NO-UNDO.
        DEFINE VARIABLE lBron AS LOGICAL NO-UNDO.

        IF piFacnr EQ ? OR piFacnr LE 0 OR (piNiveau NE 1 AND piNiveau NE 2) THEN
            UNDO, THROW NEW AppError("Geef een factuurnummer en niveau 1 of 2 op.":u, 400).
        EMPTY TEMP-TABLE ttWijzig.
        IF plLock THEN DO:
            FIND bKlant WHERE bKlant.klnr EQ piKlnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bKlant THEN Conflict().
        END.
        ELSE FIND bKlant WHERE bKlant.klnr EQ piKlnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bKlant THEN UNDO, THROW NEW AppError("Klant niet gevonden.":u, 404).
        IF plLock THEN DO:
            FIND bFactuur WHERE bFactuur.facnr EQ piFacnr SHARE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bFactuur THEN Conflict().
        END.
        ELSE FIND bFactuur WHERE bFactuur.facnr EQ piFacnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bFactuur OR bFactuur.klnr NE piKlnr THEN Conflict().

        ASSIGN oData = NEW JsonObject() oRijen = NEW JsonArray().
        oData:Add("klnr":u, piKlnr).
        oData:Add("facnr":u, piFacnr).
        oData:Add("niveau":u, piNiveau).
        oData:Add("datum":u, ISO-DATE(TODAY)).
        oData:Add("aanmaning":u, bKlant.aanmaning).
        oData:Add("taal":u, bKlant.taal).
        oData:Add("regels":u, oRijen).

        FOR EACH bBetaal NO-LOCK WHERE bBetaal.klnr EQ piKlnr AND bBetaal.swBetaald EQ FALSE BY bBetaal.facnr:
            IF plLock AND OS-GETENV("LUNA_MARCTEST_AANMANING_PILOT":u) NE ?
                AND OS-GETENV("LUNA_MARCTEST_AANMANING_PILOT":u) NE "" AND oRijen:Length GE 5 THEN Conflict().
            IF plLock THEN DO:
                FIND bSlot WHERE bSlot.facnr EQ bBetaal.facnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bSlot THEN Conflict().
                IF NOT AVAILABLE bSlot OR bSlot.klnr NE piKlnr OR bSlot.swBetaald NE FALSE THEN Conflict().
                FIND bBel WHERE bBel.swProforma EQ FALSE AND bBel.facnr EQ bSlot.facnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bBel THEN Conflict().
            END.
            ELSE DO:
                FIND bSlot WHERE bSlot.facnr EQ bBetaal.facnr NO-LOCK NO-ERROR.
                IF NOT AVAILABLE bSlot OR bSlot.klnr NE piKlnr OR bSlot.swBetaald NE FALSE THEN Conflict().
                FIND bBel WHERE bBel.swProforma EQ FALSE AND bBel.facnr EQ bSlot.facnr NO-LOCK NO-ERROR.
            END.
            CREATE ttWijzig.
            ASSIGN ttWijzig.facnr = bSlot.facnr ttWijzig.markering = "":u.
            oRij = NEW JsonObject().
            oRij:Add("facnr":u, bSlot.facnr).
            oRij:Add("vervaldat":u, ISO-DATE(bSlot.vervaldat)).
            oRij:Add("saldo":u, bSlot.saldo).
            oRij:Add("munt":u, bSlot.munt).
            oRij:Add("type":u, bSlot.type).
            oRij:Add("markering":u, bSlot.markering).
            IF AVAILABLE bBel THEN DO:
                oRij:Add("belKlnr":u, bBel.klnr).
                oRij:Add("aanmDatum1":u, ISO-DATE(bBel.aanm-datum1)).
                oRij:Add("aanmDatum2":u, ISO-DATE(bBel.aanm-datum2)).
                oRij:Add("aanmDatum3":u, ISO-DATE(bBel.aanm-datum3)).
                oRij:Add("afgehandeldDatum":u, ISO-DATE(bBel.afgehandeld-datum)).
                IF bBel.klnr NE piKlnr THEN Conflict().
                IF bBel.afgehandeld-datum EQ ? AND bBel.aanm-datum1 NE ? THEN DO:
                    IF piNiveau EQ 1 AND Vervallen(bBel.aanm-datum1) AND bBel.aanm-datum2 EQ ? THEN
                        ttWijzig.volgendeDatum = TODAY + 14.
                    IF piNiveau EQ 2 AND bBel.aanm-datum2 NE ? AND bBel.aanm-datum3 EQ ? THEN DO:
                        IF Vervallen(bBel.aanm-datum2) THEN ttWijzig.volgendeDatum = TODAY + 14.
                        ELSE ttWijzig.markering = "###":u.
                    END.
                END.
            END.
            IF bSlot.vervaldat NE ? AND bSlot.vervaldat LT TODAY AND ttWijzig.markering NE "###":u THEN
                ttWijzig.markering = "***":u.
            IF ttWijzig.facnr EQ piFacnr AND ttWijzig.volgendeDatum NE ? THEN lBron = TRUE.
            oRijen:Add(oRij).
        END.
        IF NOT lBron THEN Conflict().
        oData:Write(lcState).
        oData:Add("selectie":u, STRING(HEX-ENCODE(SHA1-DIGEST(lcState)))).
        RETURN oData.
    END METHOD.

    METHOD PUBLIC JsonObject Voorbereiden(INPUT piKlnr AS INTEGER, INPUT piFacnr AS INTEGER, INPUT piNiveau AS INTEGER):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        oResult = Selectie(piKlnr, piFacnr, piNiveau, FALSE).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject Registreren(INPUT piKlnr AS INTEGER, INPUT piFacnr AS INTEGER,
        INPUT piNiveau AS INTEGER, INPUT pcSelectie AS CHARACTER):
        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bBetaal FOR betaal.
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE VARIABLE oSelectie AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE iDatums AS INTEGER NO-UNDO.
        IF NOT IsWritesEnabled(piKlnr) THEN
            UNDO, THROW NEW AppError("Aanmaning registreren is uitgeschakeld.":u, 403).
        DO FOR bKlant, bBetaal, bBel TRANSACTION:
            oSelectie = Selectie(piKlnr, piFacnr, piNiveau, TRUE).
            IF pcSelectie EQ ? OR pcSelectie NE oSelectie:GetCharacter("selectie":u) THEN Conflict().
            IF NOT IsWritesEnabled(piKlnr) THEN
                UNDO, THROW NEW AppError("Aanmaning registreren is uitgeschakeld.":u, 403).
            FIND bKlant WHERE bKlant.klnr EQ piKlnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bKlant OR NOT AVAILABLE bKlant THEN Conflict().
            bKlant.aanmaning = "AN":u + STRING(piNiveau).
            FOR EACH ttWijzig BY ttWijzig.facnr:
                FIND bBetaal WHERE bBetaal.facnr EQ ttWijzig.facnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bBetaal OR NOT AVAILABLE bBetaal THEN Conflict().
                bBetaal.markering = ttWijzig.markering.
                IF ttWijzig.volgendeDatum EQ ? THEN NEXT.
                FIND bBel WHERE bBel.swProforma EQ FALSE AND bBel.facnr EQ ttWijzig.facnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bBel OR NOT AVAILABLE bBel THEN Conflict().
                IF piNiveau EQ 1 THEN bBel.aanm-datum2 = ttWijzig.volgendeDatum.
                ELSE bBel.aanm-datum3 = ttWijzig.volgendeDatum.
                iDatums = iDatums + 1.
            END.
        END.
        oResult = NEW JsonObject().
        oResult:Add("klnr":u, piKlnr).
        oResult:Add("niveau":u, piNiveau).
        oResult:Add("bijgewerkt":u, iDatums).
        RETURN oResult.
    END METHOD.
END CLASS.
