USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonDataType.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.CodeLijstHelper.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.CodeLijstBE:

    DEFINE PRIVATE TEMP-TABLE ttLijst NO-UNDO
        FIELD lijst AS CHARACTER
        FIELD labelText AS CHARACTER
        FIELD category AS CHARACTER
        FIELD policy AS CHARACTER
        INDEX idxLijst IS PRIMARY UNIQUE lijst.

    DEFINE PRIVATE TEMP-TABLE ttVeld NO-UNDO
        FIELD lijst AS CHARACTER
        FIELD veld AS CHARACTER CASE-SENSITIVE
        FIELD labelText AS CHARACTER
        FIELD maxLen AS INTEGER
        FIELD arraySize AS INTEGER
        FIELD volgorde AS INTEGER
        INDEX idxVeld IS PRIMARY UNIQUE lijst veld
        INDEX idxVolgorde lijst volgorde.

    CONSTRUCTOR PUBLIC CodeLijstBE():
        RegisterLijst("vrtgw":u, "Vertegenwoordigers":u, "klant-verkoop":u, 5,
            "naam:Naam:35,tel:Telefoon:20,email:E-mail:80,passief:Passief:0":u).
        RegisterLijst("groep":u, "Productgroepen":u, "artikelen-projecten":u, 5,
            "omschr:Omschrijving:35":u).
        RegisterLijst("soort":u, "Soorten":u, "klant-verkoop":u, 5,
            "omschr:Omschrijving:35,standaard:Standaard:0":u).
        RegisterLijst("type":u, "Types":u, "artikelen-projecten":u, 5,
            "omschr:Omschrijving:35,vomschr:Vertaalde omschrijvingen:40:4":u).
        RegisterLijst("type_onderdeel":u, "Types onderdelen":u, "artikelen-projecten":u, 15,
            "standaard:Standaard:0":u).
        RegisterLijst("aktiviteit":u, "Activiteiten":u, "klant-verkoop":u, 5,
            "omschr:Omschrijving:35,standaard:Standaard:0":u).
        RegisterLijst("aanspreking":u, "Aansprekingen":u, "klant-verkoop":u, 5,
            "omschr:Omschrijving:35,vomschr:Vertaalde omschrijvingen:60:4,standaard:Standaard:0":u).
        RegisterLijst("proj_type":u, "Projecttypes":u, "artikelen-projecten":u, 20,
            "":u).
        RegisterLijst("bemiddeling":u, "Bemiddeling":u, "klant-verkoop":u, 1,
            "omschr:Omschrijving:35":u).
        RegisterLijst("eindklant":u, "Eindklant":u, "klant-verkoop":u, 1,
            "omschr:Omschrijving:35":u).
        RegisterLijst("verkoop":u, "Verkoop":u, "klant-verkoop":u, 1,
            "omschr:Omschrijving:35":u).
    END CONSTRUCTOR.

    METHOD PRIVATE VOID RegisterLijst(INPUT pcLijst AS CHARACTER, INPUT pcLabel AS CHARACTER,
        INPUT pcCategory AS CHARACTER, INPUT piKeyLength AS INTEGER, INPUT pcFields AS CHARACTER):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE cField AS CHARACTER NO-UNDO.

        CREATE ttLijst.
        ASSIGN ttLijst.lijst = pcLijst
               ttLijst.labelText = pcLabel
               ttLijst.category = pcCategory
               ttLijst.policy = "niveau12":u.
        RELEASE ttLijst.

        RegisterVeld(pcLijst, "kode":u, "Code":u, piKeyLength, 0, 0).
        DO i = 1 TO NUM-ENTRIES(pcFields):
            cField = ENTRY(i, pcFields).
            RegisterVeld(pcLijst, ENTRY(1, cField, ":":u), ENTRY(2, cField, ":":u),
                INTEGER(ENTRY(3, cField, ":":u)),
                (IF NUM-ENTRIES(cField, ":":u) EQ 4 THEN INTEGER(ENTRY(4, cField, ":":u)) ELSE 0), i).
        END.
    END METHOD.

    METHOD PRIVATE VOID RegisterVeld(INPUT pcLijst AS CHARACTER, INPUT pcVeld AS CHARACTER,
        INPUT pcLabel AS CHARACTER, INPUT piMax AS INTEGER, INPUT piSize AS INTEGER, INPUT piOrder AS INTEGER):
        CREATE ttVeld.
        ASSIGN ttVeld.lijst = pcLijst
               ttVeld.veld = pcVeld
               ttVeld.labelText = pcLabel
               ttVeld.maxLen = piMax
               ttVeld.arraySize = piSize
               ttVeld.volgorde = piOrder.
        RELEASE ttVeld.
    END METHOD.

    METHOD PRIVATE CHARACTER WritePolicy(INPUT pcLijst AS CHARACTER):
        FIND ttLijst WHERE ttLijst.lijst EQ pcLijst NO-ERROR.
        IF NOT AVAILABLE ttLijst THEN
            UNDO, THROW NEW AppError("Onbekende codelijst.":u, 404).
        RETURN ttLijst.policy.
    END METHOD.

    METHOD PRIVATE LOGICAL SupportsUpdate(INPUT pcLijst AS CHARACTER):
        RETURN CAN-FIND(FIRST ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.veld NE "kode":u).
    END METHOD.

    METHOD PUBLIC JsonObject GetMetadata(INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oList AS JsonObject NO-UNDO.
        DEFINE VARIABLE oField AS JsonObject NO-UNDO.
        DEFINE VARIABLE aLists AS JsonArray NO-UNDO.
        DEFINE VARIABLE aFields AS JsonArray NO-UNDO.

        aLists = NEW JsonArray().
        FOR EACH ttLijst BY ttLijst.category BY ttLijst.labelText:
            oList = NEW JsonObject().
            oList:Add("key":u, ttLijst.lijst).
            oList:Add("label":u, ttLijst.labelText).
            oList:Add("category":u, ttLijst.category).
            oList:Add("supportsUpdate":u, SupportsUpdate(ttLijst.lijst)).
            oList:Add("supportsStandard":u,
                CAN-FIND(FIRST ttVeld WHERE ttVeld.lijst EQ ttLijst.lijst AND ttVeld.veld EQ "standaard":u)).
            oList:Add("supportsPassief":u,
                CAN-FIND(FIRST ttVeld WHERE ttVeld.lijst EQ ttLijst.lijst AND ttVeld.veld EQ "passief":u)).
            oList:Add("canWrite":u, CodeLijstHelper:CanWrite(piNiveau, plAdmin, ttLijst.policy)).
            aFields = NEW JsonArray().
            FOR EACH ttVeld WHERE ttVeld.lijst EQ ttLijst.lijst BY ttVeld.volgorde:
                oField = NEW JsonObject().
                oField:Add("key":u, ttVeld.veld).
                oField:Add("label":u, ttVeld.labelText).
                oField:Add("type":u, (IF ttVeld.arraySize GT 0 THEN "string[]":u
                    ELSE IF ttVeld.maxLen EQ 0 THEN "boolean":u ELSE "string":u)).
                IF ttVeld.maxLen GT 0 THEN oField:Add("maxLength":u, ttVeld.maxLen).
                IF ttVeld.arraySize GT 0 THEN oField:Add("arrayLength":u, ttVeld.arraySize).
                oField:Add("editable":u, ttVeld.veld NE "kode":u).
                aFields:Add(oField).
            END.
            oList:Add("fields":u, aFields).
            aLists:Add(oList).
        END.
        oResult = NEW JsonObject().
        oResult:Add("lijsten":u, aLists).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE JsonObject CopyRow(INPUT pcLijst AS CHARACTER, INPUT phRow AS HANDLE):
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE aValues AS JsonArray NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        oRow = NEW JsonObject().
        FOR EACH ttVeld WHERE ttVeld.lijst EQ pcLijst:
            hField = phRow:BUFFER-FIELD(ttVeld.veld).
            IF ttVeld.arraySize GT 0 THEN DO:
                aValues = NEW JsonArray().
                DO i = 1 TO ttVeld.arraySize:
                    aValues:Add(CHARACTER(hField:BUFFER-VALUE(i))).
                END.
                oRow:Add(ttVeld.veld, aValues).
            END.
            ELSE IF ttVeld.maxLen EQ 0 THEN
                oRow:Add(ttVeld.veld, LOGICAL(hField:BUFFER-VALUE)).
            ELSE
                oRow:Add(ttVeld.veld, CHARACTER(hField:BUFFER-VALUE)).
        END.
        RETURN oRow.
    END METHOD.

    METHOD PRIVATE LOGICAL MatchesQuery(INPUT poRow AS JsonObject, INPUT pcQuery AS CHARACTER):
        DEFINE VARIABLE cField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE aValues AS JsonArray NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE j AS INTEGER NO-UNDO.

        IF pcQuery EQ "":u OR pcQuery EQ ? THEN RETURN TRUE.
        DO i = 1 TO 3:
            cField = ENTRY(i, "kode,omschr,naam":u).
            IF poRow:Has(cField) AND NOT poRow:IsNull(cField)
                AND INDEX(LC(poRow:GetCharacter(cField)), pcQuery) GT 0 THEN RETURN TRUE.
        END.
        IF poRow:Has("vomschr":u) THEN DO:
            aValues = poRow:GetJsonArray("vomschr":u).
            DO j = 1 TO aValues:Length:
                IF NOT aValues:IsNull(j) AND INDEX(LC(aValues:GetCharacter(j)), pcQuery) GT 0 THEN RETURN TRUE.
            END.
        END.
        RETURN FALSE.
    END METHOD.

    METHOD PUBLIC JsonObject ListItems(INPUT pcLijst AS CHARACTER, INPUT pcQuery AS CHARACTER,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE hQuery AS HANDLE NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE aItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE cPolicy AS CHARACTER NO-UNDO.

        ASSIGN pcLijst = LC(pcLijst)
               cPolicy = WritePolicy(pcLijst)
               pcQuery = LC(TRIM(pcQuery)).
        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + pcLijst).
        CREATE QUERY hQuery.
        hQuery:SET-BUFFERS(hRow).
        hQuery:QUERY-PREPARE("FOR EACH ":u + hRow:NAME + " NO-LOCK BY kode":u).
        hQuery:QUERY-OPEN().
        aItems = NEW JsonArray().
        DO WHILE hQuery:GET-NEXT(NO-LOCK):
            oRow = CopyRow(pcLijst, hRow).
            IF MatchesQuery(oRow, pcQuery) THEN aItems:Add(oRow).
        END.
        oResult = NEW JsonObject().
        oResult:Add("lijst":u, pcLijst).
        oResult:Add("items":u, aItems).
        oResult:Add("total":u, aItems:Length).
        oResult:Add("canWrite":u, CodeLijstHelper:CanWrite(piNiveau, plAdmin, cPolicy)).
        RETURN oResult.
        FINALLY:
            IF VALID-HANDLE(hQuery) THEN DELETE OBJECT hQuery.
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE CHARACTER KeyWhere(INPUT pcKode AS CHARACTER):
        RETURN "WHERE kode EQ ":u + QUOTER(REPLACE(pcKode, CHR(126), CHR(126) + CHR(126))).
    END METHOD.

    METHOD PUBLIC JsonObject GetItem(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE cPolicy AS CHARACTER NO-UNDO.

        ASSIGN pcLijst = LC(pcLijst)
               cPolicy = WritePolicy(pcLijst).
        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + pcLijst).
        hRow:FIND-FIRST(KeyWhere(pcKode), NO-LOCK) NO-ERROR.
        IF NOT hRow:AVAILABLE THEN
            UNDO, THROW NEW AppError("Code niet gevonden.":u, 404).
        RETURN CopyRow(pcLijst, hRow).
        FINALLY:
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE VOID CheckText(INPUT pcVeld AS CHARACTER, INPUT pcText AS CHARACTER, INPUT piMax AS INTEGER):
        IF pcText EQ ? OR LENGTH(pcText) GT piMax THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet tekst van maximaal &2 tekens zijn.":u, pcVeld, piMax), 400).
    END METHOD.

    METHOD PRIVATE VOID ValidateBody(INPUT pcLijst AS CHARACTER, INPUT poBody AS JsonObject, INPUT plCreate AS LOGICAL):
        DEFINE VARIABLE cNames AS CHARACTER EXTENT NO-UNDO.
        DEFINE VARIABLE cName AS CHARACTER CASE-SENSITIVE NO-UNDO.
        DEFINE VARIABLE cKode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE aValues AS JsonArray NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE j AS INTEGER NO-UNDO.

        IF NOT VALID-OBJECT(poBody) OR (plCreate AND NOT poBody:Has("kode":u)) THEN
            UNDO, THROW NEW AppError("Geef een code op.":u, 400).
        cNames = poBody:GetNames().
        IF EXTENT(cNames) EQ 0 OR EXTENT(cNames) EQ ? THEN
            UNDO, THROW NEW AppError("Geef minstens een veld op.":u, 400).

        DO i = 1 TO EXTENT(cNames):
            cName = cNames[i].
            IF cName EQ "kode":u AND NOT plCreate THEN
                UNDO, THROW NEW AppError("De primaire code kan niet worden gewijzigd.":u, 400).
            FIND ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.veld EQ cName NO-ERROR.
            IF NOT AVAILABLE ttVeld THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("Onbekend veld: &1.":u, cName), 400).
            IF ttVeld.arraySize GT 0 THEN DO:
                IF poBody:GetType(cName) NE JsonDataType:ARRAY THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet een lijst met teksten zijn.":u, cName), 400).
                aValues = poBody:GetJsonArray(cName).
                IF aValues:Length NE ttVeld.arraySize THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet &2 teksten bevatten.":u, cName, ttVeld.arraySize), 400).
                DO j = 1 TO aValues:Length:
                    IF aValues:GetType(j) NE JsonDataType:STRING THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet teksten bevatten.":u, cName), 400).
                    CheckText(cName, aValues:GetCharacter(j), ttVeld.maxLen).
                END.
            END.
            ELSE IF ttVeld.maxLen EQ 0 THEN DO:
                IF poBody:GetType(cName) NE JsonDataType:BOOLEAN THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet true of false zijn.":u, cName), 400).
            END.
            ELSE DO:
                IF poBody:GetType(cName) NE JsonDataType:STRING THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet tekst zijn.":u, cName), 400).
                CheckText(cName, poBody:GetCharacter(cName), ttVeld.maxLen).
            END.
        END.
        IF plCreate THEN DO:
            cKode = poBody:GetCharacter("kode":u).
            IF TRIM(cKode) EQ "":u OR LENGTH(TRIM(cKode)) NE LENGTH(cKode) THEN
                UNDO, THROW NEW AppError("Geef een code zonder spaties aan het begin of einde op.":u, 400).
            DO i = 1 TO LENGTH(cKode):
                IF ASC(SUBSTRING(cKode, i, 1)) LT 32 THEN
                    UNDO, THROW NEW AppError("De code mag geen stuurtekens bevatten.":u, 400).
            END.
        END.
    END METHOD.

    METHOD PRIVATE VOID ApplyFields(INPUT pcLijst AS CHARACTER, INPUT poBody AS JsonObject, INPUT phRow AS HANDLE):
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE aValues AS JsonArray NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        FOR EACH ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.veld NE "kode":u:
            IF NOT poBody:Has(ttVeld.veld) THEN NEXT.
            hField = phRow:BUFFER-FIELD(ttVeld.veld).
            IF ttVeld.arraySize GT 0 THEN DO:
                aValues = poBody:GetJsonArray(ttVeld.veld).
                DO i = 1 TO ttVeld.arraySize:
                    hField:BUFFER-VALUE(i) = aValues:GetCharacter(i).
                END.
            END.
            ELSE IF ttVeld.maxLen EQ 0 THEN
                hField:BUFFER-VALUE = poBody:GetLogical(ttVeld.veld).
            ELSE
                hField:BUFFER-VALUE = poBody:GetCharacter(ttVeld.veld).
        END.
    END METHOD.

    METHOD PRIVATE VOID ResetStandard(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER):
        DEFINE VARIABLE hOther AS HANDLE NO-UNDO.
        DEFINE VARIABLE hQuery AS HANDLE NO-UNDO.
        DEFINE VARIABLE hStandard AS HANDLE NO-UNDO.

        CREATE BUFFER hOther FOR TABLE ("LunaNew.":u + pcLijst).
        CREATE QUERY hQuery.
        hQuery:SET-BUFFERS(hOther).
        hQuery:QUERY-PREPARE("FOR EACH ":u + hOther:NAME + " NO-LOCK BY kode":u).
        hQuery:QUERY-OPEN().
        hStandard = hOther:BUFFER-FIELD("standaard":u).
        DO WHILE hQuery:GET-NEXT(NO-LOCK):
            IF CHARACTER(hOther:BUFFER-FIELD("kode":u):BUFFER-VALUE) EQ pcKode THEN NEXT.
            hOther:FIND-CURRENT(EXCLUSIVE-LOCK, NO-WAIT) NO-ERROR.
            IF hOther:LOCKED THEN
                UNDO, THROW NEW AppError("Een andere code is in gebruik. Probeer opnieuw.":u, 409).
            IF hOther:AVAILABLE AND LOGICAL(hStandard:BUFFER-VALUE) NE FALSE THEN
                hStandard:BUFFER-VALUE = FALSE.
        END.
        FINALLY:
            IF VALID-HANDLE(hQuery) THEN DELETE OBJECT hQuery.
            IF VALID-HANDLE(hOther) THEN DELETE OBJECT hOther.
        END FINALLY.
    END METHOD.

    METHOD PUBLIC JsonObject CreateItem(INPUT pcLijst AS CHARACTER, INPUT poBody AS JsonObject,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        RETURN SaveItem(LC(pcLijst), "":u, poBody, piNiveau, plAdmin, pcUser, TRUE).
    END METHOD.

    METHOD PUBLIC JsonObject UpdateItem(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER, INPUT poBody AS JsonObject,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        RETURN SaveItem(LC(pcLijst), pcKode, poBody, piNiveau, plAdmin, pcUser, FALSE).
    END METHOD.

    METHOD PRIVATE JsonObject SaveItem(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER, INPUT poBody AS JsonObject,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER, INPUT plCreate AS LOGICAL):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, WritePolicy(pcLijst)).
        IF NOT plCreate AND NOT SupportsUpdate(pcLijst) THEN
            UNDO, THROW NEW AppError("Deze codelijst heeft geen wijzigbare velden.":u, 400).
        ValidateBody(pcLijst, poBody, plCreate).
        IF plCreate THEN pcKode = poBody:GetCharacter("kode":u).
        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + pcLijst).
        DO TRANSACTION ON ERROR UNDO, THROW:
            hRow:FIND-FIRST(KeyWhere(pcKode), EXCLUSIVE-LOCK, NO-WAIT) NO-ERROR.
            IF hRow:LOCKED THEN
                UNDO, THROW NEW AppError("De code is in gebruik. Probeer opnieuw.":u, 409).
            IF plCreate THEN DO:
                IF hRow:AVAILABLE THEN
                    UNDO, THROW NEW AppError("Deze code bestaat al.":u, 409).
                hRow:BUFFER-CREATE().
                hRow:BUFFER-FIELD("kode":u):BUFFER-VALUE = pcKode.
            END.
            ELSE IF NOT hRow:AVAILABLE THEN
                UNDO, THROW NEW AppError("Code niet gevonden.":u, 404).

            IF poBody:Has("standaard":u) AND poBody:GetLogical("standaard":u) THEN ResetStandard(pcLijst, pcKode).
            ApplyFields(pcLijst, poBody, hRow).
            hRow:BUFFER-VALIDATE().
            oRow = CopyRow(pcLijst, hRow).
            hRow:BUFFER-RELEASE().

            CATCH oError AS Progress.Lang.SysError:
                DO i = 1 TO oError:NumMessages:
                    IF oError:GetMessageNum(i) EQ 132 THEN
                        UNDO, THROW NEW AppError("Deze code bestaat al.":u, 409).
                END.
                UNDO, THROW oError.
            END CATCH.
        END.
        CodeLijstHelper:LogAudit((IF plCreate THEN "create":u ELSE "update":u), pcLijst, pcKode, pcUser).
        RETURN oRow.
        FINALLY:
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PUBLIC VOID DeleteItem(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE cUsed AS CHARACTER NO-UNDO.

        pcLijst = LC(pcLijst).
        CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, WritePolicy(pcLijst)).
        cUsed = Referenties(pcLijst, pcKode).
        IF cUsed NE "":u THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("De code is in gebruik in: &1.":u, LEFT-TRIM(cUsed, ", ":u)), 409).

        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + pcLijst).
        DO TRANSACTION:
            hRow:FIND-FIRST(KeyWhere(pcKode), EXCLUSIVE-LOCK, NO-WAIT) NO-ERROR.
            IF hRow:LOCKED THEN
                UNDO, THROW NEW AppError("De code is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT hRow:AVAILABLE THEN
                UNDO, THROW NEW AppError("Code niet gevonden.":u, 404).
            hRow:BUFFER-DELETE().
        END.
        CodeLijstHelper:LogAudit("delete":u, pcLijst, pcKode, pcUser).
        FINALLY:
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE CHARACTER Referenties(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER):
        DEFINE VARIABLE cUsed AS CHARACTER NO-UNDO.

        CASE pcLijst:
            WHEN "vrtgw":u THEN DO:
                IF CAN-FIND(FIRST afkeur WHERE afkeur.vrtgw EQ pcKode
                    OR afkeur.opgesteld EQ pcKode
                    OR afkeur.opvolger EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", afkeur":u.
                IF CAN-FIND(FIRST bon WHERE bon.vrtgw EQ pcKode
                    OR bon.project EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
                IF CAN-FIND(FIRST bon_herstel WHERE bon_herstel.technieker EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon_herstel":u.
                IF CAN-FIND(FIRST factuur WHERE factuur.vrtgw EQ pcKode
                    OR factuur.project EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", factuur":u.
                IF CAN-FIND(FIRST kas WHERE kas.vrtgw EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", kas":u.
                IF CAN-FIND(FIRST klant WHERE klant.vrtgw EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant":u.
                IF CAN-FIND(FIRST levering WHERE levering.vrtgw EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", levering":u.
                IF CAN-FIND(FIRST lever-prijs WHERE lever-prijs.vtgw EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", lever-prijs":u.
                IF CAN-FIND(FIRST offerte WHERE offerte.vrtgw EQ pcKode
                    OR offerte.project EQ pcKode
                    OR offerte.opvolging EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", offerte":u.
                IF CAN-FIND(FIRST off_intern WHERE off_intern.id EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", off_intern":u.
                IF CAN-FIND(FIRST order WHERE order.vrtgw EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", order":u.
                IF CAN-FIND(FIRST pakbon WHERE pakbon.vrtgw EQ pcKode
                    OR pakbon.project EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", pakbon":u.
                IF CAN-FIND(FIRST plaatsing WHERE plaatsing.vrtgw EQ pcKode
                    OR plaatsing.project EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", plaatsing":u.
                IF CAN-FIND(FIRST proforma WHERE proforma.vrtgw EQ pcKode
                    OR proforma.project EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", proforma":u.
                IF CAN-FIND(FIRST project WHERE project.ontwerper EQ pcKode
                    OR project.opvolger EQ pcKode
                    OR project.uitwerker EQ pcKode
                    OR project.uitwerker2 EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", project":u.
                IF CAN-FIND(FIRST proj_intern WHERE proj_intern.id EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", proj_intern":u.
            END.
            WHEN "groep":u THEN DO:
                IF CAN-FIND(FIRST artikel WHERE artikel.groep EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", artikel":u.
                IF CAN-FIND(FIRST lever-voorzet WHERE lever-voorzet.groep EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", lever-voorzet":u.
                IF CAN-FIND(FIRST korting WHERE korting.artnr EQ pcKode AND korting.swGroep NO-LOCK) THEN cUsed = cUsed + ", korting":u.
            END.
            WHEN "soort":u THEN DO:
                IF CAN-FIND(FIRST art_netto WHERE art_netto.soort EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", art_netto":u.
                IF CAN-FIND(FIRST bon WHERE bon.soort EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
                IF CAN-FIND(FIRST klant WHERE klant.soort EQ pcKode
                    OR klant.soort2 EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant":u.
                IF CAN-FIND(FIRST offerte WHERE offerte.soort EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", offerte":u.
                IF CAN-FIND(FIRST korting WHERE korting.klnr EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", korting":u.
            END.
            WHEN "type":u THEN DO:
                IF CAN-FIND(FIRST afkeur WHERE afkeur.type EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", afkeur":u.
            END.
            WHEN "type_onderdeel":u THEN DO:
                IF CAN-FIND(FIRST artikel WHERE artikel.type EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", artikel":u.
            END.
            WHEN "aktiviteit":u THEN DO:
                IF CAN-FIND(FIRST klant WHERE klant.aktiviteit EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant":u.
                IF CAN-FIND(FIRST proj_contact WHERE proj_contact.aktiviteit EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", proj_contact":u.
            END.
            WHEN "aanspreking":u THEN DO:
                IF CAN-FIND(FIRST klant WHERE klant.aanspreking EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant":u.
                IF CAN-FIND(FIRST klant-contact WHERE klant-contact.aanspreking EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant-contact":u.
            END.
            WHEN "proj_type":u THEN DO:
                IF CAN-FIND(FIRST project WHERE project.type EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", project":u.
            END.
            WHEN "bemiddeling":u THEN DO:
                IF CAN-FIND(FIRST bon WHERE bon.bemiddeling EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
            END.
            WHEN "eindklant":u THEN DO:
                IF CAN-FIND(FIRST bon WHERE bon.eindklant EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
            END.
            WHEN "verkoop":u THEN DO:
                IF CAN-FIND(FIRST bon WHERE bon.verkoop EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
            END.
        END CASE.
        RETURN cUsed.
    END METHOD.

END CLASS.
