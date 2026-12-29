/*------------------------------------------------------------------------
    File        : RapportageHandler.cls
    Purpose     : WebHandler mounted at /rapportage for the "Rapportage"
                  section - a dedicated mount point (not bolted onto any
                  existing CRUD handler) since this section is expected to
                  grow more than one report over time.
    Syntax      : GET /web/rapportage/verkoop-fur - Verkoop FUR dealer
                  overview (see Luna.BusinessLogic.VerkoopFurBE).
    Description : Thin WebHandler only - routing/parsing/response shaping.
                  The path after /rapportage/ must be a known literal report
                  route. Unknown -> 400. All
                  business logic and DB access lives in
                  Luna.BusinessLogic.VerkoopFurBE / OmzetanalyseDealersBE. See
                  docs/architecture/verkoop-fur-ontwerp.md for the full
                  design.
    Author(s)   : Devin
    Created     : 2026-09-03
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING OpenEdge.Web.WebResponseWriter.
USING OpenEdge.Net.HTTP.StatusCodeEnum.
USING OpenEdge.Web.IWebRequest.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.ObjectModelParser.
USING Luna.BusinessLogic.VerkoopFurBE.
USING Luna.BusinessLogic.KlantorderOverzichtBE.
USING Luna.BusinessLogic.VervaldagbalansBE.
USING Luna.BusinessLogic.OmzetMargeBE.
USING Luna.BusinessLogic.ReservatiesBE.
USING Luna.BusinessLogic.InventarisverschillenBE.
USING Luna.BusinessLogic.RecupelAangifteBE.
USING Luna.BusinessLogic.KantoorplanningBE.
USING Luna.BusinessLogic.OmzetanalyseDealersBE.
USING Luna.BusinessLogic.OmzetanalyseDealersCacheService.
USING Luna.BusinessLogic.OpenInkoopBE.
USING Luna.Web.Util.QueryParamHelper.
USING Luna.BusinessLogic.AuthGuard.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.RapportageHandler INHERITS Luna.Web.LunaWebHandler:

    /* URI mapping in openedge.properties is "/rapportage" with the
       implicit trailing wildcard, so this also matches every nested path
       below it too (e.g. "/rapportage/verkoop-fur"). This constant is the
       mount point we strip off PathInfo to find the remaining path
       segment(s). */
    DEFINE PRIVATE VARIABLE cMountPoint AS CHARACTER NO-UNDO INITIAL "/rapportage":u.

    DEFINE PRIVATE VARIABLE cVerkoopFurSegment      AS CHARACTER NO-UNDO INITIAL "verkoop-fur":u.
    DEFINE PRIVATE VARIABLE cOmzetSegment           AS CHARACTER NO-UNDO INITIAL "omzetanalyse-dealers":u.
    DEFINE PRIVATE VARIABLE cOmzetSoortenSegment    AS CHARACTER NO-UNDO INITIAL "omzetanalyse-dealers/soorten":u.
    DEFINE PRIVATE VARIABLE cVervaldagbalansSegment AS CHARACTER NO-UNDO INITIAL "vervaldagbalans":u.
    DEFINE PRIVATE VARIABLE cKlantorderSegment      AS CHARACTER NO-UNDO INITIAL "klantorders":u.

    /*------------------------------------------------------------------------------
        Purpose: Extracts the path segment(s) (if any) after the mount
                 point, e.g. "/rapportage/verkoop-fur" -> "verkoop-fur",
                 "/rapportage" or "/rapportage/" -> "".
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE CHARACTER GetPathRemainder( INPUT poRequest AS IWebRequest ):

        DEFINE VARIABLE cPathInfo AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cRest     AS CHARACTER NO-UNDO.

        cPathInfo = poRequest:PathInfo.

        IF cPathInfo BEGINS cMountPoint THEN
            cRest = SUBSTRING(cPathInfo, LENGTH(cMountPoint) + 1).
        ELSE
            cRest = cPathInfo.

        cRest = TRIM(cRest, "/":u).

        RETURN cRest.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Number of "/"-separated segments in the path remainder ("" -> 0).
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE INTEGER SegmentCount( INPUT pcRemainder AS CHARACTER ):

        IF pcRemainder EQ "":u THEN
            RETURN 0.

        RETURN NUM-ENTRIES(pcRemainder, "/":u).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Serializes a result handle (from a Business Entity) to a JsonObject.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE JsonObject ResultHandleToJson( INPUT phResult AS HANDLE ):

        DEFINE VARIABLE lcJson  AS LONGCHAR          NO-UNDO.
        DEFINE VARIABLE oParser AS ObjectModelParser NO-UNDO.

        phResult:WRITE-JSON("LONGCHAR":u, lcJson, TRUE).

        oParser = NEW ObjectModelParser().

        RETURN CAST(oParser:Parse(lcJson), JsonObject).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Writes a JSON response with the given status code.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID WriteJsonResponse( INPUT piStatusCode AS INTEGER, INPUT poBody AS JsonObject ):

        DEFINE VARIABLE oResponse AS OpenEdge.Net.HTTP.IHttpResponse NO-UNDO.
        DEFINE VARIABLE oWriter   AS WebResponseWriter               NO-UNDO.

        ASSIGN
            oResponse             = NEW OpenEdge.Web.WebResponse()
            oResponse:StatusCode  = piStatusCode
            oResponse:Entity      = poBody
            oResponse:ContentType = "application/json":u
            .

        oWriter = NEW WebResponseWriter(oResponse).
        oWriter:Open().
        oWriter:Close().

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Writes a JSON error response: {"error": {"message": "...", "code": n}}.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID WriteErrorResponse( INPUT piStatusCode AS INTEGER, INPUT pcMessage AS CHARACTER ):

        DEFINE VARIABLE oError AS JsonObject NO-UNDO.
        DEFINE VARIABLE oBody  AS JsonObject NO-UNDO.

        oError = NEW JsonObject().
        oError:Add("message":u, pcMessage).
        oError:Add("code":u, piStatusCode).

        oBody = NEW JsonObject().
        oBody:Add("error":u, oError).

        WriteJsonResponse(piStatusCode, oBody).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Maps an AppError raised by a Business Entity (400/404/409)
                 to an HTTP status code, defaulting unrecognized codes to
                 500 so no ABL stack trace ever leaks to the client.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID HandleAppError( INPUT poError AS Progress.Lang.AppError ):

        DEFINE VARIABLE iStatus AS INTEGER NO-UNDO.

        iStatus = poError:GetMessageNum(1).

        IF LOOKUP(STRING(iStatus), "400,404,409":u) EQ 0 THEN
            iStatus = INTEGER(StatusCodeEnum:InternalServerError).

        WriteErrorResponse(iStatus, poError:GetMessage(1)).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: TRUE when pcValue is non-empty and consists of digits 0-9 only.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE LOGICAL IsDigits( INPUT pcValue AS CHARACTER ):

        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        IF pcValue EQ ? OR pcValue EQ "":u THEN
            RETURN FALSE.

        DO i = 1 TO LENGTH(pcValue):
            IF INDEX("0123456789":u, SUBSTRING(pcValue, i, 1)) EQ 0 THEN
                RETURN FALSE.
        END.

        RETURN TRUE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Parses an optional "YYYY-MM-DD" query value. "" -> ? (not given).
                 Returns FALSE when the value is present but malformed.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE LOGICAL TryParseDate( INPUT pcValue AS CHARACTER, OUTPUT pdValue AS DATE ):

        DEFINE VARIABLE iYear  AS INTEGER NO-UNDO.
        DEFINE VARIABLE iMonth AS INTEGER NO-UNDO.
        DEFINE VARIABLE iDay   AS INTEGER NO-UNDO.

        pdValue = ?.

        IF pcValue EQ "":u THEN
            RETURN TRUE.

        IF LENGTH(pcValue) NE 10 OR SUBSTRING(pcValue, 5, 1) NE "-":u OR SUBSTRING(pcValue, 8, 1) NE "-":u THEN
            RETURN FALSE.

        IF NOT (IsDigits(SUBSTRING(pcValue, 1, 4))
            AND IsDigits(SUBSTRING(pcValue, 6, 2))
            AND IsDigits(SUBSTRING(pcValue, 9, 2))) THEN
            RETURN FALSE.

        ASSIGN
            iYear  = INTEGER(SUBSTRING(pcValue, 1, 4))
            iMonth = INTEGER(SUBSTRING(pcValue, 6, 2))
            iDay   = INTEGER(SUBSTRING(pcValue, 9, 2))
            .

        IF iYear LT 1900 OR iMonth LT 1 OR iMonth GT 12 OR iDay LT 1 OR iDay GT 31 THEN
            RETURN FALSE.

        pdValue = DATE(iMonth, iDay, iYear) NO-ERROR.
        IF ERROR-STATUS:ERROR OR pdValue EQ ? THEN
        DO:
            pdValue = ?.
            RETURN FALSE.
        END.

        /* DATE(2,31,..) would silently roll over in some releases - round-trip check. */
        IF DAY(pdValue) NE iDay OR MONTH(pdValue) NE iMonth THEN
        DO:
            pdValue = ?.
            RETURN FALSE.
        END.

        RETURN TRUE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Parses an optional boolean query value ("true"/"false").
                 "" -> pcDefault. Returns FALSE when present but invalid.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE LOGICAL TryParseBool( INPUT pcValue AS CHARACTER, INPUT plDefault AS LOGICAL, OUTPUT plValue AS LOGICAL ):

        plValue = plDefault.

        IF pcValue EQ "":u THEN
            RETURN TRUE.

        IF pcValue EQ "true":u THEN
            plValue = TRUE.
        ELSE IF pcValue EQ "false":u THEN
            plValue = FALSE.
        ELSE
            RETURN FALSE.

        RETURN TRUE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Makes sure an (optional) nested array property exists on a JsonObject
                 - WRITE-JSON may omit empty nested child tables.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID EnsureArray( INPUT poObj AS JsonObject, INPUT pcName AS CHARACTER ):

        IF NOT poObj:Has(pcName) THEN
            poObj:Add(pcName, NEW JsonArray()).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Response shaping for the Omzetanalyse dealers ProDataSet JSON:
                 unwraps dataset/root table, turns the one-row "filters" array into
                 an object, turns the "meters" rows into
                 {ledstripNomatrack:[..], coverLicht:[..]}, guarantees empty arrays.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE JsonObject ShapeOmzetanalyse( INPUT poRaw AS JsonObject ):

        DEFINE VARIABLE oDs        AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRoot      AS JsonObject NO-UNDO.
        DEFINE VARIABLE aFilters   AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aSecties   AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aCats      AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aRijen     AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aMeters    AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aLsn       AS JsonArray  NO-UNDO.
        DEFINE VARIABLE aCover     AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oSectie    AS JsonObject NO-UNDO.
        DEFINE VARIABLE oCat       AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRij       AS JsonObject NO-UNDO.
        DEFINE VARIABLE oMeter     AS JsonObject NO-UNDO.
        DEFINE VARIABLE oMeters    AS JsonObject NO-UNDO.
        DEFINE VARIABLE oFilters   AS JsonObject NO-UNDO.
        DEFINE VARIABLE cNames     AS CHARACTER  NO-UNDO EXTENT.
        DEFINE VARIABLE iSec       AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iCat       AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iRij       AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iMet       AS INTEGER    NO-UNDO.

        cNames = poRaw:GetNames().
        oDs    = poRaw:GetJsonObject(cNames[1]).
        oRoot = oDs:GetJsonArray("analyse":u):GetJsonObject(1).

        EnsureArray(oRoot, "kolommen":u).
        EnsureArray(oRoot, "secties":u).

        aFilters = oRoot:GetJsonArray("filters":u).
        oFilters = aFilters:GetJsonObject(1).
        oRoot:Remove("filters":u).
        oRoot:Add("filters":u, oFilters).

        aSecties = oRoot:GetJsonArray("secties":u).
        DO iSec = 1 TO aSecties:Length:
            oSectie = aSecties:GetJsonObject(iSec).
            EnsureArray(oSectie, "categorieen":u).
            EnsureArray(oSectie, "omzet":u).
            EnsureArray(oSectie, "meters":u).

            aMeters = oSectie:GetJsonArray("meters":u).
            aLsn    = NEW JsonArray().
            aCover  = NEW JsonArray().
            DO iMet = 1 TO aMeters:Length:
                oMeter = aMeters:GetJsonObject(iMet).
                aLsn:Add(oMeter:GetDecimal("ledstripNomatrack":u)).
                aCover:Add(oMeter:GetDecimal("coverLicht":u)).
            END.
            oMeters = NEW JsonObject().
            oMeters:Add("ledstripNomatrack":u, aLsn).
            oMeters:Add("coverLicht":u, aCover).
            oSectie:Remove("meters":u).
            oSectie:Add("meters":u, oMeters).

            aCats = oSectie:GetJsonArray("categorieen":u).
            DO iCat = 1 TO aCats:Length:
                oCat = aCats:GetJsonObject(iCat).
                EnsureArray(oCat, "rijen":u).
                EnsureArray(oCat, "totalen":u).
                aRijen = oCat:GetJsonArray("rijen":u).
                DO iRij = 1 TO aRijen:Length:
                    oRij = aRijen:GetJsonObject(iRij).
                    EnsureArray(oRij, "perioden":u).
                END.
            END.
        END.

        RETURN oRoot.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: GET /rapportage/omzetanalyse-dealers[/soorten] - parses query
                 params (type validation only), calls the BE, shapes the response.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID HandleOmzetanalyse( INPUT poRequest AS IWebRequest, INPUT pcRemainder AS CHARACTER ):

        DEFINE VARIABLE oService    AS OmzetanalyseDealersBE NO-UNDO.
        DEFINE VARIABLE hResult     AS HANDLE     NO-UNDO.
        DEFINE VARIABLE oBody       AS JsonObject NO-UNDO.
        DEFINE VARIABLE cVan        AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cTot        AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cKlnr       AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cSoort      AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cPerDealer  AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cLeeg       AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cInclZonder AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE lInclZonder AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE dVan        AS DATE       NO-UNDO.
        DEFINE VARIABLE dTot        AS DATE       NO-UNDO.
        DEFINE VARIABLE iKlnr       AS INTEGER    NO-UNDO.
        DEFINE VARIABLE lPerDealer  AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE lLeeg       AS LOGICAL    NO-UNDO.

        oService = NEW OmzetanalyseDealersBE().

        IF pcRemainder EQ cOmzetSoortenSegment THEN
        DO:
            hResult = oService:GetSoorten().
            oBody   = ResultHandleToJson(hResult).
            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oBody).
            RETURN.
        END.

        ASSIGN
            cVan       = QueryParamHelper:GetQueryValue(poRequest, "datumVan":u)
            cTot       = QueryParamHelper:GetQueryValue(poRequest, "datumTot":u)
            cKlnr      = QueryParamHelper:GetQueryValue(poRequest, "klnr":u)
            cSoort     = QueryParamHelper:GetQueryValue(poRequest, "soort":u)
            cPerDealer = QueryParamHelper:GetQueryValue(poRequest, "perDealer":u)
            cLeeg      = QueryParamHelper:GetQueryValue(poRequest, "leegRijen":u)
            cInclZonder = QueryParamHelper:GetQueryValue(poRequest, "inclusiefZonderOmzet":u)
            .

        IF NOT TryParseDate(cVan, OUTPUT dVan) THEN
        DO:
            WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest), "Ongeldige datumVan - verwacht formaat YYYY-MM-DD":u).
            RETURN.
        END.
        IF NOT TryParseDate(cTot, OUTPUT dTot) THEN
        DO:
            WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest), "Ongeldige datumTot - verwacht formaat YYYY-MM-DD":u).
            RETURN.
        END.

        iKlnr = ?.
        IF cKlnr NE "":u THEN
        DO:
            IF LENGTH(cKlnr) GT 9 OR NOT IsDigits(cKlnr) OR INTEGER(cKlnr) LE 0 THEN
            DO:
                WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest), "Ongeldige klnr - verwacht een positief geheel getal":u).
                RETURN.
            END.
            iKlnr = INTEGER(cKlnr).
        END.

        IF NOT TryParseBool(cPerDealer, FALSE, OUTPUT lPerDealer) THEN
        DO:
            WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest), "Ongeldige perDealer - verwacht true of false":u).
            RETURN.
        END.
        IF NOT TryParseBool(cLeeg, TRUE, OUTPUT lLeeg) THEN
        DO:
            WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest), "Ongeldige leegRijen - verwacht true of false":u).
            RETURN.
        END.

        IF NOT TryParseBool(cInclZonder, FALSE, OUTPUT lInclZonder) THEN
        DO:
            WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest), "Ongeldige inclusiefZonderOmzet - verwacht true of false":u).
            RETURN.
        END.

        /* The dashboard page always fires one canned request (JAREN mode,
           soort DNOM, per dealer, no empty rows, seeded zero-omzet dealers)
           whose live scan takes ~20s - serve it from the file cache that the
           scheduled refresh keeps warm. Every other combination computes
           live as before. */
        IF dVan EQ ? AND dTot EQ ? AND iKlnr EQ ?
           AND cSoort EQ "DNOM":u
           AND lPerDealer EQ TRUE AND lLeeg EQ FALSE AND lInclZonder EQ TRUE THEN
        DO:
            DEFINE VARIABLE oCacheService AS OmzetanalyseDealersCacheService NO-UNDO.
            DEFINE VARIABLE oCached       AS JsonObject                    NO-UNDO.
            oCacheService = NEW OmzetanalyseDealersCacheService().
            oCached       = oCacheService:GetReport().
            oBody         = ShapeOmzetanalyse(oCached:GetJsonObject("data":u)).
            /* generatedAt reflects the cache-refresh time, not request time. */
            oBody:Add("generatedAt":u, oCached:GetCharacter("generatedAt":u)).
            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oBody).
            RETURN.
        END.

        hResult = oService:GetAnalyse(dVan, dTot, iKlnr,
                                      (IF cSoort EQ "":u THEN ? ELSE cSoort),
                                      lPerDealer, lLeeg, lInclZonder).

        oBody = ShapeOmzetanalyse(ResultHandleToJson(hResult)).
        oBody:Add("generatedAt":u, ISO-DATE(NOW)).

        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oBody).

    END METHOD.

    METHOD PRIVATE INTEGER PositiefGetal(INPUT pcValue AS CHARACTER, INPUT piDefault AS INTEGER,
        INPUT pcNaam AS CHARACTER):
        IF pcValue EQ "":u THEN RETURN piDefault.
        IF LENGTH(pcValue) GT 9 OR NOT IsDigits(pcValue) THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige &1 - verwacht een positief geheel getal":u, pcNaam), 400).
        IF INTEGER(pcValue) LE 0 THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige &1 - verwacht een positief geheel getal":u, pcNaam), 400).
        RETURN INTEGER(pcValue).
    END METHOD.

    METHOD PRIVATE VOID HandleKlantorders(INPUT poRequest AS IWebRequest, INPUT pcMode AS CHARACTER):
        DEFINE VARIABLE oService AS KlantorderOverzichtBE NO-UNDO.
        DEFINE VARIABLE dVan AS DATE NO-UNDO.
        DEFINE VARIABLE dTot AS DATE NO-UNDO.
        DEFINE VARIABLE cWijze AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iPage AS INTEGER NO-UNDO.
        DEFINE VARIABLE iSize AS INTEGER NO-UNDO.
        DEFINE VARIABLE lAlles AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lGevalideerd AS LOGICAL NO-UNDO.

        IF LOOKUP(pcMode, "open,levertijden,nog-af-te-halen,te-factureren":u) EQ 0 THEN
            UNDO, THROW NEW AppError("Onbekende klantorderlijst":u, 400).
        IF NOT TryParseDate(QueryParamHelper:GetQueryValue(poRequest, "datumVan":u), OUTPUT dVan)
            OR NOT TryParseDate(QueryParamHelper:GetQueryValue(poRequest, "datumTot":u), OUTPUT dTot) THEN
            UNDO, THROW NEW AppError("Ongeldige datum - verwacht YYYY-MM-DD":u, 400).
        IF dVan NE ? AND dTot NE ? AND dVan GT dTot THEN
            UNDO, THROW NEW AppError("Datum van ligt na datum tot":u, 400).
        IF NOT TryParseBool(QueryParamHelper:GetQueryValue(poRequest, "alles":u), FALSE, OUTPUT lAlles)
            OR NOT TryParseBool(QueryParamHelper:GetQueryValue(poRequest, "gevalideerd":u), FALSE, OUTPUT lGevalideerd) THEN
            UNDO, THROW NEW AppError("Ongeldige optie - verwacht true of false":u, 400).

        ASSIGN
            iKlnr = PositiefGetal(QueryParamHelper:GetQueryValue(poRequest, "klnr":u), 0, "klnr":u)
            iPage = PositiefGetal(QueryParamHelper:GetQueryValue(poRequest, "page":u), 1, "page":u)
            iSize = PositiefGetal(QueryParamHelper:GetQueryValue(poRequest, "pageSize":u), 25, "pageSize":u)
            cWijze = QueryParamHelper:GetQueryValue(poRequest, "plaatsingWijze":u).
        IF iSize GT 100 THEN
            UNDO, THROW NEW AppError("pageSize is maximaal 100":u, 400).
        IF cWijze NE "":u AND LOOKUP(cWijze, "Af te halen,Te plaatsen,Te leveren":u) EQ 0 THEN
            UNDO, THROW NEW AppError("Ongeldige plaatsingswijze":u, 400).

        oService = NEW KlantorderOverzichtBE().
        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oService:GetOverzicht(pcMode, iKlnr, dVan, dTot, cWijze,
            QueryParamHelper:GetQueryValue(poRequest, "voorzetsel":u), lGevalideerd, iPage, iSize, lAlles)).
    END METHOD.

    METHOD PRIVATE JsonObject GetOpenInkoop(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oInkoop AS OpenInkoopBE NO-UNDO.
        DEFINE VARIABLE cMode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cLevnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLevnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE dVan AS DATE NO-UNDO.
        DEFINE VARIABLE dTot AS DATE NO-UNDO.

        ASSIGN cMode = LC(QueryParamHelper:GetQueryValue(poRequest, "mode":u))
               cLevnr = QueryParamHelper:GetQueryValue(poRequest, "levnr":u)
               cArtnr = QueryParamHelper:GetQueryValue(poRequest, "artnr":u).
        IF cMode EQ "":u THEN cMode = "open":u.
        IF cMode NE "open":u AND cMode NE "overtijd":u AND cMode NE "leverancier":u THEN
            UNDO, THROW NEW AppError("Ongeldige inkoopweergave.":u, 400).
        IF cLevnr NE "":u THEN
        DO:
            IF NOT IsDigits(cLevnr) THEN
                UNDO, THROW NEW AppError("Ongeldig leveranciersnummer.":u, 400).
            iLevnr = INTEGER(cLevnr) NO-ERROR.
            IF ERROR-STATUS:NUM-MESSAGES GT 0 THEN
                UNDO, THROW NEW AppError("Ongeldig leveranciersnummer.":u, 400).
        END.
        IF NOT TryParseDate(QueryParamHelper:GetQueryValue(poRequest, "datumVan":u), OUTPUT dVan)
            OR NOT TryParseDate(QueryParamHelper:GetQueryValue(poRequest, "datumTot":u), OUTPUT dTot) THEN
            UNDO, THROW NEW AppError("Gebruik geldige datums (JJJJ-MM-DD).":u, 400).
        IF cMode EQ "open":u AND (dVan NE ? OR dTot NE ?) THEN
            UNDO, THROW NEW AppError("Deze inkoopweergave heeft geen datumfilter.":u, 400).
        IF cMode NE "leverancier":u AND cArtnr NE "":u THEN
            UNDO, THROW NEW AppError("Kies Per leverancier om op artikel te filteren.":u, 400).

        oInkoop = NEW OpenInkoopBE().
        RETURN oInkoop:GetOverzicht(cMode, iLevnr, dVan, dTot, cArtnr).
    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: GET /rapportage/vervaldagbalans - parses query params (type
                 validation only), calls VervaldagbalansBE and writes JSON.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID HandleVervaldagbalans( INPUT poRequest AS IWebRequest ):

        DEFINE VARIABLE oService         AS VervaldagbalansBE NO-UNDO.
        DEFINE VARIABLE oBody            AS JsonObject        NO-UNDO.
        DEFINE VARIABLE cModus           AS CHARACTER         NO-UNDO.
        DEFINE VARIABLE cVervalDatum     AS CHARACTER         NO-UNDO.
        DEFINE VARIABLE cAlleenVoorschot AS CHARACTER         NO-UNDO.
        DEFINE VARIABLE cKlnr            AS CHARACTER         NO-UNDO.
        DEFINE VARIABLE dVervalDatum     AS DATE              NO-UNDO.
        DEFINE VARIABLE lAlleenVoorschot AS LOGICAL           NO-UNDO.
        DEFINE VARIABLE iKlnr            AS INTEGER           NO-UNDO.

        ASSIGN
            cModus           = QueryParamHelper:GetQueryValue(poRequest, "modus":u)
            cVervalDatum     = QueryParamHelper:GetQueryValue(poRequest, "vervalDatum":u)
            cAlleenVoorschot = QueryParamHelper:GetQueryValue(poRequest, "alleenVoorschot":u)
            cKlnr            = QueryParamHelper:GetQueryValue(poRequest, "klnr":u)
            .

        IF NOT TryParseDate(cVervalDatum, OUTPUT dVervalDatum) THEN
        DO:
            WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest), "Ongeldige vervalDatum - verwacht formaat YYYY-MM-DD":u).
            RETURN.
        END.

        IF NOT TryParseBool(cAlleenVoorschot, FALSE, OUTPUT lAlleenVoorschot) THEN
        DO:
            WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest), "Ongeldige alleenVoorschot - verwacht true of false":u).
            RETURN.
        END.

        iKlnr = ?.
        IF cKlnr NE "":u THEN
        DO:
            IF LENGTH(cKlnr) GT 9 OR NOT IsDigits(cKlnr) OR INTEGER(cKlnr) LE 0 THEN
            DO:
                WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest), "Ongeldige klnr - verwacht een positief geheel getal":u).
                RETURN.
            END.
            iKlnr = INTEGER(cKlnr).
        END.

        oService = NEW VervaldagbalansBE().
        oBody    = oService:GetVervaldagbalans(cModus, dVervalDatum, lAlleenVoorschot, iKlnr).

        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oBody).

    END METHOD.

    METHOD PRIVATE VOID HandleOmzetMarge(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS OmzetMargeBE NO-UNDO.
        DEFINE VARIABLE dVan AS DATE NO-UNDO.
        DEFINE VARIABLE dTot AS DATE NO-UNDO.
        DEFINE VARIABLE cKlnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE lMargeOpAankoop AS LOGICAL NO-UNDO.

        IF NOT TryParseDate(QueryParamHelper:GetQueryValue(poRequest, "datumVan":u), OUTPUT dVan)
           OR NOT TryParseDate(QueryParamHelper:GetQueryValue(poRequest, "datumTot":u), OUTPUT dTot) THEN
            UNDO, THROW NEW AppError("Ongeldige periode - verwacht YYYY-MM-DD.":u, 400).

        cKlnr = QueryParamHelper:GetQueryValue(poRequest, "klnr":u).
        IF cKlnr NE "":u THEN DO:
            IF LENGTH(cKlnr) GT 9 OR NOT IsDigits(cKlnr) OR INTEGER(cKlnr) LE 0 THEN
                UNDO, THROW NEW AppError("Ongeldige klnr - verwacht een positief geheel getal.":u, 400).
            iKlnr = INTEGER(cKlnr).
        END.

        IF NOT TryParseBool(QueryParamHelper:GetQueryValue(poRequest, "margeOpAankoop":u),
            FALSE, OUTPUT lMargeOpAankoop) THEN
            UNDO, THROW NEW AppError("Ongeldige margeOpAankoop - verwacht true of false.":u, 400).

        oService = NEW OmzetMargeBE().
        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oService:GetOverzicht(
            dVan, dTot, iKlnr,
            QueryParamHelper:GetQueryValue(poRequest, "vrtgw":u),
            QueryParamHelper:GetQueryValue(poRequest, "voorzetsel":u),
            QueryParamHelper:GetQueryValue(poRequest, "groepen":u),
            lMargeOpAankoop)).
    END METHOD.

    METHOD PRIVATE DECIMAL NietNegatiefDecimaal(INPUT pcValue AS CHARACTER, INPUT pcNaam AS CHARACTER):
        DEFINE VARIABLE dValue AS DECIMAL NO-UNDO.

        IF pcValue EQ "":u THEN RETURN 0.
        IF NUM-ENTRIES(pcValue, ".":u) GT 2
            OR NOT IsDigits(REPLACE(pcValue, ".":u, "":u))
            OR pcValue BEGINS ".":u OR SUBSTRING(pcValue, LENGTH(pcValue), 1) EQ ".":u THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige &1 - verwacht een niet-negatief decimaal getal.":u, pcNaam), 400).

        dValue = DECIMAL(REPLACE(pcValue, ".":u, SESSION:NUMERIC-DECIMAL-POINT)) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR dValue EQ ? THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige &1 - verwacht een niet-negatief decimaal getal.":u, pcNaam), 400).
        RETURN dValue.
    END METHOD.

    METHOD PRIVATE VOID HandleReservaties(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS ReservatiesBE NO-UNDO.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iBonnr AS INTEGER NO-UNDO.

        ASSIGN iKlnr = PositiefGetal(QueryParamHelper:GetQueryValue(poRequest, "klnr":u), 0, "klnr":u)
               iBonnr = PositiefGetal(QueryParamHelper:GetQueryValue(poRequest, "bonnr":u), 0, "bonnr":u).
        oService = NEW ReservatiesBE().
        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oService:GetOverzicht(
            QueryParamHelper:GetQueryValue(poRequest, "artnr":u),
            QueryParamHelper:GetQueryValue(poRequest, "groep":u), iKlnr, iBonnr)).
    END METHOD.

    METHOD PRIVATE VOID HandleInventarisverschillen(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS InventarisverschillenBE NO-UNDO.
        DEFINE VARIABLE dMinPercAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dMinPercWaarde AS DECIMAL NO-UNDO.
        DEFINE VARIABLE lAlleenVerschillen AS LOGICAL NO-UNDO.

        ASSIGN dMinPercAantal = NietNegatiefDecimaal(QueryParamHelper:GetQueryValue(poRequest, "minPercAantal":u), "minPercAantal":u)
               dMinPercWaarde = NietNegatiefDecimaal(QueryParamHelper:GetQueryValue(poRequest, "minPercWaarde":u), "minPercWaarde":u).
        IF NOT TryParseBool(QueryParamHelper:GetQueryValue(poRequest, "alleenVerschillen":u),
            FALSE, OUTPUT lAlleenVerschillen) THEN
            UNDO, THROW NEW AppError("Ongeldige alleenVerschillen - verwacht true of false.":u, 400).

        oService = NEW InventarisverschillenBE().
        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oService:GetOverzicht(
            QueryParamHelper:GetQueryValue(poRequest, "artnr":u),
            QueryParamHelper:GetQueryValue(poRequest, "groep":u),
            dMinPercAantal, dMinPercWaarde, lAlleenVerschillen)).
    END METHOD.

    METHOD PRIVATE VOID HandleRecupelAangifte(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS RecupelAangifteBE NO-UNDO.
        DEFINE VARIABLE dVan     AS DATE              NO-UNDO.
        DEFINE VARIABLE dTot     AS DATE              NO-UNDO.

        IF NOT TryParseDate(QueryParamHelper:GetQueryValue(poRequest, "datumVan":u), OUTPUT dVan)
           OR NOT TryParseDate(QueryParamHelper:GetQueryValue(poRequest, "datumTot":u), OUTPUT dTot) THEN
            UNDO, THROW NEW AppError("Ongeldige periode - verwacht YYYY-MM-DD.":u, 400).

        oService = NEW RecupelAangifteBE().
        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oService:GetAangifte(
            dVan, dTot,
            QueryParamHelper:GetQueryValue(poRequest, "richting":u),
            QueryParamHelper:GetQueryValue(poRequest, "categorie":u),
            QueryParamHelper:GetQueryValue(poRequest, "artnr":u),
            QueryParamHelper:GetQueryValue(poRequest, "land":u))).
    END METHOD.

    METHOD PRIVATE VOID HandleKantoorplanning(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS KantoorplanningBE NO-UNDO.
        DEFINE VARIABLE dVan     AS DATE              NO-UNDO.
        DEFINE VARIABLE dTot     AS DATE              NO-UNDO.

        IF NOT TryParseDate(QueryParamHelper:GetQueryValue(poRequest, "datumVan":u), OUTPUT dVan)
           OR NOT TryParseDate(QueryParamHelper:GetQueryValue(poRequest, "datumTot":u), OUTPUT dTot) THEN
            UNDO, THROW NEW AppError("Ongeldige periode - verwacht YYYY-MM-DD.":u, 400).

        IF dVan NE ? AND dTot NE ? AND dVan GT dTot THEN
            UNDO, THROW NEW AppError("datumVan mag niet na datumTot liggen.":u, 400).

        oService = NEW KantoorplanningBE().
        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oService:GetOverzicht(dVan, dTot)).
    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Routes GET /rapportage/<report>. Route table:
                   verkoop-fur                     -> VerkoopFurBE
                   omzetanalyse-dealers            -> OmzetanalyseDealersBE:GetAnalyse
                   omzetanalyse-dealers/soorten    -> OmzetanalyseDealersBE:GetSoorten
                   klantorders/{lijst}             -> KlantorderOverzichtBE:GetOverzicht
                   open-inkoop                     -> OpenInkoopBE:GetOverzicht
                   vervaldagbalans                 -> VervaldagbalansBE:GetVervaldagbalans
                   omzet-marge                     -> OmzetMargeBE:GetOverzicht
                   reservaties                     -> ReservatiesBE:GetOverzicht
                   inventarisverschillen           -> InventarisverschillenBE:GetOverzicht
                   recupel-aangifte                -> RecupelAangifteBE:GetAangifte
                   kantoorplanning                 -> KantoorplanningBE:GetOverzicht
                 Anything else -> 400.
    ------------------------------------------------------------------------------*/
    METHOD OVERRIDE PROTECTED INTEGER HandleGet( INPUT poRequest AS IWebRequest ):

        DEFINE VARIABLE cRemainder AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE iSegCount  AS INTEGER    NO-UNDO.
        DEFINE VARIABLE oService   AS VerkoopFurBE NO-UNDO.
        DEFINE VARIABLE hResult    AS HANDLE     NO-UNDO.
        DEFINE VARIABLE oBody      AS JsonObject NO-UNDO.
        DEFINE VARIABLE dPeriodeVan AS DATE      NO-UNDO.
        DEFINE VARIABLE dPeriodeTot AS DATE      NO-UNDO.

        cRemainder = GetPathRemainder(poRequest).
        iSegCount  = SegmentCount(cRemainder).

        IF cRemainder EQ "omzet-marge":u THEN DO:
            IF NOT AuthGuard:RequireFacturatieReadOnly(poRequest) THEN RETURN 0.
            HandleOmzetMarge(poRequest).
            RETURN 0.
        END.

        IF iSegCount EQ 1 AND cRemainder EQ cVervaldagbalansSegment THEN
        DO:
            IF NOT AuthGuard:RequireFacturatie(poRequest) THEN RETURN 0.
            HandleVervaldagbalans(poRequest).
            RETURN 0.
        END.

        IF cRemainder EQ "reservaties":u OR cRemainder EQ "inventarisverschillen":u THEN DO:
            IF NOT AuthGuard:CheckReadOnly(poRequest) THEN RETURN 0.
            IF cRemainder EQ "reservaties":u THEN HandleReservaties(poRequest).
            ELSE HandleInventarisverschillen(poRequest).
            RETURN 0.
        END.

        IF cRemainder EQ "recupel-aangifte":u THEN DO:
            IF NOT AuthGuard:CheckReadOnly(poRequest) THEN RETURN 0.
            HandleRecupelAangifte(poRequest).
            RETURN 0.
        END.

        IF cRemainder EQ "kantoorplanning":u THEN DO:
            IF NOT AuthGuard:CheckReadOnly(poRequest) THEN RETURN 0.
            HandleKantoorplanning(poRequest).
            RETURN 0.
        END.

        IF cRemainder EQ cKlantorderSegment OR cRemainder BEGINS cKlantorderSegment + "/":u THEN
        DO:
            IF NOT AuthGuard:CheckReadOnly(poRequest) THEN RETURN 0.
            IF iSegCount NE 2 THEN
                UNDO, THROW NEW AppError("Onbekende klantorderlijst":u, 400).
            HandleKlantorders(poRequest, ENTRY(2, cRemainder, "/":u)).
            RETURN 0.
        END.

        IF NOT AuthGuard:Check(poRequest) THEN
            RETURN 0.

        IF cRemainder EQ "open-inkoop":u THEN
        DO:
            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), GetOpenInkoop(poRequest)).
            RETURN 0.
        END.

        IF iSegCount GE 1 AND iSegCount LE 2
           AND (cRemainder EQ cOmzetSegment OR cRemainder EQ cOmzetSoortenSegment) THEN
        DO:
            HandleOmzetanalyse(poRequest, cRemainder).
            RETURN 0.
        END.

        IF iSegCount NE 1 OR cRemainder NE cVerkoopFurSegment THEN
        DO:
            WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest),
                SUBSTITUTE("Unknown report /rapportage/&1 - expected /rapportage/&2, /rapportage/&3, /rapportage/&4, /rapportage/open-inkoop, /rapportage/omzet-marge, /rapportage/reservaties, /rapportage/inventarisverschillen, /rapportage/recupel-aangifte, /rapportage/kantoorplanning, /rapportage/&5 or /rapportage/&6/<lijst>":u,
                    cRemainder, cVerkoopFurSegment, cOmzetSegment, cOmzetSoortenSegment, cVervaldagbalansSegment,
                    cKlantorderSegment)).
            RETURN 0.
        END.

        oService = NEW VerkoopFurBE().
        hResult  = oService:GetVerkoopFurOverzicht(OUTPUT dPeriodeVan, OUTPUT dPeriodeTot).

        oBody = ResultHandleToJson(hResult).
        oBody:Add("periodeVan":u, dPeriodeVan).
        oBody:Add("periodeTot":u, dPeriodeTot).
        oBody:Add("generatedAt":u, ISO-DATE(NOW)).

        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oBody).

        RETURN 0.

        CATCH oAppError AS Progress.Lang.AppError:
            HandleAppError(oAppError).
            RETURN 0.
        END CATCH.

        CATCH oError AS Progress.Lang.Error:
            WriteErrorResponse(INTEGER(StatusCodeEnum:InternalServerError), "Interne fout bij het opbouwen van het rapport":u).
            RETURN 0.
        END CATCH.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Handler for unsupported HTTP methods on this endpoint (all
                 except GET).
    ------------------------------------------------------------------------------*/
    METHOD OVERRIDE PROTECTED INTEGER HandleNotAllowedMethod( INPUT poRequest AS IWebRequest ):
        WriteErrorResponse(INTEGER(StatusCodeEnum:MethodNotAllowed), "Method not allowed on /rapportage":u).
        RETURN 0.
    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Handler for unimplemented HTTP methods on this endpoint.
    ------------------------------------------------------------------------------*/
    METHOD OVERRIDE PROTECTED INTEGER HandleNotImplemented( INPUT poRequest AS IWebRequest ):
        WriteErrorResponse(INTEGER(StatusCodeEnum:NotImplemented), "Method not implemented on /rapportage":u).
        RETURN 0.
    END METHOD.

END CLASS.
