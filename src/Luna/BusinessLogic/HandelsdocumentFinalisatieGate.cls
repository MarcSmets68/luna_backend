CLASS Luna.BusinessLogic.HandelsdocumentFinalisatieGate:
    METHOD PRIVATE STATIC LOGICAL GeldigeMarker(INPUT pcPath AS CHARACTER):
        DEFINE VARIABLE iLeeftijd AS INTEGER NO-UNDO.
        FILE-INFO:FILE-NAME = pcPath.
        IF FILE-INFO:FULL-PATHNAME EQ ? OR INDEX(FILE-INFO:FILE-TYPE, "F":u) EQ 0 THEN RETURN FALSE.
        iLeeftijd = (TODAY - FILE-INFO:FILE-MOD-DATE) * 86400 + TIME - FILE-INFO:FILE-MOD-TIME.
        RETURN iLeeftijd GE 0 AND iLeeftijd LT 180.
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL Toegestaan(INPUT pcSoort AS CHARACTER,
        INPUT pcFlag AS CHARACTER, INPUT piNummer AS INTEGER):
        RETURN Toegestaan(pcSoort, pcFlag, piNummer, "LUNA_MARCTEST_HANDELSDOCUMENT_PILOT":u).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL Toegestaan(INPUT pcSoort AS CHARACTER,
        INPUT pcFlag AS CHARACTER, INPUT piNummer AS INTEGER, INPUT pcPilotFlag AS CHARACTER):
        DEFINE VARIABLE cPilot AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        cPilot = OS-GETENV(pcPilotFlag).
        IF cPilot NE ? AND cPilot NE "" THEN DO:
            IF NOT GeldigeMarker(cPilot + "/":u + pcSoort + ".enabled":u) THEN RETURN FALSE.
            IF piNummer EQ ? THEN RETURN TRUE.
            IF piNummer LE 0 THEN RETURN FALSE.
            RETURN GeldigeMarker(cPilot + "/":u + pcSoort + "-":u
                + TRIM(STRING(piNummer, ">>>>>>>>>>9":u)) + ".permit":u).
        END.
        cFlag = OS-GETENV(pcFlag).
        RETURN cFlag NE ? AND CAPS(TRIM(cFlag)) EQ "TRUE":u.
    END METHOD.
END CLASS.
