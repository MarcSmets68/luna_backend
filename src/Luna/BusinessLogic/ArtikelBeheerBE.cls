USING Progress.Lang.AppError.
USING Progress.Lang.SysError.
USING Progress.Json.JsonError.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.ArtikelBeheerBE:

    DEFINE PRIVATE VARIABLE cTextFields AS CHARACTER NO-UNDO INITIAL
        "x-ref,merk,type,omschr-n,omschr-f,groep,magazijn,pickingkode,pickingkleur,barcode,omschr-off,tekst,info".
    DEFINE PRIVATE VARIABLE cIntegerFields AS CHARACTER NO-UNDO INITIAL "levnr,doos".
    DEFINE PRIVATE VARIABLE cDecimalFields AS CHARACTER NO-UNDO INITIAL "minv,maxv,verpakking,nomaverpakking,gewicht".

    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        cFlag = OS-GETENV("ARTIKEL_BEHEER_WRITES_ENABLED":u).
        RETURN cFlag NE ? AND CAPS(TRIM(cFlag)) EQ "TRUE":u.
    END METHOD.

    METHOD PUBLIC STATIC VOID RequireWrites():
        IF NOT IsWritesEnabled() THEN
            UNDO, THROW NEW AppError("Artikelbeheer is alleen-lezen.":u, 403).
    END METHOD.

    METHOD PUBLIC JsonObject Config():
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        oResult = NEW JsonObject().
        oResult:Add("writesEnabled":u, IsWritesEnabled()).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID CheckText(INPUT pcName AS CHARACTER, INPUT pcValue AS CHARACTER, INPUT piMax AS INTEGER):
        DEFINE VARIABLE cCodepage AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cRoundTrip AS CHARACTER NO-UNDO.
        cCodepage = DBCODEPAGE("LunaNew":u).
        cRoundTrip = CODEPAGE-CONVERT(CODEPAGE-CONVERT(pcValue, cCodepage), SESSION:CPINTERNAL, cCodepage) NO-ERROR.
        IF pcValue EQ ? OR LENGTH(pcValue) GT piMax OR ERROR-STATUS:NUM-MESSAGES GT 0
        OR cRoundTrip EQ ? OR MD5-DIGEST(cRoundTrip) NE MD5-DIGEST(pcValue) THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige tekst of lengte voor &1.":u, pcName), 400).
    END METHOD.

    METHOD PRIVATE VOID CheckKey(INPUT pcArtnr AS CHARACTER):
        IF pcArtnr EQ ? OR TRIM(pcArtnr) EQ "":u THEN
            UNDO, THROW NEW AppError("Geef een artikelnummer op.":u, 400).
        CheckText("artnr":u, pcArtnr, 50).
    END METHOD.

    METHOD PRIVATE VOID CheckNewKey(INPUT pcArtnr AS CHARACTER):
        DEFINE VARIABLE iDot AS INTEGER NO-UNDO.
        DEFINE VARIABLE cPrefix AS CHARACTER NO-UNDO.
        DEFINE BUFFER bPrefix FOR lever-voorzet.
        CheckKey(pcArtnr).
        IF INDEX(pcArtnr, "_":u) GT 0 THEN
            UNDO, THROW NEW AppError("Gebruik geen underscore in het artikelnummer.":u, 400).
        iDot = INDEX(pcArtnr, ".":u).
        IF iDot GT 0 THEN DO:
            cPrefix = SUBSTRING(pcArtnr, 1, iDot).
            IF NOT CAN-FIND(FIRST bPrefix WHERE bPrefix.voorzetsel EQ cPrefix) THEN
                UNDO, THROW NEW AppError("Dit artikelvoorzetsel is niet gekoppeld aan een leverancier.":u, 400).
        END.
    END METHOD.

    METHOD PRIVATE JsonObject ReadArticleFields(INPUT phArticle AS HANDLE):
        DEFINE VARIABLE oFields AS JsonObject NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE cField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE cFields AS CHARACTER NO-UNDO.
        oFields = NEW JsonObject().
        cFields = cTextFields + ",":u + cIntegerFields + ",":u + cDecimalFields.
        DO i = 1 TO NUM-ENTRIES(cFields):
            cField = ENTRY(i, cFields).
            hField = phArticle:BUFFER-FIELD(cField).
            IF hField:BUFFER-VALUE EQ ? THEN
                oFields:AddNull(cField).
            ELSE
                CASE hField:DATA-TYPE:
                    WHEN "CHARACTER":u THEN oFields:Add(cField, STRING(hField:BUFFER-VALUE)).
                    WHEN "INTEGER":u THEN oFields:Add(cField, INTEGER(hField:BUFFER-VALUE)).
                    WHEN "DECIMAL":u THEN oFields:Add(cField, DECIMAL(hField:BUFFER-VALUE)).
                END CASE.
        END.
        RETURN oFields.
    END METHOD.

    METHOD PRIVATE CHARACTER BuildArticleRevision(INPUT phArticle AS HANDLE, INPUT poFields AS JsonObject):
        DEFINE VARIABLE cJson AS LONGCHAR NO-UNDO.
        DEFINE VARIABLE cSnapshot AS LONGCHAR NO-UNDO.
        DEFINE VARIABLE cRevision AS CHARACTER NO-UNDO.
        poFields:Write(INPUT-OUTPUT cJson).
        cSnapshot = STRING(phArticle:ROWID) + ":":u + cJson.
        cRevision = BASE64-ENCODE(MD5-DIGEST(cSnapshot)).
        RETURN cRevision.
    END METHOD.

    METHOD PRIVATE JsonObject Detail(INPUT phArticle AS HANDLE):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oFields AS JsonObject NO-UNDO.
        oResult = NEW JsonObject().
        oFields = ReadArticleFields(phArticle).
        oResult:Add("artnr":u, STRING(phArticle:BUFFER-FIELD("artnr":u):BUFFER-VALUE)).
        oResult:Add("nummer":u, DECIMAL(phArticle:BUFFER-FIELD("nummer":u):BUFFER-VALUE)).
        oResult:Add("revision":u, BuildArticleRevision(phArticle, oFields)).
        oResult:Add("velden":u, oFields).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject ReadArtikel(INPUT pcArtnr AS CHARACTER):
        DEFINE BUFFER bArticle FOR artikel.
        CheckKey(pcArtnr).
        FIND bArticle WHERE bArticle.artnr EQ pcArtnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bArticle THEN
            UNDO, THROW NEW AppError("Artikel niet gevonden.":u, 404).
        RETURN Detail(BUFFER bArticle:HANDLE).
    END METHOD.

    METHOD PRIVATE VOID CheckKeys(INPUT poBody AS JsonObject, INPUT pcAllowed AS CHARACTER):
        DEFINE VARIABLE cNames AS CHARACTER EXTENT NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        cNames = poBody:GetNames().
        DO i = 1 TO EXTENT(cNames):
            IF LOOKUP(cNames[i], pcAllowed) EQ 0 THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("Veld &1 is niet toegestaan.":u, cNames[i]), 400).
        END.
    END METHOD.

    METHOD PRIVATE VOID ApplyFields(INPUT poFields AS JsonObject, BUFFER pbArticle FOR artikel):
        DEFINE VARIABLE cNames AS CHARACTER EXTENT NO-UNDO.
        DEFINE VARIABLE hArticle AS HANDLE NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE cName AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dValue AS DECIMAL NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iMax AS INTEGER NO-UNDO.
        DEFINE BUFFER bSupplier FOR lever.

        CheckKeys(poFields, cTextFields + ",":u + cIntegerFields + ",":u + cDecimalFields).
        hArticle = BUFFER pbArticle:HANDLE.
        cNames = poFields:GetNames().
        DO i = 1 TO EXTENT(cNames):
            cName = cNames[i].
            hField = hArticle:BUFFER-FIELD(cName).
            IF LOOKUP(cName, cTextFields) GT 0 THEN DO:
                cValue = poFields:GetCharacter(cName).
                iMax = INTEGER(ENTRY(1, ENTRY(2, hField:FORMAT, "(":u), ")":u)).
                CheckText(cName, cValue, iMax).
                hField:BUFFER-VALUE = cValue.
            END.
            ELSE DO:
                dValue = poFields:GetDecimal(cName).
                IF dValue EQ ? OR dValue LT 0 OR dValue GT 999999 OR dValue NE ROUND(dValue, 3) THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige waarde voor &1.":u, cName), 400).
                IF LOOKUP(cName, cIntegerFields) GT 0 THEN DO:
                    IF dValue NE TRUNCATE(dValue, 0) OR (cName EQ "doos":u AND dValue GT 99) THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldig geheel getal voor &1.":u, cName), 400).
                    IF cName EQ "levnr":u AND dValue GT 0
                    AND NOT CAN-FIND(FIRST bSupplier WHERE bSupplier.levnr EQ INTEGER(dValue)) THEN
                        UNDO, THROW NEW AppError("Leverancier niet gevonden.":u, 400).
                    hField:BUFFER-VALUE = INTEGER(dValue).
                END.
                ELSE hField:BUFFER-VALUE = dValue.
            END.
        END.
        IF (poFields:Has("minv":u) OR poFields:Has("maxv":u))
        AND pbArticle.minv NE ? AND pbArticle.maxv GT 0 AND pbArticle.minv GT pbArticle.maxv THEN
            UNDO, THROW NEW AppError("Minimumvoorraad is hoger dan maximumvoorraad.":u, 400).
    END METHOD.

    METHOD PRIVATE DECIMAL NextNumber():
        DEFINE BUFFER bLast FOR artikel.
        DEFINE BUFFER bCheck FOR artikel.
        DEFINE VARIABLE dNumber AS DECIMAL NO-UNDO.
        FIND LAST bLast USE-INDEX artikel-x09 NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bLast THEN RETURN 1.
        FIND CURRENT bLast EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bLast OR NOT AVAILABLE bLast THEN
            UNDO, THROW NEW AppError("Artikelnummering is in gebruik.":u, 409).
        FIND LAST bCheck USE-INDEX artikel-x09 NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bCheck OR ROWID(bCheck) NE ROWID(bLast) OR bLast.nummer EQ ? THEN
            UNDO, THROW NEW AppError("Artikelnummering is gewijzigd.":u, 409).
        dNumber = bLast.nummer + 1.
        RELEASE bLast.
        RETURN dNumber.
    END METHOD.

    METHOD PUBLIC JsonObject CreateArtikel(INPUT poBody AS JsonObject, INPUT plCopy AS LOGICAL):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE BUFFER bSource FOR artikel.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSource AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cRevision AS CHARACTER NO-UNDO CASE-SENSITIVE.
        DEFINE VARIABLE oFields AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE dNumber AS DECIMAL NO-UNDO.

        RequireWrites().
        CheckKeys(poBody, IF plCopy THEN "artnr,bronArtnr,revision,velden":u ELSE "artnr,velden":u).
        ASSIGN cArtnr = TRIM(poBody:GetCharacter("artnr":u))
               oFields = poBody:GetJsonObject("velden":u).
        CheckNewKey(cArtnr).
        IF plCopy THEN DO:
            ASSIGN cSource = poBody:GetCharacter("bronArtnr":u)
                   cRevision = poBody:GetCharacter("revision":u).
            CheckKey(cSource).
        END.

        DO TRANSACTION:
            dNumber = NextNumber().
            FIND bArticle WHERE bArticle.artnr EQ cArtnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bArticle OR AVAILABLE bArticle THEN
                UNDO, THROW NEW AppError("Dit artikelnummer is al in gebruik.":u, 409).
            IF plCopy THEN DO:
                FIND bSource WHERE bSource.artnr EQ cSource SHARE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bSource THEN UNDO, THROW NEW AppError("Bronartikel is in gebruik.":u, 409).
                IF NOT AVAILABLE bSource THEN UNDO, THROW NEW AppError("Bronartikel niet gevonden.":u, 404).
                IF cRevision EQ ? OR cRevision NE BuildArticleRevision(BUFFER bSource:HANDLE, ReadArticleFields(BUFFER bSource:HANDLE)) THEN
                    UNDO, THROW NEW AppError("Bronartikel is gewijzigd. Open het formulier opnieuw.":u, 409).
            END.
            CREATE bArticle.
            ASSIGN bArticle.artnr = cArtnr bArticle.nummer = dNumber bArticle.datum = TODAY.
            IF plCopy THEN
                ASSIGN bArticle.merk = bSource.merk bArticle.type = bSource.type
                       bArticle.omschr-n = bSource.omschr-n bArticle.omschr-f = bSource.omschr-f
                       bArticle.groep = bSource.groep bArticle.levnr = bSource.levnr
                       bArticle.magazijn = bSource.magazijn bArticle.doos = bSource.doos
                       bArticle.omschr-off = bSource.omschr-off bArticle.gewicht = bSource.gewicht
                       bArticle.verpakking = bSource.verpakking bArticle.nomaverpakking = bSource.nomaverpakking
                       bArticle.minv = bSource.minv bArticle.maxv = bSource.maxv bArticle.info = bSource.info.
            ApplyFields(oFields, BUFFER bArticle).
            VALIDATE bArticle.
            oResult = Detail(BUFFER bArticle:HANDLE).
            RELEASE bArticle.
            IF plCopy THEN RELEASE bSource.
        END.
        RETURN oResult.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige of ontbrekende JSON-velden.":u, 400).
        END CATCH.
        CATCH oDbError AS SysError:
            DEFINE VARIABLE i AS INTEGER NO-UNDO.
            DO i = 1 TO oDbError:NumMessages:
                IF oDbError:GetMessageNum(i) EQ 132 THEN
                    UNDO, THROW NEW AppError("Dit artikelnummer is inmiddels in gebruik.":u, 409).
            END.
            UNDO, THROW oDbError.
        END CATCH.
    END METHOD.

    METHOD PUBLIC JsonObject UpdateArtikel(INPUT pcArtnr AS CHARACTER, INPUT poBody AS JsonObject):
        DEFINE BUFFER bArticle FOR artikel.
        DEFINE VARIABLE cRevision AS CHARACTER NO-UNDO CASE-SENSITIVE.
        DEFINE VARIABLE oFields AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        RequireWrites().
        CheckKey(pcArtnr).
        CheckKeys(poBody, "revision,velden":u).
        ASSIGN cRevision = poBody:GetCharacter("revision":u)
               oFields = poBody:GetJsonObject("velden":u).

        DO TRANSACTION:
            FIND bArticle WHERE bArticle.artnr EQ pcArtnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bArticle THEN UNDO, THROW NEW AppError("Artikel is in gebruik.":u, 409).
            IF NOT AVAILABLE bArticle THEN UNDO, THROW NEW AppError("Artikel niet gevonden.":u, 404).
            IF cRevision EQ ? OR cRevision NE BuildArticleRevision(BUFFER bArticle:HANDLE, ReadArticleFields(BUFFER bArticle:HANDLE)) THEN
                UNDO, THROW NEW AppError("Stamdata is gewijzigd. Open het formulier opnieuw.":u, 409).
            ApplyFields(oFields, BUFFER bArticle).
            VALIDATE bArticle.
            oResult = Detail(BUFFER bArticle:HANDLE).
            RELEASE bArticle.
        END.
        RETURN oResult.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige of ontbrekende JSON-velden.":u, 400).
        END CATCH.
    END METHOD.
END CLASS.
