/*------------------------------------------------------------------------
    File        : AuthBE.cls
    Purpose     : Business Entity for the Auth-MVP login/logout/session
                  feature. The ONLY class allowed to reference
                  gebruiker.Password and to create/read/delete
                  authenticationToken rows for auth purposes.
    Schema notes: authenticationToken.userRole is repurposed to carry
                  gebruiker.kode (character x(10), not a role string) -
                  a deliberate, Marc-approved semantic reuse, not a
                  schema change. See docs/architecture/login-auth-ontwerp.md
                  paragraaf 2.3. authenticationToken.uid stays unused/0.
    Syntax      : Called from Luna.Web.LoginHandler (POST /web/login) and
                  Luna.Web.LogoutHandler (POST /web/logout).
    Description : Owns all DB access for auth - no direct DB access is
                  allowed from the WebHandler layer. NO-LOCK for reads,
                  EXCLUSIVE-LOCK within a transaction for writes/deletes.
    Author(s)   : Devin
    Created     : 2026-08-12
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING Luna.BusinessLogic.LoginThrottle.
USING Luna.BusinessLogic.SessionTokenGenerator.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.AuthBE:

    /* Result shape for a successful login - ontwerp paragraaf 1.6.
       SERIALIZE-NAME "items" so LoginHandler can reuse the same
       ResultHandleToJson()+GetJsonArray("items"):GetJsonObject(1)
       unwrap-to-flat-object pattern already used by KlantHandler etc -
       the client-facing response is still the flat top-level object
       the ontwerp specifies. */
    DEFINE TEMP-TABLE ttLoginResult NO-UNDO SERIALIZE-NAME "items":u
        FIELD token               AS CHARACTER   SERIALIZE-NAME "token":u
        FIELD kode                AS CHARACTER   SERIALIZE-NAME "kode":u
        FIELD naam                AS CHARACTER   SERIALIZE-NAME "naam":u
        FIELD niveau              AS INTEGER     SERIALIZE-NAME "niveau":u
        FIELD everyoneAdminActive AS LOGICAL     SERIALIZE-NAME "everyoneAdminActive":u
        FIELD swControle          AS LOGICAL     SERIALIZE-NAME "swControle":u
        FIELD swProductie         AS LOGICAL     SERIALIZE-NAME "swProductie":u
        FIELD swPlanning          AS LOGICAL     SERIALIZE-NAME "swPlanning":u
        FIELD admin               AS LOGICAL     SERIALIZE-NAME "admin":u
        FIELD klant               AS CHARACTER   SERIALIZE-NAME "klant":u
        FIELD expiresAt           AS DATETIME-TZ SERIALIZE-NAME "expiresAt":u.

    /* Reads the AUTH_EVERYONE_ADMIN OS-environment variable feature flag
       (ontwerp paragraaf 3.1). No caching - read fresh via OS-GETENV() on
       every call so a flag toggle (+ PASOE restart) takes effect
       immediately for new logins and every open session next check.
       Anything other than exactly "true" (case-insensitive) is FALSE -
       fail-closed. */
    METHOD PRIVATE LOGICAL IsEveryoneAdminActive():

        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.

        cFlag = OS-GETENV("AUTH_EVERYONE_ADMIN":u).

        IF cFlag EQ ? THEN
            RETURN FALSE.

        RETURN UPPER(TRIM(cFlag)) EQ "TRUE":u.

    END METHOD.

    METHOD PUBLIC STATIC LOGICAL IsAdminNiveau(INPUT piNiveau AS INTEGER):
        RETURN piNiveau NE ? AND (piNiveau EQ 1 OR piNiveau EQ 2).
    END METHOD.

    /* V12 Menu.w:4928-4934 blokkeert Facturatie met `ws-niv > 2`,
       dus niveau <= 2 (inclusief 0) is toegelaten. */
    METHOD PUBLIC STATIC LOGICAL IsFacturatieNiveau(INPUT piNiveau AS INTEGER):
        RETURN piNiveau NE ? AND piNiveau LE 2.
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL IsNiveau1(INPUT piNiveau AS INTEGER):
        RETURN piNiveau NE ? AND piNiveau EQ 1.
    END METHOD.

    /* V12 Bon/Offerte/Factuur/Pakbon kopvelden: syspara.swVrtgw = TRUE
       ("Vrtgw verbeterbaar") opent vrtgw/project/opvolging voor iedereen;
       anders zijn ze op wijzigen enkel voor syspara.admin. */
    METHOD PUBLIC STATIC LOGICAL CanEditAdminHeaderFields(INPUT plAdmin AS LOGICAL):
        DEFINE BUFFER bSys FOR syspara.

        IF plAdmin THEN
            RETURN TRUE.

        FIND FIRST bSys NO-LOCK NO-ERROR.
        RETURN AVAILABLE bSys AND bSys.swVrtgw EQ TRUE.
    END METHOD.

    /* Central "iedereen admin" override point (ontwerp paragraaf 3) -
       called by both Login() and ValidateToken() so a flag toggle applies
       to brand-new logins and to every already-open sessions next
       check, without needing to re-login. */
    METHOD PRIVATE INTEGER GetEffectiveNiveau( INPUT piNiveau AS INTEGER ):

        IF IsEveryoneAdminActive() THEN
            RETURN 1.

        RETURN piNiveau.

    END METHOD.

    /* V12 admin list: syspara.admin holds comma-separated gebruiker codes.
       Independent of niveau (1 = highest). */
    METHOD PRIVATE LOGICAL IsAdminKode( INPUT pcKode AS CHARACTER, INPUT pcAdminList AS CHARACTER ):

        IF IsEveryoneAdminActive() THEN
            RETURN TRUE.

        RETURN pcAdminList NE ? AND LOOKUP(TRIM(pcKode), REPLACE(pcAdminList, " ":u, "":u)) GT 0.

    END METHOD.

    /* Rejects candidates already present in authenticationToken. */
    METHOD PRIVATE CHARACTER GenerateUniqueToken():

        DEFINE VARIABLE cCandidate AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iAttempt   AS INTEGER   NO-UNDO.

        DO iAttempt = 1 TO 5:
            cCandidate = SessionTokenGenerator:GenerateToken().

            FIND FIRST authenticationToken NO-LOCK
                WHERE authenticationToken.token EQ cCandidate NO-ERROR.

            IF NOT AVAILABLE authenticationToken THEN
                RETURN cCandidate.
        END.

        UNDO, THROW NEW Progress.Lang.AppError("Kon geen unieke sessietoken genereren":u, 500).

    END METHOD.

    /* Login beslisboom - ontwerp paragraaf 1.2.1, exacte volgorde, geen
       bypass-pad:
         1. kode/password leeg/ontbrekend -> 400
       1b. 5 mislukte pogingen binnen 15 min voor deze kode -> 429
         2. onbekende kode                -> 401 (generiek)
         3. fout wachtwoord                -> 401 (generiek, identiek aan 2)
         4. gebruiker.passief              -> 403 (NA de wachtwoordcheck)
         5. alles gepasseerd -> token aanmaken, effectief niveau, 200
       Errors: AppError 400/401/403 - Luna.Web.LoginHandler vertaalt deze
       naar de bijbehorende HTTP-statuscode. */
    METHOD PUBLIC HANDLE Login( INPUT pcKode AS CHARACTER, INPUT pcPassword AS CHARACTER ):

        DEFINE VARIABLE cToken    AS CHARACTER   NO-UNDO.
        DEFINE VARIABLE dtExpires AS DATETIME-TZ NO-UNDO.
        DEFINE VARIABLE oThrottle AS LoginThrottle NO-UNDO.
        DEFINE VARIABLE iLockMin  AS INTEGER     NO-UNDO.
        DEFINE VARIABLE cAdmins   AS CHARACTER   NO-UNDO.
        DEFINE VARIABLE cKlant    AS CHARACTER   NO-UNDO.

        DEFINE BUFFER bSys FOR syspara.

        EMPTY TEMP-TABLE ttLoginResult.

        /* Stap 1. */
        IF TRIM(pcKode) EQ "":u OR TRIM(pcPassword) EQ "":u THEN
            UNDO, THROW NEW Progress.Lang.AppError("Gebruikerskode en wachtwoord zijn verplicht":u, 400).

        /* Stap 1b - inlogbeperking (429): 5 mislukte pogingen per kode binnen
           15 minuten. Geldt voor bestaande EN onbestaande kodes en wordt
           gecontroleerd VOOR het wachtwoord, zodat het antwoord niet
           onthult of een kode bestaat. Zie Luna.BusinessLogic.LoginThrottle. */
        oThrottle = NEW LoginThrottle().
        iLockMin  = oThrottle:GetLockoutMinutes(pcKode).
        IF iLockMin GT 0 THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Te veel mislukte inlogpogingen. Probeer het over &1 &2 opnieuw.":u,
                           iLockMin, IF iLockMin EQ 1 THEN "minuut":u ELSE "minuten":u), 429).

        /* Stap 2 - generieke fout, geen user-enumeratie. */
        FIND FIRST gebruiker NO-LOCK WHERE gebruiker.kode EQ pcKode NO-ERROR.
        IF NOT AVAILABLE gebruiker THEN
        DO:
            oThrottle:RecordFailure(pcKode).
            UNDO, THROW NEW Progress.Lang.AppError("Gebruikersnaam of wachtwoord onjuist":u, 401).
        END.

        /* Stap 3.
           TODO(security, productie-blocker): plaintext-vergelijking - GEEN hashing.
           Bewuste MVP-beslissing van Marc. Moet gehashed worden voor
           een echte productie-rollout met klantdata. Zie
           docs/architecture/login-auth-ontwerp.md paragraaf 5. */
        IF gebruiker.Password NE pcPassword THEN
        DO:
            oThrottle:RecordFailure(pcKode).
            UNDO, THROW NEW Progress.Lang.AppError("Gebruikersnaam of wachtwoord onjuist":u, 401).
        END.

        oThrottle:Reset(pcKode).

        /* Stap 4 - NA de wachtwoordcheck, specifieke melding. */
        IF gebruiker.passief EQ TRUE THEN
            UNDO, THROW NEW Progress.Lang.AppError("Dit account is niet actief. Neem contact op met de beheerder.":u, 403).

        /* Stap 5 - sessie aanmaken. 8 uur vast vanaf login, geen sliding
           expiry (ontwerp paragraaf 6). */
        dtExpires = ADD-INTERVAL(NOW, 8, "hours":u).

        DO TRANSACTION:
            cToken = GenerateUniqueToken().

            CREATE authenticationToken.
            ASSIGN
                authenticationToken.token      = cToken
                /* userRole draagt hier gebruiker.kode, geen rol-string -
                   zie klasse-header en ontwerp paragraaf 2.3. */
                authenticationToken.userRole   = gebruiker.kode
                authenticationToken.uid        = 0
                authenticationToken.expiryDate = dtExpires
                .
        END.

        FIND FIRST bSys NO-LOCK NO-ERROR.
        IF AVAILABLE bSys THEN
            ASSIGN
                cAdmins = bSys.admin
                cKlant  = bSys.klant
                .

        CREATE ttLoginResult.
        ASSIGN
            ttLoginResult.token               = cToken
            ttLoginResult.kode                = gebruiker.kode
            ttLoginResult.naam                = gebruiker.naam
            ttLoginResult.niveau              = GetEffectiveNiveau(gebruiker.niveau)
            ttLoginResult.everyoneAdminActive = IsEveryoneAdminActive()
            ttLoginResult.swControle          = gebruiker.swControle EQ TRUE
            ttLoginResult.swProductie         = gebruiker.swProductie EQ TRUE
            ttLoginResult.swPlanning          = gebruiker.swPlanning EQ TRUE
            ttLoginResult.admin               = IsAdminKode(gebruiker.kode, cAdmins)
            ttLoginResult.klant               = (IF cKlant EQ ? THEN "":u ELSE cKlant)
            ttLoginResult.expiresAt           = dtExpires
            .

        RETURN TEMP-TABLE ttLoginResult:HANDLE.

    END METHOD.

    /* Logout - valideert dat het token bestaat en niet verlopen is,
       verwijdert het authenticationToken-record (DELETE). Een verlopen
       token wordt zo mogelijk opgeruimd (passieve cleanup, paragraaf 6)
       maar telt niet als een geldige uitlog-actie.
       Errors: AppError 401 - token ontbreekt/onbekend/verlopen;
       AppError 409 - geldig token is in gebruik. */
    METHOD PUBLIC VOID Logout( INPUT pcToken AS CHARACTER ):

        DEFINE VARIABLE lExpired AS LOGICAL NO-UNDO INITIAL FALSE.

        IF TRIM(pcToken) EQ "":u THEN
            UNDO, THROW NEW Progress.Lang.AppError("Ongeldige of verlopen sessie":u, 401).

        FIND FIRST authenticationToken NO-LOCK
            WHERE authenticationToken.token EQ pcToken NO-ERROR.

        IF NOT AVAILABLE authenticationToken THEN
            UNDO, THROW NEW Progress.Lang.AppError("Ongeldige of verlopen sessie":u, 401).

        lExpired = authenticationToken.expiryDate LT NOW.

        DO TRANSACTION:
            FIND FIRST authenticationToken EXCLUSIVE-LOCK
                WHERE authenticationToken.token EQ pcToken NO-WAIT NO-ERROR.
            IF LOCKED authenticationToken AND NOT lExpired THEN
                UNDO, THROW NEW Progress.Lang.AppError("Sessie is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT LOCKED authenticationToken AND AVAILABLE authenticationToken THEN
                DELETE authenticationToken.
        END.

        IF lExpired THEN
            UNDO, THROW NEW Progress.Lang.AppError("Ongeldige of verlopen sessie":u, 401).

    END METHOD.

    /* Valideert een sessietoken en levert de gebruikerscontext (kode +
       effectief niveau, na "iedereen admin") - herbruikbaar door andere
       Business Entities in latere iteraties. Controleert expiryDate < NOW
       en ruimt verlopen tokens op als ze niet vergrendeld zijn - paragraaf 6.
       Returns: TRUE + gevulde OUTPUT-parameters als het token geldig is,
       anders FALSE (en lege/0 OUTPUT-parameters). */
    METHOD PUBLIC LOGICAL ValidateToken(
        INPUT  pcToken  AS CHARACTER,
        OUTPUT pcKode   AS CHARACTER,
        OUTPUT piNiveau AS INTEGER ):
        RETURN ValidateToken(pcToken, TRUE, OUTPUT pcKode, OUTPUT piNiveau).
    END METHOD.

    METHOD PUBLIC LOGICAL ValidateToken(
        INPUT  pcToken  AS CHARACTER,
        INPUT  plPruneExpired AS LOGICAL,
        OUTPUT pcKode   AS CHARACTER,
        OUTPUT piNiveau AS INTEGER ):
        ASSIGN
            pcKode   = "":u
            piNiveau = 0
            .

        IF TRIM(pcToken) EQ "":u THEN
            RETURN FALSE.

        FIND FIRST authenticationToken NO-LOCK
            WHERE authenticationToken.token EQ pcToken NO-ERROR.

        IF NOT AVAILABLE authenticationToken THEN
            RETURN FALSE.

        IF authenticationToken.expiryDate LT NOW THEN
        DO:
            IF NOT plPruneExpired THEN RETURN FALSE.
            DO TRANSACTION:
                FIND FIRST authenticationToken EXCLUSIVE-LOCK
                    WHERE authenticationToken.token EQ pcToken NO-WAIT NO-ERROR.
                IF NOT LOCKED authenticationToken AND AVAILABLE authenticationToken THEN
                    DELETE authenticationToken.
            END.
            RETURN FALSE.
        END.

        FIND FIRST gebruiker NO-LOCK
            WHERE gebruiker.kode EQ authenticationToken.userRole NO-ERROR.

        IF NOT AVAILABLE gebruiker THEN
            RETURN FALSE.
        IF gebruiker.passief EQ TRUE THEN RETURN FALSE.

        ASSIGN
            pcKode   = gebruiker.kode
            piNiveau = GetEffectiveNiveau(gebruiker.niveau)
            .

        RETURN TRUE.

    END METHOD.

    /* Valideert een sessietoken en levert naast kode en effectief niveau
       ook de V12-rechtencontext (syspara.admin en gebruiker.sw*-vlaggen).
       Strictly NO-LOCK when plPruneExpired = FALSE. */
    METHOD PUBLIC LOGICAL ValidateTokenWithRights(
        INPUT  pcToken        AS CHARACTER,
        INPUT  plPruneExpired AS LOGICAL,
        OUTPUT pcKode         AS CHARACTER,
        OUTPUT piNiveau       AS INTEGER,
        OUTPUT plAdmin        AS LOGICAL,
        OUTPUT plSwControle   AS LOGICAL,
        OUTPUT plSwProductie  AS LOGICAL,
        OUTPUT plSwPlanning   AS LOGICAL ):

        DEFINE BUFFER bGebr FOR gebruiker.
        DEFINE BUFFER bSys  FOR syspara.
        DEFINE VARIABLE cAdmins AS CHARACTER NO-UNDO.

        ASSIGN
            pcKode        = "":u
            piNiveau      = 0
            plAdmin       = FALSE
            plSwControle  = FALSE
            plSwProductie = FALSE
            plSwPlanning  = FALSE
            .

        IF NOT ValidateToken(pcToken, plPruneExpired, OUTPUT pcKode, OUTPUT piNiveau) THEN
            RETURN FALSE.

        FIND FIRST bGebr NO-LOCK WHERE bGebr.kode EQ pcKode NO-ERROR.
        IF NOT AVAILABLE bGebr THEN
            RETURN FALSE.

        FIND FIRST bSys NO-LOCK NO-ERROR.
        IF AVAILABLE bSys THEN
            cAdmins = bSys.admin.

        ASSIGN
            plAdmin       = IsAdminKode(pcKode, cAdmins)
            plSwControle  = bGebr.swControle EQ TRUE
            plSwProductie = bGebr.swProductie EQ TRUE
            plSwPlanning  = bGebr.swPlanning EQ TRUE
            .

        RETURN TRUE.

    END METHOD.

END CLASS.
