USING OpenEdge.Net.HTTP.IHttpResponse.
USING OpenEdge.Net.HTTP.StatusCodeEnum.
USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.ObjectModelParser.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.GebruikerBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.GebruikerHandler INHERITS Luna.Web.LunaWebHandler:

    METHOD OVERRIDE PROTECTED INTEGER HandleGet( INPUT poRequest AS IWebRequest ):
        DEFINE VARIABLE oService AS GebruikerBE        NO-UNDO.
        DEFINE VARIABLE hResult  AS HANDLE             NO-UNDO.
        DEFINE VARIABLE lcJson   AS LONGCHAR           NO-UNDO.
        DEFINE VARIABLE oParser  AS ObjectModelParser  NO-UNDO.
        DEFINE VARIABLE oBody    AS JsonObject         NO-UNDO.

        IF NOT AuthGuard:CheckReadOnly(poRequest) THEN RETURN 0.

        oService = NEW GebruikerBE().
        hResult = oService:GetGebruikers().
        hResult:WRITE-JSON("LONGCHAR":u, lcJson).
        oParser = NEW ObjectModelParser().
        oBody = CAST(oParser:Parse(lcJson), JsonObject).

        IF NOT oBody:Has("items":u) THEN
            oBody:Add("items":u, NEW JsonArray()).

        WriteJsonResponse(INTEGER(StatusCodeEnum:OK), oBody).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotAllowedMethod( INPUT poRequest AS IWebRequest ):
        WriteErrorResponse(INTEGER(StatusCodeEnum:MethodNotAllowed), "Method not allowed on /gebruiker":u).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotImplemented( INPUT poRequest AS IWebRequest ):
        WriteErrorResponse(INTEGER(StatusCodeEnum:NotImplemented), "Method not implemented on /gebruiker":u).
        RETURN 0.
    END METHOD.

    METHOD PRIVATE VOID WriteJsonResponse( INPUT piStatusCode AS INTEGER, INPUT poBody AS JsonObject ):
        DEFINE VARIABLE oResponse AS IHttpResponse     NO-UNDO.
        DEFINE VARIABLE oWriter   AS WebResponseWriter NO-UNDO.

        ASSIGN
            oResponse             = NEW WebResponse()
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

END CLASS.
