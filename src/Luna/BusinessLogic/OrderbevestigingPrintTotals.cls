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

    METHOD PUBLIC STATIC VOID RefreshStoredOpenBon(BUFFER pbBon FOR bon, BUFFER pbLine FOR bonlijn, INPUT plDeleting AS LOGICAL):
        DEFINE VARIABLE dNetto AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dRecupel AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dBtw AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dNettoRuw AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAankoop AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAfNetto AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAfRecupel AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAfBtw AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAfTotaal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE oAfTotals AS Luna.BusinessLogic.OrderbevestigingPrintTotals NO-UNDO.
        DEFINE VARIABLE oPricing AS Luna.BusinessLogic.FormPricingBE NO-UNDO.
        DEFINE VARIABLE oRequest AS Progress.Json.ObjectModel.JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS Progress.Json.ObjectModel.JsonObject NO-UNDO.
        DEFINE VARIABLE oRows AS Progress.Json.ObjectModel.JsonArray NO-UNDO.
        DEFINE VARIABLE iChangedLine AS INTEGER INITIAL ? NO-UNDO.
        DEFINE BUFFER bTotalLine FOR bonlijn.
        DEFINE BUFFER bRegime FOR btw-regime.

        IF pbBon.stempel NE "O":u THEN RETURN.
        FIND FIRST bRegime NO-LOCK WHERE bRegime.kode EQ pbBon.btw-reg NO-ERROR.
        IF NOT AVAILABLE bRegime THEN RETURN.
        IF AVAILABLE pbLine THEN iChangedLine = pbLine.lijnnr.

        DO ON ERROR UNDO, THROW:
            oAfTotals = NEW Luna.BusinessLogic.OrderbevestigingPrintTotals(bRegime.sw1 EQ TRUE, 0).
            ASSIGN oPricing = NEW Luna.BusinessLogic.FormPricingBE()
                   oRequest = NEW Progress.Json.ObjectModel.JsonObject()
                   oRows = NEW Progress.Json.ObjectModel.JsonArray().
            oRequest:Add("document":u, "bon":u).
            oRequest:Add("swRegime":u, bRegime.sw1 EQ TRUE).
            oRequest:Add("korting":u, pbBon.korting).
            oRequest:Add("kortKont":u, pbBon.kort-kont).

            FOR EACH bTotalLine NO-LOCK
                WHERE bTotalLine.bonnr EQ pbBon.bonnr
                  AND (iChangedLine EQ ? OR bTotalLine.lijnnr NE iChangedLine)
                BY bTotalLine.lijnnr:
                oRows:Add(PricingLine(BUFFER bTotalLine)).
                oAfTotals:AddAfgehaaldeLijn(BUFFER bTotalLine).
                IF bTotalLine.bedrag NE 0 THEN
                    dAankoop = dAankoop + ROUND(bTotalLine.aantal * bTotalLine.aprijs, 2).
            END.
            IF AVAILABLE pbLine AND NOT plDeleting THEN DO:
                oRows:Add(PricingLine(BUFFER pbLine)).
                oAfTotals:AddAfgehaaldeLijn(BUFFER pbLine).
                IF pbLine.bedrag NE 0 THEN
                    dAankoop = dAankoop + ROUND(pbLine.aantal * pbLine.aprijs, 2).
            END.
            oRequest:Add("regels":u, oRows).
            oResult = oPricing:Calculate(oRequest).
            ASSIGN dNetto = oResult:GetDecimal("netto":u)
                   dNettoRuw = oResult:GetDecimal("nettoVoorKorting":u)
                   dRecupel = oResult:GetDecimal("recupel":u)
                   dBtw = oResult:GetDecimal("btw":u)
                   dTotaal = oResult:GetDecimal("inclBtw":u).
            oAfTotals:GetTotals(OUTPUT dAfNetto, OUTPUT dAfRecupel, OUTPUT dAfBtw, OUTPUT dAfTotaal).

            CATCH oError AS AppError:
                IF oError:GetMessageNum(1) NE 409 THEN UNDO, THROW oError.
                RETURN.
            END CATCH.
        END.
        ASSIGN pbBon.n-bedrag = dNetto
               pbBon.recupel-bedrag = dRecupel
               pbBon.tot-btw = dBtw
               pbBon.b-bedrag = dTotaal
               pbBon.kort-bedrag = dNetto - dNettoRuw
               pbBon.a-bedrag = dAankoop
               pbBon.kvk-bedrag = ROUND(dNettoRuw * pbBon.kort-kont / 100, 2)
               pbBon.n-bedrag2 = dAfNetto
               pbBon.recupel-bedrag2 = dAfRecupel
               pbBon.b-bedrag2 = dAfTotaal
               pbBon.kvk-bedrag2 = ROUND(dAfNetto * pbBon.kort-kont / 100, 2).

        FINALLY:
            IF VALID-OBJECT(oAfTotals) THEN DELETE OBJECT oAfTotals.
            IF VALID-OBJECT(oPricing) THEN DELETE OBJECT oPricing.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE STATIC Progress.Json.ObjectModel.JsonObject PricingLine(BUFFER pbLine FOR bonlijn):
        RETURN Luna.BusinessLogic.FormPricingBE:StoredLine(pbLine.artnr, pbLine.btw-kode,
            pbLine.aantal, pbLine.vprijs, pbLine.aprijs, pbLine.korting, pbLine.bedrag,
            pbLine.totaal-recupel, pbLine.kolomtitel, pbLine.infolijn).
    END METHOD.

    METHOD PRIVATE VOID AddAfgehaaldeLijn(BUFFER pbBonLijn FOR bonlijn):
        DEFINE VARIABLE dBedrag AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dRecup AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTarief AS DECIMAL INITIAL ? NO-UNDO.
        DEFINE BUFFER bBtwKode FOR btw-kode.

        IF pbBonLijn.afgehaald EQ 0 THEN RETURN.
        ASSIGN dBedrag = ROUND(pbBonLijn.afgehaald * pbBonLijn.vprijs * (1 - pbBonLijn.korting / 100), 2)
               dRecup = ROUND(pbBonLijn.afgehaald * pbBonLijn.recupel, 2).
        IF dBedrag + dRecup EQ 0 THEN RETURN.
        IF lBtw THEN DO:
            FIND FIRST bBtwKode NO-LOCK WHERE bBtwKode.kode EQ pbBonLijn.btw-kode NO-ERROR.
            IF AVAILABLE bBtwKode THEN dTarief = bBtwKode.btw.
        END.
        AddLine(dBedrag, dRecup, pbBonLijn.btw-kode, dTarief).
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
                UNDO, THROW NEW AppError("Meer dan twee BTW-codes op de bon.":u, 400).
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
