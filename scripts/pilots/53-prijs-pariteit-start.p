BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE cBuild AS CHARACTER NO-UNDO.
DEFINE VARIABLE cPilots AS CHARACTER NO-UNDO.
DEFINE VARIABLE cDlc AS CHARACTER NO-UNDO.

{53-prijs-4500.i}

ASSIGN cBuild = OS-GETENV("WEEK53_FORM_BUILD":u)
       cPilots = OS-GETENV("WEEK53_PILOTS":u)
       cDlc = OS-GETENV("DLC":u).
IF cBuild EQ ? OR cBuild EQ "" OR cPilots EQ ? OR cPilots EQ "" OR cDlc EQ ? OR cDlc EQ "" THEN
    UNDO, THROW NEW Progress.Lang.AppError("Week 53 build, pilots and DLC paths are required.":u).

PROPATH = cBuild + ",":u + cPilots + ",":u + cDlc + "/tty,":u + PROPATH.
RUN VALUE(cPilots + "/53-prijs-pariteit.p":u).
