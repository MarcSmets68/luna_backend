USING Progress.Json.ObjectModel.ObjectModelParser.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Luna.BusinessLogic.DocumentenPdf.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE oParser AS ObjectModelParser NO-UNDO.
DEFINE VARIABLE oDoc AS JsonObject NO-UNDO.
DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
DEFINE VARIABLE oOut AS JsonObject NO-UNDO.
DEFINE VARIABLE oAgain AS JsonObject NO-UNDO.
DEFINE VARIABLE oPdf AS DocumentenPdf NO-UNDO.
DEFINE VARIABLE mBytes AS MEMPTR NO-UNDO.
DEFINE VARIABLE cPdf AS CHARACTER NO-UNDO.
DEFINE VARIABLE i AS INTEGER NO-UNDO.
DEFINE VARIABLE iXref AS INTEGER NO-UNDO.

oParser = NEW ObjectModelParser().
oDoc = CAST(oParser:Parse('{"soort":"offerte","nummer":8,"versie":2,"titel":"Offre","datum":"2026-12-09","merk":"nomaled","taal":"fr","stempel":"O","metPrijs":false,"adres":["Client"],"leveradres":[],"info":[],"regels":[],"ontbrekendeV12Layouts":[],"labels":{"open":"Document ouvert","aantal":"Quantité","artikel":"Article","bedrag":"Montant"}}'), JsonObject).
oRows = oDoc:GetJsonArray("regels").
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
SET-SIZE(mBytes) = 0.
PUT UNFORMATTED "DOCUMENTEN_PDF_TEST_OK" SKIP.
