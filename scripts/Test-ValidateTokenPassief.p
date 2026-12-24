USING Progress.Lang.AppError.
USING Progress.Lang.Object.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE BUFFER bActive FOR gebruiker.
DEFINE BUFFER bPassive FOR gebruiker.
DEFINE BUFFER bToken FOR authenticationToken.
DEFINE VARIABLE oAuth AS Object NO-UNDO.
DEFINE VARIABLE cActiveKode AS CHARACTER NO-UNDO.
DEFINE VARIABLE cPassiveKode AS CHARACTER NO-UNDO.
DEFINE VARIABLE cActiveToken AS CHARACTER NO-UNDO.
DEFINE VARIABLE cPassiveToken AS CHARACTER NO-UNDO.
DEFINE VARIABLE cActiveSessionKode AS CHARACTER NO-UNDO.
DEFINE VARIABLE cPassiveSessionKode AS CHARACTER NO-UNDO.
DEFINE VARIABLE iActiveSessionNiveau AS INTEGER NO-UNDO.
DEFINE VARIABLE iPassiveSessionNiveau AS INTEGER NO-UNDO.
DEFINE VARIABLE lActiveValid AS LOGICAL NO-UNDO.
DEFINE VARIABLE lPassiveValid AS LOGICAL NO-UNDO.
DEFINE VARIABLE dtExpires AS DATETIME-TZ NO-UNDO.
DEFINE VARIABLE cDbParams AS CHARACTER NO-UNDO.
DEFINE VARIABLE cDbParam AS CHARACTER NO-UNDO.
DEFINE VARIABLE iParam AS INTEGER NO-UNDO.

IF NOT SESSION:BATCH-MODE OR TRANSACTION OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew":u THEN
    RETURN ERROR "An isolated LunaNew TEST batch session is required.":u.
cDbParams = DBPARAM(1).
IF cDbParams EQ ? OR LOOKUP("-H lhdc01":u, cDbParams) EQ 0 OR LOOKUP("-S 4500":u, cDbParams) EQ 0 THEN
    RETURN ERROR "LunaNew TEST lhdc01:4500 is required.":u.
DO iParam = 1 TO NUM-ENTRIES(cDbParams):
    cDbParam = ENTRY(iParam, cDbParams).
    IF (cDbParam BEGINS "-H ":u AND cDbParam NE "-H lhdc01":u)
        OR (cDbParam BEGINS "-S ":u AND cDbParam NE "-S 4500":u) THEN
        RETURN ERROR "Conflicting LunaNew TEST connection parameters.":u.
END.

FIND FIRST bActive WHERE bActive.passief EQ FALSE NO-LOCK NO-ERROR.
FIND FIRST bPassive WHERE bPassive.passief EQ TRUE NO-LOCK NO-ERROR.
IF NOT AVAILABLE bActive OR NOT AVAILABLE bPassive THEN
    RETURN ERROR "The regression needs an active and a passive TEST user.":u.

PROPATH = SESSION:PARAMETER + ",":u + PROPATH.
oAuth = DYNAMIC-NEW "Luna.BusinessLogic.AuthBE":u ().
ASSIGN
    cActiveKode = bActive.kode
    cPassiveKode = bPassive.kode
    cActiveToken = DYNAMIC-INVOKE("Luna.BusinessLogic.SessionTokenGenerator":u, "GenerateToken":u)
    cPassiveToken = DYNAMIC-INVOKE("Luna.BusinessLogic.SessionTokenGenerator":u, "GenerateToken":u)
    dtExpires = ADD-INTERVAL(NOW, 8, "hours":u).

DO TRANSACTION ON ERROR UNDO, THROW:
    IF cActiveToken EQ cPassiveToken
        OR CAN-FIND(FIRST bToken WHERE bToken.token EQ cActiveToken NO-LOCK)
        OR CAN-FIND(FIRST bToken WHERE bToken.token EQ cPassiveToken NO-LOCK) THEN
        UNDO, THROW NEW AppError("Test token collision.":u).

    CREATE bToken.
    ASSIGN
        bToken.token = cActiveToken
        bToken.userRole = cActiveKode
        bToken.uid = 0
        bToken.expiryDate = dtExpires.
    RELEASE bToken.

    CREATE bToken.
    ASSIGN
        bToken.token = cPassiveToken
        bToken.userRole = cPassiveKode
        bToken.uid = 0
        bToken.expiryDate = dtExpires.
    RELEASE bToken.

    lActiveValid = DYNAMIC-INVOKE(oAuth, "ValidateToken":u, INPUT cActiveToken, INPUT FALSE,
        OUTPUT cActiveSessionKode, OUTPUT iActiveSessionNiveau).
    lPassiveValid = DYNAMIC-INVOKE(oAuth, "ValidateToken":u, INPUT cPassiveToken, INPUT FALSE,
        OUTPUT cPassiveSessionKode, OUTPUT iPassiveSessionNiveau).
    UNDO, LEAVE.
END.

FIND FIRST bToken WHERE bToken.token EQ cActiveToken NO-LOCK NO-ERROR.
IF AVAILABLE bToken THEN RETURN ERROR "Active test token survived rollback.":u.
FIND FIRST bToken WHERE bToken.token EQ cPassiveToken NO-LOCK NO-ERROR.
IF AVAILABLE bToken THEN RETURN ERROR "Passive test token survived rollback.":u.

IF lActiveValid NE TRUE OR cActiveSessionKode NE cActiveKode THEN
    RETURN ERROR "The unexpired active-user token did not validate.":u.

IF lPassiveValid NE FALSE OR cPassiveSessionKode NE "":u OR iPassiveSessionNiveau NE 0 THEN DO:
    MESSAGE "PASSIEF_TOKEN_FAIL":u.
    RETURN ERROR "A passive user's token was accepted or exposed session context.":u.
END.

MESSAGE "PASSIEF_TOKEN_PASS":u.
