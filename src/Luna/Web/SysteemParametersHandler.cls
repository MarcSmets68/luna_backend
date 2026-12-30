USING OpenEdge.Net.HTTP.HttpHeader.
USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.SysteemParametersBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.SysteemParametersHandler INHERITS Luna.Web.LunaWebHandler:

    METHOD OVERRIDE PROTECTED INTEGER HandleGet(INPUT poRequest AS IWebRequest):
        RETURN Dispatch(poRequest, FALSE).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePut(INPUT poRequest AS IWebRequest):
        RETURN Dispatch(poRequest, TRUE).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePost(INPUT poRequest AS IWebRequest):
        RETURN HandleNotAllowedMethod(poRequest).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleDelete(INPUT poRequest AS IWebRequest):
        RETURN HandleNotAllowedMethod(poRequest).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotAllowedMethod(INPUT poRequest AS IWebRequest):
        RespondError(405, "Deze methode is niet toegestaan.":u).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotImplemented(INPUT poRequest AS IWebRequest):
        RespondError(501, "Deze methode is niet geïmplementeerd.":u).
        RETURN 0.
    END METHOD.

    METHOD PRIVATE INTEGER Dispatch(INPUT poRequest AS IWebRequest, INPUT plUpdate AS LOGICAL):
        DEFINE VARIABLE cUser AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        DEFINE VARIABLE lAdmin AS LOGICAL NO-UNDO.
        DEFINE VARIABLE oService AS SysteemParametersBE NO-UNDO.
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE iStatus AS INTEGER NO-UNDO.

        IF NOT AuthGuard:Check(poRequest, TRUE, OUTPUT cUser, OUTPUT iNiveau, OUTPUT lAdmin) THEN
            RETURN 0.
        IF poRequest:PathInfo NE "/systeem/parameters":u AND poRequest:PathInfo NE "/systeem/parameters/":u THEN
            UNDO, THROW NEW AppError("Ongeldige route voor systeemparameters.":u, 404).

        oService = NEW SysteemParametersBE().
        IF plUpdate THEN oBody = oService:UpdateParameters(GetJsonBody(poRequest), iNiveau, lAdmin, cUser).
        ELSE oBody = oService:GetParameters(iNiveau, lAdmin).
        Respond(200, oBody).
        RETURN 0.

        CATCH oError AS Progress.Lang.Error:
            iStatus = oError:GetMessageNum(1).
            IF NOT TYPE-OF(oError, AppError) OR LOOKUP(STRING(iStatus), "400,403,404,409":u) EQ 0 THEN DO:
                LOG-MANAGER:WRITE-MESSAGE(SUBSTITUTE("Systeemparameters: onverwachte fout (&1).":u, iStatus), "SysteemParameters":u).
                iStatus = 500.
            END.
            RespondError(iStatus, (IF iStatus EQ 500 THEN "De systeemparameteractie is mislukt.":u ELSE oError:GetMessage(1))).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD PRIVATE JsonObject GetJsonBody(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oEntity AS Progress.Lang.Object NO-UNDO.

        oEntity = poRequest:Entity.
        IF NOT VALID-OBJECT(oEntity) OR NOT TYPE-OF(oEntity, JsonObject) THEN RETURN ?.
        RETURN CAST(oEntity, JsonObject).

        CATCH oError AS Progress.Lang.Error:
            RETURN ?.
        END CATCH.
    END METHOD.

    METHOD PRIVATE VOID Respond(INPUT piStatus AS INTEGER, INPUT poBody AS JsonObject):
        DEFINE VARIABLE oResponse AS WebResponse NO-UNDO.
        DEFINE VARIABLE oWriter AS WebResponseWriter NO-UNDO.

        oResponse = NEW WebResponse().
        ASSIGN oResponse:StatusCode = piStatus
               oResponse:Entity = poBody
               oResponse:ContentType = "application/json":u.
        oResponse:SetHeader(NEW HttpHeader("Cache-Control":u, "private, no-store":u)).
        oWriter = NEW WebResponseWriter(oResponse).
        oWriter:Open().
        oWriter:Close().
    END METHOD.

    METHOD PRIVATE VOID RespondError(INPUT piStatus AS INTEGER, INPUT pcMessage AS CHARACTER):
        DEFINE VARIABLE oDetail AS JsonObject NO-UNDO.
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.

        oDetail = NEW JsonObject().
        oDetail:Add("message":u, pcMessage).
        oDetail:Add("code":u, piStatus).
        oBody = NEW JsonObject().
        oBody:Add("error":u, oDetail).
        Respond(piStatus, oBody).
    END METHOD.

END CLASS.
