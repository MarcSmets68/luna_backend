USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Luna.BusinessLogic.DocumentenPdf.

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
DEFINE VARIABLE cFormat AS CHARACTER NO-UNDO INITIAL "->>>>>>>>>>>>>9.9999".
DEFINE VARIABLE cExpected AS CHARACTER NO-UNDO.
DEFINE VARIABLE cGross AS CHARACTER NO-UNDO.
DEFINE VARIABLE i AS INTEGER NO-UNDO.
DEFINE VARIABLE iXref AS INTEGER NO-UNDO.
DEFINE VARIABLE iGross AS INTEGER NO-UNDO.
DEFINE VARIABLE lVoorschot AS LOGICAL NO-UNDO.

ASSIGN oDoc = NEW JsonObject() oAdres = NEW JsonArray()
    oLabels = NEW JsonObject() oRows = NEW JsonArray().
oAdres:Add("Client").
oLabels:Add("open", "Document ouvert — € – “texte” 中").
oLabels:Add("aantal", "Quantité").
oLabels:Add("artikel", "Article").
oLabels:Add("bedrag", "Montant").
oLabels:Add("netto", "Hors TVA").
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
oDoc:Add("regels", NEW JsonArray()).
oBedragen = NEW JsonObject().
oBedragen:Add("munt", "EUR").
oBedragen:Add("netto", 90.00).
oBedragen:Add("btw", 18.90).
oBedragen:Add("inclusiefBtw", 108.90).
oDoc:Add("prijsBasis", "netto").
cGross = "(Total TTC: " + TRIM(STRING(108.90, cFormat)) + " EUR)".
DO i = 1 TO 4:
    IF i EQ 3 THEN DO:
        oDoc:Remove("prijsBasis").
        oDoc:Add("prijsBasis", "inclusief-btw").
    END.
    ASSIGN lVoorschot = i MODULO 2 EQ 0
        cExpected = IF i LE 2 THEN
            "(Hors TVA: " + TRIM(STRING(90.00, cFormat)) + " EUR) Tj T*" + CHR(10) +
            "(TVA: " + TRIM(STRING(18.90, cFormat)) + " EUR) Tj T*" + CHR(10)
            ELSE "".
    cExpected = cExpected + cGross + " Tj T*" + CHR(10).
    IF lVoorschot THEN DO:
        oBedragen:Add("voorschot", 20.00).
        oBedragen:Add("teBetalen", 88.90).
        cExpected = cExpected + "(Acompte: " + TRIM(STRING(20.00, cFormat)) + " EUR) Tj T*" + CHR(10) +
            "(Solde: " + TRIM(STRING(88.90, cFormat)) + " EUR) Tj T*" + CHR(10).
    END.
    oDoc:Add("bedragen", oBedragen).
    oOut = oPdf:Render(oDoc).
    oDoc:Remove("bedragen").
    mBytes = BASE64-DECODE(oOut:GetLongchar("base64")).
    ASSIGN cPdf = GET-STRING(mBytes, 1, GET-SIZE(mBytes))
        iGross = INDEX(cPdf, cGross).
    SET-SIZE(mBytes) = 0.
    IF INDEX(cPdf, cExpected) EQ 0 OR INDEX(cPdf, cGross, iGross + 1) GT 0 OR
        (i GT 2 AND (INDEX(cPdf, "(Hors TVA: ") GT 0 OR INDEX(cPdf, "(TVA: ") GT 0)) OR
        (NOT lVoorschot AND (INDEX(cPdf, "(Acompte: ") GT 0 OR INDEX(cPdf, "(Solde: ") GT 0)) THEN
        UNDO, THROW NEW Progress.Lang.AppError("PDF totals layout failed for case " + STRING(i) + ".", 0).
    IF lVoorschot THEN DO:
        oBedragen:Remove("voorschot").
        oBedragen:Remove("teBetalen").
    END.
END.
PUT UNFORMATTED "DOCUMENTEN_PDF_TEST_OK" SKIP.
