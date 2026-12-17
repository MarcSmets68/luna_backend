/*------------------------------------------------------------------------
    File        : 52-3-vervaldagbalans-check.p
    Purpose     : Read-only 4500 parity check comparing direct V12 LstOpen.w
                  source logic against Luna.BusinessLogic.VervaldagbalansBE
                  across all modes (openstaand-vervallen, vervallen,
                  vervallen-op-datum, 30-60, 60-90, 90-plus) and voorschot.
    Notes       : NO-LOCK reads only. Zero writes.
  ----------------------------------------------------------------------*/

USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Luna.BusinessLogic.VervaldagbalansBE.

DEFINE BUFFER bBetaal  FOR betaal.
DEFINE BUFFER bFactuur FOR factuur.

DEFINE VARIABLE oBe       AS VervaldagbalansBE NO-UNDO.
DEFINE VARIABLE oRes      AS JsonObject        NO-UNDO.
DEFINE VARIABLE oTot      AS JsonObject        NO-UNDO.
DEFINE VARIABLE oVerv     AS JsonObject        NO-UNDO.
DEFINE VARIABLE oOpen     AS JsonObject        NO-UNDO.
DEFINE VARIABLE oAll      AS JsonObject        NO-UNDO.
DEFINE VARIABLE oWarn     AS JsonArray         NO-UNDO.
DEFINE VARIABLE dToday    AS DATE              NO-UNDO.
DEFINE VARIABLE dEndMonth AS DATE              NO-UNDO.

DEFINE VARIABLE deV12VervTot   AS DECIMAL NO-UNDO.
DEFINE VARIABLE deV12Verv30    AS DECIMAL NO-UNDO.
DEFINE VARIABLE deV12Verv3060  AS DECIMAL NO-UNDO.
DEFINE VARIABLE deV12Verv6090  AS DECIMAL NO-UNDO.
DEFINE VARIABLE deV12Verv90    AS DECIMAL NO-UNDO.
DEFINE VARIABLE deV12OpenTot   AS DECIMAL NO-UNDO.
DEFINE VARIABLE deV12Open30    AS DECIMAL NO-UNDO.
DEFINE VARIABLE deV12Open3060  AS DECIMAL NO-UNDO.
DEFINE VARIABLE deV12Open6090  AS DECIMAL NO-UNDO.
DEFINE VARIABLE deV12Open90    AS DECIMAL NO-UNDO.
DEFINE VARIABLE iV12Rows       AS INTEGER NO-UNDO.
DEFINE VARIABLE iMpl           AS INTEGER NO-UNDO.
DEFINE VARIABLE iDag           AS INTEGER NO-UNDO.
DEFINE VARIABLE lVerv          AS LOGICAL NO-UNDO.
DEFINE VARIABLE lMismatch      AS LOGICAL NO-UNDO INITIAL FALSE.
DEFINE VARIABLE iIdx           AS INTEGER NO-UNDO.

PROCEDURE RunCheck:
    DEFINE INPUT PARAMETER pcModus     AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pdVervalDat AS DATE      NO-UNDO.
    DEFINE INPUT PARAMETER plVoorschot AS LOGICAL   NO-UNDO.

    ASSIGN
        deV12VervTot  = 0 deV12Verv30 = 0 deV12Verv3060 = 0 deV12Verv6090 = 0 deV12Verv90 = 0
        deV12OpenTot  = 0 deV12Open30 = 0 deV12Open3060 = 0 deV12Open6090 = 0 deV12Open90 = 0
        iV12Rows      = 0.

    FOR EACH bBetaal NO-LOCK WHERE bBetaal.swBetaald EQ FALSE,
        FIRST bFactuur OF bBetaal NO-LOCK WHERE (IF plVoorschot THEN bFactuur.swFactuur ELSE TRUE):

        IF bBetaal.vervaldat EQ ? THEN
        DO:
            IF pcModus NE "openstaand-vervallen":u THEN NEXT.
            iMpl = (IF bBetaal.type EQ TRUE THEN 1 ELSE -1).
            deV12OpenTot = deV12OpenTot + (IF bBetaal.saldo NE ? THEN bBetaal.saldo * iMpl ELSE 0).
            iV12Rows = iV12Rows + 1.
            NEXT.
        END.

        iDag  = dToday - bBetaal.vervaldat.
        lVerv = (bBetaal.vervaldat LT dToday).

        CASE pcModus:
            WHEN "openstaand-vervallen":u THEN .
            WHEN "vervallen":u THEN IF NOT lVerv THEN NEXT.
            WHEN "vervallen-op-datum":u THEN IF bBetaal.vervaldat GT pdVervalDat THEN NEXT.
            WHEN "30-60":u THEN IF NOT (iDag GT 30 AND iDag LE 60) THEN NEXT.
            WHEN "60-90":u THEN IF NOT (iDag GT 60 AND iDag LE 90) THEN NEXT.
            WHEN "90-plus":u THEN IF NOT (iDag GT 90) THEN NEXT.
        END CASE.

        iMpl = (IF bBetaal.type EQ TRUE THEN 1 ELSE -1).
        iV12Rows = iV12Rows + 1.

        IF lVerv THEN
        DO:
            deV12VervTot = deV12VervTot + (bBetaal.saldo * iMpl).
            IF iDag LE 30 THEN deV12Verv30 = deV12Verv30 + (bBetaal.saldo * iMpl).
            ELSE IF iDag LE 60 THEN deV12Verv3060 = deV12Verv3060 + (bBetaal.saldo * iMpl).
            ELSE IF iDag LE 90 THEN deV12Verv6090 = deV12Verv6090 + (bBetaal.saldo * iMpl).
            ELSE deV12Verv90 = deV12Verv90 + (bBetaal.saldo * iMpl).
        END.
        ELSE
        DO:
            deV12OpenTot = deV12OpenTot + (bBetaal.saldo * iMpl).
            IF iDag LE 30 THEN deV12Open30 = deV12Open30 + (bBetaal.saldo * iMpl).
            ELSE IF iDag LE 60 THEN deV12Open3060 = deV12Open3060 + (bBetaal.saldo * iMpl).
            ELSE IF iDag LE 90 THEN deV12Open6090 = deV12Open6090 + (bBetaal.saldo * iMpl).
            ELSE deV12Open90 = deV12Open90 + (bBetaal.saldo * iMpl).
        END.
    END.

    oRes  = oBe:GetVervaldagbalans(pcModus, pdVervalDat, plVoorschot, ?).
    oTot  = oRes:GetJsonObject("totalen":u).
    oVerv = oTot:GetJsonObject("vervallen":u).
    oOpen = oTot:GetJsonObject("openstaand":u).
    oAll  = oTot:GetJsonObject("totaal":u).
    oWarn = oRes:GetJsonArray("waarschuwingen":u).

    PUT UNFORMATTED
        "MODE=" pcModus " VOORSCHOT=" plVoorschot
        " ROWS=" oRes:GetInteger("aantalFacturen":u) "/" iV12Rows
        " KLANTEN=" oRes:GetInteger("aantalKlanten":u)
        " EXACT=" oRes:GetLogical("exactTotaal":u)
        " VERV=" oVerv:GetDecimal("totaal":u) "/" deV12VervTot
        " OPEN=" oOpen:GetDecimal("totaal":u) "/" deV12OpenTot
        " TOT=" oAll:GetDecimal("totaal":u) "/" (deV12VervTot + deV12OpenTot)
        " B30=" oVerv:GetDecimal("tot30":u) "/" deV12Verv30
        " B3060=" oVerv:GetDecimal("d30_60":u) "/" deV12Verv3060
        " B6090=" oVerv:GetDecimal("d60_90":u) "/" deV12Verv6090
        " B90=" oVerv:GetDecimal("d90Plus":u) "/" deV12Verv90
        SKIP.

    IF oWarn:Length GT 0 THEN
    DO iIdx = 1 TO oWarn:Length:
        PUT UNFORMATTED "  WARN: " oWarn:GetCharacter(iIdx) SKIP.
    END.

    IF oRes:GetInteger("aantalFacturen":u) NE iV12Rows
       OR oVerv:GetDecimal("totaal":u)  NE deV12VervTot
       OR oOpen:GetDecimal("totaal":u)  NE deV12OpenTot
       OR oVerv:GetDecimal("tot30":u)   NE deV12Verv30
       OR oVerv:GetDecimal("d30_60":u)  NE deV12Verv3060
       OR oVerv:GetDecimal("d60_90":u)  NE deV12Verv6090
       OR oVerv:GetDecimal("d90Plus":u) NE deV12Verv90 THEN
    DO:
        PUT UNFORMATTED "  MISMATCH DETECTED!" SKIP.
        lMismatch = TRUE.
    END.
END PROCEDURE.

dToday    = TODAY.
dEndMonth = dToday + 14.
oBe       = NEW VervaldagbalansBE().

RUN RunCheck("openstaand-vervallen":u, ?, FALSE).
RUN RunCheck("vervallen":u, ?, FALSE).
RUN RunCheck("vervallen-op-datum":u, dEndMonth, FALSE).
RUN RunCheck("30-60":u, ?, FALSE).
RUN RunCheck("60-90":u, ?, FALSE).
RUN RunCheck("90-plus":u, ?, FALSE).
RUN RunCheck("openstaand-vervallen":u, ?, TRUE).

IF lMismatch THEN
    QUIT.
