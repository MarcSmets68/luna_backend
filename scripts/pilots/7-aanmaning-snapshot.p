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

IF NOT SESSION:BATCH-MODE OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew"
    OR LOOKUP("-H lhdc01", DBPARAM(1)) EQ 0 OR LOOKUP("-S 4500", DBPARAM(1)) EQ 0 THEN
    UNDO, THROW NEW AppError("LunaNew test lhdc01:4500 is vereist.").
iFacnr = INTEGER(SESSION:PARAMETER).
IF iFacnr EQ ? OR iFacnr LE 0 THEN UNDO, THROW NEW AppError("Een factuurnummer is vereist.").
FIND klant WHERE klant.klnr EQ 11790 NO-LOCK NO-ERROR.
IF NOT AVAILABLE klant OR NOT CAPS(klant.naam) MATCHES "*TEST*" THEN
    UNDO, THROW NEW AppError("Klant 11790 is geen herkenbare testklant.").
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
