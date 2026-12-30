USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonDataType.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.
USING Progress.Lang.SysError.
USING Luna.BusinessLogic.CodeLijstHelper.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.KortingBeheerBE:

    DEFINE TEMP-TABLE ttLijn NO-UNDO
        FIELD artnr LIKE basis-lijn.artnr
        INDEX ixLijn IS UNIQUE PRIMARY artnr.

    METHOD PRIVATE CHARACTER RequiredText(INPUT poBody AS JsonObject, INPUT pcField AS CHARACTER,
        INPUT piMax AS INTEGER):
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.

        IF NOT poBody:Has(pcField) OR poBody:GetType(pcField) NE JsonDataType:STRING THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet tekst zijn.":u, pcField), 400).
        cValue = TRIM(poBody:GetCharacter(pcField)).
        IF cValue EQ ? OR cValue EQ "":u OR LENGTH(cValue) GT piMax THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet 1 tot &2 tekens bevatten.":u, pcField, piMax), 400).
        RETURN cValue.
    END METHOD.

    METHOD PRIVATE DECIMAL RequiredNumber(INPUT poBody AS JsonObject, INPUT pcField AS CHARACTER):
        DEFINE VARIABLE dValue AS DECIMAL NO-UNDO.

        IF NOT poBody:Has(pcField) OR poBody:GetType(pcField) NE JsonDataType:NUMBER THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet een getal zijn.":u, pcField), 400).
        dValue = poBody:GetDecimal(pcField) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR dValue EQ ? THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 is geen geldig getal.":u, pcField), 400).
        RETURN dValue.
    END METHOD.

    METHOD PRIVATE INTEGER RequiredKlantnr(INPUT poBody AS JsonObject, INPUT pcField AS CHARACTER):
        DEFINE VARIABLE dValue AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.

        dValue = RequiredNumber(poBody, pcField).
        iValue = INTEGER(dValue) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iValue EQ ? OR iValue NE dValue THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet een geheel getal zijn.":u, pcField), 400).
        RETURN iValue.
    END METHOD.

    METHOD PRIVATE DATE RequiredDate(INPUT poBody AS JsonObject, INPUT pcField AS CHARACTER):
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dValue AS DATE NO-UNDO.

        IF NOT poBody:Has(pcField) OR poBody:GetType(pcField) NE JsonDataType:STRING THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige &1. Gebruik jjjj-mm-dd.":u, pcField), 400).
        cValue = poBody:GetCharacter(pcField).
        IF LENGTH(cValue) EQ 10 AND SUBSTRING(cValue, 5, 1) EQ "-":u
            AND SUBSTRING(cValue, 8, 1) EQ "-":u
            AND LENGTH(REPLACE(cValue, "-":u, "")) EQ 8
            AND TRIM(REPLACE(cValue, "-":u, ""), "0123456789":u) EQ "" THEN
            dValue = DATE(INTEGER(SUBSTRING(cValue, 6, 2)), INTEGER(SUBSTRING(cValue, 9, 2)),
                          INTEGER(SUBSTRING(cValue, 1, 4))) NO-ERROR.
        IF dValue EQ ? OR ISO-DATE(dValue) NE cValue THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige &1. Gebruik jjjj-mm-dd.":u, pcField), 400).
        RETURN dValue.
    END METHOD.

    METHOD PRIVATE LOGICAL IsConfirmed(INPUT poBody AS JsonObject):
        IF NOT poBody:Has("confirm":u) THEN RETURN FALSE.
        IF poBody:GetType("confirm":u) NE JsonDataType:BOOLEAN THEN
            UNDO, THROW NEW AppError("confirm moet true of false zijn.":u, 400).
        RETURN poBody:GetLogical("confirm":u).
    END METHOD.

    METHOD PRIVATE CHARACTER RequireKlant(INPUT piKlnr AS INTEGER):
        DEFINE BUFFER bKlant FOR klant.

        FIND FIRST bKlant WHERE bKlant.klnr EQ piKlnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bKlant THEN
            UNDO, THROW NEW AppError("Klant niet gevonden.":u, 404).
        RETURN bKlant.naam.
    END METHOD.

    METHOD PRIVATE VOID RethrowWriteError(INPUT poError AS SysError):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        DO i = 1 TO poError:NumMessages:
            IF poError:GetMessageNum(i) EQ 132 THEN
                UNDO, THROW NEW AppError("Deze code bestaat al.":u, 409).
        END.
        UNDO, THROW poError.
    END METHOD.

    METHOD PRIVATE JsonObject ListResult(INPUT poItems AS JsonArray, INPUT piTotal AS INTEGER,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        oResult = NEW JsonObject().
        oResult:Add("items":u, poItems).
        oResult:Add("total":u, piTotal).
        oResult:Add("canWrite":u, CodeLijstHelper:CanWrite(piNiveau, plAdmin, "admin_1_2":u)).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID ReadLijnen(INPUT poBody AS JsonObject, INPUT plCreate AS LOGICAL):
        DEFINE VARIABLE aLijnen AS JsonArray NO-UNDO.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        EMPTY TEMP-TABLE ttLijn.
        IF plCreate AND NOT poBody:Has("lijnen":u) THEN RETURN.
        IF NOT poBody:Has("lijnen":u) OR poBody:GetType("lijnen":u) NE JsonDataType:ARRAY THEN
            UNDO, THROW NEW AppError("lijnen moet een lijst met voorzetsels zijn.":u, 400).
        aLijnen = poBody:GetJsonArray("lijnen":u).
        DO i = 1 TO aLijnen:Length:
            IF aLijnen:GetType(i) NE JsonDataType:STRING THEN
                UNDO, THROW NEW AppError("lijnen moet voorzetsels als tekst bevatten.":u, 400).
            cArtnr = TRIM(aLijnen:GetCharacter(i)).
            IF cArtnr EQ ? OR cArtnr EQ "":u OR LENGTH(cArtnr) GT 50 THEN
                UNDO, THROW NEW AppError("Een voorzetsel moet 1 tot 50 tekens bevatten.":u, 400).
            IF NOT CAN-FIND(FIRST lever-voorzet WHERE lever-voorzet.voorzetsel EQ cArtnr NO-LOCK) THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("Onbekend voorzetsel: &1.":u, cArtnr), 400).
            IF NOT CAN-FIND(FIRST ttLijn WHERE ttLijn.artnr EQ cArtnr) THEN DO:
                CREATE ttLijn.
                ttLijn.artnr = cArtnr.
            END.
        END.
    END METHOD.

    METHOD PRIVATE VOID DeleteLijnen(INPUT pcKode AS CHARACTER):
        DEFINE BUFFER bRead FOR basis-lijn.
        DEFINE BUFFER bLine FOR basis-lijn.

        FOR EACH bRead WHERE bRead.kode EQ pcKode NO-LOCK:
            FIND bLine WHERE ROWID(bLine) EQ ROWID(bRead) EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bLine THEN
                UNDO, THROW NEW AppError("Record is in gebruik door een andere gebruiker.":u, 409).
            IF NOT AVAILABLE bLine OR bLine.kode NE pcKode THEN
                UNDO, THROW NEW AppError("De basisregels zijn gewijzigd. Probeer opnieuw.":u, 409).
            DELETE bLine.
        END.
    END METHOD.

    METHOD PRIVATE JsonObject BasisRow(BUFFER pbBasis FOR basis):
        DEFINE BUFFER bLine FOR basis-lijn.
        DEFINE VARIABLE aLijnen AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.

        aLijnen = NEW JsonArray().
        FOR EACH bLine WHERE bLine.kode EQ pbBasis.kode NO-LOCK BY bLine.artnr:
            aLijnen:Add(bLine.artnr).
        END.
        oItem = NEW JsonObject().
        oItem:Add("kode":u, pbBasis.kode).
        oItem:Add("korting":u, pbBasis.korting).
        oItem:Add("lijnen":u, aLijnen).
        RETURN oItem.
    END METHOD.

    METHOD PUBLIC JsonObject ListBasis(INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE BUFFER bRow FOR basis.
        DEFINE VARIABLE aItems AS JsonArray NO-UNDO.

        aItems = NEW JsonArray().
        FOR EACH bRow NO-LOCK BY bRow.kode:
            aItems:Add(BasisRow(BUFFER bRow)).
        END.
        RETURN ListResult(aItems, aItems:Length, piNiveau, plAdmin).
    END METHOD.

    METHOD PUBLIC JsonObject GetBasis(INPUT pcKode AS CHARACTER):
        DEFINE BUFFER bRow FOR basis.

        FIND FIRST bRow WHERE bRow.kode EQ pcKode NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bRow THEN
            UNDO, THROW NEW AppError("Basiskorting niet gevonden.":u, 404).
        RETURN BasisRow(BUFFER bRow).
    END METHOD.

    METHOD PUBLIC JsonObject CreateBasis(INPUT poBody AS JsonObject, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        RETURN SaveBasis("":u, poBody, piNiveau, plAdmin, pcUser, TRUE).
    END METHOD.

    METHOD PUBLIC JsonObject UpdateBasis(INPUT pcKode AS CHARACTER, INPUT poBody AS JsonObject, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        RETURN SaveBasis(pcKode, poBody, piNiveau, plAdmin, pcUser, FALSE).
    END METHOD.

    METHOD PRIVATE JsonObject SaveBasis(INPUT pcKode AS CHARACTER, INPUT poBody AS JsonObject,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER, INPUT plCreate AS LOGICAL):
        DEFINE BUFFER bRow FOR basis.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE BUFFER bLine FOR basis-lijn.
        DEFINE VARIABLE dKorting AS DECIMAL NO-UNDO.

        CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, "admin_1_2":u).
        IF NOT plCreate AND poBody:Has("kode":u) THEN
            UNDO, THROW NEW AppError("De primaire code kan niet worden gewijzigd.":u, 400).
        IF plCreate THEN DO:
            pcKode = RequiredText(poBody, "kode":u, 10).
        END.
        IF NOT plCreate OR poBody:Has("korting":u) THEN dKorting = RequiredNumber(poBody, "korting":u).
        IF dKorting LT 0 OR dKorting GT 100 THEN
            UNDO, THROW NEW AppError("korting moet tussen 0 en 100 liggen.":u, 400).
        ReadLijnen(poBody, plCreate).
        DO TRANSACTION:
            FIND FIRST bRow WHERE bRow.kode EQ pcKode EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bRow THEN
                UNDO, THROW NEW AppError("Record is in gebruik door een andere gebruiker.":u, 409).
            IF plCreate THEN DO:
                IF AVAILABLE bRow THEN
                    UNDO, THROW NEW AppError("Deze code bestaat al.":u, 409).
                CREATE bRow.
                bRow.kode = pcKode.
            END.
            ELSE DO:
                IF NOT AVAILABLE bRow THEN
                    UNDO, THROW NEW AppError("Basiskorting niet gevonden.":u, 404).
            END.
            bRow.korting = dKorting.
            IF NOT plCreate THEN DeleteLijnen(pcKode).
            FOR EACH ttLijn:
                CREATE bLine.
                ASSIGN bLine.kode = bRow.kode
                       bLine.artnr = ttLijn.artnr.
                VALIDATE bLine.
                RELEASE bLine.
            END.
            VALIDATE bRow.
            oRow = BasisRow(BUFFER bRow).
            RELEASE bRow.
            CATCH oError AS SysError:
                RethrowWriteError(oError).
            END CATCH.
        END.
        CodeLijstHelper:LogAudit((IF plCreate THEN "create":u ELSE "update":u), "basis":u, pcKode, pcUser).
        RETURN oRow.
    END METHOD.

    METHOD PUBLIC VOID DeleteBasis(INPUT pcKode AS CHARACTER, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bRow FOR basis.

        CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, "admin_1_2":u).
        DO TRANSACTION:
            FIND FIRST bRow WHERE bRow.kode EQ pcKode EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bRow THEN
                UNDO, THROW NEW AppError("Record is in gebruik door een andere gebruiker.":u, 409).
            IF NOT AVAILABLE bRow THEN
                UNDO, THROW NEW AppError("Basiskorting niet gevonden.":u, 404).
            DeleteLijnen(bRow.kode).
            DELETE bRow.
        END.
        CodeLijstHelper:LogAudit("delete":u, "basis":u, pcKode, pcUser).
    END METHOD.

    METHOD PUBLIC JsonObject ApplyBasisToKlant(INPUT pcKode AS CHARACTER, INPUT poBody AS JsonObject,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bBasis FOR basis.
        DEFINE BUFFER bLine FOR basis-lijn.
        DEFINE BUFFER bKorting FOR korting.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE cKlnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cNaam AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lConfirm AS LOGICAL NO-UNDO.
        DEFINE VARIABLE iCreate AS INTEGER NO-UNDO.
        DEFINE VARIABLE iSkip AS INTEGER NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        lConfirm = IsConfirmed(poBody).
        IF lConfirm THEN CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, "admin_1_2":u).
        ASSIGN iKlnr = RequiredKlantnr(poBody, "klnr":u)
               cKlnr = STRING(iKlnr)
               cNaam = RequireKlant(iKlnr).

        DO TRANSACTION:
            IF lConfirm THEN DO:
                FIND FIRST bBasis WHERE bBasis.kode EQ pcKode EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bBasis THEN
                    UNDO, THROW NEW AppError("Record is in gebruik door een andere gebruiker.":u, 409).
            END.
            ELSE FIND FIRST bBasis WHERE bBasis.kode EQ pcKode NO-LOCK NO-ERROR.
            IF NOT AVAILABLE bBasis THEN
                UNDO, THROW NEW AppError("Basiskorting niet gevonden.":u, 404).
            FOR EACH bLine WHERE bLine.kode EQ bBasis.kode NO-LOCK:
                IF CAN-FIND(FIRST bKorting WHERE bKorting.klnr EQ cKlnr
                    AND bKorting.artnr EQ bLine.artnr NO-LOCK) THEN DO:
                    iSkip = iSkip + 1.
                    NEXT.
                END.

                iCreate = iCreate + 1.
                IF lConfirm THEN DO:
                    CREATE bKorting.
                    ASSIGN bKorting.klnr = cKlnr
                           bKorting.artnr = bLine.artnr
                           bKorting.korting = bBasis.korting
                           bKorting.swGroep = FALSE.
                    VALIDATE bKorting.
                    RELEASE bKorting.
                END.
            END.
            oResult = NEW JsonObject().
            oResult:Add("kode":u, bBasis.kode).
            oResult:Add("klnr":u, iKlnr).
            oResult:Add("klantNaam":u, cNaam).
            oResult:Add("korting":u, bBasis.korting).
            oResult:Add((IF lConfirm THEN "createdCount":u ELSE "toCreate":u), iCreate).
            oResult:Add((IF lConfirm THEN "skippedCount":u ELSE "toSkip":u), iSkip).
            oResult:Add("total":u, iCreate + iSkip).
            oResult:Add("confirmed":u, lConfirm).
            RELEASE bBasis.
            CATCH oError AS SysError:
                RethrowWriteError(oError).
            END CATCH.
        END.
        IF lConfirm THEN CodeLijstHelper:LogAudit("apply":u, "basis":u, pcKode + "/":u + cKlnr, pcUser).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE LOGICAL ActieActief(INPUT pdVan AS DATE, INPUT pdTot AS DATE):
        RETURN pdVan NE ? AND pdTot NE ? AND pdVan LE TODAY AND pdTot GE TODAY.
    END METHOD.

    METHOD PRIVATE JsonObject ActieRow(BUFFER pbActie FOR actie):
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.

        FIND FIRST bArtikel WHERE bArtikel.artnr EQ pbActie.artnr NO-LOCK NO-ERROR.
        oItem = NEW JsonObject().
        oItem:Add("artnr":u, pbActie.artnr).
        oItem:Add("omschr":u, (IF AVAILABLE bArtikel THEN bArtikel.omschr-n ELSE "":u)).
        IF AVAILABLE bArtikel THEN oItem:Add("basisVprijs":u, bArtikel.vprijs).
        ELSE oItem:AddNull("basisVprijs":u).
        oItem:Add("vprijs":u, pbActie.vprijs).
        IF pbActie.vdatum EQ ? THEN oItem:AddNull("vdatum":u).
        ELSE oItem:Add("vdatum":u, ISO-DATE(pbActie.vdatum)).
        IF pbActie.tdatum EQ ? THEN oItem:AddNull("tdatum":u).
        ELSE oItem:Add("tdatum":u, ISO-DATE(pbActie.tdatum)).
        oItem:Add("actief":u, ActieActief(pbActie.vdatum, pbActie.tdatum)).
        RETURN oItem.
    END METHOD.

    METHOD PUBLIC JsonObject ListActies(INPUT pcQuery AS CHARACTER, INPUT plAlleenActief AS LOGICAL,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE BUFFER bRow FOR actie.
        DEFINE VARIABLE aItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE cQuery AS CHARACTER NO-UNDO.

        ASSIGN aItems = NEW JsonArray()
               cQuery = TRIM(pcQuery).
        FOR EACH bRow NO-LOCK BY bRow.artnr:
            IF plAlleenActief AND NOT ActieActief(bRow.vdatum, bRow.tdatum) THEN NEXT.
            oItem = ActieRow(BUFFER bRow).
            IF cQuery NE "":u AND NOT Contains(bRow.artnr, cQuery)
                AND NOT Contains(oItem:GetCharacter("omschr":u), cQuery) THEN NEXT.
            aItems:Add(oItem).
        END.
        RETURN ListResult(aItems, aItems:Length, piNiveau, plAdmin).
    END METHOD.

    METHOD PUBLIC JsonObject GetActie(INPUT pcArtnr AS CHARACTER):
        DEFINE BUFFER bRow FOR actie.

        FIND FIRST bRow WHERE bRow.artnr EQ pcArtnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bRow THEN
            UNDO, THROW NEW AppError("Actieprijs niet gevonden.":u, 404).
        RETURN ActieRow(BUFFER bRow).
    END METHOD.

    METHOD PUBLIC JsonObject CreateActie(INPUT poBody AS JsonObject, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        RETURN SaveActie("":u, poBody, piNiveau, plAdmin, pcUser, TRUE).
    END METHOD.

    METHOD PUBLIC JsonObject UpdateActie(INPUT pcArtnr AS CHARACTER, INPUT poBody AS JsonObject, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        RETURN SaveActie(pcArtnr, poBody, piNiveau, plAdmin, pcUser, FALSE).
    END METHOD.

    METHOD PRIVATE JsonObject SaveActie(INPUT pcArtnr AS CHARACTER, INPUT poBody AS JsonObject,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER, INPUT plCreate AS LOGICAL):
        DEFINE BUFFER bRow FOR actie.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE dPrijs AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dVan AS DATE NO-UNDO.
        DEFINE VARIABLE dTot AS DATE NO-UNDO.

        CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, "admin_1_2":u).
        IF NOT plCreate AND poBody:Has("artnr":u) THEN
            UNDO, THROW NEW AppError("De primaire code kan niet worden gewijzigd.":u, 400).
        IF plCreate THEN DO:
            pcArtnr = RequiredText(poBody, "artnr":u, 50).
            IF NOT CAN-FIND(FIRST artikel WHERE artikel.artnr EQ pcArtnr NO-LOCK) THEN
                UNDO, THROW NEW AppError("Artikel niet gevonden.":u, 400).
        END.
        ASSIGN dPrijs = RequiredNumber(poBody, "vprijs":u)
               dVan = RequiredDate(poBody, "vdatum":u)
               dTot = RequiredDate(poBody, "tdatum":u).
        IF dPrijs LT 0 THEN
            UNDO, THROW NEW AppError("vprijs mag niet negatief zijn.":u, 400).
        IF dVan GT dTot THEN
            UNDO, THROW NEW AppError("vdatum mag niet na tdatum liggen.":u, 400).
        DO TRANSACTION:
            FIND FIRST bRow WHERE bRow.artnr EQ pcArtnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bRow THEN
                UNDO, THROW NEW AppError("Record is in gebruik door een andere gebruiker.":u, 409).
            IF plCreate THEN DO:
                IF AVAILABLE bRow THEN
                    UNDO, THROW NEW AppError("Deze code bestaat al.":u, 409).
                CREATE bRow.
                bRow.artnr = pcArtnr.
            END.
            ELSE DO:
                IF NOT AVAILABLE bRow THEN
                    UNDO, THROW NEW AppError("Actieprijs niet gevonden.":u, 404).
            END.
            ASSIGN bRow.vprijs = dPrijs
                   bRow.vdatum = dVan
                   bRow.tdatum = dTot.
            VALIDATE bRow.
            oRow = ActieRow(BUFFER bRow).
            RELEASE bRow.
            CATCH oError AS SysError:
                RethrowWriteError(oError).
            END CATCH.
        END.
        CodeLijstHelper:LogAudit((IF plCreate THEN "create":u ELSE "update":u), "actie":u, pcArtnr, pcUser).
        RETURN oRow.
    END METHOD.

    METHOD PUBLIC VOID DeleteActie(INPUT pcArtnr AS CHARACTER, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bRow FOR actie.

        CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, "admin_1_2":u).
        DO TRANSACTION:
            FIND FIRST bRow WHERE bRow.artnr EQ pcArtnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bRow THEN
                UNDO, THROW NEW AppError("Record is in gebruik door een andere gebruiker.":u, 409).
            IF NOT AVAILABLE bRow THEN
                UNDO, THROW NEW AppError("Actieprijs niet gevonden.":u, 404).
            DELETE bRow.
        END.
        CodeLijstHelper:LogAudit("delete":u, "actie":u, pcArtnr, pcUser).
    END METHOD.

    METHOD PRIVATE LOGICAL Contains(INPUT pcValue AS CHARACTER, INPUT pcFilter AS CHARACTER):
        RETURN pcFilter EQ "":u OR (pcValue NE ? AND INDEX(LC(pcValue), LC(pcFilter)) GT 0).
    END METHOD.

    METHOD PRIVATE CHARACTER KortingKlantNaam(INPUT pcKlnr AS CHARACTER):
        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bSoort FOR soort.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.

        IF pcKlnr NE ? AND pcKlnr NE "":u AND TRIM(pcKlnr, "0123456789":u) EQ "":u THEN DO:
            iKlnr = INTEGER(pcKlnr) NO-ERROR.
            IF iKlnr NE ? AND ERROR-STATUS:NUM-MESSAGES EQ 0 THEN DO:
                FIND FIRST bKlant WHERE bKlant.klnr EQ iKlnr NO-LOCK NO-ERROR.
                IF AVAILABLE bKlant THEN RETURN bKlant.naam.
            END.
        END.
        FIND FIRST bSoort WHERE bSoort.kode EQ pcKlnr NO-LOCK NO-ERROR.
        RETURN (IF AVAILABLE bSoort THEN bSoort.omschr ELSE "":u).
    END METHOD.

    METHOD PRIVATE CHARACTER KortingArtikelOmschr(INPUT pcArtnr AS CHARACTER, INPUT plGroep AS LOGICAL):
        DEFINE BUFFER bGroep FOR groep.
        DEFINE BUFFER bArtikel FOR artikel.

        IF plGroep THEN DO:
            FIND FIRST bGroep WHERE bGroep.kode EQ pcArtnr NO-LOCK NO-ERROR.
            RETURN (IF AVAILABLE bGroep THEN bGroep.omschr ELSE "":u).
        END.
        FIND FIRST bArtikel WHERE bArtikel.artnr EQ pcArtnr NO-LOCK NO-ERROR.
        RETURN (IF AVAILABLE bArtikel THEN bArtikel.omschr-n ELSE "":u).
    END METHOD.

    METHOD PUBLIC JsonObject ListKortingen(INPUT pcKlnr AS CHARACTER, INPUT pcArtnr AS CHARACTER,
        INPUT pcQuery AS CHARACTER, INPUT pcSwGroep AS CHARACTER, INPUT piLimit AS INTEGER, INPUT piOffset AS INTEGER,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE BUFFER bRow FOR korting.
        DEFINE VARIABLE aItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE cNaam AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOmschr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iTotal AS INTEGER NO-UNDO.
        DEFINE VARIABLE iLimit AS INTEGER NO-UNDO.
        DEFINE VARIABLE iOffset AS INTEGER NO-UNDO.

        IF pcSwGroep NE "":u AND LOOKUP(pcSwGroep, "true,false":u) EQ 0 THEN
            UNDO, THROW NEW AppError("swGroep moet true of false zijn.":u, 400).
        ASSIGN aItems = NEW JsonArray()
               iLimit = (IF piLimit EQ ? OR piLimit LE 0 THEN 200 ELSE MINIMUM(piLimit, 500))
               iOffset = (IF piOffset EQ ? THEN 0 ELSE MAXIMUM(0, piOffset)).

        FOR EACH bRow NO-LOCK
            WHERE (pcSwGroep EQ "":u OR bRow.swGroep EQ (pcSwGroep EQ "true":u))
            BY bRow.klnr BY bRow.artnr BY bRow.swGroep:
            IF NOT Contains(bRow.klnr, pcKlnr) OR NOT Contains(bRow.artnr, pcArtnr) THEN NEXT.
            IF pcQuery NE "":u OR (iTotal GE iOffset AND aItems:Length LT iLimit) THEN
                ASSIGN cNaam = KortingKlantNaam(bRow.klnr)
                       cOmschr = KortingArtikelOmschr(bRow.artnr, bRow.swGroep).
            IF pcQuery NE "":u AND NOT Contains(bRow.klnr, pcQuery) AND NOT Contains(bRow.artnr, pcQuery)
                AND NOT Contains(cNaam, pcQuery) AND NOT Contains(cOmschr, pcQuery) THEN NEXT.

            iTotal = iTotal + 1.
            IF iTotal LE iOffset OR aItems:Length GE iLimit THEN NEXT.
            oItem = NEW JsonObject().
            oItem:Add("klnr":u, bRow.klnr).
            oItem:Add("artnr":u, bRow.artnr).
            oItem:Add("korting":u, bRow.korting).
            oItem:Add("swGroep":u, bRow.swGroep).
            oItem:Add("klantNaam":u, cNaam).
            oItem:Add("artikelOmschr":u, cOmschr).
            aItems:Add(oItem).
        END.
        oResult = ListResult(aItems, iTotal, piNiveau, plAdmin).
        oResult:Add("limit":u, iLimit).
        oResult:Add("offset":u, iOffset).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject CopyKortingen(INPUT poBody AS JsonObject, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bBron FOR korting.
        DEFINE BUFFER bDoelRead FOR korting.
        DEFINE BUFFER bDoel FOR korting.
        DEFINE BUFFER bDoelKlant FOR klant.
        DEFINE VARIABLE iVan AS INTEGER NO-UNDO.
        DEFINE VARIABLE iNaar AS INTEGER NO-UNDO.
        DEFINE VARIABLE cVan AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cNaar AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lConfirm AS LOGICAL NO-UNDO.
        DEFINE VARIABLE iBron AS INTEGER NO-UNDO.
        DEFINE VARIABLE iDoel AS INTEGER NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        lConfirm = IsConfirmed(poBody).
        IF lConfirm THEN CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, "admin_1_2":u).
        ASSIGN iVan = RequiredKlantnr(poBody, "vanKlnr":u)
               iNaar = RequiredKlantnr(poBody, "naarKlnr":u)
               cVan = STRING(iVan)
               cNaar = STRING(iNaar).
        IF iVan EQ iNaar THEN
            UNDO, THROW NEW AppError("Bron- en doelklant moeten verschillen.":u, 400).

        oResult = NEW JsonObject().
        oResult:Add("vanKlnr":u, iVan).
        oResult:Add("vanNaam":u, RequireKlant(iVan)).
        oResult:Add("naarKlnr":u, iNaar).
        oResult:Add("naarNaam":u, RequireKlant(iNaar)).
        oResult:Add("confirmed":u, lConfirm).

        IF NOT lConfirm THEN DO:
            FOR EACH bBron WHERE bBron.klnr EQ cVan NO-LOCK:
                iBron = iBron + 1.
            END.
            FOR EACH bDoelRead WHERE bDoelRead.klnr EQ cNaar NO-LOCK:
                iDoel = iDoel + 1.
            END.
            oResult:Add("bronAantal":u, iBron).
            oResult:Add("doelAantal":u, iDoel).
            RETURN oResult.
        END.

        DO TRANSACTION:
            FIND bDoelKlant WHERE bDoelKlant.klnr EQ iNaar EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bDoelKlant THEN
                UNDO, THROW NEW AppError("Record is in gebruik door een andere gebruiker.":u, 409).
            IF NOT AVAILABLE bDoelKlant THEN
                UNDO, THROW NEW AppError("Klant niet gevonden.":u, 404).
            FOR EACH bDoelRead WHERE bDoelRead.klnr EQ cNaar NO-LOCK:
                FIND bDoel WHERE ROWID(bDoel) EQ ROWID(bDoelRead) EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bDoel THEN
                    UNDO, THROW NEW AppError("Record is in gebruik door een andere gebruiker.":u, 409).
                IF NOT AVAILABLE bDoel OR bDoel.klnr NE cNaar THEN
                    UNDO, THROW NEW AppError("De doelkortingen zijn gewijzigd. Probeer opnieuw.":u, 409).
                DELETE bDoel.
                iDoel = iDoel + 1.
            END.
            FOR EACH bBron WHERE bBron.klnr EQ cVan NO-LOCK:
                CREATE bDoel.
                BUFFER-COPY bBron EXCEPT klnr TO bDoel ASSIGN bDoel.klnr = cNaar.
                VALIDATE bDoel.
                RELEASE bDoel.
                iBron = iBron + 1.
            END.
            RELEASE bDoelKlant.
            CATCH oError AS SysError:
                RethrowWriteError(oError).
            END CATCH.
        END.
        CodeLijstHelper:LogAudit("copy":u, "korting":u, cVan + "->":u + cNaar, pcUser).
        oResult:Add("deletedCount":u, iDoel).
        oResult:Add("copiedCount":u, iBron).
        RETURN oResult.
    END METHOD.

END CLASS.
