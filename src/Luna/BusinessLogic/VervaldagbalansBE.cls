/*------------------------------------------------------------------------
    File        : VervaldagbalansBE.cls
    Purpose     : Read-only Business Entity for the Week 52 action 52-3
                  vervaldagbalans overview, equivalent to LunaV12
                  Lijst/LstOpen.w (openstaand/vervallen, vervallen,
                  vervallen op datum, 30-60d, 60-90d, >90d).
    Rules       : - Read-only (NO-LOCK on betaal, factuur, klant). No writes,
                    no cache, no row cap/truncation.
                  - V12-equivalent sign rule (DB-12): betaal.type = TRUE ->
                    FAC (+1), betaal.type = FALSE -> CRE (-1). Totals and
                    row amounts apply this sign explicitly.
                  - Aging buckets relative to peildatum (TODAY), matching
                    LstOpen.w:642-683:
                      vervallen:  betaal.vervaldat < peildatum
                      openstaand: betaal.vervaldat >= peildatum
                      days = peildatum - betaal.vervaldat
                        <= 30        -> tot30
                        > 30 & <= 60 -> d30_60
                        > 60 & <= 90 -> d60_90
                        > 90         -> d90Plus
                  - ERP-ADVIES item 6: totals are computed live and exact
                    from source rows. Any source anomaly (orphan betaal
                    without factuur, missing vervaldat, missing bedrag/saldo,
                    mixed currencies) sets exactTotaal = FALSE and emits a
                    blocking warning in waarschuwingen.
    Syntax      : Called from Luna.Web.RapportageHandler
                  (GET /web/rapportage/vervaldagbalans).
    Author(s)   : Devin
    Created     : 2026-12-17
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.VervaldagbalansBE:

    DEFINE PRIVATE VARIABLE dPeildatum            AS DATE       NO-UNDO.
    DEFINE PRIVATE VARIABLE cModus                AS CHARACTER  NO-UNDO.
    DEFINE PRIVATE VARIABLE dVervalDatum          AS DATE       NO-UNDO.
    DEFINE PRIVATE VARIABLE lAlleenVoorschot      AS LOGICAL    NO-UNDO.

    DEFINE PRIVATE VARIABLE deVervTotaal          AS DECIMAL    NO-UNDO.
    DEFINE PRIVATE VARIABLE deVervTot30           AS DECIMAL    NO-UNDO.
    DEFINE PRIVATE VARIABLE deVerv30_60           AS DECIMAL    NO-UNDO.
    DEFINE PRIVATE VARIABLE deVerv60_90           AS DECIMAL    NO-UNDO.
    DEFINE PRIVATE VARIABLE deVerv90Plus          AS DECIMAL    NO-UNDO.

    DEFINE PRIVATE VARIABLE deOpenTotaal          AS DECIMAL    NO-UNDO.
    DEFINE PRIVATE VARIABLE deOpenTot30           AS DECIMAL    NO-UNDO.
    DEFINE PRIVATE VARIABLE deOpen30_60           AS DECIMAL    NO-UNDO.
    DEFINE PRIVATE VARIABLE deOpen60_90           AS DECIMAL    NO-UNDO.
    DEFINE PRIVATE VARIABLE deOpen90Plus          AS DECIMAL    NO-UNDO.

    DEFINE PRIVATE VARIABLE iAantalFacturen       AS INTEGER    NO-UNDO.
    DEFINE PRIVATE VARIABLE iAantalKlanten        AS INTEGER    NO-UNDO.
    DEFINE PRIVATE VARIABLE iLastKlnr             AS INTEGER    NO-UNDO.
    DEFINE PRIVATE VARIABLE iOntbrekendeFacturen  AS INTEGER    NO-UNDO.
    DEFINE PRIVATE VARIABLE iOntbrekendeVervaldat AS INTEGER    NO-UNDO.
    DEFINE PRIVATE VARIABLE iOntbrekendeBedragen  AS INTEGER    NO-UNDO.
    DEFINE PRIVATE VARIABLE iOntbrekendeValutas   AS INTEGER    NO-UNDO.
    DEFINE PRIVATE VARIABLE cValutas              AS CHARACTER  NO-UNDO.
    DEFINE PRIVATE VARIABLE oItems                AS JsonArray  NO-UNDO.

    /*------------------------------------------------------------------------------
        Purpose: Builds a bucket totals JsonObject with exact decimal fields.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE JsonObject BuildBucketTotals(
        INPUT pdeTotaal AS DECIMAL,
        INPUT pdeTot30  AS DECIMAL,
        INPUT pde30_60  AS DECIMAL,
        INPUT pde60_90  AS DECIMAL,
        INPUT pde90Plus AS DECIMAL ):

        DEFINE VARIABLE oObj AS JsonObject NO-UNDO.

        oObj = NEW JsonObject().
        oObj:Add("totaal":u,  pdeTotaal).
        oObj:Add("tot30":u,   pdeTot30).
        oObj:Add("d30_60":u,  pde30_60).
        oObj:Add("d60_90":u,  pde60_90).
        oObj:Add("d90Plus":u, pde90Plus).

        RETURN oObj.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Processes a single open betaal record against the active mode
                 and filters, updating exact totals and anomaly counters.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID ProcessBetaalRow( BUFFER pbBetaal FOR betaal ):

        DEFINE BUFFER bFactuur FOR factuur.
        DEFINE BUFFER bKlant   FOR klant.

        DEFINE VARIABLE cType        AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE iMpl         AS INTEGER    NO-UNDO.
        DEFINE VARIABLE deBedrag     AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE deSaldo      AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE lVervallen   AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE iDagen       AS INTEGER    NO-UNDO.
        DEFINE VARIABLE cBucket      AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cMunt        AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cKlantNaam   AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cNetTel      AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cTel         AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cKlantTel    AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE lKlantFound  AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE cVperiode    AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE lVoorschot   AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE oRij         AS JsonObject NO-UNDO.

        /* Match V12 LstOpen.w inner join: FIRST factuur OF betaal NO-LOCK. */
        FIND FIRST bFactuur NO-LOCK WHERE bFactuur.facnr EQ pbBetaal.facnr NO-ERROR.
        IF NOT AVAILABLE bFactuur THEN
        DO:
            iOntbrekendeFacturen = iOntbrekendeFacturen + 1.
            RETURN.
        END.

        lVoorschot = (bFactuur.swFactuur EQ TRUE).
        IF lAlleenVoorschot AND NOT lVoorschot THEN
            RETURN.

        /* Check missing due date before date-based filtering. */
        IF pbBetaal.vervaldat EQ ? THEN
        DO:
            iOntbrekendeVervaldat = iOntbrekendeVervaldat + 1.
            IF cModus NE "openstaand-vervallen":u THEN
                RETURN.
            ASSIGN
                lVervallen = FALSE
                iDagen     = ?
                cBucket    = "onbekend":u.
        END.
        ELSE
        DO:
            ASSIGN
                iDagen     = dPeildatum - pbBetaal.vervaldat
                lVervallen = (pbBetaal.vervaldat LT dPeildatum).

            /* Mode-specific selection matching V12 LstOpen.w. */
            CASE cModus:
                WHEN "openstaand-vervallen":u THEN .
                WHEN "vervallen":u THEN
                    IF NOT lVervallen THEN RETURN.
                WHEN "vervallen-op-datum":u THEN
                    IF pbBetaal.vervaldat GT dVervalDatum THEN RETURN.
                WHEN "30-60":u THEN
                    IF NOT (iDagen GT 30 AND iDagen LE 60) THEN RETURN.
                WHEN "60-90":u THEN
                    IF NOT (iDagen GT 60 AND iDagen LE 90) THEN RETURN.
                WHEN "90-plus":u THEN
                    IF NOT (iDagen GT 90) THEN RETURN.
            END CASE.

            IF iDagen LE 30 THEN
                cBucket = "tot30":u.
            ELSE IF iDagen GT 30 AND iDagen LE 60 THEN
                cBucket = "30-60":u.
            ELSE IF iDagen GT 60 AND iDagen LE 90 THEN
                cBucket = "60-90":u.
            ELSE
                cBucket = "90-plus":u.
        END.

        /* Sign rule (DB-12 / LstOpen.w:632-641): FAC = +1, CRE = -1. */
        IF pbBetaal.type EQ TRUE THEN
            ASSIGN
                cType = "FAC":u
                iMpl  = 1.
        ELSE
            ASSIGN
                cType = "CRE":u
                iMpl  = -1.

        IF pbBetaal.bedrag EQ ? OR pbBetaal.saldo EQ ? THEN
        DO:
            iOntbrekendeBedragen = iOntbrekendeBedragen + 1.
            ASSIGN
                deBedrag = (IF pbBetaal.bedrag NE ? THEN pbBetaal.bedrag * iMpl ELSE 0)
                deSaldo  = (IF pbBetaal.saldo  NE ? THEN pbBetaal.saldo  * iMpl ELSE 0).
        END.
        ELSE
            ASSIGN
                deBedrag = pbBetaal.bedrag * iMpl
                deSaldo  = pbBetaal.saldo  * iMpl.

        /* Track currencies to detect missing or mixed-currency totals. */
        cMunt = CAPS(TRIM(IF pbBetaal.munt NE ? THEN pbBetaal.munt ELSE "":u)).
        IF cMunt EQ "":u THEN
            iOntbrekendeValutas = iOntbrekendeValutas + 1.
        ELSE IF LOOKUP(cMunt, cValutas) EQ 0 THEN
            cValutas = (IF cValutas EQ "":u THEN cMunt ELSE cValutas + ",":u + cMunt).

        /* Accumulate exact totals per Vervallen / Openstaand and aging bucket. */
        IF lVervallen THEN
        DO:
            deVervTotaal = deVervTotaal + deSaldo.
            CASE cBucket:
                WHEN "tot30":u   THEN deVervTot30  = deVervTot30  + deSaldo.
                WHEN "30-60":u   THEN deVerv30_60  = deVerv30_60  + deSaldo.
                WHEN "60-90":u   THEN deVerv60_90  = deVerv60_90  + deSaldo.
                WHEN "90-plus":u THEN deVerv90Plus = deVerv90Plus + deSaldo.
            END CASE.
        END.
        ELSE
        DO:
            deOpenTotaal = deOpenTotaal + deSaldo.
            CASE cBucket:
                WHEN "tot30":u   THEN deOpenTot30  = deOpenTot30  + deSaldo.
                WHEN "30-60":u   THEN deOpen30_60  = deOpen30_60  + deSaldo.
                WHEN "60-90":u   THEN deOpen60_90  = deOpen60_90  + deSaldo.
                WHEN "90-plus":u THEN deOpen90Plus = deOpen90Plus + deSaldo.
            END CASE.
        END.

        /* Lookup klant (same as LstOpen.w:612-620: missing klant keeps row). */
        FIND FIRST bKlant NO-LOCK WHERE bKlant.klnr EQ pbBetaal.klnr NO-ERROR.
        IF AVAILABLE bKlant THEN
        DO:
            ASSIGN
                lKlantFound = TRUE
                cKlantNaam  = TRIM(IF bKlant.naam    NE ? THEN bKlant.naam    ELSE "":u)
                cNetTel     = TRIM(IF bKlant.net-tel NE ? THEN bKlant.net-tel ELSE "":u)
                cTel        = TRIM(IF bKlant.tel     NE ? THEN bKlant.tel     ELSE "":u).
            IF cNetTel NE "":u AND cTel NE "":u THEN
                cKlantTel = cNetTel + "/":u + cTel.
            ELSE
                cKlantTel = cNetTel + cTel.
        END.
        ELSE
            ASSIGN
                lKlantFound = FALSE
                cKlantNaam  = "":u
                cKlantTel   = "":u.

        cVperiode = TRIM(IF bFactuur.vperiode NE ? THEN bFactuur.vperiode ELSE "":u).

        iAantalFacturen = iAantalFacturen + 1.
        IF iLastKlnr EQ ? OR pbBetaal.klnr NE iLastKlnr THEN
            ASSIGN
                iAantalKlanten = iAantalKlanten + 1
                iLastKlnr      = pbBetaal.klnr.

        oRij = NEW JsonObject().
        oRij:Add("facnr":u,         pbBetaal.facnr).
        oRij:Add("type":u,          cType).
        oRij:Add("klnr":u,          pbBetaal.klnr).
        oRij:Add("klantNaam":u,     cKlantNaam).
        oRij:Add("klantTelefoon":u, cKlantTel).
        oRij:Add("klantGevonden":u, lKlantFound).
        IF pbBetaal.datum NE ? THEN
            oRij:Add("datum":u, ISO-DATE(pbBetaal.datum)).
        ELSE
            oRij:AddNull("datum":u).
        IF pbBetaal.vervaldat NE ? THEN
            oRij:Add("vervaldatum":u, ISO-DATE(pbBetaal.vervaldat)).
        ELSE
            oRij:AddNull("vervaldatum":u).
        oRij:Add("vperiode":u,   cVperiode).
        oRij:Add("bedrag":u,     deBedrag).
        oRij:Add("saldo":u,      deSaldo).
        oRij:Add("munt":u,       cMunt).
        oRij:Add("vervallen":u,  lVervallen).
        IF iDagen NE ? THEN
            oRij:Add("dagenVervallen":u, iDagen).
        ELSE
            oRij:AddNull("dagenVervallen":u).
        oRij:Add("bucket":u,     cBucket).
        oRij:Add("voorschot":u,  lVoorschot).

        oItems:Add(oRij).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Computes the live, exact vervaldagbalans overview.
        Params : pcModus          - "openstaand-vervallen" (default), "vervallen",
                                    "vervallen-op-datum", "30-60", "60-90", "90-plus"
                 pdVervalDatum    - required when pcModus = "vervallen-op-datum"
                 plAlleenVoorschot - TRUE -> only factuur.swFactuur = TRUE
                 piKlnr           - optional klantnr filter (? = all customers)
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC JsonObject GetVervaldagbalans(
        INPUT pcModus           AS CHARACTER,
        INPUT pdVervalDatum     AS DATE,
        INPUT plAlleenVoorschot AS LOGICAL,
        INPUT piKlnr            AS INTEGER ):

        DEFINE BUFFER bBetaal FOR betaal.

        DEFINE VARIABLE oResult         AS JsonObject NO-UNDO.
        DEFINE VARIABLE oFilters        AS JsonObject NO-UNDO.
        DEFINE VARIABLE oTotalen        AS JsonObject NO-UNDO.
        DEFINE VARIABLE oWaarschuwingen AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oValutas        AS JsonArray  NO-UNDO.
        DEFINE VARIABLE lExactTotaal    AS LOGICAL    NO-UNDO INITIAL TRUE.
        DEFINE VARIABLE iIdx            AS INTEGER    NO-UNDO.

        cModus = TRIM(IF pcModus NE ? AND pcModus NE "":u THEN LC(pcModus) ELSE "openstaand-vervallen":u).

        IF INDEX(cModus, ",":u) GT 0
           OR LOOKUP(cModus, "openstaand-vervallen,vervallen,vervallen-op-datum,30-60,60-90,90-plus":u) EQ 0 THEN
            UNDO, THROW NEW AppError(
                SUBSTITUTE("Ongeldige modus '&1' - verwacht openstaand-vervallen, vervallen, vervallen-op-datum, 30-60, 60-90 of 90-plus":u, cModus),
                400).

        IF cModus EQ "vervallen-op-datum":u AND pdVervalDatum EQ ? THEN
            UNDO, THROW NEW AppError(
                "Parameter vervalDatum (YYYY-MM-DD) is verplicht voor modus vervallen-op-datum":u,
                400).

        ASSIGN
            dPeildatum            = TODAY
            dVervalDatum          = pdVervalDatum
            lAlleenVoorschot      = (plAlleenVoorschot EQ TRUE)
            deVervTotaal          = 0
            deVervTot30           = 0
            deVerv30_60           = 0
            deVerv60_90           = 0
            deVerv90Plus          = 0
            deOpenTotaal          = 0
            deOpenTot30           = 0
            deOpen30_60           = 0
            deOpen60_90           = 0
            deOpen90Plus          = 0
            iAantalFacturen       = 0
            iAantalKlanten        = 0
            iLastKlnr             = ?
            iOntbrekendeFacturen  = 0
            iOntbrekendeVervaldat = 0
            iOntbrekendeBedragen  = 0
            iOntbrekendeValutas   = 0
            cValutas              = "":u
            oItems                = NEW JsonArray().

        /* Use betaal-x2 when filtering on a specific klantnr; otherwise scan
           open betaal rows NO-LOCK in V12 LstOpen.w order (klnr, vervaldat). */
        IF piKlnr NE ? THEN
        DO:
            FOR EACH bBetaal NO-LOCK
                WHERE bBetaal.klnr EQ piKlnr
                  AND bBetaal.swBetaald EQ FALSE
                BY bBetaal.klnr
                BY bBetaal.vervaldat
                BY bBetaal.facnr:
                ProcessBetaalRow(BUFFER bBetaal).
            END.
        END.
        ELSE
        DO:
            FOR EACH bBetaal NO-LOCK
                WHERE bBetaal.swBetaald EQ FALSE
                BY bBetaal.klnr
                BY bBetaal.vervaldat
                BY bBetaal.facnr:
                ProcessBetaalRow(BUFFER bBetaal).
            END.
        END.

        /* Assemble blocking warnings per ERP-ADVIES item 6. */
        oWaarschuwingen = NEW JsonArray().

        IF iOntbrekendeFacturen GT 0 THEN
        DO:
            lExactTotaal = FALSE.
            oWaarschuwingen:Add(SUBSTITUTE(
                "&1 openstaande betaalpost(en) zonder gekoppelde factuur zijn uitgesloten (conform V12 LstOpen.w).":u,
                iOntbrekendeFacturen)).
        END.

        IF iOntbrekendeVervaldat GT 0 THEN
        DO:
            lExactTotaal = FALSE.
            oWaarschuwingen:Add(SUBSTITUTE(
                "&1 openstaande factuur/facturen zonder vervaldatum: verdeling over vervalcategorieen is onvolledig.":u,
                iOntbrekendeVervaldat)).
        END.

        IF iOntbrekendeBedragen GT 0 THEN
        DO:
            lExactTotaal = FALSE.
            oWaarschuwingen:Add(SUBSTITUTE(
                "&1 openstaande post(en) met ontbrekend bedrag of saldo: totaal is niet volledig exact.":u,
                iOntbrekendeBedragen)).
        END.

        IF iOntbrekendeValutas GT 0 THEN
        DO:
            lExactTotaal = FALSE.
            oWaarschuwingen:Add(SUBSTITUTE(
                "&1 openstaande post(en) zonder valuta: totaal is niet volledig exact.":u,
                iOntbrekendeValutas)).
        END.

        IF cValutas NE "":u AND NUM-ENTRIES(cValutas) GT 1 THEN
        DO:
            lExactTotaal = FALSE.
            oWaarschuwingen:Add(SUBSTITUTE(
                "Meerdere valuta's gevonden (&1): bedragen zijn niet naar een eenheidsvaluta omgerekend.":u,
                REPLACE(cValutas, ",":u, ", ":u))).
        END.

        oValutas = NEW JsonArray().
        IF cValutas NE "":u THEN
        DO iIdx = 1 TO NUM-ENTRIES(cValutas):
            oValutas:Add(ENTRY(iIdx, cValutas)).
        END.

        oFilters = NEW JsonObject().
        oFilters:Add("modus":u, cModus).
        IF dVervalDatum NE ? THEN
            oFilters:Add("vervalDatum":u, ISO-DATE(dVervalDatum)).
        ELSE
            oFilters:AddNull("vervalDatum":u).
        oFilters:Add("alleenVoorschot":u, lAlleenVoorschot).
        IF piKlnr NE ? THEN
            oFilters:Add("klnr":u, piKlnr).
        ELSE
            oFilters:AddNull("klnr":u).

        oTotalen = NEW JsonObject().
        oTotalen:Add("vervallen":u, BuildBucketTotals(
            deVervTotaal, deVervTot30, deVerv30_60, deVerv60_90, deVerv90Plus)).
        oTotalen:Add("openstaand":u, BuildBucketTotals(
            deOpenTotaal, deOpenTot30, deOpen30_60, deOpen60_90, deOpen90Plus)).
        oTotalen:Add("totaal":u, BuildBucketTotals(
            deVervTotaal + deOpenTotaal,
            deVervTot30  + deOpenTot30,
            deVerv30_60  + deOpen30_60,
            deVerv60_90  + deOpen60_90,
            deVerv90Plus + deOpen90Plus)).

        oResult = NEW JsonObject().
        oResult:Add("peildatum":u,      ISO-DATE(dPeildatum)).
        oResult:Add("generatedAt":u,    ISO-DATE(NOW)).
        oResult:Add("filters":u,        oFilters).
        oResult:Add("exactTotaal":u,    lExactTotaal).
        oResult:Add("waarschuwingen":u, oWaarschuwingen).
        oResult:Add("valutas":u,        oValutas).
        oResult:Add("aantalFacturen":u, iAantalFacturen).
        oResult:Add("aantalKlanten":u,  iAantalKlanten).
        oResult:Add("totalen":u,        oTotalen).
        oResult:Add("items":u,          oItems).

        RETURN oResult.

    END METHOD.

END CLASS.
