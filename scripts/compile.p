/*------------------------------------------------------------------------
    File        : compile.p
    Purpose     : CLI compile-all for the Luna backend. Walks Backend/src
                  recursively and compiles every .cls / .p / .w it finds
                  into Backend/build, preserving the package structure.
    Usage       : _progres -b -cpstream UTF-8 -cpinternal UTF-8 -p compile.p -param "<srcDir>;<buildDir>[;<checkOnlyFile>...]"
  ----------------------------------------------------------------------*/

DEFINE VARIABLE cSrcDir     AS CHARACTER NO-UNDO.
DEFINE VARIABLE cBuildDir   AS CHARACTER NO-UNDO.
DEFINE VARIABLE iNumFiles   AS INTEGER   NO-UNDO INITIAL 0.
DEFINE VARIABLE iNumErrors  AS INTEGER   NO-UNDO INITIAL 0.

DEFINE VARIABLE cSaveDir AS CHARACTER NO-UNDO.
DEFINE VARIABLE cNetLib  AS CHARACTER NO-UNDO.
DEFINE VARIABLE cCheckFile AS CHARACTER NO-UNDO.
DEFINE VARIABLE cBasePropath AS CHARACTER NO-UNDO.
DEFINE VARIABLE cDlc AS CHARACTER NO-UNDO.
DEFINE VARIABLE iCheckFile AS INTEGER NO-UNDO.
DEFINE VARIABLE iCheckMessage AS INTEGER NO-UNDO.

IF SESSION:CPSTREAM NE "UTF-8":u OR SESSION:CPINTERNAL NE "UTF-8":u OR
    "é":u NE CHR(233, SESSION:CPINTERNAL, "1252":u) THEN DO:
    MESSAGE "ERROR compiling: expected UTF-8 source and internal code pages.".
    RETURN.
END.

cDlc = OS-GETENV("DLC":u).
IF cDlc EQ ? OR cDlc EQ "" THEN DO:
    MESSAGE "ERROR compiling: DLC is not set.".
    RETURN.
END.

/* OE 12.8+ ships the HTTP/WebHandler library as OpenEdge.Net.apl;
   OE 12.2 still ships it as OpenEdge.Net.pl. Pick whichever exists. */
cNetLib = cDlc + "/tty/netlib/OpenEdge.Net.apl":u.
FILE-INFO:FILE-NAME = cNetLib.
IF FILE-INFO:FULL-PATHNAME = ? THEN
    cNetLib = cDlc + "/tty/netlib/OpenEdge.Net.pl":u.

ASSIGN
    cSrcDir   = ENTRY(1, SESSION:PARAMETER, ";")
    cBuildDir = ENTRY(2, SESSION:PARAMETER, ";")
    PROPATH   = cSrcDir + ",":u
              + cDlc + "/tty,":u
              + cNetLib + ",":u
              + PROPATH
    .

PROCEDURE compileDir:
    DEFINE INPUT PARAMETER pcDir AS CHARACTER NO-UNDO.

    DEFINE VARIABLE cFile     AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cFullPath AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cAttr     AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cExt      AS CHARACTER NO-UNDO.
    DEFINE VARIABLE iMessage  AS INTEGER NO-UNDO.

    INPUT FROM OS-DIR(pcDir).
    REPEAT:
        IMPORT cFile cFullPath cAttr.

        IF LOOKUP(cFile, ".,..":u) > 0 THEN NEXT.

        IF cAttr MATCHES "*D*":u THEN
            RUN compileDir(cFullPath).
        ELSE IF cAttr MATCHES "*F*":u THEN
        DO:
            cExt = IF NUM-ENTRIES(cFile, ".":u) > 1
                   THEN ENTRY(NUM-ENTRIES(cFile, ".":u), cFile, ".":u)
                   ELSE "".

            IF LOOKUP(cExt, "cls,p,w":u) > 0 THEN
            DO:
                iNumFiles = iNumFiles + 1.
                MESSAGE "Compiling:" cFullPath.

                COMPILE VALUE(cFullPath)
                    SAVE INTO VALUE(cBuildDir)
                    NO-ERROR.

                IF ERROR-STATUS:ERROR OR COMPILER:NUM-MESSAGES > 0 THEN
                DO:
                    iNumErrors = iNumErrors + 1.
                    IF ERROR-STATUS:ERROR THEN
                        MESSAGE "  ERROR compiling" cFullPath ":" ERROR-STATUS:GET-MESSAGE(1).
                    DO iMessage = 1 TO COMPILER:NUM-MESSAGES:
                        MESSAGE "  ERROR compiling" cFullPath ":" COMPILER:GET-MESSAGE(iMessage).
                    END.
                END.
            END.
        END.
    END.
    INPUT CLOSE.
END PROCEDURE.

RUN compileDir(cSrcDir).

cBasePropath = PROPATH.
DO iCheckFile = 3 TO NUM-ENTRIES(SESSION:PARAMETER, ";"):
    cCheckFile = REPLACE(ENTRY(iCheckFile, SESSION:PARAMETER, ";"), CHR(92), "/":u).
    PROPATH = SUBSTRING(cCheckFile, 1, R-INDEX(cCheckFile, "/":u)) + ",":u + cBasePropath.
    iNumFiles = iNumFiles + 1.
    MESSAGE "Compiling (check only):" cCheckFile.
    COMPILE VALUE(cCheckFile) SAVE = FALSE NO-ERROR.
    IF ERROR-STATUS:ERROR OR COMPILER:NUM-MESSAGES > 0 THEN DO:
        iNumErrors = iNumErrors + 1.
        IF ERROR-STATUS:ERROR THEN
            MESSAGE "  ERROR compiling" cCheckFile ":" ERROR-STATUS:GET-MESSAGE(1).
        DO iCheckMessage = 1 TO COMPILER:NUM-MESSAGES:
            MESSAGE "  ERROR compiling" cCheckFile ":" COMPILER:GET-MESSAGE(iCheckMessage).
        END.
    END.
END.

MESSAGE SUBSTITUTE("Compiled &1 file(s), &2 error(s).", iNumFiles, iNumErrors).
