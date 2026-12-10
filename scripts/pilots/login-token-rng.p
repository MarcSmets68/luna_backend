BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE cMode  AS CHARACTER NO-UNDO.
DEFINE VARIABLE cToken AS CHARACTER NO-UNDO.
DEFINE VARIABLE iToken AS INTEGER   NO-UNDO.
DEFINE VARIABLE iChar  AS INTEGER   NO-UNDO.
DEFINE VARIABLE iCode  AS INTEGER   NO-UNDO.
DEFINE VARIABLE rDigest AS RAW      NO-UNDO.

FUNCTION LegacyCandidate RETURNS CHARACTER () FORWARD.

IF NOT CONNECTED("LunaNew":u) THEN
    RETURN ERROR "LunaNew is not connected.":u.
IF NUM-ENTRIES(SESSION:PARAMETER, ";":u) NE 2 THEN
    RETURN ERROR "Expected -param mode;buildPath.":u.

ASSIGN
    cMode   = ENTRY(1, SESSION:PARAMETER, ";":u)
    PROPATH = ENTRY(2, SESSION:PARAMETER, ";":u) + ",":u + PROPATH.
IF LOOKUP(cMode, "legacy,current":u) EQ 0 THEN
    RETURN ERROR "Expected legacy or current mode.":u.

DO iToken = 1 TO 5:
    cToken = IF cMode EQ "legacy":u THEN LegacyCandidate()
             ELSE DYNAMIC-INVOKE("Luna.BusinessLogic.SessionTokenGenerator":u, "GenerateToken":u).
    IF cToken EQ ? OR LENGTH(cToken) NE 44 THEN
        RETURN ERROR "Expected 44 hex characters.":u.
    DO iChar = 1 TO LENGTH(cToken):
        iCode = ASC(SUBSTRING(cToken, iChar, 1)).
        IF NOT ((iCode GE 48 AND iCode LE 57) OR (iCode GE 97 AND iCode LE 102)) THEN
            RETURN ERROR "Expected lowercase hex.":u.
    END.
    rDigest = MESSAGE-DIGEST("SHA-256":u, cToken).
    MESSAGE "sha256=" + STRING(HEX-ENCODE(rDigest)).
END.

FUNCTION LegacyCandidate RETURNS CHARACTER ():
    DEFINE VARIABLE cHexChars AS CHARACTER NO-UNDO INITIAL "0123456789abcdef":u.
    DEFINE VARIABLE cCandidate AS CHARACTER NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.
    DEFINE VARIABLE iVal AS INTEGER NO-UNDO.

    /* Hold the clock at the same phase in both AVMs. */
    DO i = 1 TO 44:
        iVal = (1 * (i + 1) + RANDOM(1, 16)) MODULO 16 + 1.
        cCandidate = cCandidate + SUBSTRING(cHexChars, iVal, 1).
    END.
    RETURN cCandidate.
END FUNCTION.
