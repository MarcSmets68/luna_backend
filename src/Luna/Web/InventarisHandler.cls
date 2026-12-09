USING Progress.Lang.AppError.
USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebHandler.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING OpenEdge.Net.HTTP.IHttpResponse.
USING OpenEdge.Net.HTTP.HttpHeader.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.AuthBE.
USING Luna.BusinessLogic.InventarisBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.InventarisHandler INHERITS WebHandler:

    METHOD PRIVATE CHARACTER Route(INPUT poRequest AS IWebRequest):
        RETURN TRIM(SUBSTRING(poRequest:PathInfo, 12), "/":u).
    END METHOD.

    METHOD PRIVATE CHARACTER QueryValue(INPUT poRequest AS IWebRequest, INPUT pcKey AS CHARACTER):
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        cValue = poRequest:URI:GetQueryValue(pcKey).
        IF cValue EQ ? THEN RETURN "":u.
        IF LENGTH(cValue) GT 100 THEN
            UNDO, THROW NEW AppError("De filter is te lang.":u, 400).
        RETURN TRIM(cValue).
    END METHOD.

    METHOD PRIVATE DECIMAL PercentValue(INPUT poRequest AS IWebRequest, INPUT pcKey AS CHARACTER):
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dValue AS DECIMAL NO-UNDO.
        cValue = QueryValue(poRequest, pcKey).
        IF cValue EQ "":u THEN RETURN 0.
        IF TRIM(cValue, "0123456789.":u) NE "":u OR NUM-ENTRIES(cValue, ".":u) GT 2 THEN
            UNDO, THROW NEW AppError("Ongeldige procentdrempel.":u, 400).
        dValue = DECIMAL(REPLACE(cValue, ".":u, SESSION:NUMERIC-DECIMAL-POINT)) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR dValue EQ ? OR dValue LT 0 THEN
            UNDO, THROW NEW AppError("Ongeldige procentdrempel.":u, 400).
        RETURN dValue.
    END METHOD.

    METHOD PRIVATE VOID SessionContext(INPUT poRequest AS IWebRequest, OUTPUT pcUser AS CHARACTER, OUTPUT piNiveau AS INTEGER):
        DEFINE VARIABLE oAuth AS AuthBE NO-UNDO.
        DEFINE VARIABLE oHeader AS HttpHeader NO-UNDO.
        DEFINE VARIABLE cToken AS CHARACTER NO-UNDO.
        IF poRequest:HasHeader("X-Auth-Token":u) THEN DO:
            oHeader = CAST(poRequest:GetHeader("X-Auth-Token":u), HttpHeader).
            cToken = oHeader:Value.
        END.
        IF cToken EQ ? OR TRIM(cToken) EQ "":u THEN
            UNDO, THROW NEW AppError("Ongeldige of verlopen sessie.":u, 401).
        oAuth = NEW AuthBE().
        IF NOT oAuth:ValidateToken(TRIM(cToken), OUTPUT pcUser, OUTPUT piNiveau) THEN
            UNDO, THROW NEW AppError("Ongeldige of verlopen sessie.":u, 401).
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

    METHOD OVERRIDE PROTECTED INTEGER HandleGet(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS InventarisBE NO-UNDO.
        DEFINE VARIABLE cUser AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        DEFINE VARIABLE cMode AS CHARACTER NO-UNDO.
        SessionContext(poRequest, OUTPUT cUser, OUTPUT iNiveau).
        oService = NEW InventarisBE().

        CASE Route(poRequest):
            WHEN "config":u THEN Respond(200, oService:Config(iNiveau)).
            WHEN "artikel":u THEN Respond(200, oService:Article(QueryValue(poRequest, "artnr":u),
                QueryValue(poRequest, "scan":u))).
            WHEN "vergelijking":u THEN Respond(200, oService:CompareCounts(QueryValue(poRequest, "groep":u),
                QueryValue(poRequest, "prefix":u), QueryValue(poRequest, "after":u),
                PercentValue(poRequest, "aantalPerc":u), PercentValue(poRequest, "waardePerc":u))).
            WHEN "lijst":u THEN DO:
                cMode = QueryValue(poRequest, "mode":u).
                IF cMode EQ "":u THEN cMode = "stock":u.
                Respond(200, oService:StockList(QueryValue(poRequest, "groep":u), QueryValue(poRequest, "prefix":u),
                    QueryValue(poRequest, "after":u), cMode)).
            END.
            OTHERWISE UNDO, THROW NEW AppError("Inventarisroute niet gevonden.":u, 404).
        END CASE.
        RETURN 0.

        CATCH oError AS AppError:
            Failure(oError).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePost(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS InventarisBE NO-UNDO.
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE cUser AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        SessionContext(poRequest, OUTPUT cUser, OUTPUT iNiveau).
        oBody = GetJsonBody(poRequest).
        oService = NEW InventarisBE().

        CASE Route(poRequest):
            WHEN "telpreview":u THEN Respond(200, oService:PreviewCounts(oBody)).
            WHEN "tellen":u THEN Respond(200, oService:SaveCounts(oBody, iNiveau)).
            WHEN "hertellen":u THEN Respond(200, oService:ApplyCount(oBody, TRUE, iNiveau)).
            WHEN "verwerken":u THEN Respond(200, oService:ApplyCount(oBody, FALSE, iNiveau)).
            WHEN "correctie":u THEN Respond(200, oService:CorrectStock(oBody, cUser, iNiveau)).
            OTHERWISE UNDO, THROW NEW AppError("Inventarisroute niet gevonden.":u, 404).
        END CASE.
        RETURN 0.

        CATCH oError AS AppError:
            Failure(oError).
            RETURN 0.
        END CATCH.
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
