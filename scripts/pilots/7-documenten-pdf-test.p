USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Luna.BusinessLogic.DocumentenPdf.
USING Luna.BusinessLogic.OrderbevestigingPrintTotals.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE oDoc AS JsonObject NO-UNDO.
DEFINE VARIABLE oAdres AS JsonArray NO-UNDO.
DEFINE VARIABLE oLabels AS JsonObject NO-UNDO.
DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
DEFINE VARIABLE oOut AS JsonObject NO-UNDO.
DEFINE VARIABLE oAgain AS JsonObject NO-UNDO.
DEFINE VARIABLE oBedragen AS JsonObject NO-UNDO.
DEFINE VARIABLE oPdf AS DocumentenPdf NO-UNDO.
DEFINE VARIABLE mBytes AS MEMPTR NO-UNDO.
DEFINE VARIABLE cPdf AS CHARACTER NO-UNDO.
DEFINE VARIABLE cFormat AS CHARACTER NO-UNDO INITIAL "->>>>>>>>>>>>>9.99".
DEFINE VARIABLE cExpected AS CHARACTER NO-UNDO.
DEFINE VARIABLE cGross AS CHARACTER NO-UNDO.
DEFINE VARIABLE i AS INTEGER NO-UNDO.
DEFINE VARIABLE iXref AS INTEGER NO-UNDO.
DEFINE VARIABLE iGross AS INTEGER NO-UNDO.
DEFINE VARIABLE lVoorschot AS LOGICAL NO-UNDO.
DEFINE VARIABLE lRecupel AS LOGICAL NO-UNDO.

ASSIGN oDoc = NEW JsonObject() oAdres = NEW JsonArray()
    oLabels = NEW JsonObject() oRows = NEW JsonArray().
oAdres:Add("Client").
oLabels:Add("open", "Document ouvert — € – “texte” 中").
oLabels:Add("aantal", "Quantité").
oLabels:Add("artikel", "Article").
oLabels:Add("bedrag", "Montant").
oLabels:Add("eenheidsprijs", "Prix unitaire").
oLabels:Add("netto", "Hors TVA").
oLabels:Add("recupel", "Recupel").
oLabels:Add("btw", "TVA").
oLabels:Add("inclusiefBtw", "Total TTC").
oLabels:Add("voorschot", "Acompte").
oLabels:Add("teBetalen", "Solde").
oDoc:Add("soort", "offerte").
oDoc:Add("nummer", 8).
oDoc:Add("versie", 2).
oDoc:Add("titel", "Offre").
oDoc:Add("datum", "2026-12-09").
oDoc:Add("merk", "nomaled").
oDoc:Add("taal", "fr").
oDoc:Add("stempel", "O").
oDoc:Add("metPrijs", FALSE).
oDoc:Add("adres", oAdres).
oDoc:Add("leveradres", NEW JsonArray()).
oDoc:Add("info", NEW JsonArray()).
oDoc:Add("regels", oRows).
oDoc:Add("ontbrekendeV12Layouts", NEW JsonArray()).
oDoc:Add("labels", oLabels).
DO i = 1 TO 52:
    oRow = NEW JsonObject().
    oRow:Add("type", "artikel").
    oRow:Add("artikel", "LED (A)").
    oRow:Add("omschrijving", "Café " + STRING(i)).
    oRow:Add("aantal", 1).
    oRows:Add(oRow).
END.
ASSIGN oPdf = NEW DocumentenPdf() oOut = oPdf:Render(oDoc) oAgain = oPdf:Render(oDoc).
IF oOut:GetCharacter("bestandsnaam") NE "offerte-8-2.pdf" OR
    oOut:GetLongchar("base64") NE oAgain:GetLongchar("base64") THEN
    UNDO, THROW NEW Progress.Lang.AppError("Filename or idempotence failed.", 0).
mBytes = BASE64-DECODE(oOut:GetLongchar("base64")).
ASSIGN cPdf = GET-STRING(mBytes, 1, GET-SIZE(mBytes)) iXref = INDEX(cPdf, "xref" + CHR(10)).
IF NOT cPdf BEGINS "%PDF-1.4" OR INDEX(cPdf, "Offre 8-2") EQ 0 OR
    INDEX(cPdf, "LED " + CHR(92) + "050A" + CHR(92) + "051") EQ 0 OR
    INDEX(cPdf, "Caf" + CHR(92) + "351") EQ 0 OR
    INDEX(cPdf, "/Count 3 ") EQ 0 OR INDEX(cPdf, "Document ouvert") EQ 0 OR
    INDEX(cPdf, "Montant") GT 0 OR iXref EQ 0 OR
    INDEX(cPdf, "startxref" + CHR(10) + STRING(iXref - 1) + CHR(10) + "%%EOF") EQ 0 THEN
    UNDO, THROW NEW Progress.Lang.AppError("PDF pages, content, price masking or offsets failed.", 0).
IF INDEX(cPdf, "(Document ouvert " + CHR(92) + "227 " + CHR(92) + "200 " + CHR(92)
    + "226 " + CHR(92) + "223texte" + CHR(92) + "224 ?)") EQ 0 THEN
    UNDO, THROW NEW Progress.Lang.AppError("PDF WinAnsi encoding or fallback failed.", 0).
SET-SIZE(mBytes) = 0.

oDoc:Remove("soort").
oDoc:Add("soort", "factuur").
oDoc:Remove("titel").
oDoc:Add("titel", "Facture").
oDoc:Remove("metPrijs").
oDoc:Add("metPrijs", TRUE).
oDoc:Remove("regels").
ASSIGN oRows = NEW JsonArray() oRow = NEW JsonObject().
oRow:Add("type", "artikel").
oRow:Add("aantal", 1.2345).
oRow:Add("prijs", 0.0425).
oRow:Add("bedrag", -3.4567).
oRow:Add("munt", "EUR").
oRows:Add(oRow).
oRow = NEW JsonObject().
oRow:Add("type", "artikel").
oRow:Add("prijs", 12.5000).
oRow:Add("munt", "EUR").
oRows:Add(oRow).
oDoc:Add("regels", oRows).
oBedragen = NEW JsonObject().
oBedragen:Add("munt", "EUR").
oBedragen:Add("netto", 90.00).
oDoc:Add("prijsBasis", "netto").
DO i = 1 TO 8:
    IF i EQ 5 THEN DO:
        oDoc:Remove("prijsBasis").
        oDoc:Add("prijsBasis", "inclusief-btw").
    END.
    ASSIGN lVoorschot = i MODULO 2 EQ 0
        lRecupel = i MODULO 4 EQ 3 OR i MODULO 4 EQ 0
        cGross = "(Total TTC: " + TRIM(STRING(IF lRecupel THEN 121.00 ELSE 108.90, cFormat)) + " EUR)"
        cExpected = IF i LE 4 THEN
            "(Hors TVA: " + TRIM(STRING(90.00, cFormat)) + " EUR) Tj T*" + CHR(10) +
            (IF lRecupel THEN "(Recupel: " + TRIM(STRING(10.00, cFormat)) + " EUR) Tj T*" + CHR(10) ELSE "") +
            "(TVA: " + TRIM(STRING(IF lRecupel THEN 21.00 ELSE 18.90, cFormat)) + " EUR) Tj T*" + CHR(10)
            ELSE "".
    IF lRecupel THEN oBedragen:Add("recupel", 10.00).
    oBedragen:Add("btw", IF lRecupel THEN 21.00 ELSE 18.90).
    oBedragen:Add("inclusiefBtw", IF lRecupel THEN 121.00 ELSE 108.90).
    cExpected = cExpected + cGross + " Tj T*" + CHR(10).
    IF lVoorschot THEN DO:
        oBedragen:Add("voorschot", 20.00).
        oBedragen:Add("teBetalen", IF lRecupel THEN 101.00 ELSE 88.90).
        cExpected = cExpected + "(Acompte: " + TRIM(STRING(20.00, cFormat)) + " EUR) Tj T*" + CHR(10) +
            "(Solde: " + TRIM(STRING(IF lRecupel THEN 101.00 ELSE 88.90, cFormat)) + " EUR) Tj T*" + CHR(10).
    END.
    oDoc:Add("bedragen", oBedragen).
    oOut = oPdf:Render(oDoc).
    oDoc:Remove("bedragen").
    mBytes = BASE64-DECODE(oOut:GetLongchar("base64")).
    ASSIGN cPdf = GET-STRING(mBytes, 1, GET-SIZE(mBytes))
        iGross = INDEX(cPdf, cGross).
    SET-SIZE(mBytes) = 0.
    IF INDEX(cPdf, " " + TRIM(STRING(1.2345, "9.9999"))
        + "   Prix unitaire: " + TRIM(STRING(0.0425, "9.9999"))
        + " EUR   Montant: " + TRIM(STRING(-3.46, cFormat)) + " EUR)") EQ 0 OR
        INDEX(cPdf, "Prix unitaire: " + TRIM(STRING(12.50, cFormat)) + " EUR)") EQ 0 THEN
        UNDO, THROW NEW Progress.Lang.AppError("PDF currency or quantity precision failed.", 0).
    IF INDEX(cPdf, cExpected) EQ 0 OR INDEX(cPdf, cGross, iGross + 1) GT 0 OR
        ((i GT 4 OR NOT lRecupel) AND INDEX(cPdf, "(Recupel: ") GT 0) OR
        (i GT 4 AND (INDEX(cPdf, "(Hors TVA: ") GT 0 OR INDEX(cPdf, "(TVA: ") GT 0)) OR
        (NOT lVoorschot AND (INDEX(cPdf, "(Acompte: ") GT 0 OR INDEX(cPdf, "(Solde: ") GT 0)) THEN
        UNDO, THROW NEW Progress.Lang.AppError("PDF totals layout failed for case " + STRING(i) + ".", 0).
    IF lVoorschot THEN DO:
        oBedragen:Remove("voorschot").
        oBedragen:Remove("teBetalen").
    END.
    IF lRecupel THEN oBedragen:Remove("recupel").
    oBedragen:Remove("btw").
    oBedragen:Remove("inclusiefBtw").
END.
RUN OpenBonTotals.
PUT UNFORMATTED "DOCUMENTEN_PDF_TEST_OK" SKIP.

PROCEDURE OpenBonTotals:
    DEFINE VARIABLE oTotals AS OrderbevestigingPrintTotals NO-UNDO.
    DEFINE VARIABLE dNet AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dLevy AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dVat AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dGross AS DECIMAL NO-UNDO.

    oDoc:Remove("soort").
    oDoc:Add("soort", "orderbevestiging").
    oDoc:Remove("titel").
    oDoc:Add("titel", "Confirmation de commande").
    oDoc:Remove("prijsBasis").
    oDoc:Add("prijsBasis", "netto").
    oDoc:Remove("regels").
    ASSIGN oRows = NEW JsonArray() oRow = NEW JsonObject().
    oRow:Add("type", "artikel").
    oRow:Add("aantal", 1).
    oRow:Add("prijs", 10).
    oRow:Add("bedrag", 0).
    oRow:Add("munt", "EUR").
    oRows:Add(oRow).
    oDoc:Add("regels", oRows).

    DO i = 1 TO 4:
        CASE i:
            WHEN 1 THEN DO:
                oTotals = NEW OrderbevestigingPrintTotals(TRUE, 0).
                oTotals:AddLine(199, 0.01, "3", 21).
                oTotals:AddLine(45, 0, "3", 21).
            END.
            WHEN 2 THEN DO:
                oTotals = NEW OrderbevestigingPrintTotals(FALSE, 0).
                oTotals:AddLine(0, 0, "3", ?).
                oTotals:AddLine(1700, 0, "3", ?).
                oTotals:AddLine(1150, 0, "3", ?).
                oTotals:AddLine(311.5, 0, "3", ?).
                oTotals:AddLine(22.5, 0, "3", ?).
            END.
            WHEN 3 THEN DO:
                oTotals = NEW OrderbevestigingPrintTotals(TRUE, 0).
                oTotals:AddLine(0, 0, "3", ?).
            END.
            WHEN 4 THEN DO:
                oTotals = NEW OrderbevestigingPrintTotals(TRUE, 10).
                oTotals:AddLine(100, 0.03, "3", 21).
                oTotals:AddLine(0.08, 0, "2", 6).
            END.
        END CASE.
        oTotals:GetTotals(OUTPUT dNet, OUTPUT dLevy, OUTPUT dVat, OUTPUT dGross).
        DELETE OBJECT oTotals.
        IF (i EQ 1 AND (dNet NE 244 OR dLevy NE 0.01 OR dVat NE 51.24 OR dGross NE 295.25))
            OR (i EQ 2 AND (dNet NE 3184 OR dLevy NE 0 OR dVat NE 0 OR dGross NE 3184))
            OR (i EQ 3 AND (dNet NE 0 OR dLevy NE 0 OR dVat NE 0 OR dGross NE 0))
            OR (i EQ 4 AND (dNet NE 90.07 OR dLevy NE 0.03 OR dVat NE 18.91 OR dGross NE 109.01)) THEN
            UNDO, THROW NEW Progress.Lang.AppError("Open order totals failed for case " + STRING(i) + ".", 0).
        ASSIGN oBedragen = NEW JsonObject().
        oBedragen:Add("munt", "EUR").
        oBedragen:Add("netto", dNet).
        IF dLevy NE 0 THEN oBedragen:Add("recupel", dLevy).
        oBedragen:Add("btw", dVat).
        oBedragen:Add("inclusiefBtw", dGross).
        oDoc:Add("bedragen", oBedragen).
        oOut = oPdf:Render(oDoc).
        oDoc:Remove("bedragen").
        mBytes = BASE64-DECODE(oOut:GetLongchar("base64")).
        cPdf = GET-STRING(mBytes, 1, GET-SIZE(mBytes)).
        SET-SIZE(mBytes) = 0.
        IF INDEX(cPdf, "(Hors TVA: " + TRIM(STRING(dNet, cFormat)) + " EUR)") EQ 0
            OR INDEX(cPdf, "(TVA: " + TRIM(STRING(dVat, cFormat)) + " EUR)") EQ 0
            OR INDEX(cPdf, "(Total TTC: " + TRIM(STRING(dGross, cFormat)) + " EUR)") EQ 0
            OR (i EQ 1 AND INDEX(cPdf, "(Recupel: " + TRIM(STRING(0.01, cFormat)) + " EUR)") EQ 0)
            OR (i EQ 3 AND INDEX(cPdf, "Prix unitaire: " + TRIM(STRING(10, cFormat)) + " EUR   Montant: "
                + TRIM(STRING(0, cFormat)) + " EUR)") EQ 0) THEN
            UNDO, THROW NEW Progress.Lang.AppError("Open order PDF failed for case " + STRING(i) + ".", 0).
    END.
END PROCEDURE.
