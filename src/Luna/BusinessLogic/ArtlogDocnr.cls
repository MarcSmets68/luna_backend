CLASS Luna.BusinessLogic.ArtlogDocnr:
    METHOD PUBLIC STATIC CHARACTER Format(INPUT pcPrefix AS CHARACTER, INPUT piNumber AS INTEGER):
        DEFINE VARIABLE cNumber AS CHARACTER NO-UNDO.

        cNumber = STRING(piNumber, "9999999":u).
        IF piNumber EQ ? THEN RETURN pcPrefix + cNumber.
        IF INDEX(cNumber, "*":u) GT 0 THEN RETURN pcPrefix + "********":u.
        RETURN pcPrefix + SUBSTRING(cNumber, 1, 3) + ".":u + SUBSTRING(cNumber, 4).
    END METHOD.
END CLASS.
