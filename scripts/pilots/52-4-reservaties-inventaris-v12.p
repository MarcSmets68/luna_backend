USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE iArtikels AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonlijnen AS INTEGER NO-UNDO.
DEFINE VARIABLE dArtikelReservatie AS DECIMAL NO-UNDO.
DEFINE VARIABLE dBonlijnReservatie AS DECIMAL NO-UNDO.
DEFINE VARIABLE iInventaris AS INTEGER NO-UNDO.
DEFINE VARIABLE dGeteld AS DECIMAL NO-UNDO.
DEFINE VARIABLE dVoorraad AS DECIMAL NO-UNDO.
DEFINE VARIABLE dTotaalGeteld AS DECIMAL NO-UNDO.
DEFINE VARIABLE dVerschil AS DECIMAL NO-UNDO.
DEFINE VARIABLE dWaardeVerschil AS DECIMAL NO-UNDO.
DEFINE VARIABLE oReport AS JsonObject NO-UNDO.
DEFINE VARIABLE oTotalen AS JsonObject NO-UNDO.
DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

FUNCTION ExactText RETURNS CHARACTER (INPUT pdValue AS DECIMAL):
    IF pdValue EQ ? THEN RETURN ?.
    RETURN REPLACE(TRIM(STRING(pdValue, "->>>>>>>>>>>>>>>>>>>>>>>>9.9999999999":u)),
                   SESSION:NUMERIC-DECIMAL-POINT, ".":u).
END FUNCTION.

IF NOT CONNECTED("LunaNew":u) OR SESSION:PARAMETER EQ "":u THEN
    UNDO, THROW NEW Progress.Lang.AppError("Expected a LunaNew connection and -param OUTPUT_JSON", 0).

/* LstReservatie.w:399-430, without the implicit SHARE-LOCK on artikel. */
FOR EACH artikel WHERE artikel.gereserveerd NE 0 NO-LOCK:
    ASSIGN iArtikels = iArtikels + 1
           dArtikelReservatie = dArtikelReservatie + artikel.gereserveerd.
    FOR EACH bonlijn WHERE bonlijn.artnr EQ artikel.artnr AND bonlijn.gereserv NE 0 NO-LOCK,
        FIRST bon WHERE bon.bonnr EQ bonlijn.bonnr NO-LOCK:
        ASSIGN iBonlijnen = iBonlijnen + 1
               dBonlijnReservatie = dBonlijnReservatie + bonlijn.gereserv.
    END.
END.

oResult = NEW JsonObject().
oReport = NEW JsonObject().
oReport:Add("aantalArtikels":u, iArtikels).
oReport:Add("aantalRegels":u, iBonlijnen).
oTotalen = NEW JsonObject().
oTotalen:Add("artikelGereserveerd":u, ExactText(dArtikelReservatie)).
oTotalen:Add("bonlijnGereserveerd":u, ExactText(dBonlijnReservatie)).
oTotalen:Add("verschil":u, ExactText(dArtikelReservatie - dBonlijnReservatie)).
oReport:Add("totalen":u, oTotalen).
oResult:Add("reservaties":u, oReport).

/* LstVgl.w:485-530,635-643, with the default empty group and zero thresholds. */
FOR EACH Inventaris NO-LOCK BREAK BY Inventaris.artnr:
    dGeteld = dGeteld + Inventaris.aantal.
    IF LAST-OF(Inventaris.artnr) THEN DO:
        FIND FIRST artikel WHERE artikel.artnr EQ Inventaris.artnr NO-LOCK NO-ERROR.
        IF AVAILABLE artikel THEN
            ASSIGN iInventaris = iInventaris + 1
                   dVoorraad = dVoorraad + artikel.aantal
                   dTotaalGeteld = dTotaalGeteld + dGeteld
                   dVerschil = dVerschil + (artikel.aantal - dGeteld)
                   dWaardeVerschil = dWaardeVerschil + (artikel.aantal - dGeteld) * artikel.aprijs.
        dGeteld = 0.
    END.
END.

oReport = NEW JsonObject().
oReport:Add("aantalLijnen":u, iInventaris).
oTotalen = NEW JsonObject().
oTotalen:Add("voorraad":u, ExactText(dVoorraad)).
oTotalen:Add("geteld":u, ExactText(dTotaalGeteld)).
oTotalen:Add("verschil":u, ExactText(dVerschil)).
oTotalen:Add("waardeVerschil":u, ExactText(dWaardeVerschil)).
oReport:Add("totalen":u, oTotalen).
oResult:Add("inventarisverschillen":u, oReport).

IF NOT oResult:WriteFile(SESSION:PARAMETER, TRUE) THEN
    UNDO, THROW NEW Progress.Lang.AppError("Could not write the reference JSON file.", 0).
