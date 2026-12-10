USING Progress.Lang.*.
USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebHandler.
USING OpenEdge.Web.WebResponseWriter.
USING Progress.Json.ObjectModel.JsonDataType.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.NPPUitvoeringBE.
USING Luna.BusinessLogic.ProductieEtiketBE.
USING Luna.Web.Util.QueryParamHelper.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.NPPUitvoeringHandler INHERITS WebHandler:

    METHOD PRIVATE VOID Respond(INPUT piStatus AS INTEGER, INPUT poBody AS JsonObject):
        DEFINE VARIABLE oResponse AS OpenEdge.Net.HTTP.IHttpResponse NO-UNDO.
        DEFINE VARIABLE oWriter AS WebResponseWriter NO-UNDO.
        ASSIGN oResponse = NEW OpenEdge.Web.WebResponse()
            oResponse:StatusCode = piStatus
            oResponse:Entity = poBody
            oResponse:ContentType = "application/json":u.
        oWriter = NEW WebResponseWriter(oResponse).
        oWriter:Open().
        oWriter:Close().
    END METHOD.

    METHOD PRIVATE VOID WriteError(INPUT piStatus AS INTEGER, INPUT pcMessage AS CHARACTER):
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE oError AS JsonObject NO-UNDO.
        oBody = NEW JsonObject().
        oError = NEW JsonObject().
        oError:Add("message":u, pcMessage).
        oError:Add("code":u, piStatus).
        oBody:Add("error":u, oError).
        Respond(piStatus, oBody).
    END METHOD.

    METHOD PRIVATE VOID HandleError(INPUT poError AS Progress.Lang.Error):
        DEFINE VARIABLE iStatus AS INTEGER NO-UNDO.
        iStatus = poError:GetMessageNum(1).
        IF TYPE-OF(poError, AppError) AND LOOKUP(STRING(iStatus), "400,403,404,409":u) GT 0 THEN
            WriteError(iStatus, poError:GetMessage(1)).
        ELSE WriteError(500, "De uitvoeringstaak kon niet worden verwerkt.":u).
    END METHOD.

    METHOD PRIVATE CHARACTER RequestPath(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE cPrefix AS CHARACTER NO-UNDO INITIAL "/npp/taken/":u.
        IF poRequest:PathInfo BEGINS cPrefix THEN
            RETURN TRIM(SUBSTRING(poRequest:PathInfo, LENGTH(cPrefix) + 1), "/":u).
        RETURN TRIM(poRequest:PathInfo, "/":u).
    END METHOD.

    METHOD PRIVATE INTEGER ParseId(INPUT pcValue AS CHARACTER, INPUT piMinimum AS INTEGER):
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        IF pcValue EQ "":u THEN UNDO, THROW NEW AppError("Ongeldige bon/groep/regel.":u, 400).
        DO i = 1 TO LENGTH(pcValue):
            IF INDEX("0123456789":u, SUBSTRING(pcValue, i, 1)) EQ 0 THEN
                UNDO, THROW NEW AppError("Ongeldige bon/groep/regel.":u, 400).
        END.
        iValue = INTEGER(pcValue) NO-ERROR.
        IF ERROR-STATUS:ERROR OR iValue EQ ? OR iValue LT piMinimum THEN
            UNDO, THROW NEW AppError("Ongeldige bon/groep/regel.":u, 400).
        RETURN iValue.
    END METHOD.

    METHOD PRIVATE INTEGER ParseOptionalInt(INPUT pcValue AS CHARACTER, INPUT piDefault AS INTEGER):
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.
        IF pcValue EQ ? OR TRIM(pcValue) EQ "":u THEN RETURN piDefault.
        iValue = INTEGER(TRIM(pcValue)) NO-ERROR.
        IF ERROR-STATUS:ERROR OR iValue EQ ? OR iValue LT 0 THEN
            UNDO, THROW NEW AppError("Ongeldige numerieke parameter.":u, 400).
        RETURN iValue.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleGet(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE cPath AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cActor AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSpotType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLijnnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iAantal AS INTEGER NO-UNDO.
        DEFINE VARIABLE oService AS NPPUitvoeringBE NO-UNDO.
        DEFINE VARIABLE oEtiket AS ProductieEtiketBE NO-UNDO.
        cPath = RequestPath(poRequest).
        IF NUM-ENTRIES(cPath, "/":u) GE 4 AND ENTRY(1, cPath, "/":u) EQ "etiket":u THEN DO:
            IF NOT AuthGuard:CheckReadOnly(poRequest, OUTPUT cActor) THEN RETURN 0.
            IF NUM-ENTRIES(cPath, "/":u) GT 5 THEN DO:
                WriteError(404, "Onbekend productie-etiket.":u).
                RETURN 0.
            END.
            cSpotType = QueryParamHelper:GetQueryValue(poRequest, "spotType":u).
            iAantal = ParseOptionalInt(QueryParamHelper:GetQueryValue(poRequest, "aantal":u), 1).
            IF NUM-ENTRIES(cPath, "/":u) EQ 5 THEN
                iLijnnr = ParseId(ENTRY(5, cPath, "/":u), 1).
            ELSE
                iLijnnr = ParseOptionalInt(QueryParamHelper:GetQueryValue(poRequest, "lijnnr":u), 0).
            oEtiket = NEW ProductieEtiketBE().
            Respond(200, oEtiket:GetEtiket(
                ENTRY(2, cPath, "/":u),
                ParseId(ENTRY(3, cPath, "/":u), 1),
                ParseId(ENTRY(4, cPath, "/":u), 0),
                iLijnnr, cActor, cSpotType, iAantal)).
            RETURN 0.
        END.
        IF NOT AuthGuard:Check(poRequest) THEN RETURN 0.
        oService = NEW NPPUitvoeringBE().
        CASE NUM-ENTRIES(cPath, "/":u):
            WHEN 1 THEN Respond(200, oService:GetQueue(cPath)).
            WHEN 4 THEN Respond(200, oService:GetDetail(ENTRY(1, cPath, "/":u),
                ParseId(ENTRY(2, cPath, "/":u), 1), ParseId(ENTRY(3, cPath, "/":u), 0),
                ParseId(ENTRY(4, cPath, "/":u), 1))).
            OTHERWISE WriteError(404, "Onbekende uitvoeringstaak.":u).
        END CASE.
        RETURN 0.
        CATCH oError AS Progress.Lang.Error:
            HandleError(oError).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePost(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE cPath AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cActor AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cLocation AS CHARACTER NO-UNDO INITIAL "".
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE oService AS NPPUitvoeringBE NO-UNDO.
        IF NOT AuthGuard:Check(poRequest, OUTPUT cActor) THEN RETURN 0.
        cPath = RequestPath(poRequest).
        IF NUM-ENTRIES(cPath, "/":u) NE 5 THEN
            UNDO, THROW NEW AppError("Onbekende uitvoeringsactie.":u, 404).
        IF NOT TYPE-OF(poRequest:Entity, JsonObject) THEN
            UNDO, THROW NEW AppError("Geef een JSON-object op.":u, 400).
        oBody = CAST(poRequest:Entity, JsonObject).
        IF oBody:Has("locatie":u) THEN DO:
            IF oBody:GetType("locatie":u) NE JsonDataType:STRING THEN
                UNDO, THROW NEW AppError("Ongeldige magazijnlocatie.":u, 400).
            cLocation = oBody:GetCharacter("locatie":u).
        END.
        oService = NEW NPPUitvoeringBE().
        Respond(200, oService:ApplyAction(ENTRY(1, cPath, "/":u),
            ParseId(ENTRY(2, cPath, "/":u), 1), ParseId(ENTRY(3, cPath, "/":u), 0),
            ParseId(ENTRY(4, cPath, "/":u), 1), ENTRY(5, cPath, "/":u), cActor, cLocation)).
        RETURN 0.
        CATCH oError AS Progress.Lang.Error:
            HandleError(oError).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotAllowedMethod(INPUT poRequest AS IWebRequest):
        WriteError(405, "Niet toegestane methode.":u).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotImplemented(INPUT poRequest AS IWebRequest):
        WriteError(501, "Niet geïmplementeerde methode.":u).
        RETURN 0.
    END METHOD.
END CLASS.
