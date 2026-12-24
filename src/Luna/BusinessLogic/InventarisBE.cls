USING Progress.Lang.AppError.
USING Progress.Lang.SysError.
USING Progress.Json.JsonError.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Luna.BusinessLogic.AuthBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.InventarisBE:
    DEFINE TEMP-TABLE ttCount NO-UNDO
        FIELD artnr AS CHARACTER
        FIELD omschr AS CHARACTER
        FIELD aantal AS DECIMAL
        FIELD versionKey AS CHARACTER
        INDEX sku IS UNIQUE PRIMARY artnr.

    DEFINE TEMP-TABLE ttLockedCount NO-UNDO
        FIELD rowKey AS ROWID.

    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        cFlag = OS-GETENV("INVENTARIS_WRITES_ENABLED":u).
        RETURN cFlag NE ? AND CAPS(TRIM(cFlag)) EQ "TRUE":u.
    END METHOD.

    METHOD PUBLIC JsonObject Config(INPUT piNiveau AS INTEGER):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE lAdmin AS LOGICAL NO-UNDO.
        lAdmin = AuthBE:IsAdminNiveau(piNiveau).
        oResult = NEW JsonObject().
        oResult:Add("writesEnabled":u, IsWritesEnabled()).
        oResult:Add("canTellen":u, piNiveau NE ? AND piNiveau GE 0).
        oResult:Add("canHertellen":u, lAdmin).
        oResult:Add("canVerwerken":u, lAdmin).
        oResult:Add("canCorrigeren":u, lAdmin).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID RequireWrite(INPUT pcAction AS CHARACTER, INPUT piNiveau AS INTEGER):
        DEFINE VARIABLE oConfig AS JsonObject NO-UNDO.
        IF NOT IsWritesEnabled() THEN
            UNDO, THROW NEW AppError("Inventariswrites zijn uitgeschakeld.":u, 403).
        oConfig = Config(piNiveau).
        IF NOT oConfig:GetLogical(pcAction) THEN
            UNDO, THROW NEW AppError("Geen rechten voor deze inventarisactie.":u, 403).
    END METHOD.

    METHOD PRIVATE CHARACTER TextValue(INPUT poBody AS JsonObject, INPUT pcKey AS CHARACTER, INPUT piMax AS INTEGER):
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        cValue = TRIM(poBody:GetCharacter(pcKey)).
        IF cValue EQ ? OR cValue EQ "":u OR LENGTH(cValue) GT piMax THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige waarde voor &1.":u, pcKey), 400).
        RETURN cValue.
    END METHOD.

    METHOD PRIVATE DECIMAL Quantity(INPUT poBody AS JsonObject):
        DEFINE VARIABLE dValue AS DECIMAL NO-UNDO.
        dValue = poBody:GetDecimal("aantal":u).
        IF dValue EQ ? OR dValue LT 0 OR dValue GT 999999999 OR dValue NE ROUND(dValue, 3) THEN
            UNDO, THROW NEW AppError("Aantal moet positief of nul zijn, met maximaal drie decimalen.":u, 400).
        RETURN dValue.
    END METHOD.

    METHOD PRIVATE CHARACTER VersionOf(INPUT poState AS JsonObject):
        DEFINE VARIABLE lcState AS LONGCHAR NO-UNDO.
        poState:Write(lcState).
        RETURN STRING(HEX-ENCODE(SHA1-DIGEST(lcState))).
    END METHOD.

    METHOD PRIVATE VOID AssertVersion(INPUT poBody AS JsonObject, INPUT pcVersion AS CHARACTER):
        IF TextValue(poBody, "version":u, 40) NE pcVersion THEN
            UNDO, THROW NEW AppError("Voorraad of telling is gewijzigd. Vernieuw de controle.":u, 409).
    END METHOD.

    METHOD PRIVATE VOID DuplicateConflict(INPUT poError AS SysError):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DO i = 1 TO poError:NumMessages:
            IF poError:GetMessageNum(i) EQ 132 THEN
                UNDO, THROW NEW AppError("Telling of voorraadlog is gelijktijdig gewijzigd.":u, 409).
        END.
    END METHOD.

    METHOD PRIVATE CHARACTER ResolveScan(INPUT pcCode AS CHARACTER, OUTPUT pdDecoded AS DECIMAL):
        DEFINE BUFFER bScan FOR artikel.
        DEFINE BUFFER bOther FOR artikel.
        DEFINE VARIABLE iDash AS INTEGER NO-UNDO.
        DEFINE VARIABLE iNumber AS INTEGER NO-UNDO.
        DEFINE VARIABLE cNumber AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cQty AS CHARACTER NO-UNDO.

        pdDecoded = 1.
        FIND bScan WHERE bScan.artnr EQ pcCode NO-LOCK NO-ERROR.
        IF AVAILABLE bScan THEN RETURN bScan.artnr.

        FIND FIRST bScan WHERE bScan.barcode EQ pcCode NO-LOCK NO-ERROR.
        IF AVAILABLE bScan THEN DO:
            FIND FIRST bOther WHERE bOther.barcode EQ pcCode AND bOther.artnr NE bScan.artnr NO-LOCK NO-ERROR.
            IF AVAILABLE bOther THEN
                UNDO, THROW NEW AppError("Barcode hoort bij meerdere artikelen. Gebruik het artikelnummer.":u, 409).
            RETURN bScan.artnr.
        END.

        iDash = INDEX(pcCode, "-":u).
        cNumber = IF iDash EQ 0 THEN pcCode ELSE SUBSTRING(pcCode, 1, iDash - 1).
        IF cNumber EQ "":u OR TRIM(cNumber, "0123456789":u) NE "":u THEN
            UNDO, THROW NEW AppError("Geen artikel gevonden voor deze scan.":u, 404).
        iNumber = INTEGER(cNumber) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iNumber LE 0 THEN
            UNDO, THROW NEW AppError("Ongeldig scannummer.":u, 400).
        IF iDash GT 0 THEN DO:
            cQty = SUBSTRING(pcCode, iDash + 1).
            IF cQty EQ "":u OR TRIM(cQty, "0123456789":u) NE "":u THEN
                UNDO, THROW NEW AppError("Ongeldig aantal in de scan.":u, 400).
            pdDecoded = DECIMAL(cQty) / 1000 NO-ERROR.
            IF ERROR-STATUS:NUM-MESSAGES GT 0 OR pdDecoded GT 999999999 THEN
                UNDO, THROW NEW AppError("Ongeldig aantal in de scan.":u, 400).
        END.
        FIND FIRST bScan WHERE bScan.nummer EQ iNumber NO-LOCK USE-INDEX artikel-x09 NO-ERROR.
        IF NOT AVAILABLE bScan THEN
            UNDO, THROW NEW AppError("Geen artikel gevonden voor deze scan.":u, 404).
        FIND FIRST bOther WHERE bOther.nummer EQ iNumber AND bOther.artnr NE bScan.artnr NO-LOCK USE-INDEX artikel-x09 NO-ERROR.
        IF AVAILABLE bOther THEN
            UNDO, THROW NEW AppError("Scannummer hoort bij meerdere artikelen. Gebruik het artikelnummer.":u, 409).
        RETURN bScan.artnr.
    END METHOD.

    METHOD PRIVATE VOID FindArticle(INPUT pcArtnr AS CHARACTER, INPUT plLock AS LOGICAL, BUFFER bArticle FOR artikel):
        IF plLock THEN DO:
            FIND bArticle WHERE bArticle.artnr EQ pcArtnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bArticle THEN
                UNDO, THROW NEW AppError("Artikel is in gebruik.":u, 409).
        END.
        ELSE FIND bArticle WHERE bArticle.artnr EQ pcArtnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bArticle THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Artikel &1 niet gevonden.":u, pcArtnr), 404).
    END METHOD.

    METHOD PRIVATE INTEGER LastLog(INPUT pcArtnr AS CHARACTER, INPUT plLock AS LOGICAL):
        DEFINE BUFFER bLast FOR artlog.
        IF plLock THEN DO:
            FIND LAST bLast WHERE bLast.artnr EQ pcArtnr EXCLUSIVE-LOCK USE-INDEX artlog-x1 NO-WAIT NO-ERROR.
            IF LOCKED bLast THEN
                UNDO, THROW NEW AppError("Voorraadlog is in gebruik.":u, 409).
        END.
        ELSE FIND LAST bLast WHERE bLast.artnr EQ pcArtnr NO-LOCK USE-INDEX artlog-x1 NO-ERROR.
        RETURN IF AVAILABLE bLast THEN bLast.lijnnr ELSE 0.
    END METHOD.

    METHOD PRIVATE DECIMAL TotalStock(BUFFER bArticle FOR artikel):
        RETURN bArticle.aantal + bArticle.gereserveerd + bArticle.winkel + bArticle.x-aantal.
    END METHOD.

    METHOD PRIVATE JsonObject ArticleState(BUFFER bArticle FOR artikel, INPUT piLastLog AS INTEGER):
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        oItem = NEW JsonObject().
        oItem:Add("artnr":u, bArticle.artnr).
        oItem:Add("omschrijving":u, bArticle.omschr-n).
        oItem:Add("groep":u, bArticle.groep).
        oItem:Add("magazijn":u, bArticle.magazijn).
        oItem:Add("vrij":u, bArticle.aantal).
        oItem:Add("gereserveerd":u, bArticle.gereserveerd).
        oItem:Add("winkel":u, bArticle.winkel).
        oItem:Add("extern":u, bArticle.x-aantal).
        oItem:Add("totaalStock":u, TotalStock(BUFFER bArticle)).
        oItem:Add("aprijs":u, bArticle.aprijs).
        oItem:Add("munt":u, bArticle.munt).
        oItem:Add("oud":u, bArticle.oud).
        oItem:Add("laatsteLijnnr":u, piLastLog).
        RETURN oItem.
    END METHOD.

    METHOD PUBLIC JsonObject Article(INPUT pcArtnr AS CHARACTER, INPUT pcScan AS CHARACTER):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dDecoded AS DECIMAL NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.

        IF pcScan NE "":u THEN cArtnr = ResolveScan(pcScan, OUTPUT dDecoded).
        ELSE cArtnr = pcArtnr.
        IF cArtnr EQ "":u THEN
            UNDO, THROW NEW AppError("Geef een artikelnummer of scan op.":u, 400).
        FindArticle(cArtnr, FALSE, BUFFER bArticle).
        oItem = ArticleState(BUFFER bArticle, LastLog(cArtnr, FALSE)).
        oItem:Add("version":u, VersionOf(oItem)).
        RETURN oItem.
    END METHOD.

    METHOD PRIVATE JsonObject TellerRow(BUFFER bCount FOR inventaris):
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        oRow = NEW JsonObject().
        oRow:Add("teller":u, bCount.id).
        oRow:Add("aantal":u, bCount.aantal).
        RETURN oRow.
    END METHOD.

    METHOD PRIVATE JsonObject CountState(BUFFER bArticle FOR artikel, INPUT piLastLog AS INTEGER,
        INPUT poCounts AS JsonArray, INPUT pdCounted AS DECIMAL):
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        oItem = ArticleState(BUFFER bArticle, piLastLog).
        oItem:Add("tellers":u, poCounts).
        oItem:Add("geteld":u, pdCounted).
        RETURN oItem.
    END METHOD.

    METHOD PRIVATE DECIMAL Percentage(INPUT pdBook AS DECIMAL, INPUT pdCounted AS DECIMAL):
        IF pdBook EQ 0 OR pdBook EQ ? OR pdCounted EQ ? THEN RETURN ?.
        RETURN ABSOLUTE((pdBook - pdCounted) / pdBook * 100).
    END METHOD.

    METHOD PUBLIC JsonObject CompareCounts(INPUT pcGroup AS CHARACTER, INPUT pcPrefix AS CHARACTER,
        INPUT pcAfter AS CHARACTER, INPUT pdUnits AS DECIMAL, INPUT pdValue AS DECIMAL):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE BUFFER bCount FOR inventaris.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oCounts AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE dCounted AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dUnits AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dValue AS DECIMAL NO-UNDO.
        DEFINE VARIABLE cAfter AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lMore AS LOGICAL NO-UNDO.

        oItems = NEW JsonArray().
        FOR EACH bCount WHERE bCount.artnr GT pcAfter AND bCount.artnr BEGINS pcPrefix
            NO-LOCK BREAK BY bCount.artnr BY bCount.id:
            IF FIRST-OF(bCount.artnr) THEN
                ASSIGN oCounts = NEW JsonArray() dCounted = 0.
            oCounts:Add(TellerRow(BUFFER bCount)).
            dCounted = dCounted + bCount.aantal.
            IF NOT LAST-OF(bCount.artnr) THEN NEXT.

            FIND bArticle WHERE bArticle.artnr EQ bCount.artnr NO-LOCK NO-ERROR.
            IF NOT AVAILABLE bArticle THEN NEXT.
            IF pcGroup NE "":u AND bArticle.groep NE pcGroup THEN NEXT.
            ASSIGN dUnits = Percentage(bArticle.aantal, dCounted)
                   dValue = Percentage(bArticle.aantal * bArticle.aprijs, dCounted * bArticle.aprijs).
            IF (pdUnits NE 0 OR pdValue NE 0) AND dUnits NE ? AND dValue NE ?
                AND (dUnits LT pdUnits OR dValue LT pdValue) THEN NEXT.
            IF oItems:Length GE 50 THEN DO:
                lMore = TRUE.
                LEAVE.
            END.
            oItem = CountState(BUFFER bArticle, LastLog(bArticle.artnr, FALSE), oCounts, dCounted).
            oItem:Add("version":u, VersionOf(oItem)).
            oItem:Add("verschil":u, bArticle.aantal - dCounted).
            oItem:Add("aantalPerc":u, dUnits).
            oItem:Add("waardePerc":u, dValue).
            oItem:Add("review":u, dUnits EQ ? OR dValue EQ ?).
            oItems:Add(oItem).
            cAfter = bArticle.artnr.
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, oItems).
        oResult:Add("nextAfter":u, IF lMore THEN cAfter ELSE "":u).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject StockList(INPUT pcGroup AS CHARACTER, INPUT pcPrefix AS CHARACTER,
        INPUT pcAfter AS CHARACTER, INPUT pcMode AS CHARACTER):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE dStock AS DECIMAL NO-UNDO.
        DEFINE VARIABLE cAfter AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lMore AS LOGICAL NO-UNDO.
        IF LOOKUP(pcMode, "stock,winkel":u) EQ 0 THEN
            UNDO, THROW NEW AppError("Kies voorraad of winkelvoorraad.":u, 400).
        oItems = NEW JsonArray().
        FOR EACH bArticle WHERE bArticle.artnr GT pcAfter AND bArticle.artnr BEGINS pcPrefix
            AND (pcGroup EQ "":u OR bArticle.groep EQ pcGroup)
            NO-LOCK USE-INDEX artikel-x01 BY bArticle.artnr:
            dStock = IF pcMode EQ "winkel":u THEN bArticle.winkel ELSE TotalStock(BUFFER bArticle).
            IF dStock EQ 0 THEN NEXT.
            IF oItems:Length GE 50 THEN DO:
                lMore = TRUE.
                LEAVE.
            END.
            oItem = ArticleState(BUFFER bArticle, 0).
            oItem:Add("lijstAantal":u, dStock).
            oItem:Add("lijstWaarde":u, IF bArticle.oud THEN 0 ELSE dStock * bArticle.aprijs).
            oItems:Add(oItem).
            cAfter = bArticle.artnr.
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, oItems).
        oResult:Add("nextAfter":u, IF lMore THEN cAfter ELSE "":u).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE DECIMAL Telstock(INPUT pcArtnr AS CHARACTER, INPUT pdVrij AS DECIMAL, INPUT pdGereserv AS DECIMAL):
        DEFINE BUFFER bLijn FOR bonlijn.
        DEFINE BUFFER bMontage FOR bonlijn.
        DEFINE VARIABLE dGemonteerd AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dEffectief AS DECIMAL NO-UNDO.

        FOR EACH bLijn FIELDS (artnr te-lev groepnr swLed bonnr gereserv swEffectief)
            WHERE bLijn.artnr EQ pcArtnr AND bLijn.te-lev NE 0
            USE-INDEX bonlijn-x2 NO-LOCK:
            IF bLijn.groepnr NE 0 AND bLijn.swLed THEN DO:
                FIND FIRST bMontage WHERE bMontage.bonnr EQ bLijn.bonnr AND bMontage.groepnr EQ bLijn.groepnr
                    AND bMontage.montage NO-LOCK NO-ERROR.
                IF AVAILABLE bMontage THEN DO:
                    IF bMontage.gereserv NE 0 OR (bMontage.besteld NE 0 AND bMontage.ledmontage) THEN
                        dGemonteerd = dGemonteerd + bLijn.gereserv.
                    ELSE IF bMontage.swEffectief THEN dEffectief = dEffectief + bLijn.gereserv.
                    NEXT.
                END.
            END.
            IF bLijn.swEffectief THEN dEffectief = dEffectief + bLijn.gereserv.
        END.
        RETURN pdVrij + (pdGereserv - dGemonteerd - dEffectief).
    END METHOD.

    METHOD PUBLIC JsonObject StocklijstExport():
        DEFINE BUFFER bStock FOR artikel.
        DEFINE VARIABLE dStock AS DECIMAL NO-UNDO.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        oItems = NEW JsonArray().
        FOR EACH bStock FIELDS (artnr omschr-n groep magazijn aantal gereserveerd winkel x-aantal pickingkode pickingkleur)
            WHERE (bStock.aantal + bStock.gereserveerd + bStock.winkel + bStock.x-aantal) GT 0
            USE-INDEX artikel-x01 NO-LOCK BY bStock.artnr:
            dStock = bStock.aantal + bStock.gereserveerd + bStock.winkel + bStock.x-aantal.

            oItem = NEW JsonObject().
            oItem:Add("artnr":u, bStock.artnr).
            oItem:Add("omschrijving":u, bStock.omschr-n).
            oItem:Add("groep":u, bStock.groep).
            oItem:Add("magazijn":u, bStock.magazijn).
            oItem:Add("lijstAantal":u, dStock).
            oItem:Add("telstock":u, Telstock(bStock.artnr, bStock.aantal, bStock.gereserveerd)).
            oItem:Add("pickingkode":u, bStock.pickingkode).
            oItem:Add("pickingkleur":u, bStock.pickingkleur).
            oItem:Add("extern":u, bStock.x-aantal).
            oItem:Add("winkel":u, bStock.winkel).
            oItems:Add(oItem).
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, oItems).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE JsonObject CountAddition(INPUT pcTeller AS CHARACTER, INPUT pcArtnr AS CHARACTER, INPUT pdAdd AS DECIMAL,
        BUFFER bCount FOR inventaris):
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE dBefore AS DECIMAL NO-UNDO.
        dBefore = IF AVAILABLE bCount THEN bCount.aantal ELSE 0.
        IF dBefore EQ ? OR dBefore + pdAdd GT 999999999 THEN
            UNDO, THROW NEW AppError("De opgetelde telling valt buiten het geldige bereik.":u, 409).
        oItem = NEW JsonObject().
        oItem:Add("teller":u, pcTeller).
        oItem:Add("artnr":u, pcArtnr).
        oItem:Add("aantal":u, pdAdd).
        oItem:Add("bestaat":u, AVAILABLE bCount).
        oItem:Add("huidig":u, dBefore).
        oItem:Add("nieuw":u, dBefore + pdAdd).
        RETURN oItem.
    END METHOD.

    METHOD PUBLIC JsonObject PreviewCounts(INPUT poBody AS JsonObject):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE BUFFER bCount FOR inventaris.
        DEFINE VARIABLE oLines AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oErrors AS JsonArray NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oLine AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE cTeller AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dDecoded AS DECIMAL NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        EMPTY TEMP-TABLE ttCount.
        cTeller = TextValue(poBody, "teller":u, 5).
        oLines = poBody:GetJsonArray("regels":u).
        IF oLines:Length EQ 0 OR oLines:Length GT 500 THEN
            UNDO, THROW NEW AppError("Geef 1 tot 500 telregels op.":u, 400).
        oErrors = NEW JsonArray().
        DO i = 1 TO oLines:Length ON ERROR UNDO, THROW:
            oLine = oLines:GetJsonObject(i).
            dAantal = Quantity(oLine).
            IF oLine:Has("scan":u) THEN DO:
                cArtnr = ResolveScan(TextValue(oLine, "scan":u, 100), OUTPUT dDecoded).
                dAantal = MAXIMUM(dAantal, dDecoded).
            END.
            ELSE cArtnr = TextValue(oLine, "artnr":u, 100).
            FindArticle(cArtnr, FALSE, BUFFER bArticle).
            FIND ttCount WHERE ttCount.artnr EQ bArticle.artnr NO-ERROR.
            IF NOT AVAILABLE ttCount THEN DO:
                CREATE ttCount.
                ASSIGN ttCount.artnr = bArticle.artnr ttCount.omschr = bArticle.omschr-n.
            END.
            ttCount.aantal = ttCount.aantal + dAantal.
            CATCH oRowError AS AppError:
                oRow = NEW JsonObject().
                oRow:Add("regel":u, i).
                oRow:Add("message":u, oRowError:GetMessage(1)).
                oErrors:Add(oRow).
            END CATCH.
        END.
        oItems = NEW JsonArray().
        FOR EACH ttCount BY ttCount.artnr:
            FIND bCount WHERE bCount.id EQ cTeller AND bCount.artnr EQ ttCount.artnr NO-LOCK NO-ERROR.
            oRow = CountAddition(cTeller, ttCount.artnr, ttCount.aantal, BUFFER bCount).
            oRow:Add("version":u, VersionOf(oRow)).
            oRow:Add("omschrijving":u, ttCount.omschr).
            oItems:Add(oRow).
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, oItems).
        oResult:Add("fouten":u, oErrors).
        RETURN oResult.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige telregels.":u, 400).
        END CATCH.
    END METHOD.

    METHOD PUBLIC JsonObject SaveCounts(INPUT poBody AS JsonObject, INPUT piNiveau AS INTEGER):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE BUFFER bCount FOR inventaris.
        DEFINE VARIABLE oLines AS JsonArray NO-UNDO.
        DEFINE VARIABLE oLine AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE cTeller AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        RequireWrite("canTellen":u, piNiveau).
        EMPTY TEMP-TABLE ttCount.
        cTeller = TextValue(poBody, "teller":u, 5).
        oLines = poBody:GetJsonArray("regels":u).
        IF oLines:Length EQ 0 OR oLines:Length GT 50 THEN
            UNDO, THROW NEW AppError("Bevestig maximaal 50 artikelen per telling.":u, 400).
        DO i = 1 TO oLines:Length:
            oLine = oLines:GetJsonObject(i).
            cArtnr = TextValue(oLine, "artnr":u, 100).
            IF CAN-FIND(ttCount WHERE ttCount.artnr EQ cArtnr) THEN
                UNDO, THROW NEW AppError("Artikel komt meer dan eenmaal voor.":u, 400).
            CREATE ttCount.
            ASSIGN ttCount.artnr = cArtnr ttCount.aantal = Quantity(oLine)
                   ttCount.versionKey = TextValue(oLine, "version":u, 40).
        END.
        DO TRANSACTION:
            FOR EACH ttCount BY ttCount.artnr:
                FindArticle(ttCount.artnr, TRUE, BUFFER bArticle).
                FIND bCount WHERE bCount.id EQ cTeller AND bCount.artnr EQ bArticle.artnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bCount THEN UNDO, THROW NEW AppError("Telregel is in gebruik.":u, 409).
                oRow = CountAddition(cTeller, bArticle.artnr, ttCount.aantal, BUFFER bCount).
                IF ttCount.versionKey NE VersionOf(oRow) THEN
                    UNDO, THROW NEW AppError("Telling is gewijzigd. Maak een nieuwe preview.":u, 409).
                IF NOT AVAILABLE bCount THEN DO:
                    CREATE bCount.
                    ASSIGN bCount.id = cTeller bCount.artnr = bArticle.artnr bCount.omschr = bArticle.omschr-n.
                END.
                bCount.aantal = oRow:GetDecimal("nieuw":u).
                VALIDATE bCount.
                RELEASE bCount.
                RELEASE bArticle.
            END.
        END.
        oResult = NEW JsonObject().
        oResult:Add("opgeslagen":u, oLines:Length).
        RETURN oResult.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige telregels.":u, 400).
        END CATCH.
        CATCH oDbError AS SysError:
            DuplicateConflict(oDbError).
            UNDO, THROW oDbError.
        END CATCH.
    END METHOD.

    METHOD PRIVATE JsonArray LockCounts(INPUT pcArtnr AS CHARACTER, OUTPUT pdSum AS DECIMAL):
        DEFINE BUFFER bCount FOR inventaris.
        DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
        EMPTY TEMP-TABLE ttLockedCount.
        oRows = NEW JsonArray().
        pdSum = 0.
        FOR EACH bCount WHERE bCount.artnr EQ pcArtnr NO-LOCK BY bCount.id:
            FIND CURRENT bCount EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bCount THEN
                UNDO, THROW NEW AppError("Telregels zijn in gebruik of gewijzigd.":u, 409).
            IF NOT AVAILABLE bCount THEN
                UNDO, THROW NEW AppError("Telregels zijn in gebruik of gewijzigd.":u, 409).
            IF oRows:Length GE 500 THEN
                UNDO, THROW NEW AppError("Te veel telregels voor deze verwerking.":u, 409).
            CREATE ttLockedCount.
            ttLockedCount.rowKey = ROWID(bCount).
            oRows:Add(TellerRow(BUFFER bCount)).
            pdSum = pdSum + bCount.aantal.
        END.
        IF oRows:Length EQ 0 OR pdSum EQ ? THEN
            UNDO, THROW NEW AppError("Geen geldige telling beschikbaar voor dit artikel.":u, 409).
        RETURN oRows.
    END METHOD.

    METHOD PRIVATE INTEGER WriteLog(BUFFER bArticle FOR artikel, INPUT piLastLog AS INTEGER,
        INPUT pcMovement AS CHARACTER, INPUT pdDelta AS DECIMAL, INPUT pcReason AS CHARACTER, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bLog FOR artlog.
        DEFINE BUFFER bCurrency FOR munt.
        DEFINE BUFFER bSupplier FOR lever.
        FIND bCurrency WHERE bCurrency.kode EQ bArticle.munt NO-LOCK NO-ERROR.
        IF pcMovement EQ "S":u THEN
            FIND bSupplier WHERE bSupplier.levnr EQ bArticle.levnr NO-LOCK NO-ERROR.
        CREATE bLog.
        ASSIGN bLog.artnr = bArticle.artnr
               bLog.lijnnr = piLastLog + 1
               bLog.datum = TODAY
               bLog.uur = STRING(TIME, "HH:MM:SS":u)
               bLog.docnr = "":u
               bLog.omschr = bArticle.omschr-n
               bLog.kllev = IF pcMovement EQ "S":u THEN bArticle.levnr ELSE 0
               bLog.naam = IF AVAILABLE bSupplier THEN bSupplier.naam ELSE "":u
               bLog.beweging = pcMovement
               bLog.aantal = pdDelta
               bLog.aprijs = bArticle.aprijs
               bLog.munt = bArticle.munt
               bLog.koers = IF AVAILABLE bCurrency THEN bCurrency.koers ELSE 1
               bLog.opm = pcReason
               bLog.stock = TotalStock(BUFFER bArticle).
        IF pcMovement EQ "S":u THEN bLog.id = pcUser.
        VALIDATE bLog.
        RETURN piLastLog + 1.
    END METHOD.

    METHOD PUBLIC JsonObject ApplyCount(INPUT poBody AS JsonObject, INPUT plRecount AS LOGICAL, INPUT piNiveau AS INTEGER):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE BUFFER bCount FOR inventaris.
        DEFINE VARIABLE oCounts AS JsonArray NO-UNDO.
        DEFINE VARIABLE oState AS JsonObject NO-UNDO.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLastLog AS INTEGER NO-UNDO.
        DEFINE VARIABLE dCounted AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dNew AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dDelta AS DECIMAL NO-UNDO.

        RequireWrite(IF plRecount THEN "canHertellen":u ELSE "canVerwerken":u, piNiveau).
        cArtnr = TextValue(poBody, "artnr":u, 100).
        IF plRecount THEN dNew = Quantity(poBody).
        DO TRANSACTION:
            FindArticle(cArtnr, TRUE, BUFFER bArticle).
            oCounts = LockCounts(bArticle.artnr, OUTPUT dCounted).
            iLastLog = LastLog(bArticle.artnr, TRUE).
            oState = CountState(BUFFER bArticle, iLastLog, oCounts, dCounted).
            AssertVersion(poBody, VersionOf(oState)).
            IF plRecount THEN DO:
                FOR EACH ttLockedCount:
                    FIND bCount WHERE ROWID(bCount) EQ ttLockedCount.rowKey EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED bCount THEN
                        UNDO, THROW NEW AppError("Telregel is in gebruik of gewijzigd.":u, 409).
                    IF NOT AVAILABLE bCount THEN
                        UNDO, THROW NEW AppError("Telregel is in gebruik of gewijzigd.":u, 409).
                    DELETE bCount.
                END.
                CREATE bCount.
                ASSIGN bCount.id = "":u bCount.artnr = bArticle.artnr
                       bCount.omschr = bArticle.omschr-n bCount.aantal = dNew.
                VALIDATE bCount.
                RELEASE bCount.
            END.
            ELSE DO:
                IF bArticle.aantal EQ ? OR dCounted LT 0 OR dCounted GT 999999999 THEN
                    UNDO, THROW NEW AppError("Onbekende voorraad of ongeldige telling: controleer het artikel.":u, 409).
                dDelta = dCounted - bArticle.aantal.
                IF dDelta NE 0 THEN DO:
                    bArticle.aantal = dCounted.
                    iLastLog = WriteLog(BUFFER bArticle, iLastLog, "I":u, dDelta, "INVENTARIS":u, "":u).
                    VALIDATE bArticle.
                END.
            END.
            oState = ArticleState(BUFFER bArticle, iLastLog).
            oState:Add("geteld":u, IF plRecount THEN dNew ELSE dCounted).
            oState:Add("delta":u, dDelta).
            RELEASE bArticle.
        END.
        RETURN oState.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige bevestiging.":u, 400).
        END CATCH.
        CATCH oDbError AS SysError:
            DuplicateConflict(oDbError).
            UNDO, THROW oDbError.
        END CATCH.
    END METHOD.

    METHOD PUBLIC JsonObject CorrectStock(INPUT poBody AS JsonObject, INPUT pcUser AS CHARACTER, INPUT piNiveau AS INTEGER):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE VARIABLE oState AS JsonObject NO-UNDO.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cReason AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cLocation AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLastLog AS INTEGER NO-UNDO.
        DEFINE VARIABLE dAmount AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dNew AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dDelta AS DECIMAL NO-UNDO.

        RequireWrite("canCorrigeren":u, piNiveau).
        cArtnr = TextValue(poBody, "artnr":u, 100).
        cType = TextValue(poBody, "type":u, 1).
        cReason = TextValue(poBody, "opm":u, 30).
        dAmount = Quantity(poBody).
        IF LOOKUP(cType, "+,-,=":u) EQ 0 OR (cType NE "=":u AND dAmount EQ 0) THEN
            UNDO, THROW NEW AppError("Kies +, - of =; optellen en aftrekken vereisen een positief aantal.":u, 400).
        IF poBody:Has("magazijn":u) THEN DO:
            cLocation = TRIM(poBody:GetCharacter("magazijn":u)).
            IF cLocation EQ ? OR LENGTH(cLocation) GT 10 THEN
                UNDO, THROW NEW AppError("Magazijn mag maximaal 10 tekens bevatten.":u, 400).
        END.
        ELSE cLocation = ?.
        DO TRANSACTION:
            FindArticle(cArtnr, TRUE, BUFFER bArticle).
            iLastLog = LastLog(bArticle.artnr, TRUE).
            AssertVersion(poBody, VersionOf(ArticleState(BUFFER bArticle, iLastLog))).
            IF bArticle.aantal EQ ? THEN
                UNDO, THROW NEW AppError("De vrije voorraad is onbekend.":u, 409).
            dNew = IF cType EQ "=":u THEN dAmount
                   ELSE IF cType EQ "+":u THEN bArticle.aantal + dAmount ELSE bArticle.aantal - dAmount.
            IF cType EQ "-":u AND dNew LT 0 THEN
                UNDO, THROW NEW AppError("Onvoldoende vrije voorraad voor deze correctie.":u, 409).
            IF dNew GT 999999999 THEN
                UNDO, THROW NEW AppError("De nieuwe voorraad valt buiten het geldige bereik.":u, 400).
            dDelta = dNew - bArticle.aantal.
            bArticle.aantal = dNew.
            IF cLocation NE ? THEN bArticle.magazijn = cLocation.
            iLastLog = WriteLog(BUFFER bArticle, iLastLog, "S":u, dDelta, cReason, pcUser).
            VALIDATE bArticle.
            oState = ArticleState(BUFFER bArticle, iLastLog).
            oState:Add("delta":u, dDelta).
            oState:Add("version":u, VersionOf(ArticleState(BUFFER bArticle, iLastLog))).
            RELEASE bArticle.
        END.
        RETURN oState.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige correctie.":u, 400).
        END CATCH.
        CATCH oDbError AS SysError:
            DuplicateConflict(oDbError).
            UNDO, THROW oDbError.
        END CATCH.
    END METHOD.
END CLASS.
