DEFINE VARIABLE cSource AS CHARACTER NO-UNDO.
DEFINE VARIABLE cRcode AS CHARACTER NO-UNDO.
DEFINE VARIABLE cPath AS CHARACTER NO-UNDO.
DEFINE VARIABLE cFile AS CHARACTER NO-UNDO.
DEFINE VARIABLE cExisting AS CHARACTER NO-UNDO.
DEFINE VARIABLE cTarget AS CHARACTER NO-UNDO.
DEFINE VARIABLE i AS INTEGER NO-UNDO.
DEFINE VARIABLE j AS INTEGER NO-UNDO.

OUTPUT TO VALUE(OS-GETENV("LUNA_V12_PREFLIGHT_REPORT")).
PUT UNFORMATTED "Compiler OpenEdge " PROVERSION " / window system=" "{&WINDOW-SYSTEM}"
    " / CPINTERNAL=" SESSION:CPINTERNAL " / CPSTREAM=" SESSION:CPSTREAM SKIP.
IF NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew" OR DBPARAM(1) EQ ?
    OR LOOKUP("-S 3500", DBPARAM(1)) GT 0
    OR LOOKUP("-S 4500", DBPARAM(1)) EQ 0 OR LOOKUP("-H lhdc01", DBPARAM(1)) EQ 0
    OR "{&WINDOW-SYSTEM}" EQ "TTY" THEN DO:
    PUT UNFORMATTED "Expected a Windows GUI compiler connected only to LunaNew at lhdc01:4500." SKIP.
    OUTPUT CLOSE.
    QUIT.
END.

ASSIGN
    PROPATH = OS-GETENV("PROPATH") + "," + PROPATH
    cSource = ENTRY(1, SESSION:PARAMETER, ";")
    cRcode = ENTRY(2, SESSION:PARAMETER, ";").
DO i = 1 TO 9:
    cPath = ENTRY(i, "7-v12-launch.p,7-v12-referentie.p,Lijst/LstEtiket.p,Lijst/LstEtiket2.p,Lijst/LstPrijsEtiket.w,VsPrint8.w,MaakEan.p,CheckCAPS.p,Titel.p").
    cTarget = IF cPath BEGINS "Lijst/" THEN cRcode + "/Lijst" ELSE cRcode.
    IF i LE 2 THEN cFile = cSource + "/" + cPath.
    ELSE IF cPath EQ "VsPrint8.w" THEN cFile = cRcode + "/" + cPath.
    ELSE DO:
        cExisting = SEARCH(SUBSTRING(cPath, 1, LENGTH(cPath) - 1) + "r").
        IF cExisting NE ? THEN DO:
            PUT UNFORMATTED "Existing V12 r-code " cPath " -> " cExisting SKIP.
            NEXT.
        END.
        cFile = SEARCH(cPath).
        IF cFile EQ ? THEN DO:
            PUT UNFORMATTED "Neither r-code nor source found for " cPath SKIP.
            OUTPUT CLOSE.
            QUIT.
        END.
    END.

    PUT UNFORMATTED "Compiling " cFile " into " cTarget SKIP.
    COMPILE VALUE(cFile) SAVE INTO VALUE(cTarget) NO-ERROR.
    DO j = 1 TO COMPILER:NUM-MESSAGES:
        PUT UNFORMATTED "COMPILE " COMPILER:GET-NUMBER(j) " line " COMPILER:GET-ROW(j)
            ": " COMPILER:GET-MESSAGE(j) SKIP.
    END.
    DO j = 1 TO ERROR-STATUS:NUM-MESSAGES:
        PUT UNFORMATTED "ERROR " ERROR-STATUS:GET-NUMBER(j) ": " ERROR-STATUS:GET-MESSAGE(j) SKIP.
    END.
    IF COMPILER:ERROR OR ERROR-STATUS:ERROR OR ERROR-STATUS:NUM-MESSAGES GT 0 THEN DO:
        OUTPUT CLOSE.
        QUIT.
    END.
END.
PUT UNFORMATTED "V12_COMPILE_OK" SKIP.
OUTPUT CLOSE.
QUIT.
