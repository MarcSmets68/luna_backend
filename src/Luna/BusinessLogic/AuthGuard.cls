/*------------------------------------------------------------------------
    File        : AuthGuard.cls
    Purpose     : Reusable token guard for WebHandlers. Reads the session
                  token from the X-Auth-Token header, validates it through
                  AuthBE:ValidateToken and - depending on the AUTH_ENFORCE
                  feature flag - either rejects the request with a 401 or
                  only logs a warning and lets it through.
    Syntax      : Call at the top of every HandleGet/HandlePost/HandlePut/
                  HandleDelete override (WebHandler:HandleRequest() takes no
                  request parameter, so it cannot be overridden for this):
                      IF NOT AuthGuard:Check(poRequest) THEN
                          RETURN 0.
    Description : AUTH_ENFORCE is an OS environment variable, read fresh on
                  every call (same idiom as AUTH_EVERYONE_ADMIN in AuthBE).
                  Anything other than exactly "true" (case-insensitive) is
                  FALSE = warn-only mode, so the frontend can start sending
                  the token before enforcement is switched on.
                  The standard Authorization header is intercepted by
                  PASOE/Tomcat, hence the custom X-Auth-Token header (see
                  Luna.Web.LogoutHandler).
                  The overloads with OUTPUT pcKode (and CheckReadOnly)
                  require a valid token regardless of AUTH_ENFORCE and
                  return the session's kode. Authorization per niveau is
                  not part of this guard.
                  CORS preflight (OPTIONS) requests carry no token and are
                  always let through.
    Author(s)   : Devin
    Created     : 2026-10-15
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING OpenEdge.Web.IWebRequest.
USING OpenEdge.Web.WebResponse.
USING OpenEdge.Web.WebResponseWriter.
USING OpenEdge.Net.HTTP.StatusCodeEnum.
USING OpenEdge.Net.HTTP.HttpHeader.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.AuthBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.AuthGuard:

    /* Reads the AUTH_ENFORCE OS-environment variable (default FALSE). */
    METHOD PUBLIC STATIC LOGICAL IsEnforced():

        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.

        cFlag = OS-GETENV("AUTH_ENFORCE":u).

        IF cFlag EQ ? THEN
            RETURN FALSE.

        RETURN UPPER(TRIM(cFlag)) EQ "TRUE":u.

    END METHOD.

    /* Extracts the session token from the X-Auth-Token header.
       Returns "":u if the header is absent/blank. */
    METHOD PRIVATE STATIC CHARACTER GetAuthToken( INPUT poRequest AS IWebRequest ):

        DEFINE VARIABLE oHeader AS HttpHeader NO-UNDO.
        DEFINE VARIABLE cValue  AS CHARACTER  NO-UNDO.

        IF NOT poRequest:HasHeader("X-Auth-Token":u) THEN
            RETURN "":u.

        oHeader = CAST(poRequest:GetHeader("X-Auth-Token":u), HttpHeader).
        cValue  = oHeader:Value.

        IF cValue EQ ? THEN
            RETURN "":u.

        RETURN TRIM(cValue).

    END METHOD.

    /* Writes a JSON error response in the standard format
       {"error": {"message": ..., "code": <status>}} - same as the handlers. */
    METHOD PRIVATE STATIC VOID WriteError( INPUT piStatusCode AS INTEGER, INPUT pcMessage AS CHARACTER ):

        DEFINE VARIABLE oError    AS JsonObject        NO-UNDO.
        DEFINE VARIABLE oBody     AS JsonObject        NO-UNDO.
        DEFINE VARIABLE oResponse AS WebResponse       NO-UNDO.
        DEFINE VARIABLE oWriter   AS WebResponseWriter NO-UNDO.

        oError = NEW JsonObject().
        oError:Add("message":u, pcMessage).
        oError:Add("code":u, piStatusCode).

        oBody = NEW JsonObject().
        oBody:Add("error":u, oError).

        ASSIGN
            oResponse             = NEW WebResponse()
            oResponse:StatusCode  = piStatusCode
            oResponse:Entity      = oBody
            oResponse:ContentType = "application/json":u
            .

        oWriter = NEW WebResponseWriter(oResponse).
        oWriter:Open().
        oWriter:Close().

    END METHOD.

    METHOD PRIVATE STATIC VOID WriteUnauthorized( INPUT pcMessage AS CHARACTER ):
        WriteError(INTEGER(StatusCodeEnum:Unauthorized), pcMessage).
    END METHOD.

    METHOD PRIVATE STATIC VOID WriteForbidden( INPUT pcMessage AS CHARACTER ):
        WriteError(INTEGER(StatusCodeEnum:Forbidden), pcMessage).
    END METHOD.

    /* Validates the request's X-Auth-Token.
       Returns TRUE  = the handler may continue (valid token, OPTIONS
                       preflight, or AUTH_ENFORCE is not "true").
               FALSE = a 401 response has already been written; the caller
                       must stop and RETURN 0.
       Never logs the token value itself. */
    METHOD PUBLIC STATIC LOGICAL Check( INPUT poRequest AS IWebRequest ):
        DEFINE VARIABLE cKode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        RETURN CheckToken(poRequest, FALSE, TRUE, OUTPUT cKode, OUTPUT iNiveau).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL Check( INPUT poRequest AS IWebRequest, OUTPUT pcKode AS CHARACTER ):
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        RETURN CheckToken(poRequest, TRUE, TRUE, OUTPUT pcKode, OUTPUT iNiveau).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL Check( INPUT poRequest AS IWebRequest,
        OUTPUT pcKode AS CHARACTER, OUTPUT piNiveau AS INTEGER ):
        RETURN CheckToken(poRequest, TRUE, TRUE, OUTPUT pcKode, OUTPUT piNiveau).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL Check( INPUT poRequest AS IWebRequest, INPUT plRequireToken AS LOGICAL,
        OUTPUT pcKode AS CHARACTER, OUTPUT piNiveau AS INTEGER, OUTPUT plAdmin AS LOGICAL ):
        DEFINE VARIABLE lSwControle AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSwProductie AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSwPlanning AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lAuth AS LOGICAL NO-UNDO.
        RETURN CheckTokenWithRights(poRequest, plRequireToken, plRequireToken,
            OUTPUT pcKode, OUTPUT piNiveau, OUTPUT plAdmin,
            OUTPUT lSwControle, OUTPUT lSwProductie, OUTPUT lSwPlanning, OUTPUT lAuth).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL Check( INPUT poRequest AS IWebRequest, INPUT plRequireToken AS LOGICAL,
        OUTPUT pcKode AS CHARACTER, OUTPUT piNiveau AS INTEGER, OUTPUT plAdmin AS LOGICAL,
        OUTPUT plSwProductie AS LOGICAL, OUTPUT plAuthenticated AS LOGICAL ):
        DEFINE VARIABLE lSwControle AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSwPlanning AS LOGICAL NO-UNDO.
        RETURN CheckTokenWithRights(poRequest, plRequireToken, plRequireToken,
            OUTPUT pcKode, OUTPUT piNiveau, OUTPUT plAdmin,
            OUTPUT lSwControle, OUTPUT plSwProductie, OUTPUT lSwPlanning, OUTPUT plAuthenticated).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL CheckReadOnly( INPUT poRequest AS IWebRequest ):
        DEFINE VARIABLE cKode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        RETURN CheckToken(poRequest, TRUE, FALSE, OUTPUT cKode, OUTPUT iNiveau).
    END METHOD.

    /* Read-only guard that requires a valid token, resolves the actor, and
       never prunes expired sessions (strictly NO-LOCK / read-only). */
    METHOD PUBLIC STATIC LOGICAL CheckReadOnly( INPUT poRequest AS IWebRequest, OUTPUT pcKode AS CHARACTER ):
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        RETURN CheckToken(poRequest, TRUE, FALSE, OUTPUT pcKode, OUTPUT iNiveau).
    END METHOD.

    /* Strict token guard that also resolves V12 syspara.admin membership. */
    METHOD PUBLIC STATIC LOGICAL CheckAdmin( INPUT poRequest AS IWebRequest,
        OUTPUT pcKode AS CHARACTER, OUTPUT plAdmin AS LOGICAL ):
        DEFINE VARIABLE iNiveau       AS INTEGER NO-UNDO.
        DEFINE VARIABLE lSwControle   AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSwProductie  AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSwPlanning   AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lAuth         AS LOGICAL NO-UNDO.
        RETURN CheckTokenWithRights(poRequest, TRUE, TRUE,
            OUTPUT pcKode, OUTPUT iNiveau, OUTPUT plAdmin,
            OUTPUT lSwControle, OUTPUT lSwProductie, OUTPUT lSwPlanning, OUTPUT lAuth).
    END METHOD.

    /* Warn-only when AUTH_ENFORCE=false and no token is sent; whenever a
       valid token IS sent, resolves kode + syspara.admin so BEs can enforce
       V12 admin-only field rules without breaking unauthenticated smoke runs. */
    METHOD PUBLIC STATIC LOGICAL CheckOptionalAdmin( INPUT poRequest AS IWebRequest,
        OUTPUT pcKode AS CHARACTER, OUTPUT plAdmin AS LOGICAL, OUTPUT plAuthenticated AS LOGICAL ):
        DEFINE VARIABLE iNiveau       AS INTEGER NO-UNDO.
        DEFINE VARIABLE lSwControle   AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSwProductie  AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSwPlanning   AS LOGICAL NO-UNDO.
        RETURN CheckTokenWithRights(poRequest, FALSE, TRUE,
            OUTPUT pcKode, OUTPUT iNiveau, OUTPUT plAdmin,
            OUTPUT lSwControle, OUTPUT lSwProductie, OUTPUT lSwPlanning, OUTPUT plAuthenticated).
    END METHOD.

    /* V12 Menu.w:4928-4934: Facturatie is enkel toegankelijk voor niveau 1 of 2. */
    METHOD PUBLIC STATIC LOGICAL RequireFacturatie( INPUT poRequest AS IWebRequest ):
        DEFINE VARIABLE cKode   AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER   NO-UNDO.
        DEFINE VARIABLE lAdmin  AS LOGICAL   NO-UNDO.
        DEFINE VARIABLE lAuth   AS LOGICAL   NO-UNDO.
        RETURN RequireFacturatie(poRequest, FALSE, TRUE,
            OUTPUT cKode, OUTPUT iNiveau, OUTPUT lAdmin, OUTPUT lAuth).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL RequireFacturatie( INPUT poRequest AS IWebRequest, OUTPUT pcKode AS CHARACTER ):
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        DEFINE VARIABLE lAdmin  AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lAuth   AS LOGICAL NO-UNDO.
        RETURN RequireFacturatie(poRequest, TRUE, TRUE,
            OUTPUT pcKode, OUTPUT iNiveau, OUTPUT lAdmin, OUTPUT lAuth).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL RequireFacturatieReadOnly( INPUT poRequest AS IWebRequest ):
        DEFINE VARIABLE cKode   AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iNiveau AS INTEGER   NO-UNDO.
        DEFINE VARIABLE lAdmin  AS LOGICAL   NO-UNDO.
        DEFINE VARIABLE lAuth   AS LOGICAL   NO-UNDO.
        RETURN RequireFacturatie(poRequest, TRUE, FALSE,
            OUTPUT cKode, OUTPUT iNiveau, OUTPUT lAdmin, OUTPUT lAuth).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL RequireFacturatieReadOnly( INPUT poRequest AS IWebRequest, OUTPUT pcKode AS CHARACTER ):
        DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
        DEFINE VARIABLE lAdmin  AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lAuth   AS LOGICAL NO-UNDO.
        RETURN RequireFacturatie(poRequest, TRUE, FALSE,
            OUTPUT pcKode, OUTPUT iNiveau, OUTPUT lAdmin, OUTPUT lAuth).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL RequireFacturatie( INPUT poRequest AS IWebRequest,
        INPUT plRequireToken AS LOGICAL, INPUT plPruneExpired AS LOGICAL,
        OUTPUT pcKode AS CHARACTER, OUTPUT piNiveau AS INTEGER,
        OUTPUT plAdmin AS LOGICAL, OUTPUT plAuthenticated AS LOGICAL ):
        DEFINE VARIABLE lSwControle   AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSwProductie  AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSwPlanning   AS LOGICAL NO-UNDO.

        IF NOT CheckTokenWithRights(poRequest, plRequireToken, plPruneExpired,
            OUTPUT pcKode, OUTPUT piNiveau, OUTPUT plAdmin,
            OUTPUT lSwControle, OUTPUT lSwProductie, OUTPUT lSwPlanning, OUTPUT plAuthenticated) THEN
            RETURN FALSE.

        IF plAuthenticated AND NOT AuthBE:IsFacturatieNiveau(piNiveau) THEN
        DO:
            LOG-MANAGER:WRITE-MESSAGE(
                SUBSTITUTE("AuthGuard: &1 &2 geweigerd (Facturatie vereist niveau <= 2, gebruiker &3 heeft niveau &4)":u,
                           poRequest:Method, poRequest:PathInfo, pcKode, piNiveau), "AuthGuard":u).
            WriteForbidden("Geen toegang tot Facturatie (niveau <= 2 vereist).":u).
            RETURN FALSE.
        END.

        RETURN TRUE.

    END METHOD.

    METHOD PRIVATE STATIC LOGICAL CheckTokenWithRights( INPUT poRequest AS IWebRequest,
        INPUT plRequireToken AS LOGICAL, INPUT plPruneExpired AS LOGICAL,
        OUTPUT pcKode AS CHARACTER, OUTPUT piNiveau AS INTEGER,
        OUTPUT plAdmin AS LOGICAL, OUTPUT plSwControle AS LOGICAL,
        OUTPUT plSwProductie AS LOGICAL, OUTPUT plSwPlanning AS LOGICAL,
        OUTPUT plAuthenticated AS LOGICAL ):
        DEFINE VARIABLE cToken  AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lValid  AS LOGICAL   NO-UNDO INITIAL FALSE.
        DEFINE VARIABLE cReason AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oAuthBE AS AuthBE    NO-UNDO.

        ASSIGN
            pcKode          = "":u
            piNiveau        = 0
            plAdmin         = FALSE
            plSwControle    = FALSE
            plSwProductie   = FALSE
            plSwPlanning    = FALSE
            plAuthenticated = FALSE
            .

        IF NOT plRequireToken AND poRequest:Method EQ "OPTIONS":u THEN
            RETURN TRUE.

        cToken = GetAuthToken(poRequest).

        IF cToken EQ "":u THEN
            cReason = "ontbrekende token":u.
        ELSE
        DO ON ERROR UNDO, LEAVE:
            oAuthBE = NEW AuthBE().
            lValid  = oAuthBE:ValidateTokenWithRights(cToken, plPruneExpired,
                OUTPUT pcKode, OUTPUT piNiveau, OUTPUT plAdmin,
                OUTPUT plSwControle, OUTPUT plSwProductie, OUTPUT plSwPlanning).
            CATCH oError AS Progress.Lang.Error:
                lValid = FALSE.
            END CATCH.
        END.

        IF lValid THEN
        DO:
            plAuthenticated = TRUE.
            RETURN TRUE.
        END.

        IF cReason EQ "":u THEN
            cReason = "ongeldige of verlopen token":u.

        IF plRequireToken OR IsEnforced() THEN
        DO:
            LOG-MANAGER:WRITE-MESSAGE(
                SUBSTITUTE("AuthGuard: &1 &2 geweigerd (&3)":u,
                           poRequest:Method, poRequest:PathInfo, cReason), "AuthGuard":u).
            WriteUnauthorized("Ongeldige of verlopen sessie":u).
            RETURN FALSE.
        END.

        LOG-MANAGER:WRITE-MESSAGE(
            SUBSTITUTE("AuthGuard WARNING (AUTH_ENFORCE=false, verzoek toegelaten): &1 &2 - &3":u,
                       poRequest:Method, poRequest:PathInfo, cReason), "AuthGuard":u).

        RETURN TRUE.

    END METHOD.

    METHOD PRIVATE STATIC LOGICAL CheckToken( INPUT poRequest AS IWebRequest,
        INPUT plRequireToken AS LOGICAL, INPUT plPruneExpired AS LOGICAL,
        OUTPUT pcKode AS CHARACTER, OUTPUT piNiveau AS INTEGER ):
        DEFINE VARIABLE cToken  AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lValid  AS LOGICAL   NO-UNDO INITIAL FALSE.
        DEFINE VARIABLE cReason AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oAuthBE AS AuthBE    NO-UNDO.

        IF NOT plRequireToken AND poRequest:Method EQ "OPTIONS":u THEN
            RETURN TRUE.

        cToken = GetAuthToken(poRequest).

        IF cToken EQ "":u THEN
            cReason = "ontbrekende token":u.
        ELSE
        DO ON ERROR UNDO, LEAVE:
            oAuthBE = NEW AuthBE().
            lValid  = oAuthBE:ValidateToken(cToken, plPruneExpired, OUTPUT pcKode, OUTPUT piNiveau).
            CATCH oError AS Progress.Lang.Error:
                lValid = FALSE.
            END CATCH.
        END.

        IF lValid THEN
            RETURN TRUE.

        IF cReason EQ "":u THEN
            cReason = "ongeldige of verlopen token":u.

        IF plRequireToken OR IsEnforced() THEN
        DO:
            LOG-MANAGER:WRITE-MESSAGE(
                SUBSTITUTE("AuthGuard: &1 &2 geweigerd (&3)":u,
                           poRequest:Method, poRequest:PathInfo, cReason), "AuthGuard":u).
            WriteUnauthorized("Ongeldige of verlopen sessie":u).
            RETURN FALSE.
        END.

        LOG-MANAGER:WRITE-MESSAGE(
            SUBSTITUTE("AuthGuard WARNING (AUTH_ENFORCE=false, verzoek toegelaten): &1 &2 - &3":u,
                       poRequest:Method, poRequest:PathInfo, cReason), "AuthGuard":u).

        RETURN TRUE.

    END METHOD.

END CLASS.
