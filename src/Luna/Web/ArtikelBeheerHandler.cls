USING Progress.Lang.AppError.
USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebHandler.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING OpenEdge.Net.HTTP.IHttpResponse.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.ArtikelBeheerBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.ArtikelBeheerHandler INHERITS WebHandler:

    METHOD PRIVATE CHARACTER Route(INPUT poRequest AS IWebRequest):
        RETURN RIGHT-TRIM(poRequest:PathInfo, "/":u).
    END METHOD.

    METHOD PRIVATE CHARACTER ArticleKey(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE cQuery AS CHARACTER NO-UNDO.
        cQuery = poRequest:URI:QueryString.
        IF cQuery EQ ? THEN RETURN "":u.
        IF cQuery BEGINS "?":u THEN cQuery = SUBSTRING(cQuery, 2).
        /* Only one parameter: a decoded ampersand can be part of the SKU. */
        IF cQuery BEGINS "artnr=":u THEN RETURN SUBSTRING(cQuery, 7).
        RETURN "":u.
    END METHOD.

    METHOD PRIVATE JsonObject Body(INPUT poRequest AS IWebRequest):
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

    METHOD PRIVATE INTEGER Failure(INPUT piStatus AS INTEGER, INPUT pcMessage AS CHARACTER):
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE oError AS JsonObject NO-UNDO.
        oBody = NEW JsonObject().
        oError = NEW JsonObject().
        oError:Add("code":u, piStatus).
        oError:Add("message":u, pcMessage).
        oBody:Add("error":u, oError).
        Respond(piStatus, oBody).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleGet(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS ArtikelBeheerBE NO-UNDO.
        IF NOT AuthGuard:Check(poRequest) THEN RETURN 0.
        oService = NEW ArtikelBeheerBE().
        CASE Route(poRequest):
            WHEN "/artikelbeheer/config":u THEN Respond(200, oService:Config()).
            WHEN "/artikelbeheer":u THEN
                Respond(200, oService:ReadArtikel(ArticleKey(poRequest))).
            OTHERWISE RETURN Failure(404, "Onbekende artikelbeheerroute.":u).
        END CASE.
        RETURN 0.

        CATCH oAppError AS AppError:
            RETURN Failure(oAppError:GetMessageNum(1), oAppError:GetMessage(1)).
        END CATCH.
        CATCH oError AS Progress.Lang.Error:
            RETURN Failure(500, "Stamdata kon niet worden gelezen.":u).
        END CATCH.
    END METHOD.

    METHOD PRIVATE INTEGER SaveArtikel(INPUT poRequest AS IWebRequest, INPUT plCreate AS LOGICAL):
        DEFINE VARIABLE cUser AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cRoute AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oService AS ArtikelBeheerBE NO-UNDO.
        IF NOT AuthGuard:Check(poRequest, OUTPUT cUser) THEN RETURN 0.
        cRoute = Route(poRequest).
        IF cRoute NE "/artikelbeheer":u AND NOT (plCreate AND cRoute EQ "/artikelbeheer/kopie":u) THEN
            RETURN Failure(404, "Onbekende artikelbeheerroute.":u).
        ArtikelBeheerBE:RequireWrites().
        oService = NEW ArtikelBeheerBE().
        IF plCreate THEN
            Respond(201, oService:CreateArtikel(Body(poRequest), cRoute EQ "/artikelbeheer/kopie":u)).
        ELSE
            Respond(200, oService:UpdateArtikel(ArticleKey(poRequest), Body(poRequest))).
        RETURN 0.

        CATCH oAppError AS AppError:
            RETURN Failure(oAppError:GetMessageNum(1), oAppError:GetMessage(1)).
        END CATCH.
        CATCH oError AS Progress.Lang.Error:
            RETURN Failure(500, "Stamdata kon niet worden opgeslagen. Controleer het artikel vóór een nieuwe poging.":u).
        END CATCH.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePost(INPUT poRequest AS IWebRequest):
        RETURN SaveArtikel(poRequest, TRUE).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePut(INPUT poRequest AS IWebRequest):
        RETURN SaveArtikel(poRequest, FALSE).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleDelete(INPUT poRequest AS IWebRequest):
        RETURN HandleNotAllowedMethod(poRequest).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotAllowedMethod(INPUT poRequest AS IWebRequest):
        RETURN Failure(405, "Deze methode is niet toegestaan.":u).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotImplemented(INPUT poRequest AS IWebRequest):
        RETURN Failure(501, "Niet geïmplementeerde methode.":u).
    END METHOD.
END CLASS.
