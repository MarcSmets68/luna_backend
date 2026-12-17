USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE iFacnr AS INTEGER NO-UNDO.
DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
DEFINE VARIABLE oRijen AS JsonArray NO-UNDO.
DEFINE VARIABLE oRij AS JsonObject NO-UNDO.
DEFINE VARIABLE lcResult AS LONGCHAR NO-UNDO.
DEFINE VARIABLE lBron AS LOGICAL NO-UNDO.
DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
DEFINE VARIABLE iAantal AS INTEGER NO-UNDO.
DEFINE VARIABLE lFixture AS LOGICAL NO-UNDO.

IF NOT SESSION:BATCH-MODE OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew" OR DBPARAM(1) EQ ?
    OR LOOKUP("-H lhdc01", DBPARAM(1)) EQ 0 OR LOOKUP("-S 4500", DBPARAM(1)) EQ 0 THEN
    UNDO, THROW NEW AppError("LunaNew test lhdc01:4500 is vereist.").
FIND klant WHERE klant.klnr EQ 11790 NO-LOCK NO-ERROR.
IF NOT AVAILABLE klant OR NOT CAPS(klant.naam) MATCHES "*TEST*" THEN
    UNDO, THROW NEW AppError("Klant 11790 is geen herkenbare testklant.").

IF SESSION:PARAMETER EQ "kandidaat" OR SESSION:PARAMETER EQ "fixture-11790" THEN DO:
    IF SESSION:PARAMETER EQ "fixture-11790" THEN DO TRANSACTION:
        FIND CURRENT klant EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF NOT AVAILABLE klant OR LOCKED klant OR NOT CAPS(klant.naam) MATCHES "*TEST*" THEN
            UNDO, THROW NEW AppError("Testklant 11790 is niet beschikbaar.").
        RUN ZoekBron(OUTPUT iFacnr, OUTPUT iNiveau, OUTPUT iAantal).
        IF iFacnr EQ 0 THEN DO:
            IF iAantal GE 5 THEN
                UNDO, THROW NEW AppError("Geen ruimte voor een fixture binnen vijf onbetaalde posten.").
            RUN MaakFixture(OUTPUT iFacnr).
            ASSIGN iNiveau = 1 lFixture = TRUE.
        END.
    END.
    ELSE RUN ZoekBron(OUTPUT iFacnr, OUTPUT iNiveau, OUTPUT iAantal).
    oResult = NEW JsonObject().
    oResult:Add("klnr", 11790).
    oResult:Add("facnr", iFacnr).
    oResult:Add("niveau", iNiveau).
    oResult:Add("fixture", lFixture).
    oResult:Write(lcResult).
    PUT UNFORMATTED STRING(lcResult) SKIP.
    RETURN.
END.

iFacnr = INTEGER(SESSION:PARAMETER).
IF iFacnr EQ ? OR iFacnr LE 0 THEN UNDO, THROW NEW AppError("Een factuurnummer is vereist.").
FIND factuur WHERE factuur.facnr EQ iFacnr AND factuur.klnr EQ 11790 NO-LOCK NO-ERROR.
IF NOT AVAILABLE factuur THEN UNDO, THROW NEW AppError("De bronfactuur hoort niet bij 11790.").

ASSIGN oResult = NEW JsonObject() oRijen = NEW JsonArray().
oResult:Add("klnr", klant.klnr).
oResult:Add("aanmaning", klant.aanmaning).
oResult:Add("bron", iFacnr).
oResult:Add("datum", ISO-DATE(TODAY)).
oResult:Add("regels", oRijen).
FOR EACH betaal NO-LOCK WHERE betaal.klnr EQ 11790 AND betaal.swBetaald EQ FALSE BY betaal.facnr:
    IF oRijen:Length GE 5 THEN UNDO, THROW NEW AppError("Meer dan vijf onbetaalde regels; pilot niet toegestaan.").
    IF betaal.facnr EQ iFacnr THEN lBron = TRUE.
    oRij = NEW JsonObject().
    oRij:Add("facnr", betaal.facnr).
    oRij:Add("vervaldat", ISO-DATE(betaal.vervaldat)).
    oRij:Add("saldo", betaal.saldo).
    oRij:Add("munt", betaal.munt).
    oRij:Add("type", betaal.type).
    oRij:Add("markering", betaal.markering).
    FIND bellijst WHERE bellijst.swProforma EQ FALSE AND bellijst.facnr EQ betaal.facnr NO-LOCK NO-ERROR.
    IF AVAILABLE bellijst THEN DO:
        oRij:Add("belKlnr", bellijst.klnr).
        oRij:Add("aanmDatum1", ISO-DATE(bellijst.aanm-datum1)).
        oRij:Add("aanmDatum2", ISO-DATE(bellijst.aanm-datum2)).
        oRij:Add("aanmDatum3", ISO-DATE(bellijst.aanm-datum3)).
        oRij:Add("afgehandeldDatum", ISO-DATE(bellijst.afgehandeld-datum)).
    END.
    oRijen:Add(oRij).
END.
IF NOT lBron THEN UNDO, THROW NEW AppError("De bronbetalingsregel is niet onbetaald voor 11790.").
oResult:Write(lcResult).
PUT UNFORMATTED STRING(lcResult) SKIP.

PROCEDURE ZoekBron:
    DEFINE OUTPUT PARAMETER piFacnr AS INTEGER NO-UNDO.
    DEFINE OUTPUT PARAMETER piNiveau AS INTEGER NO-UNDO.
    DEFINE OUTPUT PARAMETER piAantal AS INTEGER NO-UNDO.
    DEFINE BUFFER bBetaal FOR betaal.
    DEFINE BUFFER bBel FOR bellijst.

    ASSIGN piFacnr = 0 piNiveau = 0 piAantal = 0.
    FOR EACH bBetaal NO-LOCK WHERE bBetaal.klnr EQ 11790 AND bBetaal.swBetaald EQ FALSE BY bBetaal.facnr:
        piAantal = piAantal + 1.
        IF piAantal GT 5 THEN UNDO, THROW NEW AppError("Meer dan vijf onbetaalde posten van 11790.").
        FIND bBel WHERE bBel.swProforma EQ FALSE AND bBel.facnr EQ bBetaal.facnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bBel THEN NEXT.
        IF bBel.klnr NE 11790 THEN UNDO, THROW NEW AppError("Bellijstpost hoort niet bij 11790.").
        IF piNiveau EQ 1 OR bBel.afgehandeld-datum NE ? OR bBel.aanm-datum1 EQ ? OR NOT CAN-FIND(
            FIRST factuur WHERE factuur.facnr EQ bBetaal.facnr AND factuur.klnr EQ 11790) THEN NEXT.
        IF bBel.aanm-datum1 LE TODAY AND bBel.aanm-datum2 EQ ? THEN
            ASSIGN piFacnr = bBetaal.facnr piNiveau = 1.
        ELSE IF piNiveau EQ 0 AND bBel.aanm-datum2 NE ? AND bBel.aanm-datum2 LE TODAY AND bBel.aanm-datum3 EQ ? THEN
            ASSIGN piFacnr = bBetaal.facnr piNiveau = 2.
    END.
END PROCEDURE.

PROCEDURE MaakFixture:
    DEFINE OUTPUT PARAMETER piFacnr AS INTEGER NO-UNDO.
    DEFINE BUFFER bFactuur FOR factuur.
    DEFINE BUFFER bBetaal FOR betaal.
    DEFINE BUFFER bBel FOR bellijst.
    DEFINE VARIABLE iNr AS INTEGER NO-UNDO.

    FIND LAST bFactuur USE-INDEX factuur-x1 NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bFactuur OR bFactuur.facnr LE 117919 THEN
        UNDO, THROW NEW AppError("Geen veilig nummer onder de bestaande factuurnummering.").
    RELEASE bFactuur.
    DO iNr = 117900 TO 117919:
        IF NOT CAN-FIND(FIRST bFactuur WHERE bFactuur.facnr EQ iNr)
            AND NOT CAN-FIND(FIRST bBetaal WHERE bBetaal.facnr EQ iNr)
            AND NOT CAN-FIND(FIRST bBel WHERE bBel.swProforma EQ FALSE AND bBel.facnr EQ iNr)
            AND NOT CAN-FIND(FIRST faclijn WHERE faclijn.facnr EQ iNr)
            AND NOT CAN-FIND(FIRST betlijn WHERE betlijn.facnr EQ iNr) THEN LEAVE.
    END.
    IF iNr GT 117919 THEN UNDO, THROW NEW AppError("Geen vrij synthetisch factuurnummer.").

    CREATE bFactuur.
    ASSIGN bFactuur.facnr = iNr bFactuur.klnr = 11790 bFactuur.naam = "ZTEST AANMANING PILOT"
        bFactuur.type = TRUE bFactuur.stempel = "O" bFactuur.datum = ? bFactuur.munt = ""
        bFactuur.swFactuur = FALSE bFactuur.boekhouding = FALSE.
    CREATE bBetaal.
    ASSIGN bBetaal.facnr = iNr bBetaal.klnr = 11790 bBetaal.datum = TODAY - 15
        bBetaal.vervaldat = TODAY - 1 bBetaal.type = TRUE bBetaal.munt = "EUR"
        bBetaal.bedrag = 1 bBetaal.saldo = 1 bBetaal.swBetaald = FALSE bBetaal.markering = "".
    CREATE bBel.
    ASSIGN bBel.swProforma = FALSE bBel.facnr = iNr bBel.klnr = 11790
        bBel.naam = "ZTEST AANMANING PILOT" bBel.b-bedrag = 1 bBel.saldo = 1
        bBel.aanm-datum1 = TODAY - 1 bBel.aanm-datum2 = ? bBel.aanm-datum3 = ? bBel.afgehandeld-datum = ?.
    piFacnr = iNr.
END PROCEDURE.
