USING Progress.Lang.AppError.
USING Progress.Json.JsonError.
USING Progress.Json.ObjectModel.JsonObject.
USING OpenEdge.Net.HTTP.HttpHeader.
USING OpenEdge.Net.HTTP.IHttpResponse.
USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING Luna.BusinessLogic.AuthGuard.
USING Luna.BusinessLogic.AanmaningBE.
USING Luna.BusinessLogic.AfkeurBE.
USING Luna.BusinessLogic.DocumentenBE.
USING Luna.BusinessLogic.DocumentenPdf.
USING Luna.BusinessLogic.OpvolglijstBE.
USING Luna.BusinessLogic.OrderbevestigingBE.
USING Luna.BusinessLogic.PakbonFactuurBE.
USING Luna.BusinessLogic.PakbonPickBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.Web.DocumentenHandler INHERITS Luna.Web.LunaWebHandler:

    METHOD PRIVATE CHARACTER QueryValue(INPUT poRequest AS IWebRequest, INPUT pcName AS CHARACTER):
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        cValue = poRequest:URI:GetQueryValue(pcName).
        RETURN IF cValue EQ ? THEN "" ELSE LC(TRIM(cValue)).
    END METHOD.

    METHOD PRIVATE INTEGER NumberValue(INPUT pcText AS CHARACTER, INPUT piDefault AS INTEGER, INPUT piMin AS INTEGER):
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.
        IF pcText EQ "" AND piDefault NE ? THEN RETURN piDefault.
        IF pcText EQ "" OR TRIM(pcText, "0123456789":u) NE "" THEN
            UNDO, THROW NEW AppError("Ongeldig nummer.":u, 400).
        iValue = INTEGER(pcText) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iValue EQ ? OR iValue LT piMin THEN
            UNDO, THROW NEW AppError("Ongeldig nummer.":u, 400).
        RETURN iValue.
    END METHOD.

    METHOD PRIVATE LOGICAL BooleanValue(INPUT pcText AS CHARACTER):
        IF pcText NE "" AND LOOKUP(pcText, "true,false":u) EQ 0 THEN
            UNDO, THROW NEW AppError("Ongeldige boolean.":u, 400).
        RETURN pcText EQ "true":u.
    END METHOD.

    METHOD PRIVATE VOID Respond(INPUT piStatus AS INTEGER, INPUT poBody AS JsonObject):
        DEFINE VARIABLE oResponse AS IHttpResponse NO-UNDO.
        DEFINE VARIABLE oWriter AS WebResponseWriter NO-UNDO.
        ASSIGN oResponse = NEW WebResponse()
            oResponse:StatusCode = piStatus
            oResponse:ContentType = "application/json":u
            oResponse:Entity = poBody.
        oResponse:SetHeader(NEW HttpHeader("Cache-Control":u, "private, no-store":u)).
        oWriter = NEW WebResponseWriter(oResponse).
        oWriter:Open().
        oWriter:Close().
    END METHOD.

    METHOD PRIVATE INTEGER RappelDagen(INPUT pcText AS CHARACTER):
        DEFINE VARIABLE iDagen AS INTEGER NO-UNDO.
        iDagen = NumberValue(pcText, 14, 0).
        IF iDagen GT 999 THEN UNDO, THROW NEW AppError("Gebruik 0 tot 999 dagen voor het rappel.":u, 400).
        RETURN iDagen.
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

    METHOD OVERRIDE PROTECTED INTEGER HandleGet(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS DocumentenBE NO-UNDO.
        DEFINE VARIABLE oPdf AS DocumentenPdf NO-UNDO.
        DEFINE VARIABLE oAanmaning AS AanmaningBE NO-UNDO.
        DEFINE VARIABLE oLijst AS OpvolglijstBE NO-UNDO.
        DEFINE VARIABLE oData AS JsonObject NO-UNDO.
        DEFINE VARIABLE oAfkeur AS AfkeurBE NO-UNDO.
        DEFINE VARIABLE cRoute AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSoort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cAction AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLimit AS INTEGER NO-UNDO.
        DEFINE VARIABLE iNummer AS INTEGER NO-UNDO.
        DEFINE VARIABLE iVersie AS INTEGER NO-UNDO.
        DEFINE VARIABLE iFase AS INTEGER NO-UNDO.
        DEFINE VARIABLE iNa AS INTEGER NO-UNDO.
        DEFINE VARIABLE iRappel AS INTEGER NO-UNDO INITIAL ?.

        cRoute = TRIM(SUBSTRING(poRequest:PathInfo, LENGTH("/documenten":u) + 1), "/":u).
        IF cRoute EQ "bellijst":u
            OR (cRoute EQ "werklijst":u AND LOWER(QueryValue(poRequest, "soort":u)) EQ "factuur":u)
            OR (NUM-ENTRIES(cRoute, "/":u) EQ 3 AND LOOKUP(ENTRY(1, cRoute, "/":u), "factuur,aanmaning":u) GT 0) THEN DO:
            IF NOT AuthGuard:RequireFacturatieReadOnly(poRequest) THEN RETURN 0.
        END.
        ELSE DO:
            IF NOT AuthGuard:CheckReadOnly(poRequest) THEN RETURN 0.
        END.
        oService = NEW DocumentenBE().
        IF cRoute EQ "config":u THEN DO:
            oData = NEW JsonObject().
            oData:Add("writesEnabled":u, OrderbevestigingBE:IsWritesEnabled()).
            oData:Add("pakbonWritesEnabled":u, PakbonPickBE:IsFinalisatieEnabled()).
            oData:Add("factuurWritesEnabled":u, PakbonFactuurBE:IsFinalisatieEnabled()).
            oData:Add("aanmaningWritesEnabled":u, AanmaningBE:IsWritesEnabled(?)).
            oData:Add("afkeurWritesEnabled":u, AfkeurBE:IsWritesEnabled(
                IF QueryValue(poRequest, "afkeurNummer":u) EQ "" THEN ?
                ELSE NumberValue(QueryValue(poRequest, "afkeurNummer":u), ?, 1))).
            Respond(200, oData).
        END.
        ELSE IF cRoute EQ "bellijst":u OR cRoute EQ "afhaallijst":u THEN DO:
            ASSIGN iLimit = NumberValue(QueryValue(poRequest, "limit":u), 50, 1)
                iFase = NumberValue(QueryValue(poRequest, "fase":u), 1, 1)
                iNa = NumberValue(QueryValue(poRequest, "naNummer":u), 0, 0)
                oLijst = NEW OpvolglijstBE().
            IF iLimit GT 100 THEN UNDO, THROW NEW AppError("Limit mag niet hoger zijn dan 100.":u, 400).
            IF cRoute EQ "bellijst":u THEN
                Respond(200, oLijst:Bel(iFase, BooleanValue(QueryValue(poRequest, "alles":u)),
                    iNa, BooleanValue(QueryValue(poRequest, "naProforma":u)), iLimit)).
            ELSE
                Respond(200, oLijst:Afhaal(iFase, BooleanValue(QueryValue(poRequest, "plaatsing":u)), iNa, iLimit)).
        END.
        ELSE IF cRoute EQ "afkeurrapport/rappel":u THEN DO:
            iLimit = NumberValue(QueryValue(poRequest, "limit":u), 50, 1).
            IF iLimit GT 100 THEN UNDO, THROW NEW AppError("Limit mag niet hoger zijn dan 100.":u, 400).
            oAfkeur = NEW AfkeurBE().
            Respond(200, oAfkeur:Rappel(RappelDagen(QueryValue(poRequest, "dagen":u)),
                NumberValue(QueryValue(poRequest, "naNummer":u), 0, 0), iLimit)).
        END.
        ELSE IF cRoute EQ "werklijst":u THEN DO:
            ASSIGN cSoort = QueryValue(poRequest, "soort":u)
                iLimit = NumberValue(QueryValue(poRequest, "limit":u), 50, 1).
            IF iLimit GT 100 THEN UNDO, THROW NEW AppError("Limit mag niet hoger zijn dan 100.":u, 400).
            Respond(200, oService:Werklijst(IF cSoort EQ "" THEN "offerte":u ELSE cSoort,
                NumberValue(QueryValue(poRequest, "naNummer":u), 0, 0),
                NumberValue(QueryValue(poRequest, "naVersie":u), 0, 0), iLimit)).
        END.
        ELSE DO:
            IF NUM-ENTRIES(cRoute, "/":u) NE 3 THEN
                UNDO, THROW NEW AppError("Documentroute niet gevonden.":u, 404).
            ASSIGN cSoort = ENTRY(1, cRoute, "/":u)
                cAction = ENTRY(3, cRoute, "/":u).
            IF cSoort EQ "aanmaning":u AND cAction EQ "registratie":u THEN DO:
                oAanmaning = NEW AanmaningBE().
                Respond(200, oAanmaning:Voorbereiden(NumberValue(ENTRY(2, cRoute, "/":u), ?, 1),
                    NumberValue(QueryValue(poRequest, "facnr":u), ?, 1),
                    NumberValue(QueryValue(poRequest, "niveau":u), ?, 1))).
                RETURN 0.
            END.
            IF LOOKUP(cAction, "preview,pdf,herdruk":u) EQ 0 THEN
                UNDO, THROW NEW AppError("Documentroute niet gevonden.":u, 404).
            IF QueryValue(poRequest, "rappelDagen":u) NE "" THEN DO:
                IF cSoort NE "afkeurrapport":u THEN UNDO, THROW NEW AppError("Rappel is alleen voor afkeurrapporten.":u, 400).
                iRappel = RappelDagen(QueryValue(poRequest, "rappelDagen":u)).
            END.
            ASSIGN iNummer = NumberValue(ENTRY(2, cRoute, "/":u), ?, 1)
                iVersie = NumberValue(QueryValue(poRequest, "versie":u), IF cSoort EQ "offerte":u THEN ? ELSE 0, 0)
                oData = oService:Preview(cSoort, iNummer, iVersie, QueryValue(poRequest, "merk":u),
                    QueryValue(poRequest, "taal":u), QueryValue(poRequest, "prijs":u), QueryValue(poRequest, "prijsBasis":u), iRappel).
            IF cAction NE "preview":u THEN DO:
                oPdf = NEW DocumentenPdf().
                oData = oPdf:Render(oData).
            END.
            Respond(200, oData).
        END.
        RETURN 0.

        CATCH oError AS AppError:
            IF oError:GetMessageNum(1) GE 400 AND oError:GetMessageNum(1) LT 500 THEN
                Failure(oError:GetMessageNum(1), oError:GetMessage(1)).
            ELSE Failure(500, "Document kon niet worden gelezen.":u).
            RETURN 0.
        END CATCH.
        CATCH oUnexpected AS Progress.Lang.Error:
            Failure(500, "Document kon niet worden gelezen.":u).
            RETURN 0.
        END CATCH.
    END METHOD.

    METHOD PRIVATE VOID LogFinalisatieFout(INPUT pcSoort AS CHARACTER, INPUT piNummer AS INTEGER,
        INPUT poError AS Progress.Lang.Error):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        LOG-MANAGER:WRITE-MESSAGE(SUBSTITUTE("Finalisatie &1 &2: onverwachte fout":u, pcSoort, piNummer), "DocumentenHandler":u).
        DO i = 1 TO poError:NumMessages:
            LOG-MANAGER:WRITE-MESSAGE(SUBSTITUTE("(&1) &2":u, poError:GetMessageNum(i), poError:GetMessage(i)),
                "DocumentenHandler":u).
        END.
        LOG-MANAGER:WRITE-MESSAGE(IF poError:CallStack EQ ? OR poError:CallStack EQ "" THEN "Geen ABL-callstack beschikbaar.":u
            ELSE poError:CallStack, "DocumentenHandler":u).
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePost(INPUT poRequest AS IWebRequest):
        DEFINE VARIABLE oService AS OrderbevestigingBE NO-UNDO.
        DEFINE VARIABLE oPakbon AS PakbonPickBE NO-UNDO.
        DEFINE VARIABLE oFactuur AS PakbonFactuurBE NO-UNDO.
        DEFINE VARIABLE oAfkeur AS AfkeurBE NO-UNDO.
        DEFINE VARIABLE oApproval AS HttpHeader NO-UNDO.
        DEFINE VARIABLE oAanmaning AS AanmaningBE NO-UNDO.
        DEFINE VARIABLE oEntity AS Progress.Lang.Object NO-UNDO.
        DEFINE VARIABLE oBody AS JsonObject NO-UNDO.
        DEFINE VARIABLE cRoute AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSoort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNummer AS INTEGER NO-UNDO.
        DEFINE VARIABLE lStackTrace AS LOGICAL NO-UNDO.

        lStackTrace = SESSION:ERROR-STACK-TRACE.
        SESSION:ERROR-STACK-TRACE = TRUE.
        cRoute = TRIM(SUBSTRING(poRequest:PathInfo, LENGTH("/documenten":u) + 1), "/":u).
        cSoort = ENTRY(1, cRoute, "/":u).
        IF cSoort EQ "aanmaning":u THEN DO:
            IF NOT AuthGuard:RequireFacturatieReadOnly(poRequest, OUTPUT cKode) THEN RETURN 0.
            IF NUM-ENTRIES(cRoute, "/":u) NE 3 OR ENTRY(3, cRoute, "/":u) NE "registreren":u THEN
                UNDO, THROW NEW AppError("Documentroute niet gevonden.":u, 404).
            iNummer = NumberValue(ENTRY(2, cRoute, "/":u), ?, 1).
            IF NOT AanmaningBE:IsWritesEnabled(iNummer) THEN
                UNDO, THROW NEW AppError("Aanmaning registreren is uitgeschakeld.":u, 403).
            oEntity = poRequest:Entity.
            IF NOT VALID-OBJECT(oEntity) OR NOT TYPE-OF(oEntity, JsonObject) THEN
                UNDO, THROW NEW AppError("JSON-object vereist.":u, 400).
            oBody = CAST(oEntity, JsonObject).
            IF oBody:GetLogical("dispatchBevestigd":u) NE TRUE THEN
                UNDO, THROW NEW AppError("Bevestig eerst dat de aanmaning al verzonden is.":u, 400).
            oAanmaning = NEW AanmaningBE().
            Respond(200, oAanmaning:Registreren(iNummer, oBody:GetInteger("facnr":u), oBody:GetInteger("niveau":u),
                oBody:GetCharacter("selectie":u))).
            RETURN 0.
        END.
        IF cSoort EQ "afkeurrapport":u THEN DO:
            IF NOT AuthGuard:CheckReadOnly(poRequest, OUTPUT cKode) THEN RETURN 0.
            IF NUM-ENTRIES(cRoute, "/":u) NE 3 OR ENTRY(3, cRoute, "/":u) NE "boeken":u THEN
                UNDO, THROW NEW AppError("Documentroute niet gevonden.":u, 404).
            iNummer = NumberValue(ENTRY(2, cRoute, "/":u), ?, 1).
            oAfkeur = NEW AfkeurBE().
            Respond(200, oAfkeur:Boek(iNummer, cKode)).
            RETURN 0.
        END.
        IF cSoort EQ "factuur":u THEN DO:
            IF NOT AuthGuard:RequireFacturatieReadOnly(poRequest, OUTPUT cKode) THEN RETURN 0.
        END.
        ELSE IF cSoort EQ "verzendnota":u THEN DO:
            IF NOT AuthGuard:CheckReadOnly(poRequest, OUTPUT cKode) THEN RETURN 0.
        END.
        ELSE DO:
            IF NOT AuthGuard:Check(poRequest) THEN RETURN 0.
            OrderbevestigingBE:RequireWrites().
        END.
        IF NUM-ENTRIES(cRoute, "/":u) NE 3 THEN
            UNDO, THROW NEW AppError("Documentroute niet gevonden.":u, 404).
        IF LOOKUP(cSoort, "orderbevestiging,verzendnota,factuur":u) EQ 0 OR ENTRY(3, cRoute, "/":u) NE "definitief":u THEN
            UNDO, THROW NEW AppError("Documentroute niet gevonden.":u, 404).
        iNummer = NumberValue(ENTRY(2, cRoute, "/":u), ?, 1).
        CASE cSoort:
            WHEN "verzendnota":u THEN DO:
                oPakbon = NEW PakbonPickBE().
                Respond(200, oPakbon:Finaliseer(iNummer, cKode)).
            END.
            WHEN "factuur":u THEN DO:
                oFactuur = NEW PakbonFactuurBE().
                Respond(200, oFactuur:Finaliseer(iNummer, cKode)).
            END.
            WHEN "orderbevestiging":u THEN DO:
                oService = NEW OrderbevestigingBE().
                IF poRequest:HasHeader("X-Luna-Pilot-Approval":u) THEN
                    oApproval = CAST(poRequest:GetHeader("X-Luna-Pilot-Approval":u), HttpHeader).
                Respond(200, oService:Finaliseer(iNummer, IF VALID-OBJECT(oApproval) THEN oApproval:Value ELSE "")).
            END.
        END CASE.
        RETURN 0.

        CATCH oError AS AppError:
            IF oError:GetMessageNum(1) GE 400 AND oError:GetMessageNum(1) LT 500 THEN
                Failure(oError:GetMessageNum(1), oError:GetMessage(1)).
            ELSE DO:
                LogFinalisatieFout(cSoort, iNummer, oError).
                Failure(500, IF cSoort EQ "afkeurrapport":u THEN "Het afkeurrapport kon niet worden geboekt.":u
                    ELSE "Het document kon niet definitief worden gemaakt.":u).
            END.
            RETURN 0.
        END CATCH.
        CATCH oJson AS JsonError:
            Failure(400, "Ongeldige JSON-aanvraag.":u).
            RETURN 0.
        END CATCH.
        CATCH oUnexpected AS Progress.Lang.Error:
            LogFinalisatieFout(cSoort, iNummer, oUnexpected).
            Failure(500, IF cSoort EQ "aanmaning":u THEN "De aanmaning kon niet worden geregistreerd.":u
                ELSE IF cSoort EQ "afkeurrapport":u THEN "Het afkeurrapport kon niet worden geboekt.":u
                ELSE "Het document kon niet definitief worden gemaakt.":u).
            RETURN 0.
        END CATCH.
        FINALLY:
            SESSION:ERROR-STACK-TRACE = lStackTrace.
        END FINALLY.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandlePut(INPUT poRequest AS IWebRequest):
        IF NOT AuthGuard:Check(poRequest) THEN RETURN 0.
        IF NOT OrderbevestigingBE:IsWritesEnabled() THEN
            Failure(403, "Definitief maken is uitgeschakeld.":u).
        ELSE Failure(405, "PUT is niet toegestaan.":u).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotAllowedMethod(INPUT poRequest AS IWebRequest):
        Failure(405, "Deze methode is niet toegestaan.":u).
        RETURN 0.
    END METHOD.

    METHOD OVERRIDE PROTECTED INTEGER HandleNotImplemented(INPUT poRequest AS IWebRequest):
        RETURN HandleNotAllowedMethod(poRequest).
    END METHOD.

END CLASS.
