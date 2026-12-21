USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

/* Independent read-only V12 reference for Lijst/LstRecupelAangifte.w:453-709.
   Computes both raw V12 totals (no creditnota sign flip, skipping missing lever-voorzet)
   and contract-signed totals (creditnota negative), plus counts of creditnotas and
   missing lever-voorzet rows so live parity checks on LunaNew 4500 are transparent. */

DEFINE TEMP-TABLE ttV12 NO-UNDO
    FIELD richting  AS CHARACTER
    FIELD artnr     LIKE faclijn.artnr
    FIELD facnr     LIKE factuur.facnr
    FIELD categorie LIKE artikel.recup-categorie
    FIELD aantalV12 AS DECIMAL
    FIELD recupV12  AS DECIMAL
    FIELD aantalSig AS DECIMAL
    FIELD recupSig  AS DECIMAL
    INDEX idxKey IS PRIMARY UNIQUE richting artnr facnr.

DEFINE BUFFER bSub FOR faclijn.
DEFINE VARIABLE cVan           AS CHARACTER  NO-UNDO.
DEFINE VARIABLE cTot           AS CHARACTER  NO-UNDO.
DEFINE VARIABLE dVan           AS DATE       NO-UNDO.
DEFINE VARIABLE dTot           AS DATE       NO-UNDO.
DEFINE VARIABLE wsSubAant      AS DECIMAL    NO-UNDO.
DEFINE VARIABLE iSign          AS INTEGER    NO-UNDO.
DEFINE VARIABLE iMissingVoorz  AS INTEGER    NO-UNDO.
DEFINE VARIABLE iMissingArt    AS INTEGER    NO-UNDO.
DEFINE VARIABLE iCreditLines   AS INTEGER    NO-UNDO.
DEFINE VARIABLE iStortenReg    AS INTEGER    NO-UNDO.
DEFINE VARIABLE iVorderenReg   AS INTEGER    NO-UNDO.
DEFINE VARIABLE dStortenAantV  AS DECIMAL    NO-UNDO.
DEFINE VARIABLE dStortenRecV   AS DECIMAL    NO-UNDO.
DEFINE VARIABLE dStortenAantS  AS DECIMAL    NO-UNDO.
DEFINE VARIABLE dStortenRecS   AS DECIMAL    NO-UNDO.
DEFINE VARIABLE dVorderenAantV AS DECIMAL    NO-UNDO.
DEFINE VARIABLE dVorderenRecV  AS DECIMAL    NO-UNDO.
DEFINE VARIABLE dVorderenAantS AS DECIMAL    NO-UNDO.
DEFINE VARIABLE dVorderenRecS  AS DECIMAL    NO-UNDO.
DEFINE VARIABLE oResult        AS JsonObject NO-UNDO.
DEFINE VARIABLE oStorten       AS JsonObject NO-UNDO.
DEFINE VARIABLE oVorderen      AS JsonObject NO-UNDO.
DEFINE VARIABLE aMissing       AS JsonArray  NO-UNDO.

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

aMissing = NEW JsonArray().

/* bereken-storten (LstRecupelAangifte.w:470-529) */
FOR EACH factuur WHERE factuur.datum GE dVan AND factuur.datum LE dTot AND factuur.land EQ "BE":u NO-LOCK,
    EACH faclijn WHERE faclijn.facnr EQ factuur.facnr
                   AND faclijn.totaal-recupel NE 0
                   AND faclijn.artnr NE "":u
                   AND faclijn.kolomtitel EQ FALSE
                   AND faclijn.subtotaal EQ FALSE NO-LOCK:
    IF faclijn.groepnr NE 0 THEN DO:
        FIND FIRST bSub WHERE bSub.facnr EQ factuur.facnr
                          AND bSub.groepnr EQ faclijn.groepnr
                          AND bSub.subtotaal NO-LOCK NO-ERROR.
        wsSubAant = IF AVAILABLE bSub THEN bSub.aantal ELSE 1.
    END.
    ELSE
        wsSubAant = 1.

    FIND FIRST lever-voorzet WHERE lever-voorzet.voorzetsel NE "":u
                               AND faclijn.artnr BEGINS lever-voorzet.voorzetsel NO-LOCK NO-ERROR.
    IF AVAILABLE lever-voorzet THEN DO:
        IF lever-voorzet.buitenland THEN DO:
            FIND FIRST artikel WHERE artikel.artnr EQ faclijn.artnr NO-LOCK NO-ERROR.
            IF NOT AVAILABLE artikel THEN iMissingArt = iMissingArt + 1.
            FIND ttV12 WHERE ttV12.richting EQ "storten":u
                         AND ttV12.artnr EQ faclijn.artnr
                         AND ttV12.facnr EQ faclijn.facnr NO-ERROR.
            IF NOT AVAILABLE ttV12 THEN DO:
                CREATE ttV12.
                ASSIGN
                    ttV12.richting  = "storten":u
                    ttV12.artnr     = faclijn.artnr
                    ttV12.facnr     = factuur.facnr
                    ttV12.categorie = IF AVAILABLE artikel THEN artikel.recup-categorie ELSE "":u.
            END.
            iSign = IF factuur.type THEN 1 ELSE -1.
            IF NOT factuur.type THEN iCreditLines = iCreditLines + 1.
            ASSIGN
                ttV12.aantalV12 = ttV12.aantalV12 + (faclijn.aantal * wsSubAant)
                ttV12.recupV12  = ttV12.recupV12 + faclijn.totaal-recupel
                ttV12.aantalSig = ttV12.aantalSig + ((faclijn.aantal * wsSubAant) * iSign)
                ttV12.recupSig  = ttV12.recupSig + (faclijn.totaal-recupel * iSign).
        END.
    END.
    ELSE DO:
        iMissingVoorz = iMissingVoorz + 1.
        IF aMissing:Length LT 10 THEN
            aMissing:Add(SUBSTITUTE("storten:&1:&2":u, factuur.facnr, faclijn.artnr)).
    END.
END.

/* bereken-vorderen (LstRecupelAangifte.w:602-659) */
FOR EACH factuur WHERE factuur.datum GE dVan AND factuur.datum LE dTot AND factuur.land NE "BE":u NO-LOCK,
    EACH faclijn WHERE faclijn.facnr EQ factuur.facnr
                   AND faclijn.artnr NE "":u
                   AND faclijn.kolomtitel EQ FALSE
                   AND faclijn.subtotaal EQ FALSE NO-LOCK:
    IF faclijn.groepnr NE 0 THEN DO:
        FIND FIRST bSub WHERE bSub.facnr EQ factuur.facnr
                          AND bSub.groepnr EQ faclijn.groepnr
                          AND bSub.subtotaal NO-LOCK NO-ERROR.
        wsSubAant = IF AVAILABLE bSub THEN bSub.aantal ELSE 1.
    END.
    ELSE
        wsSubAant = 1.

    FIND FIRST lever-voorzet WHERE lever-voorzet.voorzetsel NE "":u
                               AND faclijn.artnr BEGINS lever-voorzet.voorzetsel NO-LOCK NO-ERROR.
    IF AVAILABLE lever-voorzet THEN DO:
        IF lever-voorzet.buitenland EQ FALSE THEN DO:
            FIND FIRST artikel WHERE artikel.artnr EQ faclijn.artnr NO-LOCK NO-ERROR.
            IF NOT AVAILABLE artikel THEN iMissingArt = iMissingArt + 1.
            FIND ttV12 WHERE ttV12.richting EQ "vorderen":u
                         AND ttV12.artnr EQ faclijn.artnr
                         AND ttV12.facnr EQ faclijn.facnr NO-ERROR.
            IF NOT AVAILABLE ttV12 THEN DO:
                CREATE ttV12.
                ASSIGN
                    ttV12.richting  = "vorderen":u
                    ttV12.artnr     = faclijn.artnr
                    ttV12.facnr     = factuur.facnr.
            END.
            IF AVAILABLE artikel THEN DO:
                iSign = IF factuur.type THEN 1 ELSE -1.
                IF NOT factuur.type THEN iCreditLines = iCreditLines + 1.
                ASSIGN
                    ttV12.categorie = artikel.recup-categorie
                    ttV12.aantalV12 = ttV12.aantalV12 + (faclijn.aantal * wsSubAant)
                    ttV12.recupV12  = ttV12.recupV12 + ((faclijn.aantal * wsSubAant) * artikel.recupel)
                    ttV12.aantalSig = ttV12.aantalSig + ((faclijn.aantal * wsSubAant) * iSign)
                    ttV12.recupSig  = ttV12.recupSig + (((faclijn.aantal * wsSubAant) * artikel.recupel) * iSign).
            END.
        END.
    END.
    ELSE DO:
        iMissingVoorz = iMissingVoorz + 1.
        IF aMissing:Length LT 10 THEN
            aMissing:Add(SUBSTITUTE("vorderen:&1:&2":u, factuur.facnr, faclijn.artnr)).
    END.
END.

FOR EACH ttV12 NO-LOCK:
    IF ttV12.richting EQ "storten":u THEN
        ASSIGN
            iStortenReg   = iStortenReg + 1
            dStortenAantV = dStortenAantV + ttV12.aantalV12
            dStortenRecV  = dStortenRecV + ttV12.recupV12
            dStortenAantS = dStortenAantS + ttV12.aantalSig
            dStortenRecS  = dStortenRecS + ttV12.recupSig.
    ELSE
        ASSIGN
            iVorderenReg   = iVorderenReg + 1
            dVorderenAantV = dVorderenAantV + ttV12.aantalV12
            dVorderenRecV  = dVorderenRecV + ttV12.recupV12
            dVorderenAantS = dVorderenAantS + ttV12.aantalSig
            dVorderenRecS  = dVorderenRecS + ttV12.recupSig.
END.

oStorten = NEW JsonObject().
oStorten:Add("regels":u, iStortenReg).
oStorten:Add("aantalV12":u, ExactText(dStortenAantV)).
oStorten:Add("recupelV12":u, ExactText(dStortenRecV)).
oStorten:Add("aantal":u, ExactText(dStortenAantS)).
oStorten:Add("recupel":u, ExactText(dStortenRecS)).

oVorderen = NEW JsonObject().
oVorderen:Add("regels":u, iVorderenReg).
oVorderen:Add("aantalV12":u, ExactText(dVorderenAantV)).
oVorderen:Add("recupelV12":u, ExactText(dVorderenRecV)).
oVorderen:Add("aantal":u, ExactText(dVorderenAantS)).
oVorderen:Add("recupel":u, ExactText(dVorderenRecS)).

oResult = NEW JsonObject().
oResult:Add("datumVan":u, cVan).
oResult:Add("datumTot":u, cTot).
oResult:Add("storten":u, oStorten).
oResult:Add("vorderen":u, oVorderen).
oResult:Add("nettoTeStortenV12":u, ExactText(dStortenRecV - dVorderenRecV)).
oResult:Add("nettoTeStorten":u, ExactText(dStortenRecS - dVorderenRecS)).
oResult:Add("missingVoorzetsel":u, iMissingVoorz).
oResult:Add("missingArtikel":u, iMissingArt).
oResult:Add("creditnotaRegels":u, iCreditLines).
oResult:Add("missingSample":u, aMissing).

IF NOT oResult:WriteFile(ENTRY(3, SESSION:PARAMETER, "|":u), TRUE) THEN
    UNDO, THROW NEW Progress.Lang.AppError("Could not write the reference JSON file.", 0).
