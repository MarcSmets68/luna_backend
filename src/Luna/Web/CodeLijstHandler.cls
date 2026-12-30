USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.CodeLijstBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.CodeLijstHandler INHERITS Luna.Web.LunaWebHandler:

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
        RespondError(405, "Deze methode is niet toegestaan.":u).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotImplemented(INPUT poRequest AS IWebRequest):
        RespondError(501, "Deze methode is niet geïmplementeerd.":u).
        RETURN 0.
    END METHOD.

    METHOD PRIVATE INTEGER Dispatch(INPUT poRequest AS IWebRequest, INPUT pcMethod AS CHARACTER):
        DEFINE VARIABLE cUser AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        DEFINE VARIABLE lAdmin AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSwProductie AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lAuthenticated AS LOGICAL NO-UNDO.
        DEFINE VARIABLE cLijst AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oService AS CodeLijstBE NO-UNDO.
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE iStatus AS INTEGER NO-UNDO.

        IF NOT AuthGuard:Check(poRequest, pcMethod NE "GET":u, OUTPUT cUser, OUTPUT iNiveau, OUTPUT lAdmin,
            OUTPUT lSwProductie, OUTPUT lAuthenticated) THEN
            RETURN 0.
        IF cUser EQ "":u THEN iNiveau = ?.

        ParsePath(poRequest, OUTPUT cLijst, OUTPUT cKode).
        oService = NEW CodeLijstBE(lAuthenticated, lSwProductie).
        iStatus = 200.
        CASE pcMethod:
            WHEN "GET":u THEN DO:
                IF cLijst EQ "":u THEN oBody = oService:GetMetadata(iNiveau, lAdmin).
                ELSE IF cKode NE "":u THEN oBody = oService:GetItem(cLijst, cKode, iNiveau, lAdmin).
                ELSE oBody = oService:ListItems(cLijst, SingleQueryValue(poRequest, "q":u), iNiveau, lAdmin).
            END.
            WHEN "POST":u THEN DO:
                IF cLijst EQ "":u OR cKode NE "":u THEN
                    UNDO, THROW NEW AppError("Ongeldige aanmaakroute.":u, 404).
                oService:CheckCreateMethod(cLijst, iNiveau, lAdmin).
                oBody = oService:CreateItem(cLijst, GetJsonBody(poRequest), iNiveau, lAdmin, cUser).
                iStatus = 201.
            END.
            WHEN "PUT":u THEN DO:
                IF cLijst EQ "":u OR cKode EQ "":u THEN
                    UNDO, THROW NEW AppError("Geef de te wijzigen code op.":u, 400).
                oBody = oService:UpdateItem(cLijst, cKode, GetJsonBody(poRequest), iNiveau, lAdmin, cUser).
            END.
            WHEN "DELETE":u THEN DO:
                IF cLijst EQ "":u THEN
                    UNDO, THROW NEW AppError("Geef de te verwijderen code op.":u, 400).
                oService:DeleteItem(cLijst, cKode, iNiveau, lAdmin, cUser).
                oBody = NEW JsonObject().
                oBody:Add("deleted":u, TRUE).
            END.
        END CASE.
        Respond(iStatus, oBody).
        RETURN 0.

        CATCH oError AS Progress.Lang.Error:
            iStatus = oError:GetMessageNum(1).
            IF NOT TYPE-OF(oError, AppError) OR LOOKUP(STRING(iStatus), "400,401,403,404,405,409":u) EQ 0 THEN DO:
                LOG-MANAGER:WRITE-MESSAGE(oError:GetMessage(1), "CodeLijst":u).
                iStatus = 500.
            END.
            RespondError(iStatus, (IF iStatus EQ 500 THEN "De codelijstactie is mislukt.":u ELSE oError:GetMessage(1))).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD PRIVATE VOID ParsePath(INPUT poRequest AS IWebRequest,
        OUTPUT pcLijst AS CHARACTER, OUTPUT pcKode AS CHARACTER):
        DEFINE VARIABLE cRest AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iSlash AS INTEGER NO-UNDO.

        cRest = poRequest:PathInfo.
        ASSIGN pcLijst = "":u
               pcKode = "":u.
        IF cRest EQ "/codes":u OR cRest EQ "/codes/":u THEN RETURN.
        IF NOT cRest BEGINS "/codes/":u THEN
            UNDO, THROW NEW AppError("Ongeldige codelijstroute.":u, 404).

        /* PASOE levert PathInfo reeds gedecodeerd; een tweede decode beschadigt letterlijke procenttekens. */
        ASSIGN cRest = SUBSTRING(cRest, 8)
               iSlash = INDEX(cRest, "/":u).
        IF iSlash EQ 0 THEN
            ASSIGN pcLijst = cRest
                   pcKode = SingleQueryValue(poRequest, "kode":u).
        ELSE
            ASSIGN pcLijst = SUBSTRING(cRest, 1, iSlash - 1)
                   pcKode = SUBSTRING(cRest, iSlash + 1).
        IF pcLijst EQ "":u OR (iSlash GT 0 AND (pcKode EQ "":u OR INDEX(pcKode, "/":u) GT 0)) THEN
            UNDO, THROW NEW AppError("Ongeldige codelijstroute.":u, 404).
    END METHOD.

    METHOD PRIVATE CHARACTER SingleQueryValue(INPUT poRequest AS IWebRequest, INPUT pcKey AS CHARACTER):
        DEFINE VARIABLE cQuery AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cPrefix AS CHARACTER NO-UNDO.

        /* Deze route accepteert één parameter; & en = kunnen deel zijn van de gedecodeerde waarde. */
        cQuery = poRequest:URI:QueryString.
        IF cQuery EQ ? THEN RETURN "":u.
        IF cQuery BEGINS "?":u THEN cQuery = SUBSTRING(cQuery, 2).
        cPrefix = pcKey + "=":u.
        IF NOT cQuery BEGINS cPrefix THEN RETURN "":u.
        RETURN SUBSTRING(cQuery, LENGTH(cPrefix) + 1).
    END METHOD.

    METHOD PRIVATE JsonObject GetJsonBody(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oEntity AS Progress.Lang.Object NO-UNDO.

        oEntity = poRequest:Entity.
        IF NOT VALID-OBJECT(oEntity) OR NOT TYPE-OF(oEntity, JsonObject) THEN
            UNDO, THROW NEW AppError("Geef een JSON-object op.":u, 400).
        RETURN CAST(oEntity, JsonObject).

        CATCH oError AS Progress.Lang.Error:
            UNDO, THROW NEW AppError("Geef een geldig JSON-object op.":u, 400).
        END CATCH.
    END METHOD.

    METHOD PRIVATE VOID Respond(INPUT piStatus AS INTEGER, INPUT poBody AS JsonObject):
        DEFINE VARIABLE oResponse AS WebResponse NO-UNDO.
        DEFINE VARIABLE oWriter AS WebResponseWriter NO-UNDO.

        oResponse = NEW WebResponse().
        ASSIGN oResponse:StatusCode = piStatus
               oResponse:Entity = poBody
               oResponse:ContentType = "application/json":u.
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
