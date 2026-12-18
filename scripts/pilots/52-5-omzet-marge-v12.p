USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE TEMP-TABLE ttV12 NO-UNDO
    FIELD artnr LIKE artikel.artnr
    FIELD aantal AS DECIMAL
    FIELD verkoop AS DECIMAL
    FIELD aankoop AS DECIMAL
    INDEX artikelKey IS UNIQUE artnr.

DEFINE BUFFER bSub FOR faclijn.
DEFINE VARIABLE cVan AS CHARACTER NO-UNDO.
DEFINE VARIABLE cTot AS CHARACTER NO-UNDO.
DEFINE VARIABLE dVan AS DATE NO-UNDO.
DEFINE VARIABLE dTot AS DATE NO-UNDO.
DEFINE VARIABLE iSign AS INTEGER NO-UNDO.
DEFINE VARIABLE vAantal LIKE faclijn.aantal NO-UNDO.
DEFINE VARIABLE vKorting LIKE faclijn.korting NO-UNDO.
DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.
DEFINE VARIABLE dVerkoop AS DECIMAL NO-UNDO.
DEFINE VARIABLE dAankoop AS DECIMAL NO-UNDO.
DEFINE VARIABLE iRegels AS INTEGER NO-UNDO.
DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

FUNCTION ExactText RETURNS CHARACTER (INPUT pdValue AS DECIMAL):
    RETURN REPLACE(TRIM(STRING(pdValue, "->>>>>>>>>>>>>>>>>>>>>>>>9.9999999999":u)),
                   SESSION:NUMERIC-DECIMAL-POINT, ".":u).
END FUNCTION.

IF NOT CONNECTED("LunaNew":u) OR NUM-ENTRIES(SESSION:PARAMETER, "|":u) NE 3 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Expected -param ISO_FROM|ISO_TO|OUTPUT_JSON", 0).

ASSIGN
    cVan = ENTRY(1, SESSION:PARAMETER, "|":u)
    cTot = ENTRY(2, SESSION:PARAMETER, "|":u)
    dVan = DATE(INTEGER(SUBSTRING(cVan, 6, 2)), INTEGER(SUBSTRING(cVan, 9, 2)), INTEGER(SUBSTRING(cVan, 1, 4)))
    dTot = DATE(INTEGER(SUBSTRING(cTot, 6, 2)), INTEGER(SUBSTRING(cTot, 9, 2)), INTEGER(SUBSTRING(cTot, 1, 4))).

IF dVan GT dTot OR dTot - dVan GE 366 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Choose a period of at most 366 days.", 0).

/* Lijst/LstOmzet.w:888-977, unfiltered except for the document period. */
FOR EACH factuur WHERE factuur.datum GE dVan AND factuur.datum LE dTot AND factuur.stempel NE "0":u NO-LOCK,
    EACH faclijn OF factuur WHERE faclijn.artnr NE "":u
        AND faclijn.kolomtitel EQ FALSE AND faclijn.infolijn EQ FALSE NO-LOCK:

    FIND FIRST artikel WHERE artikel.artnr EQ faclijn.artnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE artikel OR faclijn.subtotaal NE FALSE THEN NEXT.
    FIND ttV12 WHERE ttV12.artnr EQ faclijn.artnr NO-ERROR.
    IF NOT AVAILABLE ttV12 THEN DO:
        CREATE ttV12.
        ttV12.artnr = faclijn.artnr.
    END.

    ASSIGN vAantal = 1 vKorting = faclijn.korting.
    IF faclijn.groepnr NE 0 THEN DO:
        FIND FIRST bSub WHERE bSub.facnr EQ factuur.facnr AND bSub.groepnr EQ faclijn.groepnr
            AND bSub.subtotaal NO-LOCK NO-ERROR.
        IF AVAILABLE bSub THEN
            ASSIGN vAantal = bSub.aantal
                   vKorting = IF bSub.korting NE 0 THEN bSub.korting ELSE faclijn.korting.
    END.
    ASSIGN
        iSign = IF factuur.type THEN 1 ELSE -1
        ttV12.aantal = ttV12.aantal + ((faclijn.aantal * vAantal) * iSign)
        ttV12.aankoop = ttV12.aankoop + (((faclijn.aantal * vAantal) * faclijn.aprijs) * iSign)
        ttV12.verkoop = ttV12.verkoop + (((faclijn.aantal * vAantal) * (faclijn.vprijs * (1 - (vKorting / 100)))) * iSign)
        iRegels = iRegels + 1.
END.

FOR EACH ttV12:
    ASSIGN dAantal = dAantal + ttV12.aantal
           dVerkoop = dVerkoop + ttV12.verkoop
           dAankoop = dAankoop + ttV12.aankoop.
END.

oResult = NEW JsonObject().
oResult:Add("datumVan":u, cVan).
oResult:Add("datumTot":u, cTot).
oResult:Add("regels":u, iRegels).
oResult:Add("aantal":u, ExactText(dAantal)).
oResult:Add("omzet":u, ExactText(dVerkoop)).
oResult:Add("kost":u, ExactText(dAankoop)).
oResult:Add("marge":u, ExactText(dVerkoop - dAankoop)).
oResult:Add("margePct":u, ExactText(IF dAankoop EQ 0 THEN 0 ELSE (dVerkoop / dAankoop) * 100 - 100)).
IF NOT oResult:WriteFile(ENTRY(3, SESSION:PARAMETER, "|":u), TRUE) THEN
    UNDO, THROW NEW Progress.Lang.AppError("Could not write the reference JSON file.", 0).
