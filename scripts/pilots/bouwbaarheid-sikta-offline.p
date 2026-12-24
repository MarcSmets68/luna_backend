USING Luna.BusinessLogic.StockAvailabilityCalculation.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE TEMP-TABLE ttBom NO-UNDO
    FIELD voorraad AS DECIMAL
    FIELD norm AS DECIMAL
    FIELD vast AS LOGICAL
    FIELD montage AS LOGICAL.

IF NUM-DBS NE 0 THEN
    UNDO, THROW NEW AppError("Run this test without a database connection.":u).

RUN AddLine(1, 1, FALSE, TRUE).
RUN AddLine(8, 3, TRUE, FALSE).
RUN AssertBuildability("Sikta montage exclusion and truncation":u, FALSE, TRUE, 2.666, 1, 2.666).
RUN AssertBuildability("soort takes precedence over Sikta Spot":u, TRUE, FALSE, 1, 1, 1).

EMPTY TEMP-TABLE ttBom.
RUN AddLine(1, 1, FALSE, TRUE).
RUN AssertBuildability("Sikta empty after exclusions":u, FALSE, TRUE, 999999, 0, ?).

EMPTY TEMP-TABLE ttBom.
RUN AddLine(-8, 3, FALSE, FALSE).
RUN AssertBuildability("Sikta negative minimum clamps to zero":u, FALSE, TRUE, 0, 1, -2.666).

PUT UNFORMATTED "PASS bouwbaarheid-sikta-offline (4 cases)" SKIP.

PROCEDURE AddLine:
    DEFINE INPUT PARAMETER pdVoorraad AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pdNorm AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER plVast AS LOGICAL NO-UNDO.
    DEFINE INPUT PARAMETER plMontage AS LOGICAL NO-UNDO.

    CREATE ttBom.
    ASSIGN ttBom.voorraad = pdVoorraad
           ttBom.norm = pdNorm
           ttBom.vast = plVast
           ttBom.montage = plMontage.
END PROCEDURE.

PROCEDURE AssertBuildability:
    DEFINE INPUT PARAMETER pcCase AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER plSoort AS LOGICAL NO-UNDO.
    DEFINE INPUT PARAMETER plExpectedSikta AS LOGICAL NO-UNDO.
    DEFINE INPUT PARAMETER pdExpected AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER piExpectedComponents AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER pdExpectedBottleneck AS DECIMAL NO-UNDO.
    DEFINE VARIABLE oCalculation AS StockAvailabilityCalculation NO-UNDO.
    DEFINE VARIABLE dRatio AS DECIMAL NO-UNDO.
    DEFINE VARIABLE iComponents AS INTEGER NO-UNDO.

    oCalculation = NEW StockAvailabilityCalculation(plSoort, "Spot":u, "SIKTA":u).
    FOR EACH ttBom:
        dRatio = oCalculation:AddComponent(TRUE, ttBom.vast, ttBom.montage, ttBom.voorraad, ttBom.norm).
        IF dRatio NE ? THEN iComponents = iComponents + 1.
    END.
    IF NOT oCalculation:IsSamengesteld() OR oCalculation:IsSiktaSpot() NE plExpectedSikta
        OR oCalculation:BouwbareEenheden() NE pdExpected OR iComponents NE piExpectedComponents
        OR (pdExpectedBottleneck NE ? AND NOT oCalculation:IsBottleneck(pdExpectedBottleneck)) THEN
        UNDO, THROW NEW AppError("FAIL " + pcCase, 0).

    PUT UNFORMATTED "PASS " pcCase SKIP.

    FINALLY:
        IF VALID-OBJECT(oCalculation) THEN DELETE OBJECT oCalculation.
    END FINALLY.
END PROCEDURE.
