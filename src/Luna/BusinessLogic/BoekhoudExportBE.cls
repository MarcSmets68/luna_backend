USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.DocumentenBE.
USING Luna.BusinessLogic.DocumentenPdf.
USING Luna.BusinessLogic.BoekhoudZip.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.BoekhoudExportBE:
    DEFINE PRIVATE VARIABLE hXml AS HANDLE NO-UNDO.
    DEFINE PRIVATE VARIABLE cCurrency AS CHARACTER NO-UNDO.

    METHOD PRIVATE CHARACTER NumberText(INPUT pdValue AS DECIMAL):
        RETURN REPLACE(TRIM(STRING(pdValue)), SESSION:NUMERIC-DECIMAL-POINT, ".":u).
    END METHOD.

    METHOD PRIVATE VOID TextValue(INPUT pcTag AS CHARACTER, INPUT pcValue AS CHARACTER):
        DEFINE VARIABLE cText AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        IF pcValue EQ ? OR pcValue EQ "" THEN RETURN.
        cText = pcValue.
        DO i = 1 TO 31:
            IF i NE 9 AND i NE 10 AND i NE 13 THEN cText = REPLACE(cText, CHR(i), "").
        END.
        hXml:WRITE-DATA-ELEMENT(pcTag, cText).
    END METHOD.

    METHOD PRIVATE VOID Amount(INPUT pcTag AS CHARACTER, INPUT pdValue AS DECIMAL):
        hXml:START-ELEMENT(pcTag).
        hXml:INSERT-ATTRIBUTE("currencyID":u, cCurrency).
        hXml:WRITE-CHARACTERS(NumberText(pdValue)).
        hXml:END-ELEMENT(pcTag).
    END METHOD.

    METHOD PRIVATE CHARACTER BelgianEnterpriseNumber(INPUT pcVat AS CHARACTER, INPUT pcCountry AS CHARACTER):
        DEFINE VARIABLE cNumber AS CHARACTER NO-UNDO.
        IF pcCountry EQ ? OR CAPS(TRIM(pcCountry)) NE "BE":u OR pcVat EQ ? THEN RETURN "".
        IF NOT pcVat BEGINS "BE":u OR LENGTH(pcVat) NE 12 THEN RETURN "".
        cNumber = SUBSTRING(pcVat, 3).
        IF TRIM(cNumber, "0123456789":u) NE ""
            OR (NOT cNumber BEGINS "0":u AND NOT cNumber BEGINS "1":u) THEN RETURN "".
        IF INTEGER(SUBSTRING(cNumber, 9, 2)) NE 97 - (INTEGER(SUBSTRING(cNumber, 1, 8)) MODULO 97) THEN RETURN "".
        RETURN cNumber.
    END METHOD.

    METHOD PRIVATE LOGICAL IsDutchVatNumber(INPUT pcVat AS CHARACTER):
        IF pcVat EQ ? OR LENGTH(pcVat) NE 14 THEN RETURN FALSE.
        RETURN pcVat BEGINS "NL":u AND SUBSTRING(pcVat, 12, 1) EQ "B":u
            AND TRIM(SUBSTRING(pcVat, 3, 9) + SUBSTRING(pcVat, 13, 2), "0123456789":u) EQ "".
    END METHOD.

    METHOD PRIVATE VOID Party(INPUT pcTag AS CHARACTER, INPUT pcName AS CHARACTER, INPUT pcName1 AS CHARACTER,
            INPUT pcStreet AS CHARACTER, INPUT pcPostcode AS CHARACTER, INPUT pcCity AS CHARACTER,
            INPUT pcCountry AS CHARACTER, INPUT pcVat AS CHARACTER, INPUT plAllowEndpoint AS LOGICAL):
        DEFINE VARIABLE cVat AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cEndpoint AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cEndpointScheme AS CHARACTER NO-UNDO.
        hXml:START-ELEMENT(pcTag).
        hXml:START-ELEMENT("cac:Party":u).
        IF pcVat NE ? AND TRIM(pcVat) NE "" THEN DO:
            cVat = CAPS(REPLACE(REPLACE(TRIM(pcVat), " ":u, "":u), ".":u, "":u)).
            IF LENGTH(TRIM(pcCountry)) EQ 2 AND TRIM(SUBSTRING(cVat, 1, 1), "0123456789":u) EQ "" THEN
                cVat = CAPS(TRIM(pcCountry)) + cVat.
            IF plAllowEndpoint THEN DO:
                cEndpoint = BelgianEnterpriseNumber(cVat, pcCountry).
                IF cEndpoint NE "" THEN cEndpointScheme = "0208":u.
                ELSE IF CAPS(TRIM(pcCountry)) EQ "NL":u AND IsDutchVatNumber(cVat) THEN
                    ASSIGN cEndpoint = cVat cEndpointScheme = "9944":u.
            END.
            IF cEndpoint NE "" THEN DO:
                hXml:START-ELEMENT("cbc:EndpointID":u).
                hXml:INSERT-ATTRIBUTE("schemeID":u, cEndpointScheme).
                hXml:WRITE-CHARACTERS(cEndpoint).
                hXml:END-ELEMENT("cbc:EndpointID":u).
            END.
        END.
        hXml:START-ELEMENT("cac:PartyName":u).
        TextValue("cbc:Name":u, pcName).
        hXml:END-ELEMENT("cac:PartyName":u).
        hXml:START-ELEMENT("cac:PostalAddress":u).
        TextValue("cbc:StreetName":u, pcStreet).
        TextValue("cbc:AdditionalStreetName":u, TRIM(pcName1)).
        TextValue("cbc:CityName":u, pcCity).
        TextValue("cbc:PostalZone":u, pcPostcode).
        IF pcCountry NE ? AND TRIM(pcCountry) NE "" THEN DO:
            hXml:START-ELEMENT("cac:Country":u).
            TextValue("cbc:IdentificationCode":u, CAPS(TRIM(pcCountry))).
            hXml:END-ELEMENT("cac:Country":u).
        END.
        hXml:END-ELEMENT("cac:PostalAddress":u).
        IF pcVat NE ? AND TRIM(pcVat) NE "" THEN DO:
            hXml:START-ELEMENT("cac:PartyTaxScheme":u).
            TextValue("cbc:CompanyID":u, cVat).
            VatScheme().
            hXml:END-ELEMENT("cac:PartyTaxScheme":u).
        END.
        hXml:START-ELEMENT("cac:PartyLegalEntity":u).
        TextValue("cbc:RegistrationName":u, pcName).
        hXml:END-ELEMENT("cac:PartyLegalEntity":u).
        hXml:END-ELEMENT("cac:Party":u).
        hXml:END-ELEMENT(pcTag).
    END METHOD.

    METHOD PRIVATE VOID VatScheme():
        hXml:START-ELEMENT("cac:TaxScheme":u).
        TextValue("cbc:ID":u, "VAT":u).
        hXml:END-ELEMENT("cac:TaxScheme":u).
    END METHOD.

    METHOD PRIVATE VOID TaxCategory(INPUT pcTag AS CHARACTER, INPUT piRegime AS INTEGER,
            INPUT pdRate AS DECIMAL, INPUT pcReason AS CHARACTER):
        DEFINE VARIABLE cCategory AS CHARACTER NO-UNDO.
        CASE piRegime:
            WHEN 2 THEN cCategory = "E":u.
            WHEN 3 THEN cCategory = "G":u.
            WHEN 4 THEN cCategory = "K":u.
            WHEN 6 THEN cCategory = "AE":u.
            OTHERWISE cCategory = IF pdRate EQ 0 THEN "Z":u ELSE "S":u.
        END CASE.
        hXml:START-ELEMENT(pcTag).
        TextValue("cbc:ID":u, cCategory).
        TextValue("cbc:Percent":u, NumberText(pdRate)).
        IF pcTag EQ "cac:TaxCategory":u AND cCategory EQ "AE":u THEN
            TextValue("cbc:TaxExemptionReasonCode":u, "VATEX-EU-AE":u).
        ELSE TextValue("cbc:TaxExemptionReason":u, pcReason).
        VatScheme().
        hXml:END-ELEMENT(pcTag).
    END METHOD.

    METHOD PRIVATE VOID Attachment(INPUT pcName AS CHARACTER, INPUT plcPdf AS LONGCHAR):
        hXml:START-ELEMENT("cac:AdditionalDocumentReference":u).
        TextValue("cbc:ID":u, pcName).
        hXml:START-ELEMENT("cac:Attachment":u).
        hXml:START-ELEMENT("cbc:EmbeddedDocumentBinaryObject":u).
        hXml:INSERT-ATTRIBUTE("mimeCode":u, "application/pdf":u).
        hXml:INSERT-ATTRIBUTE("filename":u, pcName).
        hXml:WRITE-CHARACTERS(plcPdf).
        hXml:END-ELEMENT("cbc:EmbeddedDocumentBinaryObject":u).
        hXml:END-ELEMENT("cac:Attachment":u).
        hXml:END-ELEMENT("cac:AdditionalDocumentReference":u).
    END METHOD.

    METHOD PRIVATE VOID WriteLine(INPUT plInvoice AS LOGICAL, INPUT piSlot AS INTEGER,
            INPUT pdBase AS DECIMAL, INPUT piRegime AS INTEGER, INPUT pdRate AS DECIMAL):
        DEFINE VARIABLE cLine AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cQuantity AS CHARACTER NO-UNDO.
        ASSIGN cLine = IF plInvoice THEN "cac:InvoiceLine":u ELSE "cac:CreditNoteLine":u
               cQuantity = IF plInvoice THEN "cbc:InvoicedQuantity":u ELSE "cbc:CreditedQuantity":u.
        hXml:START-ELEMENT(cLine).
        TextValue("cbc:ID":u, STRING(piSlot)).
        hXml:START-ELEMENT(cQuantity).
        hXml:INSERT-ATTRIBUTE("unitCode":u, "C62":u).
        hXml:WRITE-CHARACTERS("1":u).
        hXml:END-ELEMENT(cQuantity).
        Amount("cbc:LineExtensionAmount":u, pdBase).
        hXml:START-ELEMENT("cac:Item":u).
        TextValue("cbc:Name":u, SUBSTITUTE("BTW-basis &1% (zie PDF)":u, NumberText(pdRate))).
        TaxCategory("cac:ClassifiedTaxCategory":u, piRegime, pdRate, "").
        hXml:END-ELEMENT("cac:Item":u).
        hXml:START-ELEMENT("cac:Price":u).
        Amount("cbc:PriceAmount":u, pdBase).
        hXml:END-ELEMENT("cac:Price":u).
        hXml:END-ELEMENT(cLine).
    END METHOD.

    METHOD PRIVATE VOID CheckVatBases(INPUT pdFrom AS DATE, INPUT pdTo AS DATE):
        DEFINE BUFFER bFac FOR factuur.
        DEFINE BUFFER bRegime FOR btw-regime.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iCount AS INTEGER NO-UNDO.
        DEFINE VARIABLE dBase AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dNet AS DECIMAL NO-UNDO.
        DEFINE VARIABLE cConflicts AS CHARACTER NO-UNDO.

        FOR EACH bFac NO-LOCK WHERE bFac.datum GE pdFrom AND bFac.datum LE pdTo
            AND bFac.stempel NE "O":u AND bFac.stempel NE ? AND bFac.TYPE NE ?
            BY bFac.datum BY bFac.facnr:
            iCount = iCount + 1.
            IF iCount GT 1000 THEN
                UNDO, THROW NEW AppError("De export is te groot. Kies een kortere periode.":u, 400).
            FIND FIRST bRegime NO-LOCK WHERE bRegime.kode EQ bFac.btw-reg NO-ERROR.
            IF NOT AVAILABLE bRegime OR NOT bRegime.sw1 THEN NEXT.
            ASSIGN dBase = 0
                   dNet = ROUND(bFac.n-bedrag + (IF bFac.recupel-bedrag EQ ? THEN 0 ELSE bFac.recupel-bedrag), 2).
            DO i = 1 TO 2:
                IF bFac.btwkode[i] NE "" AND bFac.btwkode[i] NE ? THEN dBase = dBase + bFac.btwbasis[i].
            END.
            IF dNet NE ? AND dBase NE ? AND dBase NE dNet THEN
                cConflicts = cConflicts + (IF cConflicts EQ "" THEN "" ELSE ", ":u) + STRING(bFac.facnr).
        END.
        IF cConflicts NE "" THEN
            UNDO, THROW NEW AppError("BTW-bases stemmen niet overeen met het nettototaal voor facturen/creditnota's: ":u
                + cConflicts, 409).
    END METHOD.

    METHOD PRIVATE LOGICAL MatchesBillingAddressPart(INPUT pcDelivery AS CHARACTER, INPUT pcBilling AS CHARACTER):
        RETURN pcDelivery EQ ? OR TRIM(pcDelivery) EQ ""
            OR (pcBilling NE ? AND TRIM(pcDelivery) EQ TRIM(pcBilling)).
    END METHOD.

    METHOD PRIVATE LOGICAL HasSeparateDeliveryAddress(BUFFER bFac FOR factuur):
        RETURN NOT (MatchesBillingAddressPart(bFac.ladres, bFac.adres)
            AND MatchesBillingAddressPart(bFac.lpostnr, bFac.postnr)
            AND MatchesBillingAddressPart(bFac.lstad, bFac.stad)).
    END METHOD.

    METHOD PRIVATE VOID WriteDelivery(BUFFER bFac FOR factuur, INPUT plSeparateDelivery AS LOGICAL):
        DEFINE VARIABLE cCountry AS CHARACTER NO-UNDO.

        IF NOT plSeparateDelivery AND bFac.land NE ? THEN
            cCountry = CAPS(TRIM(bFac.land)).

        IF bFac.aflevdat EQ ? AND cCountry EQ "" THEN RETURN.
        hXml:START-ELEMENT("cac:Delivery":u).
        IF bFac.aflevdat NE ? THEN TextValue("cbc:ActualDeliveryDate":u, ISO-DATE(bFac.aflevdat)).
        IF cCountry NE "" THEN DO:
            hXml:START-ELEMENT("cac:DeliveryLocation":u).
            hXml:START-ELEMENT("cac:Address":u).
            hXml:START-ELEMENT("cac:Country":u).
            TextValue("cbc:IdentificationCode":u, cCountry).
            hXml:END-ELEMENT("cac:Country":u).
            hXml:END-ELEMENT("cac:Address":u).
            hXml:END-ELEMENT("cac:DeliveryLocation":u).
        END.
        hXml:END-ELEMENT("cac:Delivery":u).
    END METHOD.

    METHOD PRIVATE VOID Render(BUFFER bFac FOR factuur, INPUT pcSellerName AS CHARACTER,
            INPUT pcSellerStreet AS CHARACTER, INPUT pcSellerPostcode AS CHARACTER,
            INPUT pcSellerCity AS CHARACTER, INPUT pcSellerVat AS CHARACTER,
            INPUT poPdf AS JsonObject, OUTPUT pmXml AS MEMPTR):
        DEFINE BUFFER bRegime FOR btw-regime.
        DEFINE BUFFER bTax FOR btw-kode.
        DEFINE VARIABLE cRoot AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cReason AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cNumber AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cGap AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cNote AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lSeparateDelivery AS LOGICAL NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iCount AS INTEGER NO-UNDO.
        DEFINE VARIABLE dNet AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dLineTotal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dRecupel AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dPrepaid AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dBase AS DECIMAL EXTENT 2 NO-UNDO.
        DEFINE VARIABLE dTax AS DECIMAL EXTENT 2 NO-UNDO.
        DEFINE VARIABLE dRate AS DECIMAL EXTENT 2 NO-UNDO.
        DEFINE VARIABLE lcPdf AS LONGCHAR NO-UNDO.

        ASSIGN cNumber = STRING(bFac.facnr)
               cRoot = IF bFac.TYPE THEN "Invoice":u ELSE "CreditNote":u
               cCurrency = CAPS(TRIM(bFac.munt))
               dRecupel = IF bFac.recupel-bedrag EQ ? THEN 0 ELSE bFac.recupel-bedrag
               dPrepaid = IF bFac.voorschot EQ ? THEN 0 ELSE bFac.voorschot
               dNet = ROUND(bFac.n-bedrag + dRecupel, 2).
        IF cCurrency EQ ? OR LENGTH(cCurrency) NE 3 OR TRIM(bFac.naam) EQ "" OR bFac.naam EQ ?
            OR dNet EQ ? OR bFac.b-bedrag EQ ? OR bFac.tot-btw EQ ? OR bFac.totaal EQ ?
            OR ROUND(dNet + bFac.tot-btw, 2) NE bFac.b-bedrag
            OR ROUND(bFac.b-bedrag - dPrepaid, 2) NE bFac.totaal THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Factuur/creditnota &1: onvolledige of afwijkende bedragen of klantgegevens.":u, cNumber), 409).

        FIND FIRST bRegime NO-LOCK WHERE bRegime.kode EQ bFac.btw-reg NO-ERROR.
        IF NOT AVAILABLE bRegime THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Factuur/creditnota &1: onbekend BTW-regime.":u, cNumber), 409).
        /* V12's invoice XML groups accounting lines by the stored VAT bases. */
        IF bRegime.sw1 THEN DO i = 1 TO 2:
            IF bFac.btwkode[i] EQ "" OR bFac.btwkode[i] EQ ? THEN NEXT.
            FIND FIRST bTax NO-LOCK WHERE bTax.kode EQ bFac.btwkode[i] NO-ERROR.
            IF NOT AVAILABLE bTax OR bTax.btw EQ ? OR bFac.btwbasis[i] EQ ? OR bFac.btwbedrag[i] EQ ? THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("Factuur/creditnota &1: onvolledige BTW-uitsplitsing.":u, cNumber), 409).
            ASSIGN iCount = iCount + 1
                   dBase[iCount] = bFac.btwbasis[i]
                   dTax[iCount] = bFac.btwbedrag[i]
                   dRate[iCount] = bTax.btw.
        END.
        ELSE cReason = bRegime.omschr.
        IF NOT bRegime.sw1 OR (iCount EQ 0 AND dNet EQ 0 AND bFac.tot-btw EQ 0) THEN
            ASSIGN iCount = 1 dBase[1] = dNet.
        dLineTotal = dBase[1] + dBase[2].
        IF iCount EQ 0 OR dLineTotal NE dNet
            OR dTax[1] + dTax[2] NE bFac.tot-btw THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Factuur/creditnota &1: BTW-bases stemmen niet overeen met de totalen.":u, cNumber), 409).

        CREATE SAX-WRITER hXml.
        hXml:ENCODING = "UTF-8":u.
        hXml:SET-OUTPUT-DESTINATION("MEMPTR":u, pmXml).
        hXml:START-DOCUMENT().
        hXml:START-ELEMENT(cRoot).
        hXml:DECLARE-NAMESPACE("urn:oasis:names:specification:ubl:schema:xsd:":u + cRoot + "-2":u).
        hXml:DECLARE-NAMESPACE("urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2":u, "cac":u).
        hXml:DECLARE-NAMESPACE("urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2":u, "cbc":u).
        TextValue("cbc:UBLVersionID":u, "2.1":u).
        TextValue("cbc:CustomizationID":u, "urn:cen.eu:en16931:2017#compliant#urn:fdc:peppol.eu:2017:poacc:billing:3.0":u).
        TextValue("cbc:ProfileID":u, "urn:fdc:peppol.eu:2017:poacc:billing:01:1.0":u).
        TextValue("cbc:ID":u, cNumber).
        TextValue("cbc:IssueDate":u, ISO-DATE(bFac.datum)).
        IF bFac.TYPE AND bFac.vervaldat NE ? THEN TextValue("cbc:DueDate":u, ISO-DATE(bFac.vervaldat)).
        IF bFac.TYPE THEN TextValue("cbc:InvoiceTypeCode":u, "380":u).
        ELSE TextValue("cbc:CreditNoteTypeCode":u, "381":u).
        IF bFac.btw-reg NE 5 AND (bFac.btw-nr EQ ? OR TRIM(bFac.btw-nr) EQ "") THEN
            cGap = "zakelijke koper zonder btw-/ondernemingsnummer":u.
        lSeparateDelivery = bFac.btw-reg EQ 4 AND HasSeparateDeliveryAddress(BUFFER bFac).
        IF lSeparateDelivery THEN
            cGap = cGap + (IF cGap EQ "" THEN "" ELSE "; ":u) + "afwijkend afleveradres zonder opgeslagen afleverland":u.
        IF bFac.btw-reg EQ 4 AND bFac.aflevdat EQ ? THEN
            cGap = cGap + (IF cGap EQ "" THEN "" ELSE "; ":u) + "intracommunautaire levering zonder opgeslagen afleveringsdatum":u.
        IF cGap NE "" THEN
            cNote = SUBSTITUTE("niet via Peppol verzendbaar (G3) - &1: &2":u, cNumber, cGap).
        IF dRecupel NE 0 THEN
            cNote = cNote + (IF cNote EQ "" THEN "" ELSE CHR(10))
                + SUBSTITUTE("Recupel inbegrepen in de BTW-basis: &1 &2":u, NumberText(dRecupel), cCurrency).
        TextValue("cbc:Note":u, cNote).
        TextValue("cbc:DocumentCurrencyCode":u, cCurrency).
        TextValue("cbc:BuyerReference":u, IF bFac.u-ref EQ ? OR TRIM(bFac.u-ref) EQ "" THEN STRING(bFac.klnr) ELSE bFac.u-ref).
        lcPdf = poPdf:GetLongchar("base64":u).
        Attachment((IF bFac.TYPE THEN "factuur-":u ELSE "creditnota-":u) + cNumber + ".pdf":u, lcPdf).
        Party("cac:AccountingSupplierParty":u, pcSellerName, "", pcSellerStreet, pcSellerPostcode, pcSellerCity, "BE":u, pcSellerVat, TRUE).
        Party("cac:AccountingCustomerParty":u, bFac.naam, bFac.naam1, bFac.adres, bFac.postnr, bFac.stad, bFac.land,
              bFac.btw-nr, bFac.btw-reg NE 5).
        IF bFac.btw-reg EQ 4 THEN WriteDelivery(BUFFER bFac, lSeparateDelivery).
        hXml:START-ELEMENT("cac:TaxTotal":u).
        Amount("cbc:TaxAmount":u, bFac.tot-btw).
        DO i = 1 TO iCount:
            hXml:START-ELEMENT("cac:TaxSubtotal":u).
            Amount("cbc:TaxableAmount":u, dBase[i]).
            Amount("cbc:TaxAmount":u, dTax[i]).
            TaxCategory("cac:TaxCategory":u, bFac.btw-reg, dRate[i], cReason).
            hXml:END-ELEMENT("cac:TaxSubtotal":u).
        END.
        hXml:END-ELEMENT("cac:TaxTotal":u).
        hXml:START-ELEMENT("cac:LegalMonetaryTotal":u).
        Amount("cbc:LineExtensionAmount":u, dLineTotal).
        Amount("cbc:TaxExclusiveAmount":u, dNet).
        Amount("cbc:TaxInclusiveAmount":u, bFac.b-bedrag).
        IF dPrepaid NE 0 THEN Amount("cbc:PrepaidAmount":u, dPrepaid).
        Amount("cbc:PayableAmount":u, bFac.totaal).
        hXml:END-ELEMENT("cac:LegalMonetaryTotal":u).
        DO i = 1 TO iCount:
            WriteLine(bFac.TYPE, i, dBase[i], bFac.btw-reg, dRate[i]).
        END.
        hXml:END-ELEMENT(cRoot).
        hXml:END-DOCUMENT().
        FINALLY:
            IF VALID-HANDLE(hXml) THEN DELETE OBJECT hXml.
        END FINALLY.
    END METHOD.

    METHOD PUBLIC VOID ExportPeriod(INPUT pdFrom AS DATE, INPUT pdTo AS DATE, OUTPUT pmZip AS MEMPTR):
        DEFINE BUFFER bFac FOR factuur.
        DEFINE BUFFER bCompany FOR syspara.
        DEFINE VARIABLE oZip AS BoekhoudZip NO-UNDO.
        DEFINE VARIABLE oDocuments AS DocumentenBE NO-UNDO.
        DEFINE VARIABLE oRenderer AS DocumentenPdf NO-UNDO.
        DEFINE VARIABLE oPdf AS JsonObject NO-UNDO.
        DEFINE VARIABLE mXml AS MEMPTR NO-UNDO.
        DEFINE VARIABLE iCount AS INTEGER NO-UNDO.
        DEFINE VARIABLE cSellerName AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSellerStreet AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSellerPostcode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSellerCity AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSellerVat AS CHARACTER NO-UNDO.

        IF pdFrom EQ ? OR pdTo EQ ? OR pdFrom GT pdTo THEN
            UNDO, THROW NEW AppError("Kies een geldige begin- en einddatum.":u, 400).
        CheckVatBases(pdFrom, pdTo).
        ASSIGN oZip = NEW BoekhoudZip() oDocuments = NEW DocumentenBE() oRenderer = NEW DocumentenPdf().
        FOR EACH bFac NO-LOCK WHERE bFac.datum GE pdFrom AND bFac.datum LE pdTo
            AND bFac.stempel NE "O":u AND bFac.stempel NE ? AND bFac.TYPE NE ?
            BY bFac.datum BY bFac.facnr:
            IF iCount EQ 0 THEN DO:
                FIND FIRST bCompany NO-LOCK NO-ERROR.
                IF NOT AVAILABLE bCompany THEN
                    UNDO, THROW NEW AppError("De bedrijfsgegevens ontbreken.":u, 409).
                IF bCompany.naam EQ ? OR TRIM(bCompany.naam) EQ ""
                    OR bCompany.btw EQ ? OR TRIM(bCompany.btw) EQ "" THEN
                    UNDO, THROW NEW AppError("De bedrijfsnaam of het BTW-nummer ontbreekt.":u, 409).
                ASSIGN cSellerName = bCompany.naam
                       cSellerStreet = bCompany.adres
                       cSellerPostcode = bCompany.postnr
                       cSellerCity = bCompany.stad
                       cSellerVat = bCompany.btw.
            END.
            oPdf = oRenderer:Render(oDocuments:Preview("factuur":u, bFac.facnr, 0, "", "", "", "", ?)).
            Render(BUFFER bFac, cSellerName, cSellerStreet, cSellerPostcode, cSellerCity, cSellerVat,
                   oPdf, OUTPUT mXml).
            oZip:Add((IF bFac.TYPE THEN "factuur-":u ELSE "creditnota-":u) + STRING(bFac.facnr) + ".xml":u, mXml).
            SET-SIZE(mXml) = 0.
            iCount = iCount + 1.
        END.
        IF iCount EQ 0 THEN
            UNDO, THROW NEW AppError("Geen verkoopfacturen of creditnota's in deze periode.":u, 404).
        oZip:Finish(OUTPUT pmZip).
        FINALLY:
            SET-SIZE(mXml) = 0.
        END FINALLY.
    END METHOD.
END CLASS.
