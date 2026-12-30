USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.KleurLakBeheerBE.
USING Luna.Web.Util.QueryParamHelper.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.KleurLakBeheerHandler INHERITS Luna.Web.LunaWebHandler:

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
        DEFINE VARIABLE cList AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cQuery AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oService AS KleurLakBeheerBE NO-UNDO.
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE iStatus AS INTEGER NO-UNDO.

        IF NOT AuthGuard:Check(poRequest, pcMethod NE "GET":u, OUTPUT cUser, OUTPUT iNiveau, OUTPUT lAdmin) THEN
            RETURN 0.

        cList = poRequest:PathInfo.
        IF cList EQ ? OR NOT cList BEGINS "/kleur-lak/":u THEN
            UNDO, THROW NEW AppError("Onbekende kleur- of laklijst.":u, 404).
        cList = SUBSTRING(cList, LENGTH("/kleur-lak/":u) + 1).
        IF LOOKUP(cList, "afwerkingen,laktechnieken,technieklever,qc-controlepunten":u) EQ 0 THEN
            UNDO, THROW NEW AppError("Onbekende kleur- of laklijst.":u, 404).

        ASSIGN cQuery = poRequest:URI:QueryString
               oService = NEW KleurLakBeheerBE()
               iStatus = 200.
        IF cQuery EQ ? OR cQuery EQ "?":u THEN cQuery = "":u.
        CASE pcMethod:
            WHEN "GET":u THEN DO:
                IF cQuery EQ "":u THEN oBody = oService:ListItems(cList, iNiveau, lAdmin).
                ELSE oBody = oService:GetItem(cList, GetKey(poRequest, cList)).
            END.
            WHEN "POST":u THEN DO:
                IF cQuery NE "":u THEN UNDO, THROW NEW AppError("Geef de sleutel op in de body.":u, 400).
                oBody = oService:SaveItem(cList, ?, GetJsonBody(poRequest), TRUE, iNiveau, lAdmin, cUser).
                iStatus = 201.
            END.
            WHEN "PUT":u THEN
                oBody = oService:SaveItem(cList, GetKey(poRequest, cList), GetJsonBody(poRequest), FALSE, iNiveau, lAdmin, cUser).
            WHEN "DELETE":u THEN DO:
                oService:DeleteItem(cList, GetKey(poRequest, cList), iNiveau, lAdmin, cUser).
                oBody = NEW JsonObject().
                oBody:Add("deleted":u, TRUE).
            END.
        END CASE.
        Respond(iStatus, oBody).
        RETURN 0.

        CATCH oError AS Progress.Lang.Error:
            iStatus = oError:GetMessageNum(1).
            IF NOT TYPE-OF(oError, AppError) OR LOOKUP(STRING(iStatus), "400,403,404,405,409":u) EQ 0 THEN DO:
                LOG-MANAGER:WRITE-MESSAGE(oError:GetMessage(1), "KleurLakBeheer":u).
                iStatus = 500.
            END.
            RespondError(iStatus, (IF iStatus EQ 500 THEN "De kleur- of lakactie is mislukt.":u ELSE oError:GetMessage(1))).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD PRIVATE JsonObject GetKey(INPUT poRequest AS IWebRequest, INPUT pcList AS CHARACTER):
        DEFINE VARIABLE oKey AS JsonObject NO-UNDO.
        DEFINE VARIABLE cFields AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cName AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        CASE pcList:
            WHEN "afwerkingen":u THEN cFields = "kleursoort,kode":u.
            WHEN "laktechnieken":u THEN cFields = "kode,kleurafwerking":u.
            WHEN "technieklever":u THEN cFields = "laktechniek,kleursoort,ledType,levnr":u.
            WHEN "qc-controlepunten":u THEN cFields = "profielgroep,swComplex,lijnnr":u.
        END CASE.
        oKey = NEW JsonObject().
        DO i = 1 TO NUM-ENTRIES(cFields):
            ASSIGN cName = ENTRY(i, cFields)
                   cValue = QueryParamHelper:GetQueryValue(poRequest, cName).
            IF cValue EQ "":u THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("Geef &1 op.":u, cName), 400).
            CASE cName:
                WHEN "lijnnr":u OR WHEN "levnr":u THEN DO:
                    iValue = INTEGER(cValue) NO-ERROR.
                    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iValue EQ ? OR TRIM(cValue, "0123456789":u) NE "":u THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet een geheel getal zijn.":u, cName), 400).
                    oKey:Add(cName, iValue).
                END.
                WHEN "swComplex":u THEN DO:
                    IF cValue NE "true":u AND cValue NE "false":u THEN
                        UNDO, THROW NEW AppError("swComplex moet true of false zijn.":u, 400).
                    oKey:Add(cName, cValue EQ "true":u).
                END.
                OTHERWISE oKey:Add(cName, cValue).
            END CASE.
        END.
        RETURN oKey.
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
