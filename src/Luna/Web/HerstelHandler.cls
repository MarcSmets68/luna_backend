USING Progress.Lang.AppError.
USING Progress.Json.JsonError.
USING Progress.Json.ObjectModel.JsonObject.
USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebHandler.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING OpenEdge.Net.HTTP.IHttpResponse.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.HerstelBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.HerstelHandler INHERITS WebHandler:

    METHOD PRIVATE CHARACTER QueryValue(INPUT poRequest AS IWebRequest, INPUT pcName AS CHARACTER):
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        cValue = poRequest:URI:GetQueryValue(pcName).
        IF cValue EQ ? THEN RETURN "":u.
        IF LENGTH(cValue) GT 150 THEN UNDO, THROW NEW AppError("Filter is te lang.":u, 400).
        RETURN TRIM(cValue).
    END METHOD.

    METHOD PRIVATE INTEGER NumberValue(INPUT pcText AS CHARACTER, INPUT pcField AS CHARACTER,
            INPUT piDefault AS INTEGER, INPUT piMin AS INTEGER, INPUT piMax AS INTEGER):
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.
        IF pcText EQ "":u AND piDefault NE ? THEN RETURN piDefault.
        IF pcText EQ "":u OR TRIM(pcText, "0123456789":u) NE "":u THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige &1.":u, pcField), 400).
        iValue = INTEGER(pcText) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iValue EQ ? OR iValue LT piMin OR iValue GT piMax THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige &1.":u, pcField), 400).
        RETURN iValue.
    END METHOD.

    METHOD PRIVATE DATE DateValue(INPUT poRequest AS IWebRequest, INPUT pcField AS CHARACTER):
        DEFINE VARIABLE cText AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dValue AS DATE NO-UNDO.
        cText = QueryValue(poRequest, pcField).
        IF cText EQ "":u THEN RETURN ?.
        IF LENGTH(cText) NE 10 OR SUBSTRING(cText, 5, 1) NE "-":u OR SUBSTRING(cText, 8, 1) NE "-":u
            OR TRIM(REPLACE(cText, "-":u, "":u), "0123456789":u) NE "":u THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige &1. Gebruik jjjj-mm-dd.":u, pcField), 400).
        dValue = DATE(INTEGER(SUBSTRING(cText, 6, 2)), INTEGER(SUBSTRING(cText, 9, 2)),
                      INTEGER(SUBSTRING(cText, 1, 4))) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR dValue EQ ? THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige &1.":u, pcField), 400).
        RETURN dValue.
    END METHOD.

    METHOD PRIVATE VOID Respond(INPUT piStatus AS INTEGER, INPUT poBody AS JsonObject):
        DEFINE VARIABLE oResponse AS IHttpResponse NO-UNDO.
        DEFINE VARIABLE oWriter AS WebResponseWriter NO-UNDO.
        oResponse = NEW WebResponse().
        oResponse:StatusCode = piStatus.
        IF VALID-OBJECT(poBody) THEN
            ASSIGN oResponse:Entity = poBody oResponse:ContentType = "application/json":u.
        oWriter = NEW WebResponseWriter(oResponse).
        oWriter:Open().
        oWriter:Close().
    END METHOD.

    METHOD PRIVATE VOID Failure(INPUT piStatus AS INTEGER, INPUT pcMessage AS CHARACTER):
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE oError AS JsonObject NO-UNDO.
        ASSIGN oBody = NEW JsonObject() oError = NEW JsonObject().
        oError:Add("code":u, STRING(piStatus)).
        oError:Add("message":u, pcMessage).
        oBody:Add("error":u, oError).
        Respond(piStatus, oBody).
    END METHOD.

    METHOD PRIVATE JsonObject GetJsonBody(INPUT poRequest AS IWebRequest, INPUT plOptional AS LOGICAL):
        DEFINE VARIABLE oEntity AS Progress.Lang.Object NO-UNDO.
        oEntity = poRequest:Entity.
        IF plOptional AND NOT VALID-OBJECT(oEntity) THEN RETURN NEW JsonObject().
        IF NOT VALID-OBJECT(oEntity) OR NOT TYPE-OF(oEntity, JsonObject) THEN
            UNDO, THROW NEW AppError("Geef een JSON-object op.":u, 400).
        RETURN CAST(oEntity, JsonObject).

        CATCH oError AS Progress.Lang.Error:
            IF TYPE-OF(oError, AppError) THEN UNDO, THROW oError.
            UNDO, THROW NEW AppError("Ongeldige JSON in het verzoek.":u, 400).
        END CATCH.
    END METHOD.

    METHOD PRIVATE INTEGER Dispatch(INPUT poRequest AS IWebRequest, INPUT pcMethod AS CHARACTER):
        DEFINE VARIABLE oService AS HerstelBE NO-UNDO.
        DEFINE VARIABLE cUser AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        DEFINE VARIABLE cRoute AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cResource AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cAction AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cStempel AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iSegments AS INTEGER NO-UNDO.
        DEFINE VARIABLE iRapnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iLimit AS INTEGER NO-UNDO.
        DEFINE VARIABLE iOffset AS INTEGER NO-UNDO.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
        IF NOT AuthGuard:Check(poRequest, OUTPUT cUser, OUTPUT iNiveau) THEN RETURN 0.
        ASSIGN oService = NEW HerstelBE()
               cRoute = TRIM(SUBSTRING(poRequest:PathInfo, 9), "/":u)
               iSegments = NUM-ENTRIES(cRoute, "/":u).
        IF iSegments EQ 0 OR iSegments GT 3 THEN
            UNDO, THROW NEW AppError("Herstelroute niet gevonden.":u, 404).
        cResource = ENTRY(1, cRoute, "/":u).
        IF iSegments GT 1 THEN DO:
            IF cResource NE "rapporten":u THEN UNDO, THROW NEW AppError("Herstelroute niet gevonden.":u, 404).
            iRapnr = NumberValue(ENTRY(2, cRoute, "/":u), "rapportnummer":u, ?, 1, 2147483647).
        END.
        IF iSegments EQ 3 THEN cAction = ENTRY(3, cRoute, "/":u).

        IF pcMethod EQ "GET":u THEN DO:
            IF iSegments EQ 1 AND cResource EQ "config":u THEN Respond(200, oService:Config()).
            ELSE IF iSegments EQ 1 AND cResource EQ "statussen":u THEN Respond(200, oService:Statussen()).
            ELSE IF iSegments EQ 1 AND (cResource EQ "bonnen":u OR cResource EQ "rapporten":u) THEN DO:
                ASSIGN cStempel = QueryValue(poRequest, "stempel":u)
                       iKlnr = NumberValue(QueryValue(poRequest, "klnr":u), "klnr":u, 0, 1, 2147483647)
                       iLimit = NumberValue(QueryValue(poRequest, "limit":u), "limit":u, 50, 1, 200)
                       iOffset = NumberValue(QueryValue(poRequest, "offset":u), "offset":u, 0, 0, 2147483647).
                IF cResource EQ "bonnen":u THEN
                    Respond(200, oService:Bonnen(IF cStempel EQ "":u THEN "ALLES BEHALVE HERSTELD":u ELSE cStempel,
                        QueryValue(poRequest, "locatie":u), QueryValue(poRequest, "technieker":u),
                        QueryValue(poRequest, "artnr":u), iKlnr, CAPS(QueryValue(poRequest, "q":u)), iLimit, iOffset)).
                ELSE Respond(200, oService:Rapporten(cStempel, iKlnr, QueryValue(poRequest, "artnr":u),
                        DateValue(poRequest, "vanDatum":u), DateValue(poRequest, "totDatum":u),
                        CAPS(QueryValue(poRequest, "q":u)), iLimit, iOffset)).
            END.
            ELSE IF iSegments EQ 2 OR (iSegments EQ 3 AND cAction EQ "preview":u) THEN
                Respond(200, oService:GetRapport(iRapnr)).
            ELSE UNDO, THROW NEW AppError("Herstelroute niet gevonden.":u, 404).
        END.
        ELSE IF cResource NE "rapporten":u THEN UNDO, THROW NEW AppError("Herstelroute niet gevonden.":u, 404).
        ELSE IF pcMethod EQ "POST":u AND iSegments EQ 1 THEN DO:
            HerstelBE:RequireWrite().
            Respond(201, oService:SaveRapport(0, GetJsonBody(poRequest, FALSE))).
        END.
        ELSE IF pcMethod EQ "PUT":u AND iSegments EQ 2 THEN DO:
            HerstelBE:RequireWrite().
            Respond(200, oService:SaveRapport(iRapnr, GetJsonBody(poRequest, FALSE))).
        END.
        ELSE IF pcMethod EQ "POST":u AND iSegments EQ 3
            AND LOOKUP(cAction, "vrijgeven,annuleren,sluiten,heropenen":u) GT 0 THEN DO:
            HerstelBE:RequireWrite().
            Respond(200, oService:RapportActie(iRapnr, cAction,
                IF cAction EQ "sluiten":u THEN GetJsonBody(poRequest, TRUE) ELSE NEW JsonObject(), cUser)).
        END.
        ELSE IF pcMethod EQ "DELETE":u AND iSegments EQ 2 THEN DO:
            oService:DeleteRapport(iRapnr).
            Respond(204, ?).
        END.
        ELSE UNDO, THROW NEW AppError("Herstelroute niet gevonden.":u, 404).
        RETURN 0.

        CATCH oJson AS JsonError:
            Failure(400, "Ongeldige waarden in het JSON-object.":u).
            RETURN 0.
        END CATCH.
        CATCH oError AS AppError:
            Failure(oError:GetMessageNum(1), oError:GetMessage(1)).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleGet(INPUT poRequest AS IWebRequest):
        RETURN Dispatch(poRequest, "GET":u).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePost(INPUT poRequest AS IWebRequest):
        RETURN Dispatch(poRequest, "POST":u).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePut(INPUT poRequest AS IWebRequest):
        RETURN Dispatch(poRequest, "PUT":u).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleDelete(INPUT poRequest AS IWebRequest):
        RETURN Dispatch(poRequest, "DELETE":u).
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
