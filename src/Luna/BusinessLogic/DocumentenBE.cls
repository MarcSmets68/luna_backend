USING Luna.BusinessLogic.OrderbevestigingPrintTotals.
USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.DocumentenBE:

    DEFINE PRIVATE VARIABLE oRegels AS JsonArray NO-UNDO.
    DEFINE PRIVATE VARIABLE lMetPrijs AS LOGICAL NO-UNDO.

    METHOD PRIVATE VOID BonRowsAndTotals(BUFFER pbBon FOR bon,
            OUTPUT pdNetto AS DECIMAL, OUTPUT pdRecupel AS DECIMAL,
            OUTPUT pdBtw AS DECIMAL, OUTPUT pdTotaal AS DECIMAL):
        DEFINE VARIABLE oTotals AS OrderbevestigingPrintTotals NO-UNDO.
        DEFINE VARIABLE lBtw AS LOGICAL NO-UNDO.
        DEFINE VARIABLE dTarief AS DECIMAL NO-UNDO.
        DEFINE BUFFER bBtwReg FOR btw-regime.
        DEFINE BUFFER bBtwKode FOR btw-kode.

        IF lMetPrijs AND pbBon.munt NE ? AND pbBon.munt NE "" AND pbBon.stempel EQ "O":u THEN DO:
            FIND bBtwReg NO-LOCK WHERE bBtwReg.kode EQ pbBon.btw-reg NO-ERROR.
            IF NOT AVAILABLE bBtwReg THEN
                UNDO, THROW NEW AppError("Onbekend BTW-regime op de bon.":u, 409).
            ASSIGN lBtw = bBtwReg.sw1 EQ TRUE
                   oTotals = NEW OrderbevestigingPrintTotals(lBtw, pbBon.korting).
        END.
        ELSE ASSIGN pdNetto = pbBon.n-bedrag pdRecupel = pbBon.recupel-bedrag
                    pdBtw = pbBon.tot-btw pdTotaal = pbBon.b-bedrag.
        FOR EACH bonlijn NO-LOCK WHERE bonlijn.bonnr EQ pbBon.bonnr BY bonlijn.lijnnr:
            AddRow(IF bonlijn.kolomtitel THEN "titel":u ELSE IF bonlijn.infolijn THEN "info":u
                ELSE IF bonlijn.subtotaal THEN "subtotaal":u ELSE "artikel":u,
                bonlijn.lijnnr, bonlijn.artnr, bonlijn.omschr, bonlijn.aantal, bonlijn.vprijs, bonlijn.bedrag, pbBon.munt).
            IF VALID-OBJECT(oTotals) THEN DO:
                dTarief = ?.
                IF lBtw AND bonlijn.bedrag + bonlijn.totaal-recupel NE 0 THEN DO:
                    FIND bBtwKode NO-LOCK WHERE bBtwKode.kode EQ bonlijn.btw-kode NO-ERROR.
                    IF AVAILABLE bBtwKode THEN dTarief = bBtwKode.btw.
                END.
                oTotals:AddLine(bonlijn.bedrag, bonlijn.totaal-recupel, bonlijn.btw-kode, dTarief).
            END.
        END.
        IF VALID-OBJECT(oTotals) THEN
            oTotals:GetTotals(OUTPUT pdNetto, OUTPUT pdRecupel, OUTPUT pdBtw, OUTPUT pdTotaal).

        FINALLY:
            IF VALID-OBJECT(oTotals) THEN DELETE OBJECT oTotals.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE VOID AddWorkItem(INPUT poItems AS JsonArray, INPUT pcSoort AS CHARACTER,
            INPUT piNummer AS INTEGER, INPUT piVersie AS INTEGER, INPUT pcCode AS CHARACTER):
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        oItem = NEW JsonObject().
        oItem:Add("soort":u, pcSoort).
        oItem:Add("nummer":u, piNummer).
        oItem:Add("versie":u, piVersie).
        oItem:Add("code":u, pcCode).
        oItem:Add("stempel":u, "O":u).
        poItems:Add(oItem).
    END METHOD.

    METHOD PUBLIC JsonObject Werklijst(INPUT pcSoort AS CHARACTER, INPUT piNaNummer AS INTEGER,
            INPUT piNaVersie AS INTEGER, INPUT piLimit AS INTEGER):
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oData AS JsonObject NO-UNDO.
        DEFINE VARIABLE lMeer AS LOGICAL NO-UNDO.
        IF LOOKUP(pcSoort, "offerte,orderbevestiging,verzendnota,factuur,leveranciersbestelling":u) EQ 0 THEN
            UNDO, THROW NEW AppError("Dit documenttype staat niet op de werklijst.":u, 400).
        oItems = NEW JsonArray().
        IF pcSoort EQ "offerte":u THEN
        FOR EACH offerte NO-LOCK WHERE offerte.stempel EQ "O":u AND
            (offerte.offnr GT piNaNummer OR (offerte.offnr EQ piNaNummer AND offerte.versie GT piNaVersie))
            BY offerte.offnr BY offerte.versie:
            IF oItems:Length GE piLimit THEN DO:
                lMeer = TRUE.
                LEAVE.
            END.
            AddWorkItem(oItems, pcSoort, offerte.offnr, offerte.versie, "OFF":u).
        END.
        IF pcSoort EQ "orderbevestiging":u THEN
        FOR EACH bon NO-LOCK WHERE bon.stempel EQ "O":u AND
            (bon.bonnr GT piNaNummer)
            BY bon.bonnr:
            IF oItems:Length GE piLimit THEN DO:
                lMeer = TRUE.
                LEAVE.
            END.
            AddWorkItem(oItems, pcSoort, bon.bonnr, 0, "BON":u).
        END.
        IF pcSoort EQ "verzendnota":u THEN
        FOR EACH pakbon NO-LOCK WHERE pakbon.stempel EQ "O":u AND
            (pakbon.paknr GT piNaNummer)
            BY pakbon.paknr:
            IF oItems:Length GE piLimit THEN DO:
                lMeer = TRUE.
                LEAVE.
            END.
            AddWorkItem(oItems, pcSoort, pakbon.paknr, 0, "VZN":u).
        END.
        IF pcSoort EQ "factuur":u THEN
        FOR EACH factuur NO-LOCK WHERE factuur.stempel EQ "O":u AND
            (factuur.facnr GT piNaNummer)
            BY factuur.facnr:
            IF oItems:Length GE piLimit THEN DO:
                lMeer = TRUE.
                LEAVE.
            END.
            AddWorkItem(oItems, pcSoort, factuur.facnr, 0, IF factuur.TYPE EQ FALSE THEN "CRE":u ELSE "FAC":u).
        END.
        IF pcSoort EQ "leveranciersbestelling":u THEN
        FOR EACH order NO-LOCK WHERE order.stempel EQ "O":u AND
            (order.ordnr GT piNaNummer)
            BY order.ordnr:
            IF oItems:Length GE piLimit THEN DO:
                lMeer = TRUE.
                LEAVE.
            END.
            AddWorkItem(oItems, pcSoort, order.ordnr, 0, "ORD":u).
        END.
        oData = NEW JsonObject().
        oData:Add("items":u, oItems).
        oData:Add("hasMore":u, lMeer).
        RETURN oData.
    END METHOD.

    METHOD PRIVATE VOID AddText(INPUT poInfo AS JsonArray, INPUT pcLabels AS CHARACTER, INPUT pcValue AS CHARACTER):
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        IF pcValue EQ ? OR TRIM(pcValue) EQ "" THEN RETURN.
        oItem = NEW JsonObject().
        oItem:Add("labels":u, pcLabels).
        oItem:Add("waarde":u, pcValue).
        poInfo:Add(oItem).
    END METHOD.

    METHOD PRIVATE VOID Address(INPUT poAdres AS JsonArray, INPUT pcNaam AS CHARACTER,
            INPUT pcNaam1 AS CHARACTER, INPUT pcStraat AS CHARACTER, INPUT pcPost AS CHARACTER,
            INPUT pcStad AS CHARACTER, INPUT pcLand AS CHARACTER):
        IF pcNaam NE ? AND pcNaam NE "" THEN poAdres:Add(pcNaam).
        IF pcNaam1 NE ? AND pcNaam1 NE "" THEN poAdres:Add(pcNaam1).
        IF pcStraat NE ? AND pcStraat NE "" THEN poAdres:Add(pcStraat).
        IF (pcPost NE ? AND pcPost NE "") OR (pcStad NE ? AND pcStad NE "") THEN
            poAdres:Add(TRIM((IF pcPost EQ ? THEN "" ELSE pcPost) + " " + (IF pcStad EQ ? THEN "" ELSE pcStad))).
        IF pcLand NE ? AND pcLand NE "" THEN poAdres:Add(pcLand).
    END METHOD.

    METHOD PRIVATE VOID ApplyPriceDefault(INPUT pcPrintCode AS CHARACTER, INPUT pcPrijs AS CHARACTER,
            INPUT plDefault AS LOGICAL):
        DEFINE BUFFER bPrint FOR sysprint.
        lMetPrijs = plDefault.
        IF pcPrijs NE "" THEN lMetPrijs = pcPrijs EQ "met":u.
        ELSE IF pcPrintCode NE "" THEN DO:
            FIND FIRST bPrint NO-LOCK WHERE bPrint.kode EQ pcPrintCode NO-ERROR.
            IF AVAILABLE bPrint AND bPrint.swPrijs NE ? THEN lMetPrijs = bPrint.swPrijs.
        END.
    END METHOD.

    METHOD PRIVATE VOID AddRow(INPUT pcType AS CHARACTER, INPUT piLijn AS INTEGER,
            INPUT pcArt AS CHARACTER, INPUT pcTekst AS CHARACTER, INPUT pdAantal AS DECIMAL,
            INPUT pdPrijs AS DECIMAL, INPUT pdBedrag AS DECIMAL, INPUT pcMunt AS CHARACTER):
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        IF oRegels:Length GE 1500 THEN
            UNDO, THROW NEW AppError("Dit document heeft meer dan 1500 regels.":u, 422).
        oRow = NEW JsonObject().
        oRow:Add("type":u, pcType).
        oRow:Add("lijn":u, piLijn).
        oRow:Add("artikel":u, IF pcArt EQ ? THEN "" ELSE pcArt).
        oRow:Add("omschrijving":u, IF pcTekst EQ ? THEN "" ELSE pcTekst).
        oRow:Add("aantal":u, pdAantal).
        IF lMetPrijs THEN DO:
            oRow:Add("prijs":u, pdPrijs).
            oRow:Add("bedrag":u, pdBedrag).
            oRow:Add("munt":u, pcMunt).
        END.
        oRegels:Add(oRow).
    END METHOD.

    METHOD PUBLIC JsonObject Preview(INPUT pcSoort AS CHARACTER, INPUT piNummer AS INTEGER,
            INPUT piVersie AS INTEGER, INPUT pcMerk AS CHARACTER, INPUT pcTaal AS CHARACTER,
            INPUT pcPrijs AS CHARACTER, INPUT pcPrijsBasis AS CHARACTER, INPUT piRappelDagen AS INTEGER):
        DEFINE VARIABLE oData AS JsonObject NO-UNDO.
        DEFINE VARIABLE oAdres AS JsonArray NO-UNDO.
        DEFINE VARIABLE oLeveradres AS JsonArray NO-UNDO.
        DEFINE VARIABLE oInfo AS JsonArray NO-UNDO.
        DEFINE VARIABLE oWaarschuwingen AS JsonArray NO-UNDO.
        DEFINE VARIABLE oBedragen AS JsonObject NO-UNDO.
        DEFINE VARIABLE oLabels AS JsonObject NO-UNDO.
        DEFINE VARIABLE cTitels AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTaal AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cStempel AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cMerk AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cPrintCode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cMunt AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dDatum AS DATE NO-UNDO.
        DEFINE VARIABLE dNetto AS DECIMAL NO-UNDO INITIAL ?.
        DEFINE VARIABLE dRecupel AS DECIMAL NO-UNDO INITIAL ?.
        DEFINE VARIABLE dBtw AS DECIMAL NO-UNDO INITIAL ?.
        DEFINE VARIABLE dTotaal AS DECIMAL NO-UNDO INITIAL ?.
        DEFINE VARIABLE dVoorschot AS DECIMAL NO-UNDO INITIAL ?.
        DEFINE VARIABLE dTeBetalen AS DECIMAL NO-UNDO INITIAL ?.
        DEFINE VARIABLE lNomaled AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lCompanyNoma AS LOGICAL NO-UNDO.
        DEFINE VARIABLE iTaal AS INTEGER NO-UNDO.

        IF (pcMerk NE "" AND LOOKUP(pcMerk, "lichthuis,nomaled":u) EQ 0)
            OR (pcTaal NE "" AND LOOKUP(pcTaal, "nl,fr,en,de":u) EQ 0)
            OR (pcPrijs NE "" AND LOOKUP(pcPrijs, "met,zonder":u) EQ 0)
            OR (pcPrijsBasis NE "" AND LOOKUP(pcPrijsBasis, "netto,inclusief-btw":u) EQ 0) THEN
            UNDO, THROW NEW AppError("Ongeldige layoutoptie.":u, 400).
        IF piNummer LE 0 OR piVersie LT 0 OR (pcSoort NE "offerte":u AND piVersie NE 0) THEN
            UNDO, THROW NEW AppError("Ongeldige documentsleutel.":u, 400).

        ASSIGN oAdres = NEW JsonArray() oLeveradres = NEW JsonArray()
               oInfo = NEW JsonArray() oRegels = NEW JsonArray() oWaarschuwingen = NEW JsonArray().
        FIND FIRST syspara NO-LOCK NO-ERROR.
        IF AVAILABLE syspara THEN lCompanyNoma = syspara.swNomaled EQ TRUE OR syspara.klant EQ "Nomaled":u.

        CASE pcSoort:
            WHEN "offerte":u THEN DO:
                FIND FIRST offerte NO-LOCK WHERE offerte.offnr EQ piNummer AND offerte.versie EQ piVersie NO-ERROR.
                IF NOT AVAILABLE offerte THEN UNDO, THROW NEW AppError("Document niet gevonden.":u, 404).
                ASSIGN
                    cTitels = "Offerte|Offre|Quotation|Angebot":u
                    cTaal = offerte.taal
                    lNomaled = offerte.swNomaled
                    cStempel = offerte.stempel
                    dDatum = offerte.datum
                    cMunt = offerte.munt
                    dNetto = offerte.n-bedrag - offerte.tot-korting
                    dTotaal = offerte.b-bedrag
                    dBtw = offerte.tot-btw.
                Address(oAdres, offerte.naam, offerte.naam1, offerte.adres, offerte.postnr, offerte.stad, offerte.land).
                Address(oLeveradres, offerte.lnaam, offerte.lnaam1, offerte.ladres, offerte.lpostnr, offerte.lstad, "").
                AddText(oInfo, "Referentie|Référence|Reference|Referenz":u, offerte.u-ref).
                AddText(oInfo, "Opmerking|Remarque|Note|Bemerkung":u, offerte.opm).
                ApplyPriceDefault("", pcPrijs, TRUE).
                FOR EACH offlijn NO-LOCK WHERE offlijn.offnr EQ piNummer AND offlijn.versie EQ piVersie BY offlijn.lijnnr:
                    AddRow(IF offlijn.kolomtitel THEN "titel":u ELSE IF offlijn.infolijn THEN "info":u
                        ELSE IF offlijn.subtotaal THEN "subtotaal":u ELSE "artikel":u,
                        offlijn.lijnnr, offlijn.artnr, IF offlijn.omschr-off NE "" AND offlijn.omschr-off NE ?
                            THEN offlijn.omschr-off ELSE offlijn.omschr, offlijn.aantal, offlijn.vprijs, offlijn.bedrag, cMunt).
                END.
            END.
            WHEN "orderbevestiging":u THEN DO:
                FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ piNummer NO-ERROR.
                IF NOT AVAILABLE bon THEN UNDO, THROW NEW AppError("Document niet gevonden.":u, 404).
                ASSIGN
                    cTitels = "Orderbevestiging|Confirmation de commande|Order confirmation|Auftragsbestätigung":u
                    cTaal = bon.taal
                    lNomaled = bon.swNomaled
                    cStempel = bon.stempel
                    dDatum = bon.datum
                    cPrintCode = "Bon":u
                    cMunt = bon.munt.
                Address(oAdres, bon.naam, bon.naam1, bon.adres, bon.postnr, bon.stad, bon.land).
                Address(oLeveradres, bon.lnaam, bon.lnaam1, bon.ladres, bon.lpostnr, bon.lstad, "").
                AddText(oInfo, "Referentie|Référence|Reference|Referenz":u, bon.u-ref).
                AddText(oInfo, "Opmerking|Remarque|Note|Bemerkung":u, bon.opm).
                ApplyPriceDefault(cPrintCode, pcPrijs, pcSoort NE "verzendnota":u).
                BonRowsAndTotals(BUFFER bon, OUTPUT dNetto, OUTPUT dRecupel, OUTPUT dBtw, OUTPUT dTotaal).
            END.
            WHEN "verzendnota":u THEN DO:
                FIND FIRST pakbon NO-LOCK WHERE pakbon.paknr EQ piNummer NO-ERROR.
                IF NOT AVAILABLE pakbon THEN UNDO, THROW NEW AppError("Document niet gevonden.":u, 404).
                ASSIGN
                    cTitels = "Verzendnota|Note d’expédition|Dispatch note|Versandanzeige":u
                    cTaal = pakbon.taal
                    lNomaled = pakbon.swNomaled
                    cStempel = pakbon.stempel
                    dDatum = pakbon.datum
                    cPrintCode = "Pakbon":u
                    cMunt = pakbon.munt
                    dNetto = pakbon.n-bedrag - pakbon.kort-bedrag
                    dTotaal = pakbon.b-bedrag
                    dVoorschot = pakbon.voorschot
                    dTeBetalen = pakbon.b-bedrag - pakbon.voorschot
                    dBtw = pakbon.tot-btw.
                Address(oAdres, pakbon.naam, pakbon.naam1, pakbon.adres, pakbon.postnr, pakbon.stad, pakbon.land).
                Address(oLeveradres, pakbon.lnaam, pakbon.lnaam1, pakbon.ladres, pakbon.lpostnr, pakbon.lstad, "").
                AddText(oInfo, "Referentie|Référence|Reference|Referenz":u, pakbon.u-ref).
                AddText(oInfo, "Opmerking|Remarque|Note|Bemerkung":u, pakbon.opm).
                ApplyPriceDefault(cPrintCode, pcPrijs, pcSoort NE "verzendnota":u).
                FOR EACH paklijn NO-LOCK WHERE paklijn.paknr EQ piNummer BY paklijn.lijnnr:
                    AddRow(IF paklijn.kolomtitel THEN "titel":u ELSE IF paklijn.infolijn THEN "info":u
                        ELSE IF paklijn.subtotaal THEN "subtotaal":u ELSE "artikel":u,
                        paklijn.lijnnr, paklijn.artnr, paklijn.omschr, paklijn.aantal, paklijn.vprijs, paklijn.bedrag, cMunt).
                END.
            END.
            WHEN "proforma":u THEN DO:
                FIND FIRST proforma NO-LOCK WHERE proforma.facnr EQ piNummer NO-ERROR.
                IF NOT AVAILABLE proforma THEN UNDO, THROW NEW AppError("Document niet gevonden.":u, 404).
                ASSIGN
                    cTitels = "Proforma|Pro forma|Pro forma invoice|Proformarechnung":u
                    cTaal = proforma.taal
                    lNomaled = proforma.swNomaled
                    cStempel = proforma.stempel
                    dDatum = proforma.datum
                    cPrintCode = "Proforma":u
                    cMunt = proforma.munt
                    dNetto = proforma.n-bedrag
                    dRecupel = proforma.recupel-bedrag
                    dTotaal = proforma.b-bedrag
                    dVoorschot = proforma.voorschot
                    dTeBetalen = proforma.totaal
                    dBtw = proforma.tot-btw.
                Address(oAdres, proforma.naam, proforma.naam1, proforma.adres, proforma.postnr, proforma.stad, proforma.land).
                Address(oLeveradres, proforma.lnaam, proforma.lnaam1, proforma.ladres, proforma.lpostnr, proforma.lstad, "").
                AddText(oInfo, "Referentie|Référence|Reference|Referenz":u, proforma.u-ref).
                AddText(oInfo, "Opmerking|Remarque|Note|Bemerkung":u, proforma.opm).
                AddText(oInfo, "Vervaldatum|Échéance|Due date|Fälligkeit":u, ISO-DATE(proforma.vervaldat)).
                ApplyPriceDefault(cPrintCode, pcPrijs, pcSoort NE "verzendnota":u).
                FOR EACH proflijn NO-LOCK WHERE proflijn.facnr EQ piNummer BY proflijn.lijnnr:
                    AddRow(IF proflijn.kolomtitel THEN "titel":u ELSE IF proflijn.infolijn THEN "info":u
                        ELSE IF proflijn.subtotaal THEN "subtotaal":u ELSE "artikel":u,
                        proflijn.lijnnr, proflijn.artnr, proflijn.omschr, proflijn.aantal, proflijn.vprijs, proflijn.bedrag, cMunt).
                END.
            END.
            WHEN "factuur":u THEN DO:
                FIND FIRST factuur NO-LOCK WHERE factuur.facnr EQ piNummer NO-ERROR.
                IF NOT AVAILABLE factuur THEN UNDO, THROW NEW AppError("Document niet gevonden.":u, 404).
                ASSIGN
                    cTitels = IF factuur.TYPE EQ FALSE THEN "Creditnota|Note de crédit|Credit note|Gutschrift":u ELSE "Factuur|Facture|Invoice|Rechnung":u
                    cTaal = factuur.taal
                    lNomaled = factuur.swNomaled
                    cStempel = factuur.stempel
                    dDatum = factuur.datum
                    cMunt = factuur.munt
                    dNetto = factuur.n-bedrag
                    dRecupel = factuur.recupel-bedrag
                    dTotaal = factuur.b-bedrag
                    dVoorschot = factuur.voorschot
                    dTeBetalen = factuur.totaal
                    dBtw = factuur.tot-btw.
                Address(oAdres, factuur.naam, factuur.naam1, factuur.adres, factuur.postnr, factuur.stad, factuur.land).
                Address(oLeveradres, factuur.lnaam, factuur.lnaam1, factuur.ladres, factuur.lpostnr, factuur.lstad, "").
                AddText(oInfo, "Referentie|Référence|Reference|Referenz":u, factuur.u-ref).
                AddText(oInfo, "Opmerking|Remarque|Note|Bemerkung":u, factuur.opm).
                AddText(oInfo, "Vervaldatum|Échéance|Due date|Fälligkeit":u, ISO-DATE(factuur.vervaldat)).
                ApplyPriceDefault("", pcPrijs, TRUE).
                FOR EACH faclijn NO-LOCK WHERE faclijn.facnr EQ piNummer BY faclijn.lijnnr:
                    AddRow(IF faclijn.kolomtitel THEN "titel":u ELSE IF faclijn.infolijn THEN "info":u
                        ELSE IF faclijn.subtotaal THEN "subtotaal":u ELSE "artikel":u,
                        faclijn.lijnnr, faclijn.artnr, faclijn.omschr, faclijn.aantal, faclijn.vprijs, faclijn.bedrag, cMunt).
                END.
            END.
            WHEN "leveranciersbestelling":u THEN DO:
                FIND FIRST order NO-LOCK WHERE order.ordnr EQ piNummer NO-ERROR.
                IF NOT AVAILABLE order THEN UNDO, THROW NEW AppError("Document niet gevonden.":u, 404).
                ASSIGN
                    cTitels = "Leveranciersbestelling|Commande fournisseur|Purchase order|Bestellung":u
                    cTaal = order.taal
                    lNomaled = lCompanyNoma
                    cStempel = order.stempel
                    dDatum = order.datum
                    cPrintCode = "Order":u
                    cMunt = order.munt
                    dNetto = order.n-bedrag - order.kort-bedrag.
                Address(oAdres, order.naam, order.naam1, order.adres, order.postnr, order.stad, order.land).
                Address(oLeveradres, order.lnaam, order.lnaam1, order.ladres, order.lpostnr, order.lstad, "").
                AddText(oInfo, "Referentie|Référence|Reference|Referenz":u, order.u-ref).
                AddText(oInfo, "Opmerking|Remarque|Note|Bemerkung":u, order.opm).
                ApplyPriceDefault(cPrintCode, pcPrijs, pcSoort NE "verzendnota":u).
                FOR EACH ordlijn NO-LOCK WHERE ordlijn.ordnr EQ piNummer BY ordlijn.lijnnr:
                    AddRow("artikel":u,
                        ordlijn.lijnnr, ordlijn.artnr, ordlijn.omschr, ordlijn.aantal, ordlijn.vprijs, ordlijn.bedrag, cMunt).
                END.
            END.
            WHEN "aflevernota":u THEN DO:
                FIND FIRST levering NO-LOCK WHERE levering.bonnr EQ piNummer NO-ERROR.
                IF NOT AVAILABLE levering THEN UNDO, THROW NEW AppError("Document niet gevonden.":u, 404).
                FIND FIRST klant NO-LOCK WHERE klant.klnr EQ levering.klnr NO-ERROR.
                ASSIGN cTitels = "Aflevernota|Bon de livraison|Delivery receipt|Lieferschein":u
                       cTaal = levering.taal cStempel = levering.stempel dDatum = levering.datum
                       lNomaled = IF AVAILABLE klant THEN klant.swNomaled ELSE lCompanyNoma.
                Address(oAdres, levering.naam, levering.naam1, levering.adres, levering.postnr, levering.stad, "").
                AddText(oInfo, "Referentie|Référence|Reference|Referenz":u, levering.referentie).
                AddText(oInfo, "Opmerking|Remarque|Note|Bemerkung":u, levering.opm).
                ApplyPriceDefault("", pcPrijs, FALSE).
                FOR EACH leverlijn NO-LOCK WHERE leverlijn.bonnr EQ piNummer BY leverlijn.lijnnr:
                    AddRow("document":u, leverlijn.lijnnr, "",
                        (IF leverlijn.swProforma EQ TRUE THEN "PRO":u ELSE IF leverlijn.paknr GT 0
                            THEN "VZN":u ELSE "FAC":u) + " " +
                        STRING(IF leverlijn.swProforma NE TRUE AND leverlijn.paknr GT 0 THEN leverlijn.paknr ELSE leverlijn.facnr),
                        ?, ?, leverlijn.b-bedrag, leverlijn.munt).
                END.
            END.
            WHEN "aanmaning":u THEN DO:
                FIND FIRST klant NO-LOCK WHERE klant.klnr EQ piNummer NO-ERROR.
                IF NOT AVAILABLE klant THEN UNDO, THROW NEW AppError("Document niet gevonden.":u, 404).
                ASSIGN cTitels = "Aanmaning|Rappel de paiement|Payment reminder|Zahlungserinnerung":u
                       cTaal = klant.taal lNomaled = klant.swNomaled.
                Address(oAdres, klant.naam, klant.naam1, klant.adres, klant.postnr, klant.stad, klant.land).
                ApplyPriceDefault("", pcPrijs, TRUE).
                FOR EACH betaal NO-LOCK WHERE betaal.klnr EQ piNummer AND betaal.swBetaald EQ FALSE
                    BY betaal.vervaldat BY betaal.facnr:
                    AddRow("betaling":u, betaal.facnr, STRING(betaal.facnr), ISO-DATE(betaal.vervaldat),
                        ?, ?, betaal.saldo, betaal.munt).
                END.
            END.
            WHEN "afkeurrapport":u THEN DO:
                FIND FIRST afkeur NO-LOCK WHERE afkeur.rapnr EQ piNummer NO-ERROR.
                IF NOT AVAILABLE afkeur THEN UNDO, THROW NEW AppError("Document niet gevonden.":u, 404).
                IF piRappelDagen NE ? AND (afkeur.stempel NE "V":u OR afkeur.stempel EQ ?
                    OR afkeur.datum-afsluiting NE ? OR afkeur.datum EQ ? OR afkeur.datum GT TODAY - piRappelDagen) THEN
                    UNDO, THROW NEW AppError("Afkeurrapport komt niet in aanmerking voor dit rappel.":u, 404).
                FIND FIRST lever NO-LOCK WHERE lever.levnr EQ afkeur.levnr NO-ERROR.
                ASSIGN cTitels = (IF piRappelDagen EQ ? THEN
                           "Afkeurrapport|Rapport de non-conformité|Rejection report|Beanstandungsbericht":u
                       ELSE "Rappel afkeurrapport|Rappel de non-conformité|Rejection report reminder|Erinnerung zur Beanstandung":u)
                       cStempel = afkeur.stempel dDatum = afkeur.datum lNomaled = lCompanyNoma
                       cTaal = IF AVAILABLE lever THEN lever.taal ELSE "N":u.
                IF AVAILABLE lever THEN Address(oAdres, afkeur.naam, lever.naam1, lever.adres, lever.postnr, lever.stad, lever.land).
                ELSE Address(oAdres, afkeur.naam, "", "", "", "", afkeur.land).
                AddText(oInfo, "Lot|Lot|Batch|Charge":u, afkeur.lot).
                AddText(oInfo, "Probleem|Problème|Issue|Problem":u, afkeur.probleem).
                AddText(oInfo, "Actie|Action|Action|Maßnahme":u, afkeur.actie-opm).
                ApplyPriceDefault("", pcPrijs, FALSE).
                AddRow("artikel":u, 1, afkeur.artnr, afkeur.omschr, afkeur.aantal, ?, ?, "").
            END.
            OTHERWISE UNDO, THROW NEW AppError("Onbekend documenttype.":u, 404).
        END CASE.

        IF pcTaal NE "" THEN cTaal = pcTaal.
        iTaal = LOOKUP(cTaal, "N,F,E,D,nl,fr,en,de":u).
        IF iTaal GT 4 THEN iTaal = iTaal - 4.
        IF iTaal EQ ? OR iTaal EQ 0 THEN iTaal = 1.
        cMerk = IF pcMerk NE "" THEN pcMerk ELSE IF lNomaled THEN "nomaled":u ELSE "lichthuis":u.

        IF pcSoort EQ "orderbevestiging":u THEN
            oWaarschuwingen:Add("bon-kort (prijs), bon-zonder-kort (prijs), bon_2-kort, bon_2-zonder-kort, bon leverdata*":u).
        IF pcSoort EQ "proforma":u THEN
            oWaarschuwingen:Add("proforma-prijs*, proforma1-prijs*":u).

        oData = NEW JsonObject().
        oData:Add("soort":u, pcSoort).
        IF piRappelDagen NE ? THEN oData:Add("rappel":u, TRUE).
        oData:Add("nummer":u, piNummer).
        oData:Add("versie":u, piVersie).
        oData:Add("titel":u, ENTRY(iTaal, cTitels, "|":u)).
        oData:Add("stempel":u, IF cStempel EQ ? THEN "" ELSE cStempel).
        oData:Add("datum":u, ISO-DATE(dDatum)).
        oData:Add("merk":u, cMerk).
        oData:Add("taal":u, ENTRY(iTaal, "nl,fr,en,de":u)).
        oData:Add("metPrijs":u, lMetPrijs).
        oData:Add("adres":u, oAdres).
        oData:Add("leveradres":u, oLeveradres).
        oData:Add("info":u, oInfo).
        oData:Add("regels":u, oRegels).
        oData:Add("ontbrekendeV12Layouts":u, oWaarschuwingen).
        oLabels = NEW JsonObject().
        oLabels:Add("leveradres":u, ENTRY(iTaal, "Leveradres|Adresse de livraison|Delivery address|Lieferadresse":u, "|":u)).
        oLabels:Add("aantal":u, ENTRY(iTaal, "Aantal|Quantité|Quantity|Menge":u, "|":u)).
        oLabels:Add("bedrag":u, ENTRY(iTaal, "Bedrag|Montant|Amount|Betrag":u, "|":u)).
        oLabels:Add("eenheidsprijs":u, ENTRY(iTaal, "Eenheidsprijs|Prix unitaire|Unit price|Stückpreis":u, "|":u)).
        oLabels:Add("open":u, SUBSTITUTE(ENTRY(iTaal, "Open document &1 niet definitief|Document ouvert &1 non définitif|Open document &1 not final|Offenes Dokument &1 nicht endgültig":u, "|":u),
            CHR(150, SESSION:CPINTERNAL, "1252":u))).
        oLabels:Add("artikel":u, ENTRY(iTaal, "Artikel|Article|Item|Artikel":u, "|":u)).
        oLabels:Add("omschrijving":u, ENTRY(iTaal, "Omschrijving|Description|Description|Beschreibung":u, "|":u)).
        oLabels:Add("factuurnummer":u, ENTRY(iTaal, "Factuurnummer|N° de facture|Invoice number|Rechnungsnummer":u, "|":u)).
        oLabels:Add("vervaldatum":u, ENTRY(iTaal, "Vervaldatum|Échéance|Due date|Fälligkeit":u, "|":u)).
        oLabels:Add("saldo":u, ENTRY(iTaal, "Openstaand saldo|Solde restant|Outstanding balance|Offener Betrag":u, "|":u)).
        oLabels:Add("netto":u, ENTRY(iTaal, "Netto|Hors TVA|Net|Netto":u, "|":u)).
        oLabels:Add("recupel":u, "Recupel":u).
        oLabels:Add("btw":u, ENTRY(iTaal, "BTW|TVA|VAT|MwSt.":u, "|":u)).
        oLabels:Add("inclusiefBtw":u, ENTRY(iTaal, "Totaal incl. btw|Total TTC|Total incl. VAT|Gesamt inkl. MwSt.":u, "|":u)).
        oLabels:Add("voorschot":u, ENTRY(iTaal, "Voorschot|Acompte|Advance payment|Anzahlung":u, "|":u)).
        oLabels:Add("teBetalen":u, ENTRY(iTaal, "Te betalen|À payer|Amount due|Zahlbetrag":u, "|":u)).
        oLabels:Add("layout":u, ENTRY(iTaal, "Ontbrekende V12-layouts|Modèles V12 manquants|Missing V12 layouts|Fehlende V12-Vorlagen":u, "|":u)).
        oData:Add("labels":u, oLabels).
        IF lMetPrijs AND cMunt NE "" AND cMunt NE ? THEN DO:
            oBedragen = NEW JsonObject().
            oBedragen:Add("munt":u, cMunt).
            oBedragen:Add("netto":u, dNetto).
            IF dRecupel NE ? AND dRecupel NE 0 THEN oBedragen:Add("recupel":u, dRecupel).
            oBedragen:Add("btw":u, dBtw).
            oBedragen:Add("inclusiefBtw":u, dTotaal).
            IF dVoorschot NE ? AND dVoorschot NE 0 THEN DO:
                oBedragen:Add("voorschot":u, dVoorschot).
                oBedragen:Add("teBetalen":u, dTeBetalen).
            END.
            oData:Add("prijsBasis":u, IF pcPrijsBasis EQ "" OR dTotaal EQ ? THEN "netto":u ELSE pcPrijsBasis).
            oData:Add("bedragen":u, oBedragen).
        END.
        RETURN oData.
    END METHOD.

END CLASS.
