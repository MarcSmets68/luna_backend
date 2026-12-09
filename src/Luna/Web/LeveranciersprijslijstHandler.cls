USING Progress.Lang.AppError.
USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebHandler.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING OpenEdge.Net.HTTP.IHttpResponse.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.LeveranciersprijslijstBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.LeveranciersprijslijstHandler INHERITS WebHandler:
    METHOD PRIVATE CHARACTER Route(INPUT poRequest AS IWebRequest):
        RETURN RIGHT-TRIM(poRequest:PathInfo, "/":u).
    END METHOD.

    METHOD PRIVATE CHARACTER QueryValue(INPUT poRequest AS IWebRequest, INPUT pcKey AS CHARACTER):
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        cValue = poRequest:URI:GetQueryValue(pcKey).
        IF cValue EQ ? THEN RETURN "":u.
        IF LENGTH(cValue) GT 100 THEN
            UNDO, THROW NEW AppError("De filter is te lang.":u, 400).
        RETURN TRIM(cValue).
    END METHOD.

    METHOD PRIVATE VOID Respond(INPUT piStatus AS INTEGER, INPUT poBody AS JsonObject):
        DEFINE VARIABLE oResponse AS IHttpResponse NO-UNDO.
        DEFINE VARIABLE oWriter AS WebResponseWriter NO-UNDO.
        oResponse = NEW WebResponse().
        ASSIGN oResponse:StatusCode = piStatus
               oResponse:Entity = poBody
               oResponse:ContentType = "application/json":u.
        oWriter = NEW WebResponseWriter(oResponse).
        oWriter:Open().
        oWriter:Close().
    END METHOD.

    METHOD PRIVATE VOID Failure(INPUT piStatus AS INTEGER, INPUT pcMessage AS CHARACTER):
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE oError AS JsonObject NO-UNDO.
        oBody = NEW JsonObject().
        oError = NEW JsonObject().
        oError:Add("code":u, STRING(piStatus)).
        oError:Add("message":u, pcMessage).
        oBody:Add("error":u, oError).
        Respond(piStatus, oBody).
    END METHOD.

    METHOD PRIVATE JsonObject GetJsonBody(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oEntity AS Progress.Lang.Object NO-UNDO.
        oEntity = poRequest:Entity.
        IF NOT VALID-OBJECT(oEntity) OR NOT TYPE-OF(oEntity, JsonObject) THEN
            UNDO, THROW NEW AppError("Geef een JSON-object op.":u, 400).
        RETURN CAST(oEntity, JsonObject).

        CATCH oError AS Progress.Lang.Error:
            UNDO, THROW NEW AppError("Ongeldige JSON in het verzoek.":u, 400).
        END CATCH.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleGet(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS LeveranciersprijslijstBE NO-UNDO.
        DEFINE VARIABLE cUser AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.

        IF NOT AuthGuard:Check(poRequest, OUTPUT cUser, OUTPUT iNiveau) THEN RETURN 0.
        oService = NEW LeveranciersprijslijstBE().
        CASE Route(poRequest):
            WHEN "/leveranciersprijslijst/config":u THEN Respond(200, oService:Config(iNiveau)).
            WHEN "/leveranciersprijslijst/voorzetsels":u THEN Respond(200, oService:Voorzetsels(
                QueryValue(poRequest, "levnr":u), QueryValue(poRequest, "q":u), QueryValue(poRequest, "after":u))).
            OTHERWISE UNDO, THROW NEW AppError("Leveranciersprijslijstroute niet gevonden.":u, 404).
        END CASE.
        RETURN 0.

        CATCH oError AS AppError:
            Failure(oError:GetMessageNum(1), oError:GetMessage(1)).
            RETURN 0.
        END CATCH.
        CATCH oUnexpected AS Progress.Lang.Error:
            Failure(500, "Leveranciersprijslijst kon niet worden gelezen.":u).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePost(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS LeveranciersprijslijstBE NO-UNDO.
        DEFINE VARIABLE cUser AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        DEFINE VARIABLE cRoute AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lCommit AS LOGICAL NO-UNDO.
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.

        IF NOT AuthGuard:Check(poRequest, OUTPUT cUser, OUTPUT iNiveau) THEN RETURN 0.
        cRoute = Route(poRequest).
        lCommit = cRoute EQ "/leveranciersprijslijst/commit":u.
        IF NOT lCommit AND cRoute NE "/leveranciersprijslijst/preview":u THEN
            UNDO, THROW NEW AppError("Leveranciersprijslijstroute niet gevonden.":u, 404).
        IF lCommit AND NOT LeveranciersprijslijstBE:IsWritesEnabled() THEN
            UNDO, THROW NEW AppError("Importschrijven staat uit.":u, 403).

        oBody = GetJsonBody(poRequest).
        oService = NEW LeveranciersprijslijstBE().
        Respond(200, oService:ImportCatalog(oBody, cUser, iNiveau, lCommit)).
        RETURN 0.

        CATCH oError AS AppError:
            Failure(oError:GetMessageNum(1), oError:GetMessage(1)).
            RETURN 0.
        END CATCH.
        CATCH oUnexpected AS Progress.Lang.Error:
            Failure(500, "Uitkomst van het importverzoek niet bevestigd. Controleer voordat u opnieuw probeert.":u).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotAllowedMethod(INPUT poRequest AS IWebRequest):
        Failure(405, "Deze methode is niet toegestaan.":u).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotImplemented(INPUT poRequest AS IWebRequest):
        Failure(501, "Deze methode is niet geïmplementeerd.":u).
        RETURN 0.
    END METHOD.
END CLASS.
