USING Progress.Lang.AppError.
USING Progress.Lang.SysError.
USING Progress.Json.JsonError.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.LeveranciersprijslijstBE:
    DEFINE TEMP-TABLE ttRow NO-UNDO
        FIELD lineNo AS INTEGER
        FIELD sku AS CHARACTER
        FIELD issue AS CHARACTER
        FIELD selectedRow AS LOGICAL
        FIELD parts AS CHARACTER EXTENT 11 INITIAL ""
        FIELD sale AS DECIMAL
        FIELD cost AS DECIMAL
        FIELD pack AS DECIMAL
        INDEX sourceLine IS UNIQUE PRIMARY lineNo
        INDEX articleKey sku lineNo.

    DEFINE TEMP-TABLE ttSelection NO-UNDO
        FIELD lineNo AS INTEGER
        INDEX sourceLine IS UNIQUE PRIMARY lineNo.

    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        cFlag = OS-GETENV("LEVERANCIERSPRIJSLIJST_WRITES_ENABLED":u).
        RETURN cFlag NE ? AND CAPS(TRIM(cFlag)) EQ "TRUE":u.
    END METHOD.

    METHOD PUBLIC JsonObject Config(INPUT piNiveau AS INTEGER):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        oResult = NEW JsonObject().
        oResult:Add("writesEnabled":u, IsWritesEnabled()).
        oResult:Add("canCommit":u, piNiveau NE ? AND piNiveau GE 9).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject Voorzetsels(INPUT pcLevnr AS CHARACTER, INPUT pcQuery AS CHARACTER,
                                        INPUT pcAfter AS CHARACTER):
        DEFINE BUFFER bPrefix FOR lever-voorzet.
        DEFINE BUFFER bSupplier FOR lever.
        DEFINE VARIABLE iLevnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iCount AS INTEGER NO-UNDO.
        DEFINE VARIABLE cNext AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        IF pcLevnr NE "":u THEN DO:
            IF TRIM(pcLevnr, "0123456789":u) NE "":u THEN
                UNDO, THROW NEW AppError("Ongeldig leveranciersnummer.":u, 400).
            iLevnr = INTEGER(pcLevnr) NO-ERROR.
            IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iLevnr EQ ? OR iLevnr LE 0 THEN
                UNDO, THROW NEW AppError("Ongeldig leveranciersnummer.":u, 400).
        END.
        oItems = NEW JsonArray().
        FOR EACH bPrefix WHERE bPrefix.voorzetsel GT pcAfter
            AND (iLevnr EQ 0 OR bPrefix.levnr EQ iLevnr)
            NO-LOCK BY bPrefix.voorzetsel:
            FIND bSupplier WHERE bSupplier.levnr EQ bPrefix.levnr NO-LOCK NO-ERROR.
            IF NOT AVAILABLE bSupplier THEN NEXT.
            IF pcQuery NE "":u AND NOT (bPrefix.voorzetsel BEGINS pcQuery
                OR bPrefix.naam BEGINS pcQuery OR bSupplier.naam BEGINS pcQuery) THEN NEXT.
            IF iCount EQ 100 THEN LEAVE.
            oItem = NEW JsonObject().
            oItem:Add("levnr":u, bPrefix.levnr).
            oItem:Add("voorzetsel":u, bPrefix.voorzetsel).
            oItem:Add("naam":u, bSupplier.naam).
            oItem:Add("omschrijving":u, bPrefix.naam).
            oItems:Add(oItem).
            ASSIGN iCount = iCount + 1 cNext = bPrefix.voorzetsel.
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, oItems).
        oResult:Add("nextAfter":u, IF iCount EQ 100 THEN cNext ELSE "":u).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE CHARACTER Digest(INPUT plcValue AS LONGCHAR):
        RETURN STRING(HEX-ENCODE(SHA1-DIGEST(plcValue))).
    END METHOD.

    METHOD PRIVATE DECIMAL FileNumber(INPUT pcValue AS CHARACTER, INPUT piScale AS INTEGER):
        DEFINE VARIABLE cNumber AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iDot AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iDigit AS INTEGER NO-UNDO.
        DEFINE VARIABLE dDivisor AS DECIMAL NO-UNDO INITIAL 1.
        DEFINE VARIABLE dNumber AS DECIMAL NO-UNDO.

        cNumber = REPLACE(TRIM(pcValue), ",":u, ".":u).
        IF cNumber EQ "":u THEN RETURN ?.
        iDot = INDEX(cNumber, ".":u).
        IF LENGTH(cNumber) GT 16
            OR (iDot GT 0 AND (iDot EQ 1 OR iDot EQ LENGTH(cNumber)
                OR INDEX(cNumber, ".":u, iDot + 1) GT 0 OR LENGTH(cNumber) - iDot GT piScale)) THEN
            UNDO, THROW NEW AppError("Ongeldige prijs of minimumverpakking.":u, 400).
        DO i = 1 TO LENGTH(cNumber):
            IF i EQ iDot THEN NEXT.
            iDigit = INDEX("0123456789":u, SUBSTRING(cNumber, i, 1)) - 1.
            IF iDigit LT 0 THEN
                UNDO, THROW NEW AppError("Ongeldige prijs of minimumverpakking.":u, 400).
            dNumber = dNumber * 10 + iDigit.
            IF iDot GT 0 AND i GT iDot THEN dDivisor = dDivisor * 10.
        END.
        RETURN dNumber / dDivisor.
    END METHOD.

    METHOD PRIVATE CHARACTER Normalize(INPUT pcText AS CHARACTER):
        RETURN REPLACE(REPLACE(TRIM(pcText), ";":u, ",":u), "|":u, "-":u).
    END METHOD.

    METHOD PRIVATE VOID ReadColumns(INPUT pcLine AS CHARACTER, BUFFER bRow FOR ttRow):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iColumn AS INTEGER NO-UNDO INITIAL 1.
        DEFINE VARIABLE cCell AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cChar AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lQuoted AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lClosed AS LOGICAL NO-UNDO.

        DO i = 1 TO LENGTH(pcLine):
            cChar = SUBSTRING(pcLine, i, 1).
            IF ASC(cChar) LT 32 AND cChar NE CHR(9) THEN
                UNDO, THROW NEW AppError("Ongeldig controleteken in CSV-regel.":u, 400).
            IF lQuoted THEN DO:
                IF cChar NE '"':u THEN cCell = cCell + cChar.
                ELSE IF SUBSTRING(pcLine, i + 1, 1) EQ '"':u THEN
                    ASSIGN cCell = cCell + cChar i = i + 1.
                ELSE ASSIGN lQuoted = FALSE lClosed = TRUE.
            END.
            ELSE IF cChar EQ ";":u THEN DO:
                IF iColumn EQ 11 THEN
                    UNDO, THROW NEW AppError("Verwacht maximaal 11 puntkommakolommen.":u, 400).
                ASSIGN bRow.parts[iColumn] = cCell iColumn = iColumn + 1
                       cCell = "":u lClosed = FALSE.
            END.
            ELSE IF lClosed OR (cChar EQ '"':u AND cCell NE "":u) THEN
                UNDO, THROW NEW AppError("Ongeldige CSV-aanhalingstekens.":u, 400).
            ELSE IF cChar EQ '"':u THEN lQuoted = TRUE.
            ELSE cCell = cCell + cChar.
        END.
        IF lQuoted THEN
            UNDO, THROW NEW AppError("Ongeldige CSV-aanhalingstekens.":u, 400).
        IF iColumn LT 3 THEN
            UNDO, THROW NEW AppError("Verwacht minimaal de kolommen artikel, omschrijving en verkoopprijs.":u, 400).
        bRow.parts[iColumn] = cCell.
    END METHOD.

    METHOD PRIVATE VOID ReadRow(INPUT pcLine AS CHARACTER, INPUT pcPrefix AS CHARACTER,
                                INPUT plUpper AS LOGICAL, BUFFER bRow FOR ttRow):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        ReadColumns(pcLine, BUFFER bRow).
        bRow.sku = REPLACE(Normalize(pcPrefix + TRIM(bRow.parts[1])), "_":u, "-":u).
        IF plUpper THEN bRow.sku = CAPS(bRow.sku).
        IF TRIM(bRow.parts[1]) EQ "":u OR LENGTH(bRow.sku) GT 50
            OR NOT (bRow.sku BEGINS pcPrefix) OR bRow.sku EQ pcPrefix
            OR INDEX(bRow.sku, CHR(9)) GT 0 THEN
            UNDO, THROW NEW AppError("Ongeldig artikelnummer na normalisatie.":u, 400).

        DO i = 2 TO 11:
            bRow.parts[i] = TRIM(bRow.parts[i]).
            IF LOOKUP(STRING(i), "2,6,10,11":u) GT 0 THEN
                bRow.parts[i] = LOWER(Normalize(bRow.parts[i])).
        END.
        bRow.parts[9] = LOWER(bRow.parts[9]).
        IF INDEX(CAPS(bRow.parts[7]), "E+":u) GT 0 THEN
            UNDO, THROW NEW AppError("Barcode staat in wetenschappelijke notatie. Gebruik de oorspronkelijke barcode als tekst.":u, 400).
        IF LENGTH(bRow.parts[2]) GT 150 OR LENGTH(bRow.parts[6]) GT 150
            OR LENGTH(bRow.parts[10]) GT 150 OR LENGTH(bRow.parts[11]) GT 150
            OR LENGTH(bRow.parts[4]) GT 8 OR LENGTH(bRow.parts[7]) GT 30
            OR LENGTH(bRow.parts[9]) GT 100 THEN
            UNDO, THROW NEW AppError("Een veld overschrijdt de toegestane lengte.":u, 400).
        ASSIGN bRow.sale = FileNumber(bRow.parts[3], 2)
               bRow.cost = FileNumber(bRow.parts[5], 4)
               bRow.pack = FileNumber(bRow.parts[8], 3).
        CATCH oError AS AppError:
            bRow.issue = oError:GetMessage(1).
        END CATCH.
    END METHOD.

    METHOD PRIVATE VOID ReadFile(INPUT plcCsv AS LONGCHAR, INPUT pcPrefix AS CHARACTER,
                                 INPUT plUpper AS LOGICAL, INPUT poSelection AS JsonArray):
        DEFINE BUFFER bPrior FOR ttRow.
        DEFINE VARIABLE iStart AS INTEGER NO-UNDO INITIAL 1.
        DEFINE VARIABLE iEnd AS INTEGER NO-UNDO.
        DEFINE VARIABLE iLength AS INTEGER NO-UNDO.
        DEFINE VARIABLE iLine AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE cLine AS CHARACTER NO-UNDO.

        EMPTY TEMP-TABLE ttRow.
        EMPTY TEMP-TABLE ttSelection.
        IF plcCsv EQ ? OR LENGTH(plcCsv, "RAW":u) GT 2000000 THEN
            UNDO, THROW NEW AppError("Het CSV-bestand ontbreekt of is te groot (maximaal 2 MB).":u, 400).
        IF VALID-OBJECT(poSelection) THEN DO:
            IF poSelection:Length EQ 0 OR poSelection:Length GT 50 THEN
                UNDO, THROW NEW AppError("Selecteer 1 tot 50 bronregels.":u, 400).
            DO i = 1 TO poSelection:Length:
                iLine = poSelection:GetInteger(i).
                IF iLine EQ ? OR iLine LE 0 OR CAN-FIND(ttSelection WHERE ttSelection.lineNo EQ iLine) THEN
                    UNDO, THROW NEW AppError("Ongeldige of dubbele regelselectie.":u, 400).
                CREATE ttSelection.
                ttSelection.lineNo = iLine.
            END.
        END.

        iLength = LENGTH(plcCsv).
        IF SUBSTRING(plcCsv, 1, 1) EQ CHR(65279) THEN iStart = 2.
        iLine = 0.
        DO WHILE iStart LE iLength:
            iLine = iLine + 1.
            IF iLine GT 35000 THEN
                UNDO, THROW NEW AppError("Maximaal 35.000 bronregels per preview.":u, 400).
            iEnd = INDEX(plcCsv, CHR(10), iStart).
            IF iEnd EQ 0 THEN iEnd = iLength + 1.
            IF iEnd - iStart GT 4000 THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("CSV-regel &1 is te lang.":u, iLine), 400).
            cLine = RIGHT-TRIM(SUBSTRING(plcCsv, iStart, iEnd - iStart), CHR(13)).
            iStart = iEnd + 1.
            IF TRIM(cLine) EQ "":u THEN NEXT.
            CREATE ttRow.
            ASSIGN ttRow.lineNo = iLine
                   ttRow.selectedRow = NOT VALID-OBJECT(poSelection)
                       OR CAN-FIND(ttSelection WHERE ttSelection.lineNo EQ iLine).
            ReadRow(cLine, pcPrefix, plUpper, BUFFER ttRow).
            IF ttRow.sku EQ "":u THEN NEXT.
            FIND FIRST bPrior WHERE bPrior.sku EQ ttRow.sku AND bPrior.lineNo LT ttRow.lineNo NO-ERROR.
            IF AVAILABLE bPrior THEN
                ASSIGN bPrior.issue = "Dubbel artikelnummer na normalisatie.":u
                       ttRow.issue = bPrior.issue.
        END.
        IF NOT CAN-FIND(FIRST ttRow) THEN
            UNDO, THROW NEW AppError("Het CSV-bestand bevat geen artikelregels.":u, 400).
        FOR EACH ttSelection:
            IF NOT CAN-FIND(ttRow WHERE ttRow.lineNo EQ ttSelection.lineNo) THEN
                UNDO, THROW NEW AppError("Geselecteerde bronregel ontbreekt.":u, 400).
        END.
    END METHOD.

    METHOD PRIVATE LOGICAL ReadCase(INPUT plCommit AS LOGICAL):
        DEFINE BUFFER bSettings FOR syspara.
        IF plCommit THEN DO:
            FIND FIRST bSettings EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bSettings THEN
                UNDO, THROW NEW AppError("Importinstellingen zijn in gebruik.":u, 409).
        END.
        ELSE FIND FIRST bSettings NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bSettings THEN
            UNDO, THROW NEW AppError("Importinstellingen ontbreken.":u, 409).
        RETURN bSettings.swHoofdLetter EQ TRUE.
    END METHOD.

    METHOD PRIVATE VOID ReadPrefix(INPUT piLevnr AS INTEGER, INPUT pcPrefix AS CHARACTER,
                                   INPUT plCommit AS LOGICAL, BUFFER bPrefix FOR lever-voorzet):
        DEFINE BUFFER bSupplier FOR lever.
        IF plCommit THEN DO:
            FIND bPrefix WHERE bPrefix.levnr EQ piLevnr AND bPrefix.voorzetsel EQ pcPrefix
                USE-INDEX lever-voorzet-x1 EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bPrefix THEN
                UNDO, THROW NEW AppError("Leveranciersprefix is in gebruik.":u, 409).
            FIND bSupplier WHERE bSupplier.levnr EQ piLevnr SHARE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bSupplier THEN
                UNDO, THROW NEW AppError("Leverancier is in gebruik.":u, 409).
        END.
        ELSE DO:
            FIND bPrefix WHERE bPrefix.levnr EQ piLevnr AND bPrefix.voorzetsel EQ pcPrefix NO-LOCK NO-ERROR.
            FIND bSupplier WHERE bSupplier.levnr EQ piLevnr NO-LOCK NO-ERROR.
        END.
        IF NOT AVAILABLE bPrefix OR NOT AVAILABLE bSupplier THEN
            UNDO, THROW NEW AppError("Onbekende combinatie van leverancier en prefix.":u, IF plCommit THEN 409 ELSE 400).
    END METHOD.

    METHOD PRIVATE DECIMAL CheckDefaults(INPUT plCommit AS LOGICAL, BUFFER bPrefix FOR lever-voorzet):
        DEFINE BUFFER bVat FOR btw-kode.
        DEFINE BUFFER bGroup FOR groep.
        IF plCommit THEN DO:
            FIND bGroup WHERE bGroup.kode EQ bPrefix.groep SHARE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bGroup THEN UNDO, THROW NEW AppError("Artikelgroep is in gebruik.":u, 409).
            FIND bVat WHERE bVat.kode EQ bPrefix.btw-kode SHARE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bVat THEN UNDO, THROW NEW AppError("Btw-code is in gebruik.":u, 409).
        END.
        ELSE DO:
            FIND bGroup WHERE bGroup.kode EQ bPrefix.groep NO-LOCK NO-ERROR.
            FIND bVat WHERE bVat.kode EQ bPrefix.btw-kode NO-LOCK NO-ERROR.
        END.
        IF NOT AVAILABLE bGroup OR NOT AVAILABLE bVat OR bVat.btw EQ ? THEN
            UNDO, THROW NEW AppError("Ongeldige artikelgroep of btw-code voor deze prefix.":u,
                IF plCommit THEN 409 ELSE 400).
        RETURN bVat.btw.
    END METHOD.

    METHOD PRIVATE DECIMAL Recupel(INPUT pcCode AS CHARACTER, INPUT plCommit AS LOGICAL):
        DEFINE BUFFER bRecupel FOR recupel.
        IF pcCode EQ "":u THEN RETURN 0.
        IF plCommit THEN DO:
            FIND bRecupel WHERE bRecupel.kode EQ pcCode SHARE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bRecupel THEN UNDO, THROW NEW AppError("Recupelcategorie is in gebruik.":u, 409).
        END.
        ELSE FIND bRecupel WHERE bRecupel.kode EQ pcCode NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bRecupel OR bRecupel.recupel EQ ? THEN RETURN ?.
        RETURN bRecupel.recupel.
    END METHOD.

    METHOD PRIVATE VOID FindArticle(INPUT pcSku AS CHARACTER, INPUT plCommit AS LOGICAL,
                                   BUFFER bArticle FOR artikel):
        IF plCommit THEN DO:
            FIND bArticle WHERE bArticle.artnr EQ pcSku EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bArticle THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("Artikel &1 is in gebruik.":u, pcSku), 409).
        END.
        ELSE FIND bArticle WHERE bArticle.artnr EQ pcSku NO-LOCK NO-ERROR.
    END METHOD.

    METHOD PRIVATE JsonObject RowPlan(INPUT plCommit AS LOGICAL, INPUT pdVat AS DECIMAL,
                                     BUFFER bPrefix FOR lever-voorzet, BUFFER bRow FOR ttRow,
                                     BUFFER bArticle FOR artikel):
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE oSource AS JsonObject NO-UNDO.
        DEFINE VARIABLE oBefore AS JsonObject NO-UNDO.
        DEFINE VARIABLE oAfter AS JsonObject NO-UNDO.
        DEFINE VARIABLE cIssue AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cAction AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dRecupel AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dCost AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dGross AS DECIMAL NO-UNDO.

        ASSIGN oItem = NEW JsonObject() oSource = NEW JsonObject()
               oBefore = NEW JsonObject() oAfter = NEW JsonObject()
               cIssue = bRow.issue.

        oItem:Add("regel":u, bRow.lineNo).
        oItem:Add("artnr":u, bRow.sku).
        oItem:Add("geselecteerd":u, bRow.selectedRow).
        oItem:Add("bron":u, oSource).
        oItem:Add("voor":u, oBefore).
        oItem:Add("na":u, oAfter).
        IF cIssue EQ "":u THEN DO:
            oSource:Add("leveranciersartikel":u, TRIM(bRow.parts[1])).
            oSource:Add("omschr-n":u, bRow.parts[2]).
            IF bRow.sale EQ ? THEN oSource:AddNull("vprijs":u).
            ELSE oSource:Add("vprijs":u, bRow.sale).
            oSource:Add("recup-categorie":u, bRow.parts[4]).
            IF bRow.cost EQ ? THEN oSource:AddNull("aprijs":u).
            ELSE oSource:Add("aprijs":u, bRow.cost).
            oSource:Add("omschr-f":u, bRow.parts[6]).
            oSource:Add("barcode":u, bRow.parts[7]).
            IF bRow.pack EQ ? THEN oSource:AddNull("verpakking":u).
            ELSE oSource:Add("verpakking":u, bRow.pack).
            oSource:Add("url":u, bRow.parts[9]).
            oSource:Add("omschr-e":u, bRow.parts[10]).
            oSource:Add("omschr-d":u, bRow.parts[11]).
            dRecupel = Recupel(bRow.parts[4], plCommit AND bRow.selectedRow).
            IF dRecupel EQ ? THEN cIssue = "Onbekende Recupelcategorie.":u.
        END.

        IF cIssue EQ "":u THEN DO:
            dCost = bRow.cost.
            IF dCost EQ ? AND bRow.sale NE ? THEN DO:
                IF bPrefix.korting EQ ? OR bPrefix.korting LT 0 OR bPrefix.korting GT 100 THEN
                    cIssue = "Ongeldige leverancierskorting voor het afleiden van de aankoopprijs.":u.
                ELSE dCost = ROUND(bRow.sale * (1 - bPrefix.korting / 100), 2).
            END.
        END.

        IF cIssue EQ "":u THEN DO:
            FindArticle(bRow.sku, plCommit AND bRow.selectedRow, BUFFER bArticle).
            IF AVAILABLE bArticle THEN DO:
                oItem:Add("geblokkeerd":u, bArticle.blokkeren).
                oItem:Add("uitverkoop":u, bArticle.uitverkoop).
                oItem:Add("manueel":u, bArticle.swManueel).
                oItem:Add("bestaandLeverancier":u, bArticle.levnr).
                oItem:Add("bestaandeMunt":u, bArticle.munt).
                oItem:Add("bestaandNummer":u, bArticle.nummer).
                oItem:Add("rowKey":u, STRING(ROWID(bArticle))).
                IF bArticle.levnr EQ ? OR bArticle.levnr NE bPrefix.levnr THEN
                    cIssue = "Dit artikel hoort bij een andere leverancier.":u.
                ELSE IF bArticle.swManueel NE FALSE THEN
                    cAction = "unchanged":u.
                ELSE IF dCost NE ? AND (bArticle.munt EQ ? OR bArticle.munt NE "EUR":u) THEN
                    cIssue = "Aankoopprijs in EUR kan een andere artikelmunt niet vervangen.":u.
                ELSE DO:
                    IF dCost NE ? AND dCost NE bArticle.aprijs THEN DO:
                        oBefore:Add("aprijs":u, bArticle.aprijs).
                        oAfter:Add("aprijs":u, dCost).
                    END.
                    IF bRow.parts[7] NE "":u AND bArticle.barcode EQ "":u THEN DO:
                        oBefore:Add("barcode":u, bArticle.barcode).
                        oAfter:Add("barcode":u, bRow.parts[7]).
                    END.
                    IF bRow.pack NE ? AND bRow.pack NE bArticle.verpakking THEN DO:
                        oBefore:Add("verpakking":u, bArticle.verpakking).
                        oAfter:Add("verpakking":u, bRow.pack).
                    END.
                    cAction = IF oAfter:Has("aprijs":u) OR oAfter:Has("barcode":u)
                        OR oAfter:Has("verpakking":u) THEN "update":u ELSE "unchanged":u.
                END.
            END.
            ELSE DO:
                IF dCost EQ ? THEN cIssue = "Geef voor een nieuw artikel een aankoopprijs of geldige verkoopprijs en korting op.":u.
                ELSE DO:
                    dGross = ROUND((IF bRow.sale EQ ? THEN 0 ELSE bRow.sale) * (1 + pdVat / 100), 2).
                    oAfter:Add("aprijs":u, dCost).
                    oAfter:Add("vprijs":u, IF bRow.sale EQ ? THEN 0 ELSE bRow.sale).
                    oAfter:Add("omschr-n":u, bRow.parts[2]).
                    oAfter:Add("omschr-f":u, bRow.parts[6]).
                    oAfter:Add("omschr-e":u, bRow.parts[10]).
                    oAfter:Add("omschr-d":u, bRow.parts[11]).
                    oAfter:Add("recup-categorie":u, bRow.parts[4]).
                    oAfter:Add("recupel":u, dRecupel).
                    oAfter:Add("barcode":u, bRow.parts[7]).
                    oAfter:Add("verpakking":u, IF bRow.pack EQ ? THEN 0 ELSE bRow.pack).
                    oAfter:Add("url":u, bRow.parts[9]).
                    oAfter:Add("groep":u, bPrefix.groep).
                    oAfter:Add("btw-kode":u, bPrefix.btw-kode).
                    oAfter:Add("levnr":u, bPrefix.levnr).
                    oAfter:Add("munt":u, "EUR":u).
                    oAfter:Add("stock":u, TRUE).
                    oAfter:Add("vprijs-in":u, dGross).
                    oAfter:Add("vprijs-in-recupel":u, dGross + ROUND(dRecupel * (1 + pdVat / 100), 2)).
                    cAction = "create":u.
                END.
            END.
        END.
        oItem:Add("actie":u, IF cIssue EQ "":u THEN cAction ELSE "error":u).
        IF cIssue NE "":u THEN oItem:Add("fout":u, cIssue).
        RETURN oItem.
    END METHOD.

    METHOD PRIVATE JsonObject Plan(INPUT pcInputHash AS CHARACTER, INPUT pcUser AS CHARACTER,
                                  INPUT plUpper AS LOGICAL, INPUT plCommit AS LOGICAL,
                                  BUFFER bPrefix FOR lever-voorzet):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oState AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oSelected AS JsonArray NO-UNDO.
        DEFINE VARIABLE dVat AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iErrors AS INTEGER NO-UNDO.
        DEFINE VARIABLE iChanges AS INTEGER NO-UNDO.
        DEFINE VARIABLE iSelected AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE cAction AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lcState AS LONGCHAR NO-UNDO.

        dVat = CheckDefaults(plCommit, BUFFER bPrefix).
        oItems = NEW JsonArray().
        oSelected = NEW JsonArray().
        FOR EACH ttRow BY ttRow.sku BY ttRow.lineNo:
            IF plCommit AND NOT ttRow.selectedRow THEN NEXT.
            oItem = RowPlan(plCommit, dVat, BUFFER bPrefix, BUFFER ttRow, BUFFER bArticle).
            RELEASE bArticle.
            cAction = oItem:GetCharacter("actie":u).
            IF cAction EQ "error":u THEN iErrors = iErrors + 1.
            IF ttRow.selectedRow THEN DO:
                iSelected = iSelected + 1.
                IF cAction EQ "update":u OR cAction EQ "create":u THEN iChanges = iChanges + 1.
                oSelected:Add(oItem).
            END.
            IF NOT plCommit THEN oItems:Add(oItem).
        END.

        oState = NEW JsonObject().
        oState:Add("input":u, pcInputHash).
        oState:Add("actor":u, pcUser).
        oState:Add("levnr":u, bPrefix.levnr).
        oState:Add("voorzetsel":u, bPrefix.voorzetsel).
        oState:Add("groep":u, bPrefix.groep).
        oState:Add("btw-kode":u, bPrefix.btw-kode).
        oState:Add("btw":u, dVat).
        oState:Add("korting":u, bPrefix.korting).
        oState:Add("xref":u, bPrefix.x-ref).
        oState:Add("uppercase":u, plUpper).
        oState:Add("regels":u, oSelected).
        oState:Write(lcState).
        IF NOT plCommit THEN DO i = 1 TO oItems:Length:
            oItem = oItems:GetJsonObject(i).
            IF oItem:Has("rowKey":u) THEN oItem:Remove("rowKey":u).
        END.

        oResult = NEW JsonObject().
        oResult:Add("previewToken":u, Digest(lcState)).
        oResult:Add("items":u, IF plCommit THEN oSelected ELSE oItems).
        oResult:Add("fouten":u, iErrors).
        oResult:Add("wijzigingen":u, iChanges).
        oResult:Add("geselecteerd":u, iSelected).
        oResult:Add("maxCommitRegels":u, 50).
        oResult:Add("kanBevestigen":u, iErrors EQ 0 AND iSelected LE 50 AND iChanges GT 0).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE DECIMAL NextNumber():
        DEFINE BUFFER bLast FOR artikel.
        DEFINE BUFFER bCheck FOR artikel.
        FIND LAST bLast USE-INDEX artikel-x09 NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bLast THEN RETURN 1.
        FIND CURRENT bLast EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bLast OR NOT AVAILABLE bLast THEN
            UNDO, THROW NEW AppError("Artikelnummering is in gebruik.":u, 409).
        FIND LAST bCheck USE-INDEX artikel-x09 NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bCheck OR ROWID(bCheck) NE ROWID(bLast) OR bLast.nummer EQ ? THEN
            UNDO, THROW NEW AppError("Artikelnummering is gewijzigd.":u, 409).
        RETURN bLast.nummer + 1.
    END METHOD.

    METHOD PRIVATE VOID ApplyPlan(INPUT poPlan AS JsonObject, BUFFER bPrefix FOR lever-voorzet):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE oAfter AS JsonObject NO-UNDO.
        DEFINE VARIABLE cAction AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE dNext AS DECIMAL NO-UNDO INITIAL ?.

        oRows = poPlan:GetJsonArray("items":u).
        DO i = 1 TO oRows:Length:
            oRow = oRows:GetJsonObject(i).
            cAction = oRow:GetCharacter("actie":u).
            IF cAction NE "create":u AND cAction NE "update":u THEN NEXT.
            oAfter = oRow:GetJsonObject("na":u).
            FindArticle(oRow:GetCharacter("artnr":u), TRUE, BUFFER bArticle).
            IF cAction EQ "create":u THEN DO:
                IF AVAILABLE bArticle THEN
                    UNDO, THROW NEW AppError("Artikel bestaat inmiddels. Maak een nieuwe preview.":u, 409).
                IF dNext EQ ? THEN dNext = NextNumber().
                CREATE bArticle.
                ASSIGN bArticle.artnr = oRow:GetCharacter("artnr":u)
                       bArticle.nummer = dNext
                       bArticle.omschr-n = oAfter:GetCharacter("omschr-n":u)
                       bArticle.omschr-f = oAfter:GetCharacter("omschr-f":u)
                       bArticle.omschr-e = oAfter:GetCharacter("omschr-e":u)
                       bArticle.omschr-d = oAfter:GetCharacter("omschr-d":u)
                       bArticle.vprijs = oAfter:GetDecimal("vprijs":u)
                       bArticle.recup-categorie = oAfter:GetCharacter("recup-categorie":u)
                       bArticle.recupel = oAfter:GetDecimal("recupel":u)
                       bArticle.vprijs-in = oAfter:GetDecimal("vprijs-in":u)
                       bArticle.vprijs-in-recupel = oAfter:GetDecimal("vprijs-in-recupel":u)
                       bArticle.url = oAfter:GetCharacter("url":u)
                       bArticle.groep = oAfter:GetCharacter("groep":u)
                       bArticle.btw-kode = oAfter:GetCharacter("btw-kode":u)
                       bArticle.levnr = bPrefix.levnr
                       bArticle.munt = "EUR":u
                       bArticle.stock = TRUE
                       bArticle.datum = TODAY.
                IF bPrefix.x-ref THEN bArticle.x-ref = STRING(dNext, "999,99,999":u).
                dNext = dNext + 1.
            END.
            ELSE IF NOT AVAILABLE bArticle THEN
                UNDO, THROW NEW AppError("Artikel ontbreekt inmiddels. Maak een nieuwe preview.":u, 409).
            IF oAfter:Has("aprijs":u) THEN bArticle.aprijs = oAfter:GetDecimal("aprijs":u).
            IF oAfter:Has("barcode":u) THEN bArticle.barcode = oAfter:GetCharacter("barcode":u).
            IF oAfter:Has("verpakking":u) THEN bArticle.verpakking = oAfter:GetDecimal("verpakking":u).
            VALIDATE bArticle.
            RELEASE bArticle.
        END.
        bPrefix.datum-import = TODAY.
    END METHOD.

    METHOD PUBLIC JsonObject ImportCatalog(INPUT poBody AS JsonObject, INPUT pcUser AS CHARACTER,
                                          INPUT piNiveau AS INTEGER, INPUT plCommit AS LOGICAL):
        DEFINE BUFFER bPrefix FOR lever-voorzet.
        DEFINE VARIABLE iLevnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE cPrefix AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cToken AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cInputHash AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lcCsv AS LONGCHAR NO-UNDO.
        DEFINE VARIABLE lUpper AS LOGICAL NO-UNDO.
        DEFINE VARIABLE oSelection AS JsonArray NO-UNDO.
        DEFINE VARIABLE oPlan AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        IF plCommit AND (NOT IsWritesEnabled() OR piNiveau EQ ? OR piNiveau LT 9) THEN
            UNDO, THROW NEW AppError("Importschrijven staat uit of u heeft geen rechten.":u, 403).

        ASSIGN iLevnr = poBody:GetInteger("levnr":u)
               cPrefix = TRIM(poBody:GetCharacter("voorzetsel":u))
               lcCsv = poBody:GetLongchar("csv":u).
        IF iLevnr EQ ? OR iLevnr LE 0 OR cPrefix EQ ? OR cPrefix EQ "":u OR LENGTH(cPrefix) GT 10 THEN
            UNDO, THROW NEW AppError("Geef een geldig leveranciersnummer en prefix op.":u, 400).
        IF poBody:Has("regels":u) THEN oSelection = poBody:GetJsonArray("regels":u).
        IF plCommit THEN DO:
            cToken = poBody:GetCharacter("previewToken":u).
            IF cToken EQ ? OR LENGTH(cToken) NE 40 THEN
                UNDO, THROW NEW AppError("Bevestig een geldige importpreview.":u, 400).
        END.

        ReadPrefix(iLevnr, cPrefix, FALSE, BUFFER bPrefix).
        lUpper = ReadCase(FALSE).
        ReadFile(lcCsv, bPrefix.voorzetsel, lUpper, oSelection).
        cInputHash = Digest(lcCsv).
        IF NOT plCommit THEN RETURN Plan(cInputHash, pcUser, lUpper, FALSE, BUFFER bPrefix).

        oPlan = Plan(cInputHash, pcUser, lUpper, FALSE, BUFFER bPrefix).
        IF oPlan:GetCharacter("previewToken":u) NE cToken THEN
            UNDO, THROW NEW AppError("Importpreview is gewijzigd. Maak een nieuwe preview.":u, 409).
        IF NOT oPlan:GetLogical("kanBevestigen":u) THEN
            UNDO, THROW NEW AppError("Bevestig maximaal 50 geldige regels met wijzigingen.":u, 400).
        RELEASE bPrefix.
        DO TRANSACTION:
            IF ReadCase(TRUE) NE lUpper THEN
                UNDO, THROW NEW AppError("Importinstellingen zijn gewijzigd. Maak een nieuwe preview.":u, 409).
            IF CAN-FIND(FIRST ctrl-prog WHERE ctrl-prog.tabel EQ "IMPORT":u OR ctrl-prog.tabel EQ "AUTOBEST":u) THEN
                UNDO, THROW NEW AppError("V12-import of automatische bestelling is in gebruik.":u, 409).
            ReadPrefix(iLevnr, cPrefix, TRUE, BUFFER bPrefix).
            oPlan = Plan(cInputHash, pcUser, lUpper, TRUE, BUFFER bPrefix).
            IF oPlan:GetCharacter("previewToken":u) NE cToken OR NOT oPlan:GetLogical("kanBevestigen":u) THEN
                UNDO, THROW NEW AppError("Importpreview is gewijzigd. Maak een nieuwe preview.":u, 409).
            ApplyPlan(oPlan, BUFFER bPrefix).
            RELEASE bPrefix.
        END.
        oResult = NEW JsonObject().
        oResult:Add("verwerkt":u, oPlan:GetInteger("wijzigingen":u)).
        RETURN oResult.

        CATCH oJson AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige invoer voor leveranciersprijslijst.":u, 400).
        END CATCH.
        CATCH oDb AS SysError:
            DO i = 1 TO oDb:NumMessages:
                IF oDb:GetMessageNum(i) EQ 132 THEN
                    UNDO, THROW NEW AppError("Een importartikel is gelijktijdig aangemaakt.":u, 409).
            END.
            UNDO, THROW oDb.
        END CATCH.
    END METHOD.
END CLASS.
