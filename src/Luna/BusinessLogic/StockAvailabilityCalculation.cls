CLASS Luna.BusinessLogic.StockAvailabilityCalculation:

    DEFINE PRIVATE VARIABLE lSamengesteld AS LOGICAL NO-UNDO.
    DEFINE PRIVATE VARIABLE lSiktaSpot AS LOGICAL NO-UNDO.
    DEFINE PRIVATE VARIABLE dMinimum AS DECIMAL NO-UNDO INITIAL ?.

    CONSTRUCTOR PUBLIC StockAvailabilityCalculation(INPUT plSoort AS LOGICAL,
        INPUT pcLedType AS CHARACTER, INPUT pcLedKenmerk AS CHARACTER):
        ASSIGN lSamengesteld = plSoort EQ TRUE
               lSiktaSpot = NOT lSamengesteld AND pcLedType EQ "Spot":u AND pcLedKenmerk EQ "SIKTA":u.
    END CONSTRUCTOR.

    METHOD PUBLIC LOGICAL IsSamengesteld():
        RETURN lSamengesteld OR lSiktaSpot.
    END METHOD.

    METHOD PUBLIC LOGICAL IsSiktaSpot():
        RETURN lSiktaSpot.
    END METHOD.

    METHOD PUBLIC DECIMAL AddComponent(INPUT plStock AS LOGICAL, INPUT plVast AS LOGICAL,
        INPUT plMontage AS LOGICAL, INPUT pdVrij AS DECIMAL, INPUT pdNorm AS DECIMAL):
        DEFINE VARIABLE dBouwbaar AS DECIMAL NO-UNDO.

        IF NOT IsSamengesteld() OR plStock NE TRUE OR pdNorm EQ 0 OR pdNorm EQ ? OR pdVrij EQ ? THEN
            RETURN ?.
        IF (lSamengesteld AND plVast EQ TRUE AND pdVrij GT 0) OR (lSiktaSpot AND plMontage) THEN
            RETURN ?.

        dBouwbaar = TRUNCATE(pdVrij / pdNorm, 3).
        IF dMinimum EQ ? OR dBouwbaar LT dMinimum THEN dMinimum = dBouwbaar.
        RETURN dBouwbaar.
    END METHOD.

    METHOD PUBLIC DECIMAL BouwbareEenheden():
        IF lSamengesteld THEN
            RETURN IF dMinimum EQ ? OR dMinimum GE 99999999 THEN 0 ELSE MAXIMUM(0, dMinimum).
        IF lSiktaSpot THEN
            RETURN IF dMinimum EQ ? THEN 999999 ELSE MAXIMUM(0, MINIMUM(999999, dMinimum)).
        RETURN ?.
    END METHOD.

    METHOD PUBLIC LOGICAL IsBottleneck(INPUT pdBouwbaar AS DECIMAL):
        RETURN dMinimum NE ? AND pdBouwbaar EQ dMinimum
            AND ((lSamengesteld AND dMinimum LT 99999999) OR (lSiktaSpot AND dMinimum LE 999999)).
    END METHOD.

END CLASS.
