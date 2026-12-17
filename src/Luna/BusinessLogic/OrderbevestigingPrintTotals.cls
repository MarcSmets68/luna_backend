USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.OrderbevestigingPrintTotals:

    DEFINE PRIVATE VARIABLE lBtw AS LOGICAL NO-UNDO.
    DEFINE PRIVATE VARIABLE dKortPct AS DECIMAL NO-UNDO.
    DEFINE PRIVATE VARIABLE dNetto AS DECIMAL NO-UNDO.
    DEFINE PRIVATE VARIABLE dRecupel AS DECIMAL NO-UNDO.
    DEFINE PRIVATE VARIABLE iCodes AS INTEGER NO-UNDO.
    DEFINE PRIVATE TEMP-TABLE ttBtw NO-UNDO
        FIELD cCode AS CHARACTER
        FIELD dTarief AS DECIMAL
        FIELD dBasis AS DECIMAL
        FIELD dRecupel AS DECIMAL
        INDEX ix IS UNIQUE cCode.

    CONSTRUCTOR PUBLIC OrderbevestigingPrintTotals(INPUT plBtw AS LOGICAL, INPUT pdKortPct AS DECIMAL):
        ASSIGN lBtw = plBtw dKortPct = pdKortPct.
    END CONSTRUCTOR.

    METHOD PUBLIC STATIC Luna.BusinessLogic.OrderbevestigingPrintTotals ForOpenBon(BUFFER pbBon FOR bon):
        DEFINE BUFFER bBtwReg FOR btw-regime.

        IF pbBon.stempel NE "O":u THEN RETURN ?.
        FIND FIRST bBtwReg NO-LOCK WHERE bBtwReg.kode EQ pbBon.btw-reg NO-ERROR.
        IF NOT AVAILABLE bBtwReg THEN
            UNDO, THROW NEW AppError("Onbekend BTW-regime op de bon.":u, 409).

        RETURN NEW Luna.BusinessLogic.OrderbevestigingPrintTotals(bBtwReg.sw1 EQ TRUE, pbBon.korting).
    END METHOD.

    METHOD PUBLIC VOID AddBonLine(BUFFER pbBonLijn FOR bonlijn):
        DEFINE VARIABLE dTarief AS DECIMAL INITIAL ? NO-UNDO.
        DEFINE BUFFER bBtwKode FOR btw-kode.

        IF lBtw AND pbBonLijn.bedrag + pbBonLijn.totaal-recupel NE 0 THEN DO:
            FIND FIRST bBtwKode NO-LOCK WHERE bBtwKode.kode EQ pbBonLijn.btw-kode NO-ERROR.
            IF AVAILABLE bBtwKode THEN dTarief = bBtwKode.btw.
        END.
        AddLine(pbBonLijn.bedrag, pbBonLijn.totaal-recupel, pbBonLijn.btw-kode, dTarief).
    END METHOD.

    METHOD PUBLIC VOID AddLine(INPUT pdBedrag AS DECIMAL, INPUT pdRecupel AS DECIMAL,
                               INPUT pcCode AS CHARACTER, INPUT pdTarief AS DECIMAL):
        ASSIGN dNetto = dNetto + pdBedrag dRecupel = dRecupel + pdRecupel.
        IF NOT lBtw OR pdBedrag + pdRecupel EQ 0 THEN RETURN.
        IF pcCode EQ "" OR pcCode EQ ? OR pdTarief EQ ? THEN
            UNDO, THROW NEW AppError("Ontbrekende of onbekende BTW-code op een bonlijn.":u, 409).
        FIND ttBtw WHERE ttBtw.cCode EQ pcCode NO-ERROR.
        IF NOT AVAILABLE ttBtw THEN DO:
            IF iCodes GE 2 THEN
                UNDO, THROW NEW AppError("Meer dan twee BTW-codes op de bon.":u, 409).
            iCodes = iCodes + 1.
            CREATE ttBtw.
            ASSIGN ttBtw.cCode = pcCode ttBtw.dTarief = pdTarief.
        END.
        ASSIGN ttBtw.dBasis = ttBtw.dBasis + pdBedrag ttBtw.dRecupel = ttBtw.dRecupel + pdRecupel.
    END METHOD.

    METHOD PUBLIC VOID GetTotals(OUTPUT pdNetto AS DECIMAL, OUTPUT pdRecupel AS DECIMAL,
                                 OUTPUT pdBtw AS DECIMAL, OUTPUT pdTotaal AS DECIMAL):
        DEFINE VARIABLE dBasis AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dGroep AS DECIMAL NO-UNDO.

        pdBtw = 0.
        IF lBtw THEN DO:
            FOR EACH ttBtw:
                ASSIGN dGroep = ttBtw.dBasis - (ttBtw.dBasis * dKortPct / 100) + ttBtw.dRecupel
                       dBasis = dBasis + dGroep
                       pdBtw = pdBtw + ROUND(dGroep * ttBtw.dTarief / 100, 2).
            END.
        END.
        ELSE dBasis = dNetto - (dNetto * dKortPct / 100) + dRecupel.
        ASSIGN pdNetto = ROUND(dBasis - dRecupel, 2)
               pdRecupel = ROUND(dRecupel, 2)
               pdTotaal = ROUND(dBasis + pdBtw, 2).
    END METHOD.

END CLASS.
