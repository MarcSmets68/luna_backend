USING Luna.BusinessLogic.OrderbevestigingBE.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE INPUT PARAMETER piBonnr AS INTEGER NO-UNDO.
DEFINE INPUT PARAMETER pcApproval AS CHARACTER NO-UNDO.
DEFINE VARIABLE oService AS OrderbevestigingBE NO-UNDO.
DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
DEFINE VARIABLE lcResult AS LONGCHAR NO-UNDO.
DEFINE VARIABLE cDbParams AS CHARACTER NO-UNDO.
DEFINE VARIABLE cParam AS CHARACTER NO-UNDO.
DEFINE VARIABLE i AS INTEGER NO-UNDO.

SESSION:ERROR-STACK-TRACE = TRUE.
IF NOT SESSION:BATCH-MODE OR TRANSACTION OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew":u
    OR piBonnr EQ ? OR piBonnr LE 0 OR pcApproval EQ ? OR LENGTH(pcApproval) NE 40 THEN
    UNDO, THROW NEW AppError("Ongeldige batchsessie, bon of goedkeuring voor de dry run.":u).

cDbParams = DBPARAM(1).
IF cDbParams EQ ? OR LOOKUP("-H lhdc01":u, cDbParams) EQ 0 OR LOOKUP("-S 4500":u, cDbParams) EQ 0 THEN
    UNDO, THROW NEW AppError("Dry run is alleen toegestaan op LunaNew lhdc01:4500.":u).
DO i = 1 TO NUM-ENTRIES(cDbParams):
    cParam = ENTRY(i, cDbParams).
    IF (cParam BEGINS "-S ":u AND cParam NE "-S 4500":u)
        OR (cParam BEGINS "-H ":u AND cParam NE "-H lhdc01":u) THEN
        UNDO, THROW NEW AppError("Tegenstrijdige databaseparameters voor de dry run.":u).
END.

oService = NEW OrderbevestigingBE().

RollbackFinalisatie:
DO TRANSACTION ON ERROR UNDO, THROW:
    oResult = oService:Finaliseer(piBonnr, pcApproval).
    UNDO RollbackFinalisatie, LEAVE RollbackFinalisatie.
END.

oResult:Write(lcResult).
MESSAGE STRING(lcResult).
MESSAGE "DRYRUN_ROLLED_BACK":u.

CATCH oError AS Progress.Lang.Error:
    DO i = 1 TO oError:NumMessages:
        MESSAGE SUBSTITUTE("(&1) &2":u, oError:GetMessageNum(i), oError:GetMessage(i)).
    END.
    MESSAGE "ABL-callstack:":u oError:CallStack.
    RETURN ERROR "Finalisatie dry run mislukt; zie foutdetails hierboven.":u.
END CATCH.
