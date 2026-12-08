USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.LakorderOpvolgingBE:

    DEFINE PRIVATE VARIABLE cSpecialProduction AS CHARACTER NO-UNDO
        INITIAL "NOMALED.SPECIAL PRODUCTION":u.

    METHOD PUBLIC JsonObject GetOpvolging():
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        oResult = NEW JsonObject().
        oResult:Add("teBestellen":u, ReadDemand()).
        oResult:Add("besteld":u, ReadPurchases()).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID AddText(
        INPUT poRow AS JsonObject, INPUT pcKey AS CHARACTER, INPUT pcValue AS CHARACTER):

        IF pcValue EQ ? OR TRIM(pcValue) EQ "":u THEN
            poRow:AddNull(pcKey).
        ELSE
            poRow:Add(pcKey, pcValue).
    END METHOD.

    METHOD PRIVATE CHARACTER CoatingSupplier(INPUT pcCoating AS CHARACTER):
        DEFINE BUFFER bCoating FOR artikel.
        DEFINE BUFFER bSupplier FOR lever.

        IF pcCoating EQ ? OR pcCoating EQ "":u THEN RETURN ?.
        FIND bCoating NO-LOCK WHERE bCoating.artnr EQ pcCoating NO-ERROR.
        IF NOT AVAILABLE bCoating THEN RETURN ?.
        FIND bSupplier NO-LOCK WHERE bSupplier.levnr EQ bCoating.levnr NO-ERROR.
        RETURN (IF AVAILABLE bSupplier THEN bSupplier.naam ELSE ?).
    END METHOD.

    METHOD PRIVATE JsonObject NewSourceRow(
        INPUT piBonnr AS INTEGER, INPUT piBlijnnr AS INTEGER, INPUT piProductielijnnr AS INTEGER,
        INPUT pcArtnr AS CHARACTER, INPUT pcOmschrijving AS CHARACTER, INPUT pcBehandeling AS CHARACTER,
        INPUT pcLeverancier AS CHARACTER):

        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.

        oRow = NEW JsonObject().
        oRow:Add("bonnr":u, piBonnr).
        oRow:Add("blijnnr":u, piBlijnnr).
        IF piProductielijnnr EQ ? THEN
            oRow:AddNull("productielijnnr":u).
        ELSE
            oRow:Add("productielijnnr":u, piProductielijnnr).
        oRow:Add("artnr":u, pcArtnr).
        AddText(oRow, "omschrijving":u, pcOmschrijving).
        AddText(oRow, "behandeling":u, pcBehandeling).
        AddText(oRow, "leverancier":u, pcLeverancier).
        oRow:AddNull("kleurTechniekAfwerking":u).
        oRow:AddNull("openSaldo":u).
        RETURN oRow.
    END METHOD.

    METHOD PRIVATE VOID AddDemand(INPUT poDemand AS JsonArray, INPUT poRow AS JsonObject):
        poRow:AddNull("productiedeadline":u).
        poRow:AddNull("status":u).
        poRow:AddNull("relatieTotKlantorderregel":u).
        poDemand:Add(poRow).
    END METHOD.

    METHOD PRIVATE JsonArray ReadDemand():
        DEFINE BUFFER bLine FOR bonlijn.
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bParentProduct FOR artikel.
        DEFINE BUFFER bProduct FOR artikel.
        DEFINE BUFFER bProduction FOR bonlijn_productie.
        DEFINE VARIABLE oDemand AS JsonArray NO-UNDO.
        DEFINE VARIABLE lParentAdded AS LOGICAL NO-UNDO.
        DEFINE VARIABLE cParentCoating AS CHARACTER NO-UNDO.

        oDemand = NEW JsonArray().

        FOR EACH bBon NO-LOCK USE-INDEX bon-x5
            WHERE bBon.geparkeerd EQ FALSE AND bBon.verzonden EQ FALSE,
            EACH bLine NO-LOCK USE-INDEX bonlijn-x1
            WHERE bLine.bonnr EQ bBon.bonnr
              AND bLine.kolomtitel EQ FALSE AND bLine.infolijn EQ FALSE AND bLine.subtotaal EQ FALSE:

            lParentAdded = FALSE.
            cParentCoating = ?.
            IF bLine.artnr NE "":u AND bLine.artnr NE ? THEN DO:
                FIND bParentProduct NO-LOCK WHERE bParentProduct.artnr EQ bLine.artnr NO-ERROR.
                IF AVAILABLE bParentProduct THEN DO:
                    cParentCoating = bParentProduct.led-coating.
                    IF bLine.te-leveren GT 0 AND bLine.te-leveren NE ?
                        AND ((bParentProduct.led-alu NE "":u AND bParentProduct.led-alu NE ?)
                             OR bParentProduct.artnr EQ cSpecialProduction) THEN DO:
                        AddDemand(oDemand, NewSourceRow(bLine.bonnr, bLine.lijnnr, ?,
                            bParentProduct.artnr, bLine.omschr, cParentCoating,
                            CoatingSupplier(cParentCoating))).
                        lParentAdded = TRUE.
                    END.
                END.
            END.

            FOR EACH bProduction NO-LOCK USE-INDEX bonlijn_productie-x1
                WHERE bProduction.bonnr EQ bLine.bonnr AND bProduction.blijnnr EQ bLine.lijnnr
                  AND bProduction.aantal GT 0 AND bProduction.aantal NE ?,
                FIRST bProduct NO-LOCK WHERE bProduct.artnr EQ bProduction.artnr
                  AND bProduct.led-alu NE "":u AND bProduct.led-alu NE ?:

                IF NOT lParentAdded THEN DO:
                    AddDemand(oDemand, NewSourceRow(bLine.bonnr, bLine.lijnnr, ?,
                        (IF bLine.artnr EQ ? THEN "":u ELSE bLine.artnr),
                        bLine.omschr, cParentCoating, CoatingSupplier(cParentCoating))).
                    lParentAdded = TRUE.
                END.

                AddDemand(oDemand, NewSourceRow(bLine.bonnr, bLine.lijnnr, bProduction.lijnnr,
                    bProduct.artnr, bProduct.omschr-n, bProduct.led-coating,
                    CoatingSupplier(bProduct.led-coating))).
            END.
        END.

        RETURN oDemand.
    END METHOD.

    METHOD PRIVATE JsonArray ReadPurchases():
        DEFINE BUFFER bPurchase FOR ordlijn.
        DEFINE BUFFER bOrder FOR order.
        DEFINE BUFFER bLine FOR bonlijn.
        DEFINE BUFFER bProduct FOR artikel.
        DEFINE BUFFER bProduction FOR bonlijn_productie.
        DEFINE VARIABLE oPurchases AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE iProductielijnnr AS INTEGER NO-UNDO.

        oPurchases = NEW JsonArray().

        FOR EACH bPurchase NO-LOCK USE-INDEX ordlijn-x4
            WHERE bPurchase.bonnr GT 0 AND bPurchase.bonnr NE ?
              AND bPurchase.blijnnr GT 0 AND bPurchase.blijnnr NE ?
              AND bPurchase.te-leveren NE 0 AND bPurchase.te-leveren NE ?,
            FIRST bLine NO-LOCK WHERE bLine.bonnr EQ bPurchase.bonnr
              AND bLine.lijnnr EQ bPurchase.blijnnr
              AND bLine.kolomtitel EQ FALSE AND bLine.infolijn EQ FALSE AND bLine.subtotaal EQ FALSE,
            FIRST bProduct NO-LOCK WHERE bProduct.artnr EQ bPurchase.artnr
              AND ((bProduct.led-alu NE "":u AND bProduct.led-alu NE ?)
                   OR bProduct.artnr EQ cSpecialProduction),
            FIRST bOrder NO-LOCK WHERE bOrder.ordnr EQ bPurchase.ordnr:

            iProductielijnnr = ?.
            IF bPurchase.volgnr GT 0 AND bPurchase.volgnr NE ? THEN DO:
                FIND bProduction NO-LOCK WHERE bProduction.bonnr EQ bLine.bonnr
                    AND bProduction.blijnnr EQ bLine.lijnnr AND bProduction.lijnnr EQ bPurchase.volgnr
                    AND bProduction.artnr EQ bPurchase.artnr NO-ERROR.
                IF AVAILABLE bProduction THEN iProductielijnnr = bProduction.lijnnr.
            END.
            oRow = NewSourceRow(bLine.bonnr, bLine.lijnnr, iProductielijnnr,
                bPurchase.artnr, bPurchase.omschr, bProduct.led-coating, bOrder.naam).
            oRow:Add("ordnr":u, bPurchase.ordnr).
            oRow:Add("ordlijnnr":u, bPurchase.lijnnr).
            IF bOrder.datum EQ ? THEN
                oRow:AddNull("bestellingsdatum":u).
            ELSE
                oRow:Add("bestellingsdatum":u, bOrder.datum).
            oRow:AddNull("beloofdeLeverdatum":u).
            oRow:AddNull("ontvangen":u).
            oRow:AddNull("externeStap":u).
            oPurchases:Add(oRow).
        END.

        RETURN oPurchases.
    END METHOD.
END CLASS.
