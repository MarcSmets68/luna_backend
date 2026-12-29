USING Progress.Lang.AppError.
USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING OpenEdge.Net.HTTP.IHttpResponse.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.ProjectPlaatsingBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.ProjectPlaatsingHandler INHERITS Luna.Web.LunaWebHandler:

    METHOD PRIVATE LOGICAL IsProject(INPUT poRequest AS IWebRequest):
        RETURN poRequest:PathInfo BEGINS "/project":u.
    END METHOD.

    METHOD PRIVATE CHARACTER Remainder(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE cPath AS CHARACTER NO-UNDO.
        cPath = poRequest:PathInfo.
        IF cPath EQ "/projecten":u OR cPath BEGINS "/projecten/":u THEN
            RETURN TRIM(SUBSTRING(cPath, 12), "/":u).
        IF cPath EQ "/plaatsingen":u OR cPath BEGINS "/plaatsingen/":u THEN
            RETURN TRIM(SUBSTRING(cPath, 14), "/":u).
        RETURN TRIM(SUBSTRING(cPath, IF IsProject(poRequest) THEN 9 ELSE 11), "/":u).
    END METHOD.

    METHOD PRIVATE INTEGER NumberValue(INPUT pcValue AS CHARACTER, INPUT piDefault AS INTEGER):
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        IF pcValue EQ ? OR pcValue EQ "":u THEN RETURN piDefault.
        DO i = 1 TO LENGTH(pcValue):
            IF INDEX("0123456789":u, SUBSTRING(pcValue, i, 1)) EQ 0 THEN
                UNDO, THROW NEW AppError("Ongeldig dossiernummer of filter.":u, 400).
        END.
        iValue = INTEGER(pcValue) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iValue EQ ? OR iValue LE 0 THEN
            UNDO, THROW NEW AppError("Ongeldig dossiernummer of filter.":u, 400).
        RETURN iValue.
    END METHOD.

    METHOD PRIVATE VOID Respond(INPUT piStatus AS INTEGER, INPUT poBody AS JsonObject):
        DEFINE VARIABLE oResponse AS IHttpResponse NO-UNDO.
        DEFINE VARIABLE oWriter AS WebResponseWriter NO-UNDO.
        oResponse = NEW WebResponse().
        ASSIGN oResponse:StatusCode = piStatus oResponse:Entity = poBody
               oResponse:ContentType = "application/json":u.
        oWriter = NEW WebResponseWriter(oResponse).
        oWriter:Open().
        oWriter:Close().
    END METHOD.

    METHOD PRIVATE VOID Failure(INPUT poError AS AppError):
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE oError AS JsonObject NO-UNDO.
        DEFINE VARIABLE iStatus AS INTEGER NO-UNDO.
        iStatus = poError:GetMessageNum(1).
        oBody = NEW JsonObject().
        oError = NEW JsonObject().
        oError:Add("code":u, STRING(iStatus)).
        oError:Add("message":u, poError:GetMessage(1)).
        oBody:Add("error":u, oError).
        Respond(iStatus, oBody).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleGet(INPUT poRequest AS IWebRequest):
        RETURN HandleDossierGet(poRequest).
    END METHOD.

    METHOD PROTECTED INTEGER HandleDossierGet(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS ProjectPlaatsingBE NO-UNDO.
        DEFINE VARIABLE cRest AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iPage AS INTEGER NO-UNDO.

        IF NOT AuthGuard:Check(poRequest) THEN RETURN 0.
        oService = NEW ProjectPlaatsingBE().
        cRest = Remainder(poRequest).
        IF cRest EQ "config":u THEN
            Respond(200, oService:Config()).
        ELSE IF IsProject(poRequest) THEN DO:
            IF cRest EQ "":u THEN DO:
                iNr = NumberValue(poRequest:URI:GetQueryValue("projectnr":u), 0).
                iKlnr = NumberValue(poRequest:URI:GetQueryValue("klnr":u), 0).
                iPage = MINIMUM(1000000, NumberValue(poRequest:URI:GetQueryValue("page":u), 1)).
                Respond(200, oService:Projects(iNr, iKlnr, iPage)).
            END.
            ELSE Respond(200, oService:GetProject(NumberValue(cRest, 0))).
        END.
        ELSE IF NUM-ENTRIES(cRest, "/":u) EQ 2 AND ENTRY(2, cRest, "/":u) EQ "dossier":u THEN
            Respond(200, oService:GetPlaatsing(NumberValue(ENTRY(1, cRest, "/":u), 0))).
        ELSE UNDO, THROW NEW AppError("Ongeldige dossierroute.":u, 404).
        RETURN 0.

        CATCH oError AS AppError:
            Failure(oError).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD PRIVATE JsonObject GetJsonBody(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oEntity AS Progress.Lang.Object NO-UNDO.
        oEntity = poRequest:Entity.
        IF NOT VALID-OBJECT(oEntity) OR NOT TYPE-OF(oEntity, JsonObject) THEN
            UNDO, THROW NEW AppError("Geef een JSON-object op.":u, 400).
        RETURN CAST(oEntity, JsonObject).

        CATCH oError AS Progress.Lang.Error:
            IF TYPE-OF(oError, AppError) THEN UNDO, THROW oError.
            UNDO, THROW NEW AppError("Ongeldige JSON in het verzoek.":u, 400).
        END CATCH.
    END METHOD.

    METHOD PRIVATE INTEGER SaveDossier(INPUT poRequest AS IWebRequest, INPUT plCreate AS LOGICAL):
        DEFINE VARIABLE oService AS ProjectPlaatsingBE NO-UNDO.
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE cUser AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lAdmin AS LOGICAL NO-UNDO.
        DEFINE VARIABLE cRest AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iStatus AS INTEGER NO-UNDO.

        IF NOT AuthGuard:CheckAdmin(poRequest, OUTPUT cUser, OUTPUT lAdmin) THEN RETURN 0.
        ProjectPlaatsingBE:RequireWrites().
        cRest = Remainder(poRequest).
        IF plCreate THEN DO:
            IF cRest NE "":u THEN UNDO, THROW NEW AppError("Ongeldige aanmaakroute.":u, 404).
        END.
        ELSE DO:
            iNr = NumberValue(cRest, 0).
            IF iNr EQ 0 THEN UNDO, THROW NEW AppError("Dossiernummer ontbreekt.":u, 400).
        END.
        oBody = GetJsonBody(poRequest).
        oService = NEW ProjectPlaatsingBE().
        iStatus = (IF plCreate THEN 201 ELSE 200).
        IF IsProject(poRequest) THEN Respond(iStatus, oService:SaveProject(iNr, oBody, cUser, lAdmin)).
        ELSE Respond(iStatus, oService:SavePlaatsing(iNr, oBody, cUser)).
        RETURN 0.

        CATCH oError AS AppError:
            Failure(oError).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePost(INPUT poRequest AS IWebRequest):
        RETURN SaveDossier(poRequest, TRUE).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePut(INPUT poRequest AS IWebRequest):
        RETURN SaveDossier(poRequest, FALSE).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotAllowedMethod(INPUT poRequest AS IWebRequest):
        Failure(NEW AppError("Deze methode is niet toegestaan.":u, 405)).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotImplemented(INPUT poRequest AS IWebRequest):
        Failure(NEW AppError("Deze methode is niet geïmplementeerd.":u, 501)).
        RETURN 0.
    END METHOD.
END CLASS.
