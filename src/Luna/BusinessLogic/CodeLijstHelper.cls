USING Progress.Lang.AppError.
USING Luna.BusinessLogic.AuthBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.CodeLijstHelper:

    METHOD PUBLIC STATIC LOGICAL CanWrite(INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcPolicy AS CHARACTER):
        RETURN CanWrite(piNiveau, plAdmin, pcPolicy, FALSE).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL CanWrite(INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL,
        INPUT pcPolicy AS CHARACTER, INPUT plSwProductie AS LOGICAL):
        DEFINE VARIABLE cReadOnly AS CHARACTER NO-UNDO.

        cReadOnly = OS-GETENV("LUNA_READ_ONLY":u).
        IF cReadOnly NE ? AND CAPS(TRIM(cReadOnly)) EQ "TRUE":u THEN RETURN FALSE.
        CASE pcPolicy:
            WHEN "sikta":u THEN RETURN plAdmin EQ TRUE OR AuthBE:IsNiveau1(piNiveau) OR plSwProductie EQ TRUE.
            WHEN "admin_1_2":u THEN RETURN AuthBE:IsAdminNiveau(piNiveau).
            WHEN "admin":u OR WHEN "public_read_admin_write":u THEN RETURN plAdmin EQ TRUE OR AuthBE:IsNiveau1(piNiveau).
        END CASE.
        RETURN FALSE.
    END METHOD.

    METHOD PUBLIC STATIC VOID RequireWriteAccess(INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcPolicy AS CHARACTER):
        RequireWriteAccess(piNiveau, plAdmin, pcPolicy, FALSE).
    END METHOD.

    METHOD PUBLIC STATIC VOID RequireWriteAccess(INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL,
        INPUT pcPolicy AS CHARACTER, INPUT plSwProductie AS LOGICAL):
        IF NOT CanWrite(piNiveau, plAdmin, pcPolicy, plSwProductie) THEN
            UNDO, THROW NEW AppError("U mag deze codelijst niet wijzigen.":u, 403).
    END METHOD.

    METHOD PUBLIC STATIC VOID DeleteDisabledUntilDatabasePhase():
        UNDO, THROW NEW AppError("Verwijderen van deze codelijst is uitgeschakeld tot de databasefase (ongeïndexeerde historische referenties).":u, 405).
    END METHOD.

    METHOD PUBLIC STATIC VOID LogAudit(INPUT pcAction AS CHARACTER, INPUT pcLijst AS CHARACTER,
        INPUT pcKode AS CHARACTER, INPUT pcUser AS CHARACTER):
        LOG-MANAGER:WRITE-MESSAGE(SUBSTITUTE("&1 &2/&3 door &4":u, pcAction, pcLijst,
            REPLACE(REPLACE(pcKode, CHR(13), " ":u), CHR(10), " ":u), pcUser), "CodeLijst":u).
    END METHOD.

END CLASS.
