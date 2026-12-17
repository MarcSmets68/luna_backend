USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebHandler.
USING OpenEdge.Web.WebRequest.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.LunaWebHandler INHERITS WebHandler ABSTRACT:

    METHOD PUBLIC OVERRIDE INTEGER HandleRequest():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cMethod AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cPath AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oRequest AS IWebRequest NO-UNDO.

        cFlag = OS-GETENV("LUNA_READ_ONLY":u).
        IF cFlag EQ ? OR CAPS(TRIM(cFlag)) NE "TRUE":u THEN
            RETURN SUPER:HandleRequest().

        oRequest = NEW WebRequest().
        ASSIGN
            cMethod = CAPS(TRIM(oRequest:Method))
            cPath   = RIGHT-TRIM(LC(TRIM(oRequest:PathInfo)), "/":u).

        IF cMethod EQ "GET":u OR cMethod EQ "HEAD":u OR cMethod EQ "OPTIONS":u
            OR (cMethod EQ "POST":u AND (cPath EQ "/login":u OR cPath EQ "/logout":u)) THEN
            RETURN SUPER:HandleRequest().

        WriteReadOnlyResponse().
        RETURN 0.
    END METHOD.

    METHOD PRIVATE VOID WriteReadOnlyResponse():
        DEFINE VARIABLE oError AS JsonObject NO-UNDO.
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResponse AS WebResponse NO-UNDO.
        DEFINE VARIABLE oWriter AS WebResponseWriter NO-UNDO.

        oError = NEW JsonObject().
        oError:Add("message":u, "Deze omgeving is alleen-lezen.":u).
        oError:Add("code":u, 403).
        oBody = NEW JsonObject().
        oBody:Add("error":u, oError).

        ASSIGN
            oResponse             = NEW WebResponse()
            oResponse:StatusCode  = 403
            oResponse:Entity      = oBody
            oResponse:ContentType = "application/json":u.

        oWriter = NEW WebResponseWriter(oResponse).
        oWriter:Open().
        oWriter:Close().
    END METHOD.

END CLASS.
