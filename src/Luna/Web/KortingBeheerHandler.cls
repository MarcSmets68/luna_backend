USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.KortingBeheerBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.KortingBeheerHandler INHERITS Luna.Web.LunaWebHandler:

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
        DEFINE VARIABLE cPath AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cQuery AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKey AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cBasisPath AS CHARACTER NO-UNDO INITIAL "/korting/basis/":u.
        DEFINE VARIABLE cActiePath AS CHARACTER NO-UNDO INITIAL "/actie/":u.
        DEFINE VARIABLE iSlash AS INTEGER NO-UNDO.
        DEFINE VARIABLE cActive AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oService AS KortingBeheerBE NO-UNDO.
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE iStatus AS INTEGER NO-UNDO.

        IF NOT AuthGuard:Check(poRequest, pcMethod NE "GET":u, OUTPUT cUser, OUTPUT iNiveau, OUTPUT lAdmin) THEN
            RETURN 0.

        ASSIGN cPath = poRequest:PathInfo
               cQuery = poRequest:URI:QueryString
               oService = NEW KortingBeheerBE()
               iStatus = 200.
        IF cQuery EQ ? THEN cQuery = "":u.
        IF cQuery BEGINS "?":u THEN cQuery = SUBSTRING(cQuery, 2).

        CASE cPath:
            WHEN "/korting":u OR WHEN "/korting/":u THEN DO:
                IF pcMethod EQ "GET":u THEN
                    oBody = oService:ListKortingen(
                        ListQueryValue(cQuery, "klnr":u), ListQueryValue(cQuery, "artnr":u),
                        ListQueryValue(cQuery, "q":u), ListQueryValue(cQuery, "swGroep":u),
                        QueryInteger(cQuery, "limit":u), QueryInteger(cQuery, "offset":u), iNiveau, lAdmin).
            END.
            WHEN "/korting/kopieer":u THEN DO:
                IF pcMethod EQ "POST":u THEN
                    oBody = oService:CopyKortingen(GetJsonBody(poRequest), iNiveau, lAdmin, cUser).
            END.
            OTHERWISE DO:
                IF cPath EQ "/korting/basis":u OR cPath BEGINS cBasisPath THEN DO:
                    IF cPath EQ (cBasisPath + "toepassen":u) AND pcMethod EQ "POST":u THEN DO:
                        cKey = DetailQueryValue(cQuery, "kode":u).
                        IF cKey NE "":u THEN
                            oBody = oService:ApplyBasisToKlant(cKey, GetJsonBody(poRequest), iNiveau, lAdmin, cUser).
                    END.
                    ELSE IF LENGTH(cPath) LE LENGTH(cBasisPath) THEN
                        oBody = BasisResponse(oService, poRequest, pcMethod, DetailQueryValue(cQuery, "kode":u),
                            iNiveau, lAdmin, cUser, OUTPUT iStatus).
                    ELSE DO:
                        ASSIGN cKey = SUBSTRING(cPath, LENGTH(cBasisPath) + 1)
                               iSlash = INDEX(cKey, "/":u).
                        IF iSlash EQ 0 THEN
                            oBody = BasisResponse(oService, poRequest, pcMethod, cKey, iNiveau, lAdmin, cUser, OUTPUT iStatus).
                        ELSE IF pcMethod EQ "POST":u AND iSlash GT 1 AND SUBSTRING(cKey, iSlash) EQ "/toepassen":u THEN
                            oBody = oService:ApplyBasisToKlant(SUBSTRING(cKey, 1, iSlash - 1),
                                GetJsonBody(poRequest), iNiveau, lAdmin, cUser).
                    END.
                END.
                ELSE IF cPath EQ "/actie":u OR cPath BEGINS cActiePath THEN DO:
                    IF LENGTH(cPath) GT LENGTH(cActiePath) THEN cKey = SUBSTRING(cPath, LENGTH(cActiePath) + 1).
                    ELSE cKey = DetailQueryValue(cQuery, "artnr":u).
                    IF LENGTH(cPath) LE LENGTH(cActiePath) OR INDEX(cKey, "/":u) EQ 0 THEN DO:
                        CASE pcMethod:
                            WHEN "GET":u THEN DO:
                                IF cKey NE "":u THEN oBody = oService:GetActie(cKey).
                                ELSE DO:
                                    cActive = ListQueryValue(cQuery, "alleenActief":u).
                                    IF cActive NE "":u AND LOOKUP(cActive, "true,false":u) EQ 0 THEN
                                        UNDO, THROW NEW AppError("alleenActief moet true of false zijn.":u, 400).
                                    oBody = oService:ListActies(ListQueryValue(cQuery, "q":u), cActive EQ "true":u, iNiveau, lAdmin).
                                END.
                            END.
                            WHEN "POST":u THEN DO:
                                IF cKey EQ "":u THEN DO:
                                    oBody = oService:CreateActie(GetJsonBody(poRequest), iNiveau, lAdmin, cUser).
                                    iStatus = 201.
                                END.
                            END.
                            WHEN "PUT":u THEN DO:
                                IF cKey NE "":u THEN oBody = oService:UpdateActie(cKey, GetJsonBody(poRequest), iNiveau, lAdmin, cUser).
                            END.
                            WHEN "DELETE":u THEN DO:
                                IF cKey NE "":u THEN DO:
                                    oService:DeleteActie(cKey, iNiveau, lAdmin, cUser).
                                    oBody = DeletedResponse().
                                END.
                            END.
                        END CASE.
                    END.
                END.
            END.
        END CASE.
        IF NOT VALID-OBJECT(oBody) THEN
            UNDO, THROW NEW AppError("Ongeldige korting- of actieroute.":u, 404).
        Respond(iStatus, oBody).
        RETURN 0.

        CATCH oError AS Progress.Lang.Error:
            iStatus = oError:GetMessageNum(1).
            IF NOT TYPE-OF(oError, AppError) OR LOOKUP(STRING(iStatus), "400,403,404,409":u) EQ 0 THEN DO:
                LOG-MANAGER:WRITE-MESSAGE(oError:GetMessage(1), "KortingBeheer":u).
                iStatus = 500.
            END.
            RespondError(iStatus, (IF iStatus EQ 500 THEN "De korting- of actiehandeling is mislukt.":u ELSE oError:GetMessage(1))).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD PRIVATE JsonObject BasisResponse(INPUT poService AS KortingBeheerBE, INPUT poRequest AS IWebRequest,
        INPUT pcMethod AS CHARACTER, INPUT pcKode AS CHARACTER, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL,
        INPUT pcUser AS CHARACTER, OUTPUT piStatus AS INTEGER):
        piStatus = 200.
        CASE pcMethod:
            WHEN "GET":u THEN DO:
                IF pcKode NE "":u THEN RETURN poService:GetBasis(pcKode).
                RETURN poService:ListBasis(piNiveau, plAdmin).
            END.
            WHEN "POST":u THEN DO:
                IF pcKode EQ "":u THEN DO:
                    piStatus = 201.
                    RETURN poService:CreateBasis(GetJsonBody(poRequest), piNiveau, plAdmin, pcUser).
                END.
            END.
            WHEN "PUT":u THEN DO:
                IF pcKode NE "":u THEN RETURN poService:UpdateBasis(pcKode, GetJsonBody(poRequest), piNiveau, plAdmin, pcUser).
            END.
            WHEN "DELETE":u THEN DO:
                IF pcKode NE "":u THEN DO:
                    poService:DeleteBasis(pcKode, piNiveau, plAdmin, pcUser).
                    RETURN DeletedResponse().
                END.
            END.
        END CASE.
        RETURN ?.
    END METHOD.

    METHOD PRIVATE CHARACTER DetailQueryValue(INPUT pcQuery AS CHARACTER, INPUT pcName AS CHARACTER):
        IF pcQuery BEGINS (pcName + "=":u) THEN RETURN SUBSTRING(pcQuery, LENGTH(pcName) + 2).
        RETURN "":u.
    END METHOD.

    METHOD PRIVATE CHARACTER ListQueryValue(INPUT pcQuery AS CHARACTER, INPUT pcName AS CHARACTER):
        DEFINE VARIABLE cKeys AS CHARACTER NO-UNDO INITIAL "klnr,artnr,q,swGroep,limit,offset,alleenActief":u.
        DEFINE VARIABLE cQuery AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iStart AS INTEGER NO-UNDO.
        DEFINE VARIABLE iEnd AS INTEGER NO-UNDO.
        DEFINE VARIABLE iNext AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        /* PASOE heeft de query al gedecodeerd; alleen bekende parameternamen begrenzen waarden. */
        cQuery = "&":u + pcQuery.
        iStart = INDEX(cQuery, "&":u + pcName + "=":u).
        IF iStart EQ 0 THEN RETURN "":u.
        ASSIGN iStart = iStart + LENGTH(pcName) + 2
               iEnd = LENGTH(cQuery) + 1.
        DO i = 1 TO NUM-ENTRIES(cKeys):
            iNext = INDEX(cQuery, "&":u + ENTRY(i, cKeys) + "=":u, iStart).
            IF iNext GT 0 AND iNext LT iEnd THEN iEnd = iNext.
        END.
        RETURN SUBSTRING(cQuery, iStart, iEnd - iStart).
    END METHOD.

    METHOD PRIVATE INTEGER QueryInteger(INPUT pcQuery AS CHARACTER, INPUT pcName AS CHARACTER):
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.

        cValue = ListQueryValue(pcQuery, pcName).
        IF cValue EQ "":u THEN RETURN ?.
        iValue = INTEGER(cValue) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iValue EQ ? OR TRIM(cValue, "0123456789":u) NE "":u THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet een niet-negatief geheel getal zijn.":u, pcName), 400).
        RETURN iValue.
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

    METHOD PRIVATE JsonObject DeletedResponse():
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.

        oBody = NEW JsonObject().
        oBody:Add("deleted":u, TRUE).
        RETURN oBody.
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
