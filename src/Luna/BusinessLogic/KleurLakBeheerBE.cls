USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonDataType.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.CodeLijstHelper.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.KleurLakBeheerBE:

    METHOD PRIVATE CHARACTER TableName(INPUT pcList AS CHARACTER):
        CASE pcList:
            WHEN "afwerkingen":u THEN RETURN "led_kleurafwerking":u.
            WHEN "laktechnieken":u THEN RETURN "led_laktechniek":u.
            WHEN "technieklever":u THEN RETURN "led_technieklever":u.
            WHEN "qc-controlepunten":u THEN RETURN "QC_controlepunten":u.
        END CASE.
        UNDO, THROW NEW AppError("Onbekende kleur- of laklijst.":u, 404).
    END METHOD.

    METHOD PRIVATE CHARACTER FieldSpecs(INPUT pcList AS CHARACTER):
        CASE pcList:
            WHEN "afwerkingen":u THEN RETURN "kleursoort:5,kode:5,omschr:30,standaard:boolean":u.
            WHEN "laktechnieken":u THEN RETURN "kode:5,kleurafwerking:5,omschr:30,kleursoort:25":u.
            WHEN "technieklever":u THEN RETURN "laktechniek:5,kleursoort:5,ledType:20,levnr:integer,instelkost:decimal,vprijs:decimal":u.
            WHEN "qc-controlepunten":u THEN RETURN "profielgroep:15,swComplex:boolean,lijnnr:integer,omschr:80,swInfo:boolean":u.
        END CASE.
        UNDO, THROW NEW AppError("Onbekende kleur- of laklijst.":u, 404).
    END METHOD.

    METHOD PRIVATE INTEGER KeyCount(INPUT pcList AS CHARACTER):
        RETURN (IF pcList EQ "technieklever":u THEN 4 ELSE IF pcList EQ "qc-controlepunten":u THEN 3 ELSE 2).
    END METHOD.

    METHOD PRIVATE CHARACTER DbField(INPUT pcField AS CHARACTER):
        RETURN (IF pcField EQ "ledType":u THEN "led-type":u ELSE pcField).
    END METHOD.

    METHOD PRIVATE VOID InvalidField(INPUT pcName AS CHARACTER):
        UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldig veld: &1.":u, pcName), 400).
    END METHOD.

    METHOD PRIVATE VOID ValidateValue(INPUT poData AS JsonObject, INPUT pcName AS CHARACTER,
        INPUT pcType AS CHARACTER, INPUT plKey AS LOGICAL):
        DEFINE VARIABLE cText AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dValue AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        CASE pcType:
            WHEN "boolean":u THEN DO:
                IF poData:GetType(pcName) NE JsonDataType:BOOLEAN THEN InvalidField(pcName).
            END.
            WHEN "integer":u OR WHEN "decimal":u THEN DO:
                IF poData:GetType(pcName) NE JsonDataType:NUMBER THEN InvalidField(pcName).
                dValue = poData:GetDecimal(pcName) NO-ERROR.
                IF ERROR-STATUS:NUM-MESSAGES GT 0 OR dValue EQ ? THEN InvalidField(pcName).
                IF pcType EQ "integer":u THEN DO:
                    iValue = poData:GetInteger(pcName) NO-ERROR.
                    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iValue EQ ? OR iValue NE dValue OR iValue LE 0 THEN
                        InvalidField(pcName).
                END.
            END.
            OTHERWISE DO:
                IF poData:GetType(pcName) NE JsonDataType:STRING THEN InvalidField(pcName).
                cText = poData:GetCharacter(pcName).
                IF cText EQ ? OR LENGTH(cText) GT INTEGER(pcType) THEN InvalidField(pcName).
                IF plKey THEN DO:
                    IF TRIM(cText) EQ "":u OR LENGTH(cText) NE LENGTH(TRIM(cText)) THEN InvalidField(pcName).
                    DO i = 1 TO LENGTH(cText):
                        IF ASC(SUBSTRING(cText, i, 1)) LT 32 THEN InvalidField(pcName).
                    END.
                END.
                IF pcName EQ "ledType":u AND LOOKUP(cText, "Geen,SIKTA,Profiel,Toebehoren":u) EQ 0 THEN InvalidField(pcName).
            END.
        END CASE.
    END METHOD.

    METHOD PRIVATE VOID ValidateBody(INPUT pcList AS CHARACTER, INPUT poBody AS JsonObject, INPUT plCreate AS LOGICAL):
        DEFINE VARIABLE cSpecs AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cNames AS CHARACTER EXTENT NO-UNDO.
        DEFINE VARIABLE cName AS CHARACTER CASE-SENSITIVE NO-UNDO.
        DEFINE VARIABLE cSpec AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iKeys AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE j AS INTEGER NO-UNDO.

        IF NOT VALID-OBJECT(poBody) THEN
            UNDO, THROW NEW AppError("Geef een JSON-object op.":u, 400).
        ASSIGN cSpecs = FieldSpecs(pcList)
               iKeys = KeyCount(pcList)
               cNames = poBody:GetNames().
        IF EXTENT(cNames) EQ ? OR EXTENT(cNames) EQ 0 THEN
            UNDO, THROW NEW AppError("Geef minstens een veld op.":u, 400).

        DO i = 1 TO EXTENT(cNames):
            cName = cNames[i].
            IF plCreate AND pcList EQ "qc-controlepunten":u AND cName EQ "insertBeforeLijnnr":u THEN DO:
                ValidateValue(poBody, cName, "integer":u, FALSE).
                NEXT.
            END.
            DO j = 1 TO NUM-ENTRIES(cSpecs):
                cSpec = ENTRY(j, cSpecs).
                IF cName EQ ENTRY(1, cSpec, ":":u) THEN LEAVE.
            END.
            IF j GT NUM-ENTRIES(cSpecs) THEN InvalidField(cName).
            IF j LE iKeys AND (NOT plCreate OR cName EQ "lijnnr":u) THEN
                UNDO, THROW NEW AppError("De primaire sleutel kan niet worden opgegeven bij deze actie.":u, 400).
            ValidateValue(poBody, cName, ENTRY(2, cSpec, ":":u), j LE iKeys).
        END.
        IF plCreate THEN DO i = 1 TO iKeys:
            cName = ENTRY(1, ENTRY(i, cSpecs), ":":u).
            IF cName NE "lijnnr":u AND NOT poBody:Has(cName) THEN InvalidField(cName).
        END.
    END METHOD.

    METHOD PRIVATE CHARACTER KeyWhere(INPUT pcList AS CHARACTER, INPUT poKey AS JsonObject):
        DEFINE VARIABLE cWhere AS CHARACTER NO-UNDO INITIAL "WHERE ":u.
        DEFINE VARIABLE cName AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cText AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        DO i = 1 TO KeyCount(pcList):
            ASSIGN cName = ENTRY(1, ENTRY(i, FieldSpecs(pcList)), ":":u)
                   cType = ENTRY(2, ENTRY(i, FieldSpecs(pcList)), ":":u).
            IF NOT poKey:Has(cName) THEN InvalidField(cName).
            ValidateValue(poKey, cName, cType, TRUE).
            CASE cType:
                WHEN "boolean":u THEN cText = (IF poKey:GetLogical(cName) THEN "TRUE":u ELSE "FALSE":u).
                WHEN "integer":u THEN cText = STRING(poKey:GetInteger(cName)).
                OTHERWISE cText = QUOTER(REPLACE(poKey:GetCharacter(cName), CHR(126), CHR(126) + CHR(126))).
            END CASE.
            IF i GT 1 THEN cWhere = cWhere + " AND ":u.
            cWhere = cWhere + DbField(cName) + " EQ ":u + cText.
        END.
        RETURN cWhere.
    END METHOD.

    METHOD PRIVATE JsonObject CopyRow(INPUT pcList AS CHARACTER, INPUT phRow AS HANDLE):
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE cSpec AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cName AS CHARACTER NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        oRow = NEW JsonObject().
        DO i = 1 TO NUM-ENTRIES(FieldSpecs(pcList)):
            ASSIGN cSpec = ENTRY(i, FieldSpecs(pcList))
                   cName = ENTRY(1, cSpec, ":":u)
                   hField = phRow:BUFFER-FIELD(DbField(cName)).
            CASE ENTRY(2, cSpec, ":":u):
                WHEN "boolean":u THEN oRow:Add(cName, LOGICAL(hField:BUFFER-VALUE)).
                WHEN "integer":u THEN oRow:Add(cName, INTEGER(hField:BUFFER-VALUE)).
                WHEN "decimal":u THEN oRow:Add(cName, DECIMAL(hField:BUFFER-VALUE)).
                OTHERWISE oRow:Add(cName, STRING(hField:BUFFER-VALUE)).
            END CASE.
        END.
        RETURN oRow.
    END METHOD.

    METHOD PRIVATE VOID ApplyFields(INPUT pcList AS CHARACTER, INPUT poData AS JsonObject, INPUT phRow AS HANDLE):
        DEFINE VARIABLE cSpec AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cName AS CHARACTER NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        DO i = 1 TO NUM-ENTRIES(FieldSpecs(pcList)):
            ASSIGN cSpec = ENTRY(i, FieldSpecs(pcList))
                   cName = ENTRY(1, cSpec, ":":u).
            IF NOT poData:Has(cName) THEN NEXT.
            hField = phRow:BUFFER-FIELD(DbField(cName)).
            CASE ENTRY(2, cSpec, ":":u):
                WHEN "boolean":u THEN hField:BUFFER-VALUE = poData:GetLogical(cName).
                WHEN "integer":u THEN hField:BUFFER-VALUE = poData:GetInteger(cName).
                WHEN "decimal":u THEN hField:BUFFER-VALUE = poData:GetDecimal(cName).
                OTHERWISE hField:BUFFER-VALUE = poData:GetCharacter(cName).
            END CASE.
        END.
    END METHOD.

    METHOD PUBLIC JsonObject ListItems(INPUT pcList AS CHARACTER, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE hQuery AS HANDLE NO-UNDO.
        DEFINE VARIABLE aItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + TableName(pcList)).
        CREATE QUERY hQuery.
        hQuery:SET-BUFFERS(hRow).
        hQuery:QUERY-PREPARE("FOR EACH ":u + hRow:NAME + " NO-LOCK":u).
        hQuery:QUERY-OPEN().
        aItems = NEW JsonArray().
        DO WHILE hQuery:GET-NEXT(NO-LOCK):
            aItems:Add(CopyRow(pcList, hRow)).
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, aItems).
        oResult:Add("total":u, aItems:Length).
        oResult:Add("canWrite":u, CodeLijstHelper:CanWrite(piNiveau, plAdmin, "admin_1_2":u)).
        RETURN oResult.
        FINALLY:
            IF VALID-HANDLE(hQuery) THEN DELETE OBJECT hQuery.
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PUBLIC JsonObject GetItem(INPUT pcList AS CHARACTER, INPUT poKey AS JsonObject):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE cWhere AS CHARACTER NO-UNDO.

        cWhere = KeyWhere(pcList, poKey).
        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + TableName(pcList)).
        hRow:FIND-FIRST(cWhere, NO-LOCK) NO-ERROR.
        IF NOT hRow:AVAILABLE THEN
            UNDO, THROW NEW AppError("Code niet gevonden.":u, 404).
        RETURN CopyRow(pcList, hRow).
        FINALLY:
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PUBLIC JsonObject SaveItem(INPUT pcList AS CHARACTER, INPUT poKey AS JsonObject,
        INPUT poBody AS JsonObject, INPUT plCreate AS LOGICAL, INPUT piNiveau AS INTEGER,
        INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE cWhere AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE BUFFER bSoort FOR led_kleursoort.
        DEFINE BUFFER bGroep FOR led_profielgroep.

        CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, "admin_1_2":u).
        ValidateBody(pcList, poBody, plCreate).
        IF plCreate THEN poKey = poBody.
        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + TableName(pcList)).
        DO TRANSACTION ON ERROR UNDO, THROW:
            IF pcList EQ "afwerkingen":u THEN DO:
                FIND bSoort WHERE bSoort.kode EQ poKey:GetCharacter("kleursoort":u)
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bSoort THEN LockConflict().
                IF NOT AVAILABLE bSoort THEN InvalidField("kleursoort":u).
            END.
            IF plCreate AND pcList EQ "qc-controlepunten":u THEN DO:
                FIND bGroep WHERE bGroep.kode EQ poKey:GetCharacter("profielgroep":u)
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bGroep THEN LockConflict().
                IF NOT AVAILABLE bGroep THEN InvalidField("profielgroep":u).
                poKey:Add("lijnnr":u, AllocateQcLine(poKey)).
            END.
            cWhere = KeyWhere(pcList, poKey).
            hRow:FIND-FIRST(cWhere, EXCLUSIVE-LOCK, NO-WAIT) NO-ERROR.
            IF hRow:LOCKED THEN LockConflict().
            IF plCreate THEN DO:
                IF hRow:AVAILABLE THEN
                    UNDO, THROW NEW AppError("Deze code bestaat al.":u, 409).
                hRow:BUFFER-CREATE().
            END.
            ELSE IF NOT hRow:AVAILABLE THEN
                UNDO, THROW NEW AppError("Code niet gevonden.":u, 404).

            ValidateReferences(pcList, poKey, poBody, plCreate).
            ApplyFields(pcList, poBody, hRow).
            IF pcList EQ "afwerkingen":u AND poBody:Has("standaard":u) AND poBody:GetLogical("standaard":u) THEN
                ResetAfwerking(poKey:GetCharacter("kleursoort":u), poKey:GetCharacter("kode":u)).
            hRow:BUFFER-VALIDATE().
            oRow = CopyRow(pcList, hRow).
            hRow:BUFFER-RELEASE().
            RELEASE bSoort.
            RELEASE bGroep.

            CATCH oError AS Progress.Lang.SysError:
                DO i = 1 TO oError:NumMessages:
                    IF oError:GetMessageNum(i) EQ 132 THEN
                        UNDO, THROW NEW AppError("Deze code bestaat al.":u, 409).
                END.
                UNDO, THROW oError.
            END CATCH.
        END.
        CodeLijstHelper:LogAudit((IF plCreate THEN "create":u ELSE "update":u), TableName(pcList), cWhere, pcUser).
        RETURN oRow.
        FINALLY:
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE VOID ValidateReferences(INPUT pcList AS CHARACTER, INPUT poKey AS JsonObject,
        INPUT poBody AS JsonObject, INPUT plCreate AS LOGICAL):
        DEFINE VARIABLE cSoorten AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSoort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cAfwerking AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTechniek AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLevnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        IF pcList EQ "laktechnieken":u THEN DO:
            cAfwerking = poKey:GetCharacter("kleurafwerking":u).
            IF plCreate AND NOT CAN-FIND(FIRST led_kleurafwerking WHERE led_kleurafwerking.kode EQ cAfwerking NO-LOCK) THEN
                InvalidField("kleurafwerking":u).
            IF poBody:Has("kleursoort":u) THEN DO:
                cSoorten = poBody:GetCharacter("kleursoort":u).
                DO i = 1 TO NUM-ENTRIES(cSoorten):
                    cSoort = TRIM(ENTRY(i, cSoorten)).
                    IF cSoort NE "":u AND NOT CAN-FIND(FIRST led_kleursoort WHERE led_kleursoort.kode EQ cSoort NO-LOCK) THEN
                        InvalidField("kleursoort":u).
                END.
            END.
        END.
        IF pcList EQ "technieklever":u AND plCreate THEN DO:
            ASSIGN cTechniek = poKey:GetCharacter("laktechniek":u)
                   cSoort = poKey:GetCharacter("kleursoort":u)
                   iLevnr = poKey:GetInteger("levnr":u).
            IF NOT CAN-FIND(FIRST led_laktechniek WHERE led_laktechniek.kode EQ cTechniek NO-LOCK) THEN InvalidField("laktechniek":u).
            IF NOT CAN-FIND(FIRST led_kleursoort WHERE led_kleursoort.kode EQ cSoort NO-LOCK) THEN InvalidField("kleursoort":u).
            IF NOT CAN-FIND(FIRST lever WHERE lever.levnr EQ iLevnr NO-LOCK) THEN InvalidField("levnr":u).
        END.
    END METHOD.

    METHOD PRIVATE VOID LockConflict():
        UNDO, THROW NEW AppError("De code is vergrendeld. Probeer opnieuw.":u, 409).
    END METHOD.

    METHOD PRIVATE VOID ResetAfwerking(INPUT pcSoort AS CHARACTER, INPUT pcKode AS CHARACTER):
        DEFINE BUFFER bOther FOR led_kleurafwerking.
        DEFINE BUFFER bWrite FOR led_kleurafwerking.

        FOR EACH bOther NO-LOCK WHERE bOther.kleursoort EQ pcSoort AND bOther.kode NE pcKode
            AND (bOther.standaard EQ TRUE OR bOther.standaard EQ ?):
            FIND bWrite WHERE ROWID(bWrite) EQ ROWID(bOther) EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bWrite THEN LockConflict().
            IF AVAILABLE bWrite THEN bWrite.standaard = FALSE.
            RELEASE bWrite.
        END.
    END METHOD.

    METHOD PRIVATE INTEGER AllocateQcLine(INPUT poKey AS JsonObject):
        DEFINE VARIABLE cGroup AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lComplex AS LOGICAL NO-UNDO.
        DEFINE VARIABLE iBefore AS INTEGER NO-UNDO.
        DEFINE VARIABLE iPrevious AS INTEGER NO-UNDO.
        DEFINE VARIABLE dLine AS DECIMAL NO-UNDO.
        DEFINE BUFFER bQc FOR QC_controlepunten.

        ASSIGN cGroup = poKey:GetCharacter("profielgroep":u)
               lComplex = poKey:GetLogical("swComplex":u).
        IF poKey:Has("insertBeforeLijnnr":u) THEN DO:
            iBefore = poKey:GetInteger("insertBeforeLijnnr":u).
            IF NOT CAN-FIND(FIRST bQc WHERE bQc.profielgroep EQ cGroup AND bQc.swComplex EQ lComplex
                AND bQc.lijnnr EQ iBefore NO-LOCK) THEN InvalidField("insertBeforeLijnnr":u).
            FIND LAST bQc WHERE bQc.profielgroep EQ cGroup AND bQc.swComplex EQ lComplex
                AND bQc.lijnnr LT iBefore NO-LOCK NO-ERROR.
            iPrevious = (IF AVAILABLE bQc THEN bQc.lijnnr ELSE 0).
            dLine = iPrevious + ROUND((DECIMAL(iBefore) - iPrevious) / 2, 0).
            IF dLine GE iBefore OR dLine LE iPrevious THEN
                UNDO, THROW NEW AppError("Geen ruimte voor een controlepunt vóór deze lijn.":u, 409).
        END.
        ELSE DO:
            FIND LAST bQc WHERE bQc.profielgroep EQ cGroup AND bQc.swComplex EQ lComplex NO-LOCK NO-ERROR.
            dLine = (IF AVAILABLE bQc THEN DECIMAL(bQc.lijnnr) + 100 ELSE 100).
        END.
        IF dLine GT 2147483647 THEN
            UNDO, THROW NEW AppError("Geen beschikbaar lijnnummer.":u, 409).
        RETURN INTEGER(dLine).
    END METHOD.

    METHOD PUBLIC VOID DeleteItem(INPUT pcList AS CHARACTER, INPUT poKey AS JsonObject,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE cWhere AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cUsed AS CHARACTER NO-UNDO.

        CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, "admin_1_2":u).
        cWhere = KeyWhere(pcList, poKey).
        cUsed = ReferencesFor(pcList, poKey).
        IF cUsed NE "":u THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("De code is in gebruik in: &1.":u, cUsed), 409).
        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + TableName(pcList)).
        DO TRANSACTION ON ERROR UNDO, THROW:
            hRow:FIND-FIRST(cWhere, EXCLUSIVE-LOCK, NO-WAIT) NO-ERROR.
            IF hRow:LOCKED THEN LockConflict().
            IF NOT hRow:AVAILABLE THEN
                UNDO, THROW NEW AppError("Code niet gevonden.":u, 404).
            hRow:BUFFER-DELETE().
        END.
        CodeLijstHelper:LogAudit("delete":u, TableName(pcList), cWhere, pcUser).
        FINALLY:
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE CHARACTER ReferencesFor(INPUT pcList AS CHARACTER, INPUT poKey AS JsonObject):
        DEFINE VARIABLE cKode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSoort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLine AS INTEGER NO-UNDO.
        DEFINE VARIABLE lComplex AS LOGICAL NO-UNDO.
        DEFINE BUFFER bComplex FOR bon_led.

        CASE pcList:
            WHEN "afwerkingen":u THEN DO:
                ASSIGN cSoort = poKey:GetCharacter("kleursoort":u)
                       cKode = poKey:GetCharacter("kode":u).
                IF CAN-FIND(FIRST led_laktechniek WHERE led_laktechniek.kleurafwerking EQ cKode NO-LOCK) THEN
                    RETURN "led_laktechniek":u.
                RETURN KleurGebruik(cSoort, ?, cKode, ?).
            END.
            WHEN "laktechnieken":u THEN DO:
                cKode = poKey:GetCharacter("kode":u).
                IF CAN-FIND(FIRST led_technieklever WHERE led_technieklever.laktechniek EQ cKode NO-LOCK) THEN
                    RETURN "led_technieklever":u.
                RETURN KleurGebruik(?, ?, ?, cKode).
            END.
            WHEN "qc-controlepunten":u THEN DO:
                ASSIGN cKode = poKey:GetCharacter("profielgroep":u)
                       iLine = poKey:GetInteger("lijnnr":u)
                       lComplex = poKey:GetLogical("swComplex":u).
                FOR EACH art_profiel NO-LOCK WHERE art_profiel.profielgroep EQ cKode,
                    EACH bon_led NO-LOCK WHERE bon_led.artnr EQ art_profiel.artnr AND bon_led.led_lijn EQ 1:
                    IF NOT CAN-FIND(FIRST bon_led_qc WHERE bon_led_qc.bonnr EQ bon_led.bonnr
                        AND bon_led_qc.groepnr EQ bon_led.groepnr AND bon_led_qc.lijnnr EQ iLine NO-LOCK) THEN NEXT.
                    FIND FIRST bComplex NO-LOCK WHERE bComplex.bonnr EQ bon_led.bonnr
                        AND bComplex.groepnr EQ bon_led.groepnr AND bComplex.led_lijn EQ 0
                        AND bComplex.lijnnr EQ 32 NO-ERROR.
                    IF lComplex EQ (IF AVAILABLE bComplex THEN bComplex.switch1 ELSE FALSE) THEN RETURN "bon_led_qc":u.
                END.
            END.
        END CASE.
        RETURN "":u.
    END METHOD.

    METHOD PUBLIC STATIC CHARACTER KleurGebruik(INPUT pcSoort AS CHARACTER, INPUT pcKode AS CHARACTER,
        INPUT pcAfwerking AS CHARACTER, INPUT pcTechniek AS CHARACTER):
        DEFINE VARIABLE cTables AS CHARACTER NO-UNDO INITIAL "bonlijn,bon_led,faclijn,fac_led,offlijn,off_led,paklijn,proflijn,tmp-lijn":u.
        DEFINE VARIABLE cTable AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE hQuery AS HANDLE NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE j AS INTEGER NO-UNDO.

        DO i = 1 TO NUM-ENTRIES(cTables):
            cTable = ENTRY(i, cTables).
            CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + cTable).
            CREATE QUERY hQuery.
            hQuery:SET-BUFFERS(hRow).
            hQuery:QUERY-PREPARE("FOR EACH ":u + hRow:NAME + " NO-LOCK":u).
            hQuery:QUERY-OPEN().
            hField = hRow:BUFFER-FIELD("SiktaKleurKodes":u).
            DO WHILE hQuery:GET-NEXT(NO-LOCK):
                DO j = 1 TO hField:EXTENT:
                    cValue = STRING(hField:BUFFER-VALUE(j)).
                    IF cValue EQ ? OR NUM-ENTRIES(cValue, ";":u) NE 4 THEN NEXT.
                    IF (pcSoort EQ ? OR ENTRY(1, cValue, ";":u) EQ pcSoort)
                        AND (pcKode EQ ? OR ENTRY(2, cValue, ";":u) EQ pcKode)
                        AND (pcAfwerking EQ ? OR ENTRY(3, cValue, ";":u) EQ pcAfwerking)
                        AND (pcTechniek EQ ? OR ENTRY(4, cValue, ";":u) EQ pcTechniek) THEN RETURN cTable.
                END.
            END.
            DELETE OBJECT hQuery.
            DELETE OBJECT hRow.
        END.
        RETURN "":u.
        FINALLY:
            IF VALID-HANDLE(hQuery) THEN DELETE OBJECT hQuery.
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

END CLASS.
