USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.DocumentenPdf:

    DEFINE PRIVATE TEMP-TABLE ttText NO-UNDO
        FIELD iLine AS INTEGER
        FIELD cText AS CHARACTER
        INDEX ix IS PRIMARY UNIQUE iLine.
    DEFINE PRIVATE VARIABLE iLines AS INTEGER NO-UNDO.

    METHOD PRIVATE VOID Line(INPUT pcText AS CHARACTER):
        DEFINE VARIABLE cText AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iCut AS INTEGER NO-UNDO.
        DEFINE VARIABLE iPos AS INTEGER NO-UNDO.
        cText = IF pcText EQ ? THEN "" ELSE REPLACE(REPLACE(REPLACE(pcText, CHR(13) + CHR(10), CHR(10)), CHR(13), CHR(10)), CHR(9), " ").
        DO iPos = 1 TO NUM-ENTRIES(cText, CHR(10)):
            pcText = ENTRY(iPos, cText, CHR(10)).
            REPEAT:
                iCut = MINIMUM(96, LENGTH(pcText)).
                IF LENGTH(pcText) GT 96 AND R-INDEX(SUBSTRING(pcText, 1, 96), " ") GT 0 THEN
                    iCut = R-INDEX(SUBSTRING(pcText, 1, 96), " ").
                CREATE ttText.
                ASSIGN iLines = iLines + 1 ttText.iLine = iLines ttText.cText = SUBSTRING(pcText, 1, iCut).
                IF LENGTH(pcText) LE 96 THEN LEAVE.
                pcText = TRIM(SUBSTRING(pcText, iCut + 1)).
            END.
        END.
        IF cText EQ "" THEN DO:
            CREATE ttText.
            ASSIGN iLines = iLines + 1 ttText.iLine = iLines ttText.cText = "".
        END.
    END METHOD.

    METHOD PRIVATE INTEGER WinAnsiByte(INPUT pcChar AS CHARACTER):
        DEFINE VARIABLE cAnsi AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cRoundTrip AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iByte AS INTEGER NO-UNDO.

        iByte = ASC(pcChar).
        IF iByte GE 32 AND iByte LE 126 THEN RETURN iByte.

        cAnsi = CODEPAGE-CONVERT(pcChar, "1252":u, SESSION:CPINTERNAL) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR cAnsi EQ ? OR LENGTH(cAnsi, "RAW":u) NE 1 THEN RETURN 63.
        cRoundTrip = CODEPAGE-CONVERT(cAnsi, SESSION:CPINTERNAL, "1252":u) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR cRoundTrip EQ ?
            OR NOT COMPARE(pcChar, "EQ":u, cRoundTrip, "RAW":u) THEN RETURN 63.

        iByte = ASC(cAnsi, "1252":u, "1252":u).
        IF iByte EQ ? OR iByte LT 32 OR iByte GT 255 OR iByte EQ 127 OR iByte EQ 129 OR iByte EQ 141
            OR iByte EQ 143 OR iByte EQ 144 OR iByte EQ 157 THEN RETURN 63.
        RETURN iByte.
    END METHOD.

    METHOD PRIVATE CHARACTER PdfString(INPUT pcText AS CHARACTER):
        DEFINE VARIABLE iChar AS INTEGER NO-UNDO.
        DEFINE VARIABLE iByte AS INTEGER NO-UNDO.
        DEFINE VARIABLE cOut AS CHARACTER NO-UNDO.
        DO iChar = 1 TO LENGTH(pcText):
            iByte = WinAnsiByte(SUBSTRING(pcText, iChar, 1)).
            IF iByte GE 127 OR iByte EQ 40 OR iByte EQ 41 OR iByte EQ 92 THEN
                cOut = cOut + CHR(92) + STRING(INTEGER(TRUNCATE(iByte / 64, 0))) +
                    STRING(INTEGER(TRUNCATE((iByte MODULO 64) / 8, 0))) + STRING(iByte MODULO 8).
            ELSE cOut = cOut + CHR(iByte).
        END.
        RETURN "(" + cOut + ")".
    END METHOD.

    METHOD PRIVATE CHARACTER TextValue(INPUT poRow AS JsonObject, INPUT pcKey AS CHARACTER):
        RETURN IF NOT poRow:Has(pcKey) OR poRow:IsNull(pcKey) THEN "" ELSE poRow:GetCharacter(pcKey).
    END METHOD.

    METHOD PRIVATE CHARACTER NumberText(INPUT poRow AS JsonObject, INPUT pcKey AS CHARACTER):
        DEFINE VARIABLE cPrice AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLength AS INTEGER NO-UNDO.
        IF NOT poRow:Has(pcKey) OR poRow:IsNull(pcKey) THEN RETURN "".
        IF pcKey EQ "aantal":u THEN RETURN TRIM(STRING(poRow:GetDecimal(pcKey), "->>>>>>>>>>>>>9.9999":u)).
        IF pcKey EQ "prijs":u THEN DO:
            cPrice = TRIM(STRING(poRow:GetDecimal(pcKey), "->>>>>>>>>>>>>9.9999999999":u)).
            iLength = MAXIMUM(INDEX(cPrice, SESSION:NUMERIC-DECIMAL-POINT) + 2, LENGTH(RIGHT-TRIM(cPrice, "0":u))).
            RETURN SUBSTRING(cPrice, 1, iLength).
        END.
        RETURN TRIM(STRING(ROUND(poRow:GetDecimal(pcKey), 2), "->>>>>>>>>>>>>9.99":u)).
    END METHOD.

    METHOD PUBLIC JsonObject Render(INPUT poDoc AS JsonObject):
        DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE oLabels AS JsonObject NO-UNDO.
        DEFINE VARIABLE oData AS JsonObject NO-UNDO.
        DEFINE VARIABLE lcPdf AS LONGCHAR NO-UNDO.
        DEFINE VARIABLE lcXref AS LONGCHAR NO-UNDO.
        DEFINE VARIABLE lcKids AS LONGCHAR NO-UNDO.
        DEFINE VARIABLE lcBody AS LONGCHAR NO-UNDO.
        DEFINE VARIABLE cLF AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTitle AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cCurrency AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cPrice AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cUnit AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iPage AS INTEGER NO-UNDO.
        DEFINE VARIABLE iPages AS INTEGER NO-UNDO.
        DEFINE VARIABLE iObj AS INTEGER NO-UNDO.
        DEFINE VARIABLE iXref AS INTEGER NO-UNDO.
        DEFINE VARIABLE iTaal AS INTEGER NO-UNDO.
        DEFINE VARIABLE mPdf AS MEMPTR NO-UNDO.

        EMPTY TEMP-TABLE ttText.
        ASSIGN iLines = 0 cLF = CHR(10)
            iTaal = LOOKUP(poDoc:GetCharacter("taal":u), "nl,fr,en,de":u)
            oLabels = poDoc:GetJsonObject("labels":u)
            cTitle = poDoc:GetCharacter("titel":u) + " " + STRING(poDoc:GetInteger("nummer":u))
                + (IF poDoc:GetCharacter("soort":u) EQ "offerte":u THEN "-" + STRING(poDoc:GetInteger("versie":u)) ELSE "").
        Line(TextValue(poDoc, "datum":u)).
        IF TextValue(poDoc, "stempel":u) EQ "O":u THEN Line(oLabels:GetCharacter("open":u)).
        oRows = poDoc:GetJsonArray("adres":u).
        DO i = 1 TO oRows:Length:
            Line(oRows:GetCharacter(i)).
        END.
        oRows = poDoc:GetJsonArray("leveradres":u).
        IF oRows:Length GT 0 THEN Line(oLabels:GetCharacter("leveradres":u) + ":").
        DO i = 1 TO oRows:Length:
            Line(oRows:GetCharacter(i)).
        END.
        oRows = poDoc:GetJsonArray("info":u).
        DO i = 1 TO oRows:Length:
            oRow = oRows:GetJsonObject(i).
            Line(ENTRY(iTaal, oRow:GetCharacter("labels":u), "|":u) + ": " + oRow:GetCharacter("waarde":u)).
        END.
        oRows = poDoc:GetJsonArray("regels":u).
        Line("").
        DO i = 1 TO oRows:Length:
            oRow = oRows:GetJsonObject(i).
            Line(TRIM(TextValue(oRow, "artikel":u) + "  " + TextValue(oRow, "omschrijving":u))).
            cPrice = NumberText(oRow, "bedrag":u).
            IF cPrice NE "" THEN cPrice = "   " + oLabels:GetCharacter(
                IF oRow:GetCharacter("type":u) EQ "betaling":u THEN "saldo":u ELSE "bedrag":u) +
                ": " + cPrice + " " + TextValue(oRow, "munt":u).
            cUnit = NumberText(oRow, "prijs":u).
            IF cUnit NE "" THEN cPrice = "   " + oLabels:GetCharacter("eenheidsprijs":u) + ": " +
                cUnit + " " + TextValue(oRow, "munt":u) + cPrice.
            IF NumberText(oRow, "aantal":u) NE "" OR cPrice NE "" THEN
                Line("  " + (IF NumberText(oRow, "aantal":u) EQ "" THEN "" ELSE oLabels:GetCharacter("aantal":u)
                    + ": " + NumberText(oRow, "aantal":u)) + cPrice).
        END.
        IF poDoc:Has("bedragen":u) THEN DO:
            oRow = poDoc:GetJsonObject("bedragen":u).
            cCurrency = TextValue(oRow, "munt":u).
            Line("").
            IF TextValue(poDoc, "prijsBasis":u) NE "inclusief-btw":u THEN DO:
                IF NOT oRow:IsNull("netto":u) THEN Line(oLabels:GetCharacter("netto":u) + ": " + NumberText(oRow, "netto":u) + " " + cCurrency).
                IF NumberText(oRow, "recupel":u) NE "" THEN
                    Line(oLabels:GetCharacter("recupel":u) + ": " + NumberText(oRow, "recupel":u) + " " + cCurrency).
                IF NOT oRow:IsNull("btw":u) THEN Line(oLabels:GetCharacter("btw":u) + ": " + NumberText(oRow, "btw":u) + " " + cCurrency).
            END.
            IF NOT oRow:IsNull("inclusiefBtw":u) THEN
                Line(oLabels:GetCharacter("inclusiefBtw":u) + ": " + NumberText(oRow, "inclusiefBtw":u) + " " + cCurrency).
            IF oRow:Has("voorschot":u) THEN DO:
                Line(oLabels:GetCharacter("voorschot":u) + ": " + NumberText(oRow, "voorschot":u) + " " + cCurrency).
                IF NOT oRow:IsNull("teBetalen":u) THEN
                    Line(oLabels:GetCharacter("teBetalen":u) + ": " + NumberText(oRow, "teBetalen":u) + " " + cCurrency).
            END.
        END.
        oRows = poDoc:GetJsonArray("ontbrekendeV12Layouts":u).
        IF oRows:Length GT 0 THEN Line(oLabels:GetCharacter("layout":u) + ":").
        DO i = 1 TO oRows:Length:
            Line(oRows:GetCharacter(i)).
        END.

        ASSIGN iPages = MAXIMUM(1, INTEGER(TRUNCATE((iLines + 49) / 50, 0)))
            lcPdf = "%PDF-1.4" + cLF
            lcKids = ""
            lcXref = "0000000000 65535 f " + cLF.
        DO iPage = 1 TO iPages:
            lcKids = lcKids + STRING(2 * iPage + 2) + " 0 R ".
        END.
        ObjectText(1, "<< /Type /Catalog /Pages 2 0 R >>", INPUT-OUTPUT lcPdf, INPUT-OUTPUT lcXref).
        ObjectText(2, "<< /Type /Pages /Count " + STRING(iPages) + " /Kids [" + lcKids + "] >>",
            INPUT-OUTPUT lcPdf, INPUT-OUTPUT lcXref).
        ObjectText(3, "<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>",
            INPUT-OUTPUT lcPdf, INPUT-OUTPUT lcXref).
        DO iPage = 1 TO iPages:
            iObj = 2 * iPage + 2.
            ObjectText(iObj, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] " +
                "/Resources << /Font << /F1 3 0 R >> >> /Contents " + STRING(iObj + 1) + " 0 R >>",
                INPUT-OUTPUT lcPdf, INPUT-OUTPUT lcXref).
            lcBody = (IF poDoc:GetCharacter("merk":u) EQ "nomaled":u THEN "0.08 0.30 0.44 rg " ELSE "0 g ") +
                "BT /F1 15 Tf 36 802 Td " +
                PdfString(IF poDoc:GetCharacter("merk":u) EQ "nomaled":u THEN "Nomaled" ELSE "Lichthuis") +
                " Tj 0 -23 Td " + PdfString(cTitle) + " Tj ET 0 g" + cLF +
                "BT /F1 9 Tf 14 TL 36 751 Td" + cLF.
            FOR EACH ttText WHERE ttText.iLine GT (iPage - 1) * 50 AND ttText.iLine LE iPage * 50 BY ttText.iLine:
                lcBody = lcBody + PdfString(ttText.cText) + " Tj T*" + cLF.
            END.
            lcBody = lcBody + "ET" + cLF + "BT /F1 9 Tf 36 32 Td (" +
                STRING(iPage) + "/" + STRING(iPages) + ") Tj ET" + cLF.
            ObjectText(iObj + 1, "<< /Length " + STRING(LENGTH(lcBody)) + " >>" + cLF +
                "stream" + cLF + lcBody + "endstream", INPUT-OUTPUT lcPdf, INPUT-OUTPUT lcXref).
        END.
        ASSIGN iXref = LENGTH(lcPdf)
            lcPdf = lcPdf + "xref" + cLF + "0 " + STRING(iObj + 2) + cLF + lcXref +
                "trailer" + cLF + "<< /Size " + STRING(iObj + 2) + " /Root 1 0 R >>" + cLF +
                "startxref" + cLF + STRING(iXref) + cLF + "%%EOF" + cLF.
        COPY-LOB FROM lcPdf TO mPdf.
        oData = NEW JsonObject().
        oData:Add("mediaType":u, "application/pdf":u).
        oData:Add("bestandsnaam":u, (IF poDoc:Has("rappel":u) THEN "rappel-":u ELSE "") +
            poDoc:GetCharacter("soort":u) + "-" + STRING(poDoc:GetInteger("nummer":u)) +
            (IF poDoc:GetCharacter("soort":u) EQ "offerte":u THEN "-" + STRING(poDoc:GetInteger("versie":u)) ELSE "") + ".pdf":u).
        oData:Add("base64":u, BASE64-ENCODE(mPdf)).
        RETURN oData.
        FINALLY:
            SET-SIZE(mPdf) = 0.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE VOID ObjectText(INPUT piNummer AS INTEGER, INPUT plcBody AS LONGCHAR,
            INPUT-OUTPUT plcPdf AS LONGCHAR, INPUT-OUTPUT plcXref AS LONGCHAR):
        plcXref = plcXref + STRING(LENGTH(plcPdf), "9999999999":u) + " 00000 n " + CHR(10).
        plcPdf = plcPdf + STRING(piNummer) + " 0 obj" + CHR(10) + plcBody + CHR(10) + "endobj" + CHR(10).
    END METHOD.

END CLASS.
