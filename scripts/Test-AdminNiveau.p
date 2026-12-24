USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.Object.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE oInventaris AS Object NO-UNDO.
DEFINE VARIABLE oPrijslijst AS Object NO-UNDO.
DEFINE VARIABLE oConfig AS JsonObject NO-UNDO.
DEFINE VARIABLE iNiveaus AS INTEGER EXTENT 6 NO-UNDO INITIAL [0, 1, 2, 3, 9, ?].
DEFINE VARIABLE lAdminExpected AS LOGICAL EXTENT 6 NO-UNDO INITIAL [FALSE, TRUE, TRUE, FALSE, FALSE, FALSE].
DEFINE VARIABLE iIndex AS INTEGER NO-UNDO.
DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
DEFINE VARIABLE iFailures AS INTEGER NO-UNDO.
DEFINE VARIABLE lExpected AS LOGICAL NO-UNDO.

PROPATH = SESSION:PARAMETER + ",":u + PROPATH.
oInventaris = DYNAMIC-NEW "Luna.BusinessLogic.InventarisBE":u ().
oPrijslijst = DYNAMIC-NEW "Luna.BusinessLogic.LeveranciersprijslijstBE":u ().

DO iIndex = 1 TO EXTENT(iNiveaus):
    ASSIGN
        iNiveau = iNiveaus[iIndex]
        lExpected = lAdminExpected[iIndex].

    oConfig = CAST(DYNAMIC-INVOKE(oInventaris, "Config":u, iNiveau), JsonObject).
    RUN CheckCapability("canHertellen":u).
    RUN CheckCapability("canVerwerken":u).
    RUN CheckCapability("canCorrigeren":u).

    oConfig = CAST(DYNAMIC-INVOKE(oPrijslijst, "Config":u, iNiveau), JsonObject).
    RUN CheckCapability("canCommit":u).
END.

IF iFailures GT 0 THEN DO:
    MESSAGE SUBSTITUTE("ADMIN_NIVEAU_FAIL &1":u, iFailures).
    RETURN ERROR "Unexpected V12 admin capabilities.":u.
END.

MESSAGE "ADMIN_NIVEAU_PASS":u.

PROCEDURE CheckCapability:
    DEFINE INPUT PARAMETER pcCapability AS CHARACTER NO-UNDO.
    DEFINE VARIABLE lActual AS LOGICAL NO-UNDO.

    lActual = oConfig:GetLogical(pcCapability).
    IF lActual EQ ? OR lActual NE lExpected THEN DO:
        iFailures = iFailures + 1.
        MESSAGE SUBSTITUTE("niveau=&1 &2: expected &3, got &4":u,
            STRING(iNiveau), pcCapability, STRING(lExpected), STRING(lActual)).
    END.
END PROCEDURE.
