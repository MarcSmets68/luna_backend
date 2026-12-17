BLOCK-LEVEL ON ERROR UNDO, THROW.

IF SESSION:PARAMETER NE "legacy":u THEN
    PROPATH = SESSION:PARAMETER + ",":u + PROPATH.

SESSION:NUMERIC-FORMAT = "AMERICAN":u.
RUN CheckCases.
SESSION:NUMERIC-FORMAT = "EUROPEAN":u.
RUN CheckCases.
MESSAGE "Artlog document numbers match V12 in AMERICAN and EUROPEAN sessions.".

PROCEDURE CheckCases:
    RUN CheckNumber("ORD":u, 2168342, "ORD216.8342":u).
    RUN CheckNumber("PAK":u, 2180491, "PAK218.0491":u).
    RUN CheckNumber("FAC":u, 2280324, "FAC228.0324":u).
    RUN CheckNumber("CRE":u, 2280000, "CRE228.0000":u).
    RUN CheckNumber("RAP":u, 2150029, "RAP215.0029":u).
    RUN CheckNumber("HER":u, 7, "HER000.0007":u).
    RUN CheckNumber("BON":u, 9999999, "BON999.9999":u).
END PROCEDURE.

PROCEDURE CheckNumber:
    DEFINE INPUT PARAMETER pcPrefix AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER piNumber AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER pcExpected AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cActual AS CHARACTER NO-UNDO.

    cActual = IF SESSION:PARAMETER EQ "legacy":u THEN pcPrefix + STRING(piNumber, "999,9999":u)
              ELSE DYNAMIC-INVOKE("Luna.BusinessLogic.ArtlogDocnr":u, "Format":u, pcPrefix, piNumber).
    IF cActual EQ ? OR cActual NE pcExpected THEN
        RETURN ERROR SUBSTITUTE("Expected &1, got &2 in &3.":u, pcExpected, cActual, SESSION:NUMERIC-FORMAT).
END PROCEDURE.
