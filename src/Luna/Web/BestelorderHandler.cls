/*------------------------------------------------------------------------
    File        : BestelorderHandler.cls
    Purpose     : Thin WebHandler exposing read + 2A inkoopbeheer write
                  routes for `order` (purchase orders to suppliers) and its
                  nested `ordlijn` rows.
                  All business logic, DB access, locking and write-flag
                  checks live in Luna.BusinessLogic.BestelorderBE and
                  Luna.BusinessLogic.OrdlijnBE.
    Syntax      : GET    /web/bestelorder/config                    - capability flag (writesEnabled)
                  GET    /web/bestelorder                           - list (paged/filtered/sorted)
                  GET    /web/bestelorder/{ordnr}                   - get one
                  GET    /web/bestelorder/{ordnr}/lijn              - list ordlijn
                  GET    /web/bestelorder/{ordnr}/lijn/{lijnnr}     - get one ordlijn
                  GET    /web/bestelorder/{ordnr}/lijn/{lijnnr}/etiket - read-only label data
                  POST   /web/bestelorder                           - create bestelorder (+ optional lines)
                  POST   /web/bestelorder/{ordnr}/annuleer          - cancel bestelorder (O or V/B BO)
                  POST   /web/bestelorder/{ordnr}/lijn              - create ordlijn
                  PUT    /web/bestelorder/{ordnr}                   - update bestelorder header
                  PUT    /web/bestelorder/{ordnr}/lijn/{lijnnr}     - update ordlijn in place
                  PUT    /web/bestelorder/{ordnr}/lijn/{lijnnr}/leverdatum - WijzOrd delivery date update
                  DELETE /web/bestelorder/{ordnr}/lijn/{lijnnr}     - delete ordlijn
    Description : Thin WebHandler only - routing, request parsing, response
                  formatting and HTTP status/error mapping.
    Author(s)   : Devin
    Created     : 2026-08-12
    Updated     : 2026-12-08 - added 2A inkoopbeheer write routes
                  (POST/PUT/DELETE) delegating to BestelorderBE/OrdlijnBE.
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING OpenEdge.Web.WebResponseWriter.
USING OpenEdge.Net.HTTP.StatusCodeEnum.
USING OpenEdge.Web.WebHandler.
USING OpenEdge.Web.IWebRequest.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.ObjectModelParser.
USING Luna.BusinessLogic.ArtikelVerzendingBE.
USING Luna.BusinessLogic.BestelOntvangstBE.
USING Luna.BusinessLogic.BestelorderBE.
USING Luna.BusinessLogic.EtiketBE.
USING Luna.BusinessLogic.OntvangstPickBE.
USING Luna.BusinessLogic.OrdlijnBE.
USING Luna.BusinessLogic.AuthGuard.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.BestelorderHandler INHERITS WebHandler:

    DEFINE PRIVATE VARIABLE cMountPoint AS CHARACTER NO-UNDO INITIAL "/bestelorder":u.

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

    METHOD PRIVATE INTEGER SegmentCount( INPUT pcRemainder AS CHARACTER ):

        IF pcRemainder EQ "":u THEN
            RETURN 0.

        RETURN NUM-ENTRIES(pcRemainder, "/":u).

    END METHOD.

    METHOD PRIVATE INTEGER ParseEntryInt( INPUT pcRemainder AS CHARACTER, INPUT piEntryNum AS INTEGER, INPUT pcLabel AS CHARACTER ):

        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iValue AS INTEGER   NO-UNDO.

        cValue = ENTRY(piEntryNum, pcRemainder, "/":u).

        iValue = INTEGER(cValue) NO-ERROR.
        IF ERROR-STATUS:ERROR OR iValue EQ ? OR iValue LE 0 THEN
            UNDO, THROW NEW Progress.Lang.AppError(SUBSTITUTE("Invalid &1 &2":u, pcLabel, cValue), 400).

        RETURN iValue.

    END METHOD.

    METHOD PRIVATE LOGICAL IsLijnSegment( INPUT pcRemainder AS CHARACTER ):

        RETURN ENTRY(2, pcRemainder, "/":u) EQ "lijn":u.

    END METHOD.

    METHOD PRIVATE CHARACTER NormalizeSortField( INPUT pcSortField AS CHARACTER ):

        IF LOOKUP(pcSortField, "ordnr,datum,naam,stempel":u) EQ 0 THEN
            RETURN "ordnr":u.

        RETURN pcSortField.

    END METHOD.

    METHOD PRIVATE CHARACTER NormalizeSortDir( INPUT pcSortDir AS CHARACTER ):

        IF pcSortDir EQ "asc":u THEN
            RETURN "asc":u.

        RETURN "desc":u.

    END METHOD.

    METHOD PRIVATE JsonObject GetJsonBody( INPUT poRequest AS IWebRequest ):

        DEFINE VARIABLE oEntity AS Progress.Lang.Object NO-UNDO.

        oEntity = poRequest:Entity.

        IF NOT VALID-OBJECT(oEntity) OR NOT TYPE-OF(oEntity, JsonObject) THEN
            UNDO, THROW NEW Progress.Lang.AppError("Request body must be a JSON object":u, 400).

        RETURN CAST(oEntity, JsonObject).

        CATCH oError AS Progress.Lang.Error:
            UNDO, THROW NEW Progress.Lang.AppError("Invalid JSON request body":u, 400).
        END CATCH.

    END METHOD.

    METHOD PRIVATE JsonObject GetOptionalJsonBody( INPUT poRequest AS IWebRequest ):

        DEFINE VARIABLE oEntity AS Progress.Lang.Object NO-UNDO.

        oEntity = poRequest:Entity.

        IF VALID-OBJECT(oEntity) AND TYPE-OF(oEntity, JsonObject) THEN
            RETURN CAST(oEntity, JsonObject).

        RETURN NEW JsonObject().

        CATCH oError AS Progress.Lang.Error:
            RETURN NEW JsonObject().
        END CATCH.

    END METHOD.

    METHOD PRIVATE JsonObject ResultHandleToJson( INPUT phResult AS HANDLE ):

        DEFINE VARIABLE lcJson  AS LONGCHAR          NO-UNDO.
        DEFINE VARIABLE oParser AS ObjectModelParser NO-UNDO.

        phResult:WRITE-JSON("LONGCHAR":u, lcJson, TRUE).

        oParser = NEW ObjectModelParser().

        RETURN CAST(oParser:Parse(lcJson), JsonObject).

    END METHOD.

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

    METHOD PRIVATE VOID HandleAppError( INPUT poError AS Progress.Lang.AppError ):

        DEFINE VARIABLE iStatus AS INTEGER NO-UNDO.

        iStatus = poError:GetMessageNum(1).

        IF LOOKUP(STRING(iStatus), "400,403,404,409":u) EQ 0 THEN
            iStatus = INTEGER(StatusCodeEnum:InternalServerError).

        WriteErrorResponse(iStatus, poError:GetMessage(1)).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: GET /bestelorder/config, GET /bestelorder,
                 GET /bestelorder/{ordnr}, GET /bestelorder/{ordnr}/lijn,
                 GET /bestelorder/{ordnr}/lijn/{lijnnr}.
                 Non-numeric {ordnr} returns 400. Invalid/non-numeric
                 levnr, page and pageSize fall back to list defaults.
    ------------------------------------------------------------------------------*/
    METHOD OVERRIDE PROTECTED INTEGER HandleGet( INPUT poRequest AS IWebRequest ):

        DEFINE VARIABLE oVerzending  AS ArtikelVerzendingBE NO-UNDO.
        DEFINE VARIABLE oOntvangst   AS BestelOntvangstBE NO-UNDO.
        DEFINE VARIABLE oService     AS BestelorderBE NO-UNDO.
        DEFINE VARIABLE oOrdlijnBE   AS OrdlijnBE     NO-UNDO.
        DEFINE VARIABLE cRemainder   AS CHARACTER     NO-UNDO.
        DEFINE VARIABLE iSegCount    AS INTEGER       NO-UNDO.
        DEFINE VARIABLE cOrdnr       AS CHARACTER     NO-UNDO.
        DEFINE VARIABLE iOrdnr       AS INTEGER       NO-UNDO.
        DEFINE VARIABLE iLijnnr      AS INTEGER       NO-UNDO.
        DEFINE VARIABLE hResult      AS HANDLE        NO-UNDO.
        DEFINE VARIABLE oBody        AS JsonObject    NO-UNDO.
        DEFINE VARIABLE oItems       AS JsonArray     NO-UNDO.
        DEFINE VARIABLE iLevnr       AS INTEGER       NO-UNDO.
        DEFINE VARIABLE cOrdnrFilter AS CHARACTER     NO-UNDO.
        DEFINE VARIABLE cNaam        AS CHARACTER     NO-UNDO.
        DEFINE VARIABLE cSortField   AS CHARACTER     NO-UNDO.
        DEFINE VARIABLE cSortDir     AS CHARACTER     NO-UNDO.
        DEFINE VARIABLE iPage        AS INTEGER       NO-UNDO.
        DEFINE VARIABLE iPageSize    AS INTEGER       NO-UNDO.
        DEFINE VARIABLE lHasMore     AS LOGICAL       NO-UNDO.

        IF NOT AuthGuard:Check(poRequest) THEN
            RETURN 0.

        cRemainder = GetPathRemainder(poRequest).
        iSegCount  = SegmentCount(cRemainder).

        IF iSegCount EQ 1 AND cRemainder EQ "config":u THEN
        DO:
            oBody = NEW JsonObject().
            oBody:Add("writesEnabled":u, BestelorderBE:IsWritesEnabled()).
            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oBody).
            RETURN 0.
        END.

        IF cRemainder EQ "ontvangst-pick-config":u THEN
        DO:
            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), OntvangstPickBE:GetConfig()).
            RETURN 0.
        END.

        IF cRemainder EQ "verzending":u THEN
        DO:
            iLevnr = INTEGER(poRequest:URI:GetQueryValue("levnr":u)) NO-ERROR.
            IF ERROR-STATUS:NUM-MESSAGES GT 0 THEN iLevnr = ?.
            oVerzending = NEW ArtikelVerzendingBE().
            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oVerzending:GetVerzendingen(iLevnr)).
            RETURN 0.
        END.

        IF iSegCount EQ 4 AND IsLijnSegment(cRemainder) AND ENTRY(4, cRemainder, "/":u) EQ "ontvangst":u THEN
        DO:
            iOrdnr = ParseEntryInt(cRemainder, 1, "ordnr":u).
            iLijnnr = ParseEntryInt(cRemainder, 3, "lijnnr":u).
            oOntvangst = NEW BestelOntvangstBE().
            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oOntvangst:GetOntvangst(iOrdnr, iLijnnr)).
            RETURN 0.
        END.

        IF iSegCount EQ 4 AND IsLijnSegment(cRemainder) AND ENTRY(4, cRemainder, "/":u) EQ "etiket":u THEN
        DO:
            iOrdnr = ParseEntryInt(cRemainder, 1, "ordnr":u).
            iLijnnr = ParseEntryInt(cRemainder, 3, "lijnnr":u).
            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), EtiketBE:GetBestelregelEtiket(iOrdnr, iLijnnr)).
            RETURN 0.
        END.

        IF iSegCount GE 2 THEN
        DO:
            IF NOT IsLijnSegment(cRemainder) OR (iSegCount NE 2 AND iSegCount NE 3) THEN
            DO:
                WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest),
                    SUBSTITUTE("Expected /bestelorder/[ordnr]/lijn[/[lijnnr]], got &1":u, cRemainder)).
                RETURN 0.
            END.
        END.

        IF iSegCount GT 0 THEN
        DO:
            cOrdnr = ENTRY(1, cRemainder, "/":u).
            iOrdnr = INTEGER(cOrdnr) NO-ERROR.
            IF ERROR-STATUS:ERROR OR iOrdnr EQ ? THEN
            DO:
                WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest),
                    SUBSTITUTE("Invalid ordnr &1":u, cOrdnr)).
                RETURN 0.
            END.
        END.

        IF iSegCount GE 2 THEN
        DO:
            oOrdlijnBE = NEW OrdlijnBE().

            IF iSegCount EQ 3 THEN
            DO:
                iLijnnr = ParseEntryInt(cRemainder, 3, "lijnnr":u).
                hResult = oOrdlijnBE:GetOrdlijn(iOrdnr, iLijnnr).
                oBody   = ResultHandleToJson(hResult).
                oItems  = oBody:GetJsonArray("items":u).

                IF oItems:Length EQ 0 THEN
                    WriteErrorResponse(INTEGER(StatusCodeEnum:NotFound),
                        SUBSTITUTE("Orderlijn &1/&2 niet gevonden":u, iOrdnr, iLijnnr)).
                ELSE
                    WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oItems:GetJsonObject(1)).

                RETURN 0.
            END.

            hResult = oOrdlijnBE:GetOrdlijnen(iOrdnr).
            oBody   = ResultHandleToJson(hResult).

            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oBody).

            RETURN 0.
        END.

        oService = NEW BestelorderBE().

        IF iSegCount EQ 1 THEN
        DO:
            /* GET /bestelorder/{ordnr} */
            hResult = oService:GetBestelorder(iOrdnr).
            oBody   = ResultHandleToJson(hResult).
            oItems  = oBody:GetJsonArray("items":u).

            IF oItems:Length EQ 0 THEN
                WriteErrorResponse(INTEGER(StatusCodeEnum:NotFound), SUBSTITUTE("Bestelorder &1 not found":u, cOrdnr)).
            ELSE
                WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oItems:GetJsonObject(1)).

            RETURN 0.
        END.

        iLevnr = INTEGER(poRequest:URI:GetQueryValue("levnr":u)) NO-ERROR.
        IF iLevnr EQ ? THEN iLevnr = 0.

        cOrdnrFilter = poRequest:URI:GetQueryValue("ordnr":u).
        IF cOrdnrFilter EQ ? THEN cOrdnrFilter = "":u.

        cNaam = poRequest:URI:GetQueryValue("naam":u).
        IF cNaam EQ ? THEN cNaam = "":u.

        cSortField = NormalizeSortField(poRequest:URI:GetQueryValue("sortField":u)).
        cSortDir   = NormalizeSortDir(poRequest:URI:GetQueryValue("sortDir":u)).

        iPage = INTEGER(poRequest:URI:GetQueryValue("page":u)) NO-ERROR.
        IF iPage EQ ? OR iPage LT 1 THEN iPage = 1.

        iPageSize = INTEGER(poRequest:URI:GetQueryValue("pageSize":u)) NO-ERROR.
        IF iPageSize EQ ? OR iPageSize LT 1 THEN iPageSize = 25.
        IF iPageSize GT 200 THEN iPageSize = 200.

        hResult = oService:GetBestelorders(iLevnr, cOrdnrFilter, cNaam, cSortField, cSortDir, iPage, iPageSize, OUTPUT lHasMore).
        oBody   = ResultHandleToJson(hResult).

        oBody:Add("page":u, iPage).
        oBody:Add("pageSize":u, iPageSize).
        oBody:Add("hasMore":u, lHasMore).
        oBody:Add("sortField":u, cSortField).
        oBody:Add("sortDir":u, cSortDir).

        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oBody).

        RETURN 0.

        CATCH oAppError AS Progress.Lang.AppError:
            HandleAppError(oAppError).
            RETURN 0.
        END CATCH.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: POST /bestelorder (create),
                 POST /bestelorder/{ordnr}/annuleer (cancel O or V/B BO),
                 POST /bestelorder/{ordnr}/lijn (create line).
    ------------------------------------------------------------------------------*/
    METHOD OVERRIDE PROTECTED INTEGER HandlePost( INPUT poRequest AS IWebRequest ):

        DEFINE VARIABLE oVerzending AS ArtikelVerzendingBE NO-UNDO.
        DEFINE VARIABLE oOntvangst  AS BestelOntvangstBE NO-UNDO.
        DEFINE VARIABLE iLijnnr     AS INTEGER NO-UNDO.
        DEFINE VARIABLE cKode       AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oService    AS BestelorderBE NO-UNDO.
        DEFINE VARIABLE oOrdlijnBE  AS OrdlijnBE     NO-UNDO.
        DEFINE VARIABLE cRemainder  AS CHARACTER     NO-UNDO.
        DEFINE VARIABLE iSegCount   AS INTEGER       NO-UNDO.
        DEFINE VARIABLE iOrdnr      AS INTEGER       NO-UNDO.
        DEFINE VARIABLE cEntry2     AS CHARACTER     NO-UNDO.
        DEFINE VARIABLE oReqBody    AS JsonObject    NO-UNDO.
        DEFINE VARIABLE hResult     AS HANDLE        NO-UNDO.
        DEFINE VARIABLE hLines      AS HANDLE        NO-UNDO.
        DEFINE VARIABLE oBody       AS JsonObject    NO-UNDO.
        DEFINE VARIABLE oLinesBody  AS JsonObject    NO-UNDO.
        DEFINE VARIABLE oItems      AS JsonArray     NO-UNDO.
        DEFINE VARIABLE oHeader     AS JsonObject    NO-UNDO.

        cRemainder = GetPathRemainder(poRequest).
        iSegCount  = SegmentCount(cRemainder).

        IF cRemainder EQ "verzending":u THEN
        DO:
            IF NOT AuthGuard:Check(poRequest, OUTPUT cKode) THEN RETURN 0.
            oVerzending = NEW ArtikelVerzendingBE().
            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oVerzending:VerwerkVerzending(GetJsonBody(poRequest))).
            RETURN 0.
        END.

        IF iSegCount EQ 4 AND IsLijnSegment(cRemainder) AND ENTRY(4, cRemainder, "/":u) EQ "ontvangst":u THEN
        DO:
            IF NOT AuthGuard:Check(poRequest, OUTPUT cKode) THEN RETURN 0.
            iOrdnr = ParseEntryInt(cRemainder, 1, "ordnr":u).
            iLijnnr = ParseEntryInt(cRemainder, 3, "lijnnr":u).
            oOntvangst = NEW BestelOntvangstBE().
            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oOntvangst:Ontvang(iOrdnr, iLijnnr, GetJsonBody(poRequest), cKode)).
            RETURN 0.
        END.

        IF NOT AuthGuard:Check(poRequest) THEN
            RETURN 0.

        IF iSegCount EQ 0 THEN
        DO:
            oReqBody   = GetJsonBody(poRequest).
            oService   = NEW BestelorderBE().
            hResult    = oService:CreateBestelorder(oReqBody, OUTPUT hLines).
            oBody      = ResultHandleToJson(hResult).
            oItems     = oBody:GetJsonArray("items":u).
            oHeader    = oItems:GetJsonObject(1).
            oLinesBody = ResultHandleToJson(hLines).
            oHeader:Add("lines":u, oLinesBody:GetJsonArray("lines":u)).

            WriteJsonResponse(INTEGER(StatusCodeEnum:Created), oHeader).
            RETURN 0.
        END.

        IF iSegCount EQ 2 THEN
        DO:
            iOrdnr  = ParseEntryInt(cRemainder, 1, "ordnr":u).
            cEntry2 = ENTRY(2, cRemainder, "/":u).

            IF cEntry2 EQ "annuleer":u THEN
            DO:
                oReqBody = GetOptionalJsonBody(poRequest).
                oService = NEW BestelorderBE().
                hResult  = oService:AnnuleerBestelorder(iOrdnr, oReqBody).
                oBody    = ResultHandleToJson(hResult).
                oItems   = oBody:GetJsonArray("items":u).

                WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oItems:GetJsonObject(1)).
                RETURN 0.
            END.

            IF cEntry2 EQ "lijn":u THEN
            DO:
                oReqBody   = GetJsonBody(poRequest).
                oOrdlijnBE = NEW OrdlijnBE().
                hResult    = oOrdlijnBE:CreateOrdlijn(iOrdnr, oReqBody).
                oBody      = ResultHandleToJson(hResult).
                oItems     = oBody:GetJsonArray("items":u).

                WriteJsonResponse(INTEGER(StatusCodeEnum:Created), oItems:GetJsonObject(1)).
                RETURN 0.
            END.
        END.

        WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest),
            SUBSTITUTE("Expected /bestelorder, /bestelorder/[ordnr]/annuleer or /bestelorder/[ordnr]/lijn, got &1":u, cRemainder)).
        RETURN 0.

        CATCH oAppError AS Progress.Lang.AppError:
            HandleAppError(oAppError).
            RETURN 0.
        END CATCH.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: PUT /bestelorder/{ordnr} (update header),
                 PUT /bestelorder/{ordnr}/lijn/{lijnnr} (update line in place),
                 PUT /bestelorder/{ordnr}/lijn/{lijnnr}/leverdatum (WijzOrd).
    ------------------------------------------------------------------------------*/
    METHOD OVERRIDE PROTECTED INTEGER HandlePut( INPUT poRequest AS IWebRequest ):

        DEFINE VARIABLE oService     AS BestelorderBE NO-UNDO.
        DEFINE VARIABLE oOrdlijnBE   AS OrdlijnBE     NO-UNDO.
        DEFINE VARIABLE cRemainder   AS CHARACTER     NO-UNDO.
        DEFINE VARIABLE iSegCount    AS INTEGER       NO-UNDO.
        DEFINE VARIABLE iOrdnr       AS INTEGER       NO-UNDO.
        DEFINE VARIABLE iLijnnr      AS INTEGER       NO-UNDO.
        DEFINE VARIABLE oReqBody     AS JsonObject    NO-UNDO.
        DEFINE VARIABLE hResult      AS HANDLE        NO-UNDO.
        DEFINE VARIABLE oBody        AS JsonObject    NO-UNDO.
        DEFINE VARIABLE oItems       AS JsonArray     NO-UNDO.
        DEFINE VARIABLE oLineObj     AS JsonObject    NO-UNDO.
        DEFINE VARIABLE lLateForCust AS LOGICAL       NO-UNDO.

        IF NOT AuthGuard:Check(poRequest) THEN
            RETURN 0.

        cRemainder = GetPathRemainder(poRequest).
        iSegCount  = SegmentCount(cRemainder).

        IF iSegCount EQ 1 THEN
        DO:
            iOrdnr   = ParseEntryInt(cRemainder, 1, "ordnr":u).
            oReqBody = GetJsonBody(poRequest).
            oService = NEW BestelorderBE().
            hResult  = oService:UpdateBestelorder(iOrdnr, oReqBody).
            oBody    = ResultHandleToJson(hResult).
            oItems   = oBody:GetJsonArray("items":u).

            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oItems:GetJsonObject(1)).
            RETURN 0.
        END.

        IF iSegCount EQ 3 AND IsLijnSegment(cRemainder) THEN
        DO:
            iOrdnr     = ParseEntryInt(cRemainder, 1, "ordnr":u).
            iLijnnr    = ParseEntryInt(cRemainder, 3, "lijnnr":u).
            oReqBody   = GetJsonBody(poRequest).
            oOrdlijnBE = NEW OrdlijnBE().
            hResult    = oOrdlijnBE:UpdateOrdlijn(iOrdnr, iLijnnr, oReqBody).
            oBody      = ResultHandleToJson(hResult).
            oItems     = oBody:GetJsonArray("items":u).

            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oItems:GetJsonObject(1)).
            RETURN 0.
        END.

        IF iSegCount EQ 4 AND IsLijnSegment(cRemainder) AND ENTRY(4, cRemainder, "/":u) EQ "leverdatum":u THEN
        DO:
            iOrdnr     = ParseEntryInt(cRemainder, 1, "ordnr":u).
            iLijnnr    = ParseEntryInt(cRemainder, 3, "lijnnr":u).
            oReqBody   = GetJsonBody(poRequest).
            oOrdlijnBE = NEW OrdlijnBE().
            hResult    = oOrdlijnBE:UpdateLeverdatum(iOrdnr, iLijnnr, oReqBody, OUTPUT lLateForCust).
            oBody      = ResultHandleToJson(hResult).
            oItems     = oBody:GetJsonArray("items":u).
            oLineObj   = oItems:GetJsonObject(1).
            oLineObj:Add("lateForCustomerOrder":u, lLateForCust).

            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oLineObj).
            RETURN 0.
        END.

        WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest),
            SUBSTITUTE("Expected /bestelorder/[ordnr] or /bestelorder/[ordnr]/lijn/[lijnnr][/leverdatum], got &1":u, cRemainder)).
        RETURN 0.

        CATCH oAppError AS Progress.Lang.AppError:
            HandleAppError(oAppError).
            RETURN 0.
        END CATCH.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: DELETE /bestelorder/{ordnr}/lijn/{lijnnr} (delete line).
    ------------------------------------------------------------------------------*/
    METHOD OVERRIDE PROTECTED INTEGER HandleDelete( INPUT poRequest AS IWebRequest ):

        DEFINE VARIABLE oOrdlijnBE AS OrdlijnBE  NO-UNDO.
        DEFINE VARIABLE cRemainder AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE iSegCount  AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iOrdnr     AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iLijnnr    AS INTEGER    NO-UNDO.
        DEFINE VARIABLE oBody      AS JsonObject NO-UNDO.

        IF NOT AuthGuard:Check(poRequest) THEN
            RETURN 0.

        cRemainder = GetPathRemainder(poRequest).
        iSegCount  = SegmentCount(cRemainder).

        IF iSegCount EQ 3 AND IsLijnSegment(cRemainder) THEN
        DO:
            iOrdnr     = ParseEntryInt(cRemainder, 1, "ordnr":u).
            iLijnnr    = ParseEntryInt(cRemainder, 3, "lijnnr":u).
            oOrdlijnBE = NEW OrdlijnBE().
            oOrdlijnBE:DeleteOrdlijn(iOrdnr, iLijnnr).

            oBody = NEW JsonObject().
            oBody:Add("deleted":u, TRUE).
            oBody:Add("ordnr":u, iOrdnr).
            oBody:Add("lijnnr":u, iLijnnr).

            WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oBody).
            RETURN 0.
        END.

        WriteErrorResponse(INTEGER(StatusCodeEnum:BadRequest),
            SUBSTITUTE("Expected /bestelorder/[ordnr]/lijn/[lijnnr], got &1":u, cRemainder)).
        RETURN 0.

        CATCH oAppError AS Progress.Lang.AppError:
            HandleAppError(oAppError).
            RETURN 0.
        END CATCH.

    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotAllowedMethod( INPUT poRequest AS IWebRequest ):
        WriteErrorResponse(INTEGER(StatusCodeEnum:MethodNotAllowed), "Method not allowed on /bestelorder":u).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotImplemented( INPUT poRequest AS IWebRequest ):
        WriteErrorResponse(INTEGER(StatusCodeEnum:NotImplemented), "Method not implemented on /bestelorder":u).
        RETURN 0.
    END METHOD.

END CLASS.
