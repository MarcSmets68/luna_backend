/*------------------------------------------------------------------------------
    File        : Luna/BusinessLogic/SiktaBE.cls
    Purpose     : SIKTA spot configurator for offerte and bon lines. Port of
                  LunaV12 Update/GetSiktaSpot.w (options, result code),
                  Update/GetSiktaSamenstelling.p (reopen), Offerte.w/Bon.w
                  (lines) and SiktaKleurOnderdelen.p (custom colour, see
                  SiktaKleurBE). See docs/modules/sikta-configurator.md.
    Notes       : Scope is the SIKTA types in SCOPE_TYPES (surface-mounted:
                  body/hinge/skirt/coat). Preview never writes.
------------------------------------------------------------------------------*/

BLOCK-LEVEL ON ERROR UNDO, THROW.

USING Progress.Lang.*.
USING Progress.Json.JsonError.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.*.

CLASS Luna.BusinessLogic.SiktaBE:

    DEFINE PRIVATE STATIC VARIABLE SCOPE_TYPES AS CHARACTER NO-UNDO INITIAL "S40M,S40R,S40J,S50M,S50R,S50J".

    DEFINE PRIVATE TEMP-TABLE ttVoorstel NO-UNDO
        FIELD volgorde AS INTEGER
        FIELD rol      AS CHARACTER
        FIELD artnr    AS CHARACTER
        FIELD omschr   AS CHARACTER
        FIELD vprijs   AS DECIMAL
        FIELD aprijs   AS DECIMAL
        FIELD korting  AS DECIMAL
        FIELD recupel  AS DECIMAL
        FIELD btwKode  AS CHARACTER
        INDEX pk IS PRIMARY volgorde.

    /* document header of the current call */
    DEFINE PRIVATE VARIABLE cDoc         AS CHARACTER NO-UNDO.
    DEFINE PRIVATE VARIABLE iNr          AS INTEGER   NO-UNDO.
    DEFINE PRIVATE VARIABLE iVersie      AS INTEGER   NO-UNDO.
    DEFINE PRIVATE VARIABLE iKlnr        AS INTEGER   NO-UNDO.
    DEFINE PRIVATE VARIABLE cSoort       AS CHARACTER NO-UNDO.
    DEFINE PRIVATE VARIABLE cTypeKorting AS CHARACTER NO-UNDO.
    DEFINE PRIVATE VARIABLE dDocKorting  AS DECIMAL   NO-UNDO.
    DEFINE PRIVATE VARIABLE cTaal        AS CHARACTER NO-UNDO.

    /*--------------------------------------------------------------------------
        Read side
    --------------------------------------------------------------------------*/

    METHOD PUBLIC JsonObject Preview(INPUT pcDoc AS CHARACTER, INPUT piNr AS INTEGER,
        INPUT piVersie AS INTEGER, INPUT poBody AS JsonObject):

        LoadDocument(pcDoc, piNr, piVersie).
        RETURN Build(poBody).

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige waarden in het JSON-object.":u, 400).
        END CATCH.
    END METHOD.

    /* Reopens an existing configuration from its spot line (V12
       GetSiktaSamenstelling.p, order independent). */
    METHOD PUBLIC JsonObject Reconstruct(INPUT pcDoc AS CHARACTER, INPUT piNr AS INTEGER,
        INPUT piVersie AS INTEGER, INPUT piLijnnr AS INTEGER):

        DEFINE VARIABLE cArtnr     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cBase      AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cType      AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cLed       AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cMontage   AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cMonKleur  AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cMonExtra  AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cFilter    AS CHARACTER  NO-UNDO INITIAL "0".
        DEFINE VARIABLE cDriver    AS CHARACTER  NO-UNDO INITIAL "0".
        DEFINE VARIABLE cKleur     AS CHARACTER  NO-UNDO EXTENT 5.
        DEFINE VARIABLE dAantal    AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dKorting   AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE iSubgroep  AS INTEGER    NO-UNDO.
        DEFINE VARIABLE i          AS INTEGER    NO-UNDO.
        DEFINE VARIABLE lTbd       AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE oResult    AS JsonObject NO-UNDO.
        DEFINE VARIABLE oChoice    AS JsonObject NO-UNDO.
        DEFINE VARIABLE oColors    AS JsonObject NO-UNDO.
        DEFINE VARIABLE oUnknown   AS JsonArray  NO-UNDO.
        DEFINE VARIABLE cParts     AS CHARACTER  NO-UNDO INITIAL "hinge,skirt,coat".
        DEFINE BUFFER bOfflijn FOR offlijn.
        DEFINE BUFFER bBonlijn FOR bonlijn.

        LoadDocument(pcDoc, piNr, piVersie).

        IF cDoc EQ "offerte":u THEN
        DO:
            FIND FIRST bOfflijn NO-LOCK WHERE bOfflijn.offnr EQ iNr AND bOfflijn.versie EQ iVersie
                AND bOfflijn.lijnnr EQ piLijnnr NO-ERROR.
            IF NOT AVAILABLE bOfflijn THEN UNDO, THROW NEW AppError("Lijn niet gevonden.":u, 404).
            ASSIGN cArtnr    = bOfflijn.artnr
                   dAantal   = bOfflijn.aantal
                   dKorting  = bOfflijn.korting
                   iSubgroep = bOfflijn.subgroepnr.
            DO i = 1 TO 5:
                cKleur[i] = bOfflijn.SiktaKleurKodes[i].
            END.
        END.
        ELSE
        DO:
            FIND FIRST bBonlijn NO-LOCK WHERE bBonlijn.bonnr EQ iNr AND bBonlijn.lijnnr EQ piLijnnr NO-ERROR.
            IF NOT AVAILABLE bBonlijn THEN UNDO, THROW NEW AppError("Lijn niet gevonden.":u, 404).
            ASSIGN cArtnr    = bBonlijn.artnr
                   dAantal   = bBonlijn.aantal
                   dKorting  = bBonlijn.korting
                   iSubgroep = bBonlijn.subgroepnr.
            DO i = 1 TO 5:
                cKleur[i] = bBonlijn.SiktaKleurKodes[i].
            END.
        END.

        IF NOT IsSiktaSpot(cArtnr) THEN
            UNDO, THROW NEW AppError("Deze lijn is geen SIKTA spot.":u, 400).

        ASSIGN
            cBase = ENTRY(1, cArtnr, "_":u)
            cType = SUBSTRING(cBase, 1, 4)
            cLed  = SUBSTRING(cBase, 7, 2)
            oUnknown = NEW JsonArray().

        IF LOOKUP(cType, SCOPE_TYPES) EQ 0 THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("SIKTA type &1 wordt nog niet ondersteund.":u, cType), 400).

        IF iSubgroep NE 0 THEN
        DO:
            IF cDoc EQ "offerte":u THEN
                FOR EACH bOfflijn NO-LOCK WHERE bOfflijn.offnr EQ iNr AND bOfflijn.versie EQ iVersie
                    AND bOfflijn.subgroepnr EQ iSubgroep AND bOfflijn.lijnnr NE piLijnnr BY bOfflijn.lijnnr:
                    Classify(bOfflijn.artnr, cType, cLed, INPUT-OUTPUT cMontage, INPUT-OUTPUT cMonKleur,
                        INPUT-OUTPUT cMonExtra, INPUT-OUTPUT cFilter, INPUT-OUTPUT cDriver, oUnknown).
                END.
            ELSE
                FOR EACH bBonlijn NO-LOCK WHERE bBonlijn.bonnr EQ iNr
                    AND bBonlijn.subgroepnr EQ iSubgroep AND bBonlijn.lijnnr NE piLijnnr BY bBonlijn.lijnnr:
                    Classify(bBonlijn.artnr, cType, cLed, INPUT-OUTPUT cMontage, INPUT-OUTPUT cMonKleur,
                        INPUT-OUTPUT cMonExtra, INPUT-OUTPUT cFilter, INPUT-OUTPUT cDriver, oUnknown).
                END.
        END.
        IF cMontage EQ "" THEN cMontage = "M10":u.

        oChoice = NEW JsonObject().
        oChoice:Add("type":u, cType).
        oChoice:Add("ip":u, SUBSTRING(cBase, 6, 1)).
        oChoice:Add("led":u, cLed).
        oChoice:Add("bundel":u, SUBSTRING(cBase, 9, 1)).
        oChoice:Add("body":u, SUBSTRING(cBase, 11, 2)).
        oChoice:Add("hinge":u, SUBSTRING(cBase, 13, 2)).
        oChoice:Add("skirt":u, SUBSTRING(cBase, 15, 2)).
        oChoice:Add("coat":u, SUBSTRING(cBase, 17, 2)).
        oChoice:Add("montage":u, cMontage).
        oChoice:Add("monKleur":u, cMonKleur).
        oChoice:Add("monExtra":u, (IF cMonExtra EQ "" THEN "0":u ELSE cMonExtra)).
        oChoice:Add("filter":u, cFilter).
        oChoice:Add("driver":u, cDriver).

        oColors = NEW JsonObject().
        DO i = 1 TO 3:
            IF cKleur[i] BEGINS "TBD":u THEN lTbd = TRUE.
            ELSE IF NUM-ENTRIES(cKleur[i], ";":u) EQ 4 THEN
                oColors:Add(ENTRY(i, cParts), ColorJson(cKleur[i])).
        END.

        oResult = NEW JsonObject().
        oResult:Add("lijnnr":u, piLijnnr).
        oResult:Add("artnr":u, cArtnr).
        oResult:Add("maatwerkArtikel":u, INDEX(cArtnr, "_":u) GT 0).
        oResult:Add("aantal":u, dAantal).
        oResult:Add("korting":u, dKorting).
        oResult:Add("choice":u, oChoice).
        oResult:Add("colors":u, oColors).
        oResult:Add("kleurTbd":u, lTbd).
        oResult:Add("onbekendeLijnen":u, oUnknown).
        RETURN oResult.
    END METHOD.

    /*--------------------------------------------------------------------------
        Write side
    --------------------------------------------------------------------------*/

    METHOD PUBLIC JsonObject Confirm(INPUT pcDoc AS CHARACTER, INPUT piNr AS INTEGER,
        INPUT piVersie AS INTEGER, INPUT poBody AS JsonObject):

        DEFINE VARIABLE oPreview AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult  AS JsonObject NO-UNDO.
        DEFINE BUFFER bOfferte FOR offerte.
        DEFINE BUFFER bBon     FOR bon.

        IF NOT poBody:Has("token":u) THEN
            UNDO, THROW NEW AppError("token is verplicht (eerst een preview opvragen).":u, 400).

        DO TRANSACTION:
            IF pcDoc EQ "offerte":u THEN
            DO:
                FIND FIRST bOfferte EXCLUSIVE-LOCK WHERE bOfferte.offnr EQ piNr
                    AND bOfferte.versie EQ piVersie NO-WAIT NO-ERROR.
                IF LOCKED bOfferte THEN UNDO, THROW NEW AppError("offerte is in gebruik. Probeer opnieuw.":u, 409).
            END.
            ELSE
            DO:
                FIND FIRST bBon EXCLUSIVE-LOCK WHERE bBon.bonnr EQ piNr NO-WAIT NO-ERROR.
                IF LOCKED bBon THEN UNDO, THROW NEW AppError("bon is in gebruik. Probeer opnieuw.":u, 409).
            END.

            LoadDocument(pcDoc, piNr, piVersie).
            oPreview = Build(poBody).

            IF oPreview:GetJsonArray("errors":u):Length GT 0 THEN
                UNDO, THROW NEW AppError(oPreview:GetJsonArray("errors":u):GetJsonObject(1):GetCharacter("message":u), 400).

            IF oPreview:GetCharacter("token":u) NE poBody:GetCharacter("token":u) THEN
                UNDO, THROW NEW AppError(
                    "Het document of de prijzen zijn intussen gewijzigd. Controleer het voorstel en bevestig opnieuw.":u, 409).

            oResult = SaveConfiguration(poBody, oPreview).
        END.

        RETURN oResult.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige waarden in het JSON-object.":u, 400).
        END CATCH.
    END METHOD.

    /*--------------------------------------------------------------------------
        Document and options
    --------------------------------------------------------------------------*/

    METHOD PRIVATE VOID LoadDocument(INPUT pcDoc AS CHARACTER, INPUT piNr AS INTEGER, INPUT piVersie AS INTEGER):

        DEFINE BUFFER bOfferte FOR offerte.
        DEFINE BUFFER bBon     FOR bon.

        ASSIGN cDoc = pcDoc iNr = piNr iVersie = piVersie.

        IF cDoc EQ "offerte":u THEN
        DO:
            FIND FIRST bOfferte NO-LOCK WHERE bOfferte.offnr EQ iNr AND bOfferte.versie EQ iVersie NO-ERROR.
            IF NOT AVAILABLE bOfferte THEN UNDO, THROW NEW AppError("Offerte niet gevonden.":u, 404).
            /* V12 only offers "Verbeter" on an open document */
            IF bOfferte.stempel NE "O":u THEN UNDO, THROW NEW AppError("Deze offerte is niet meer open.":u, 409).
            ASSIGN iKlnr        = bOfferte.klnr
                   cSoort       = bOfferte.soort
                   cTypeKorting = bOfferte.type-korting
                   dDocKorting  = bOfferte.korting
                   cTaal        = bOfferte.taal.
        END.
        ELSE
        DO:
            FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ iNr NO-ERROR.
            IF NOT AVAILABLE bBon THEN UNDO, THROW NEW AppError("Bon niet gevonden.":u, 404).
            IF bBon.stempel NE "O":u THEN UNDO, THROW NEW AppError("Deze bon is niet meer open.":u, 409).
            ASSIGN iKlnr        = bBon.klnr
                   cSoort       = bBon.soort
                   cTypeKorting = "K1":u   /* a bon has no korting type */
                   dDocKorting  = bBon.korting
                   cTaal        = bBon.taal.
        END.

        /* V12 stores "K1 (Soort 1)" on screen, the code in the database */
        cTypeKorting = SUBSTRING(cTypeKorting, 1, 2).
        IF LOOKUP(cTypeKorting, "K1,K2,K3,K4,K5":u) EQ 0 THEN cTypeKorting = "K1":u.
    END METHOD.

    METHOD PRIVATE LOGICAL IsSiktaSpot(INPUT pcArtnr AS CHARACTER):
        DEFINE BUFFER bArtikel FOR artikel.

        RETURN CAN-FIND(FIRST bArtikel WHERE bArtikel.artnr EQ pcArtnr
            AND bArtikel.led-type EQ "Spot":u AND bArtikel.led-kenmerk EQ "SIKTA":u).
    END METHOD.

    METHOD PRIVATE CHARACTER SpotLabel(INPUT pcCategorie AS CHARACTER, INPUT pcWaarde AS CHARACTER):
        DEFINE BUFFER bSpot FOR siktaspot.

        FIND FIRST bSpot NO-LOCK WHERE bSpot.categorie EQ pcCategorie AND bSpot.waarde EQ pcWaarde NO-ERROR.
        RETURN (IF AVAILABLE bSpot THEN bSpot.omschr ELSE "").
    END METHOD.

    METHOD PRIVATE VOID AddOption(INPUT poList AS JsonArray, INPUT pcCode AS CHARACTER, INPUT pcLabel AS CHARACTER):
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.

        oItem = NEW JsonObject().
        oItem:Add("code":u, pcCode).
        oItem:Add("label":u, pcLabel).
        poList:Add(oItem).
    END METHOD.

    /* V12 createOptionList: "00" and "21" are handled apart from the range. */
    METHOD PRIVATE JsonArray RangeOptions(INPUT pcCategorie AS CHARACTER, INPUT pcMin AS CHARACTER,
        INPUT pcMax AS CHARACTER):

        DEFINE VARIABLE oList AS JsonArray NO-UNDO.
        DEFINE BUFFER bSpot FOR siktaspot.

        oList = NEW JsonArray().
        IF (pcMin EQ "" OR pcMin EQ "00":u)
            AND CAN-FIND(FIRST bSpot WHERE bSpot.categorie EQ pcCategorie AND bSpot.waarde EQ "00":u) THEN
            AddOption(oList, "00":u, SpotLabel(pcCategorie, "00":u)).
        IF pcMax NE "00":u THEN
        DO:
            IF CAN-FIND(FIRST bSpot WHERE bSpot.categorie EQ pcCategorie AND bSpot.waarde EQ "21":u) THEN
                AddOption(oList, "21":u, SpotLabel(pcCategorie, "21":u)).
            FOR EACH bSpot NO-LOCK WHERE bSpot.categorie EQ pcCategorie
                AND bSpot.waarde NE "00":u AND bSpot.waarde NE "21":u BY bSpot.waarde:
                IF pcMax NE "" AND (bSpot.waarde LT pcMin OR bSpot.waarde GT pcMax) THEN NEXT.
                AddOption(oList, bSpot.waarde, bSpot.omschr).
            END.
        END.
        RETURN oList.
    END METHOD.

    METHOD PRIVATE JsonArray TypeOptions():
        DEFINE VARIABLE oList  AS JsonArray NO-UNDO.
        DEFINE VARIABLE i      AS INTEGER   NO-UNDO.
        DEFINE VARIABLE cType  AS CHARACTER NO-UNDO.
        DEFINE BUFFER bSpot FOR siktaspot.

        oList = NEW JsonArray().
        DO i = 1 TO NUM-ENTRIES(SCOPE_TYPES):
            cType = ENTRY(i, SCOPE_TYPES).
            FIND FIRST bSpot NO-LOCK WHERE bSpot.categorie EQ "Type":u AND bSpot.waarde EQ cType NO-ERROR.
            IF AVAILABLE bSpot THEN AddOption(oList, bSpot.waarde, bSpot.omschr).
        END.
        RETURN oList.
    END METHOD.

    METHOD PRIVATE JsonArray BundleOptions(INPUT pcLed AS CHARACTER):
        CASE pcLed:
            WHEN "02":u OR WHEN "03":u OR WHEN "04":u THEN RETURN RangeOptions("Bundel":u, "1":u, "1":u).
            WHEN "81":u THEN RETURN RangeOptions("Bundel":u, "4":u, "4":u).
            OTHERWISE RETURN RangeOptions("Bundel":u, "2":u, "5":u).
        END CASE.
    END METHOD.

    METHOD PRIVATE JsonArray FilterOptions(INPUT pcType AS CHARACTER, INPUT pcIp AS CHARACTER,
        INPUT pcLed AS CHARACTER, INPUT pcSkirt AS CHARACTER):

        DEFINE VARIABLE oList AS JsonArray NO-UNDO.
        DEFINE BUFFER bSpot   FOR siktaspot.
        DEFINE BUFFER bFilter FOR siktaFilters.

        oList = NEW JsonArray().
        IF CAN-FIND(FIRST bSpot WHERE bSpot.categorie EQ "Filter":u AND bSpot.waarde EQ "0":u) THEN
            AddOption(oList, "0":u, SpotLabel("Filter":u, "0":u)).
        IF pcSkirt EQ "00":u THEN RETURN oList.

        FOR EACH bFilter NO-LOCK WHERE bFilter.SiktaType EQ pcType AND bFilter.IPwaarde EQ pcIp BY bFilter.waarde:
            IF LOOKUP(bFilter.waarde, "4,5":u) GT 0 AND LOOKUP(pcLed, "70,80,90":u) GT 0 THEN NEXT.
            AddOption(oList, bFilter.waarde, SpotLabel("Filter":u, bFilter.waarde)).
        END.
        RETURN oList.
    END METHOD.

    METHOD PRIVATE JsonArray DriverOptions(INPUT pcLed AS CHARACTER):
        DEFINE VARIABLE oList AS JsonArray NO-UNDO.
        DEFINE BUFFER bSpot   FOR siktaspot.
        DEFINE BUFFER bDriver FOR siktaDrivers.

        oList = NEW JsonArray().
        IF CAN-FIND(FIRST bSpot WHERE bSpot.categorie EQ "Driver":u AND bSpot.waarde EQ "0":u) THEN
            AddOption(oList, "0":u, SpotLabel("Driver":u, "0":u)).
        FOR EACH bDriver NO-LOCK WHERE bDriver.lichtkleur EQ pcLed BY bDriver.waarde:
            AddOption(oList, bDriver.waarde, SpotLabel("Driver":u, bDriver.waarde)).
        END.
        RETURN oList.
    END METHOD.

    METHOD PRIVATE JsonArray MontageOptions(INPUT pcType AS CHARACTER):
        DEFINE VARIABLE oList AS JsonArray NO-UNDO.
        DEFINE BUFFER bSpot    FOR siktaspot.
        DEFINE BUFFER bMontage FOR siktaMontages.

        oList = NEW JsonArray().
        IF CAN-FIND(FIRST bSpot WHERE bSpot.categorie EQ "Montage":u AND bSpot.waarde EQ "M10":u) THEN
            AddOption(oList, "M10":u, SpotLabel("Montage":u, "M10":u)).
        FOR EACH bMontage NO-LOCK WHERE bMontage.SiktaType EQ pcType AND bMontage.waarde NE "M10":u BY bMontage.waarde:
            IF CAN-FIND(FIRST bSpot WHERE bSpot.categorie EQ "Montage":u AND bSpot.waarde EQ bMontage.waarde) THEN
                AddOption(oList, bMontage.waarde, SpotLabel("Montage":u, bMontage.waarde)).
        END.
        RETURN oList.
    END METHOD.

    /* Value of choice.<field> when it is still offered; otherwise empty and reported as cleared. */
    METHOD PRIVATE CHARACTER Pick(INPUT poChoice AS JsonObject, INPUT pcField AS CHARACTER,
        INPUT poList AS JsonArray, INPUT poCleared AS JsonArray):

        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i      AS INTEGER   NO-UNDO.

        cValue = TextOf(poChoice, pcField).
        IF cValue EQ "" THEN RETURN "".
        DO i = 1 TO poList:Length:
            IF poList:GetJsonObject(i):GetCharacter("code":u) EQ cValue THEN RETURN cValue.
        END.
        poCleared:Add(pcField).
        RETURN "".
    END METHOD.

    METHOD PRIVATE CHARACTER TextOf(INPUT poObject AS JsonObject, INPUT pcField AS CHARACTER):
        IF NOT VALID-OBJECT(poObject) THEN RETURN "".
        IF NOT poObject:Has(pcField) OR poObject:IsNull(pcField) THEN RETURN "".
        RETURN poObject:GetCharacter(pcField).
    END METHOD.

    METHOD PRIVATE JsonObject ObjectOf(INPUT poObject AS JsonObject, INPUT pcField AS CHARACTER):
        IF NOT poObject:Has(pcField) OR poObject:IsNull(pcField) THEN RETURN NEW JsonObject().
        RETURN poObject:GetJsonObject(pcField).
    END METHOD.

    METHOD PRIVATE VOID AddError(INPUT poList AS JsonArray, INPUT pcCode AS CHARACTER,
        INPUT pcField AS CHARACTER, INPUT pcMessage AS CHARACTER):

        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.

        oItem = NEW JsonObject().
        oItem:Add("code":u, pcCode).
        oItem:Add("field":u, pcField).
        oItem:Add("message":u, pcMessage).
        poList:Add(oItem).
    END METHOD.

    METHOD PRIVATE VOID AddRequired(INPUT poList AS JsonArray, INPUT pcField AS CHARACTER):
        AddError(poList, "KEUZE_ONTBREEKT":u, pcField, SUBSTITUTE("Maak een keuze voor &1.":u, pcField)).
    END METHOD.

    /*--------------------------------------------------------------------------
        Proposal
    --------------------------------------------------------------------------*/

    METHOD PRIVATE JsonObject Build(INPUT poBody AS JsonObject):

        DEFINE VARIABLE oChoice   AS JsonObject NO-UNDO.
        DEFINE VARIABLE oColorsIn AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult   AS JsonObject NO-UNDO.
        DEFINE VARIABLE oOptions  AS JsonObject NO-UNDO.
        DEFINE VARIABLE oOut      AS JsonObject NO-UNDO.
        DEFINE VARIABLE oCleared  AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oErrors   AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oList     AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oColorParts AS JsonArray NO-UNDO.
        DEFINE VARIABLE cType     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cIp       AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cLed      AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cBundel   AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cBody     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cHinge    AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cSkirt    AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cCoat     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cMontage  AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cMonKleur AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cMonExtra AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cFilter   AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cDriver   AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cCode     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cKleur    AS CHARACTER  NO-UNDO EXTENT 3.
        DEFINE VARIABLE cPart     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cOmschr   AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE lMonKleur AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE lExtra    AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE lTbd      AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE dAantal   AS DECIMAL    NO-UNDO INITIAL 1.
        DEFINE VARIABLE dKorting  AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dProposed AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE i         AS INTEGER    NO-UNDO.
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE BUFFER bMontage FOR siktaMontages.
        DEFINE BUFFER bExtra   FOR siktaExtra.
        DEFINE BUFFER bSpot    FOR siktaspot.
        DEFINE BUFFER bFilter  FOR siktaFilters.
        DEFINE BUFFER bDriver  FOR siktaDrivers.

        ASSIGN
            oChoice   = ObjectOf(poBody, "choice":u)
            oColorsIn = ObjectOf(poBody, "colors":u)
            oOptions  = NEW JsonObject()
            oCleared  = NEW JsonArray()
            oErrors   = NEW JsonArray()
            oColorParts = NEW JsonArray().

        oList = TypeOptions().
        oOptions:Add("type":u, oList).
        cType = Pick(oChoice, "type":u, oList, oCleared).

        oList = RangeOptions("IP waarde":u, "", "").
        oOptions:Add("ip":u, oList).
        cIp = Pick(oChoice, "ip":u, oList, oCleared).

        oList = RangeOptions("Lichtkleur":u, "", "").
        oOptions:Add("led":u, oList).
        cLed = Pick(oChoice, "led":u, oList, oCleared).

        oList = BundleOptions(cLed).
        oOptions:Add("bundel":u, oList).
        cBundel = Pick(oChoice, "bundel":u, oList, oCleared).

        oList = RangeOptions("Body":u, "", "").
        oOptions:Add("body":u, oList).
        cBody = Pick(oChoice, "body":u, oList, oCleared).

        oList = RangeOptions("Hinge":u, "", "").
        oOptions:Add("hinge":u, oList).
        cHinge = Pick(oChoice, "hinge":u, oList, oCleared).

        oList = RangeOptions("Skirt":u, "", "").
        oOptions:Add("skirt":u, oList).
        cSkirt = Pick(oChoice, "skirt":u, oList, oCleared).

        IF cBundel GT "1":u AND cSkirt EQ "00":u THEN oList = RangeOptions("Coat":u, "01":u, "99":u).
        ELSE oList = RangeOptions("Coat":u, "", "").
        oOptions:Add("coat":u, oList).
        cCoat = Pick(oChoice, "coat":u, oList, oCleared).

        oList = MontageOptions(cType).
        oOptions:Add("montage":u, oList).
        cMontage = Pick(oChoice, "montage":u, oList, oCleared).

        lMonKleur = CAN-FIND(FIRST bMontage WHERE bMontage.SiktaType EQ cType
            AND bMontage.waarde EQ cMontage AND bMontage.swKleurVariant).
        oList = NEW JsonArray().
        IF lMonKleur THEN
            FOR EACH bSpot NO-LOCK WHERE bSpot.categorie EQ "MonKleur":u BY bSpot.waarde:
                AddOption(oList, bSpot.waarde, bSpot.omschr).
            END.
        oOptions:Add("monKleur":u, oList).
        cMonKleur = Pick(oChoice, "monKleur":u, oList, oCleared).

        lExtra = CAN-FIND(FIRST bExtra WHERE bExtra.SiktaType EQ cType AND bExtra.montagewaarde EQ cMontage).
        oList = NEW JsonArray().
        IF lExtra THEN
        DO:
            AddOption(oList, "0":u, "--- Geen ---":u).
            FOR EACH bSpot NO-LOCK WHERE bSpot.categorie EQ "MonExtra":u AND bSpot.waarde NE "0":u BY bSpot.waarde:
                AddOption(oList, bSpot.waarde, bSpot.omschr).
            END.
        END.
        oOptions:Add("monExtra":u, oList).
        cMonExtra = Pick(oChoice, "monExtra":u, oList, oCleared).

        oList = FilterOptions(cType, cIp, cLed, cSkirt).
        oOptions:Add("filter":u, oList).
        cFilter = Pick(oChoice, "filter":u, oList, oCleared).

        oList = DriverOptions(cLed).
        oOptions:Add("driver":u, oList).
        cDriver = Pick(oChoice, "driver":u, oList, oCleared).

        /* required choices */
        IF cType EQ "" THEN AddRequired(oErrors, "type":u).
        IF cIp EQ "" THEN AddRequired(oErrors, "ip":u).
        IF cLed EQ "" THEN AddRequired(oErrors, "led":u).
        IF cBundel EQ "" THEN AddRequired(oErrors, "bundel":u).
        IF cBody EQ "" THEN AddRequired(oErrors, "body":u).
        IF cHinge EQ "" THEN AddRequired(oErrors, "hinge":u).
        IF cSkirt EQ "" THEN AddRequired(oErrors, "skirt":u).
        IF cCoat EQ "" THEN AddRequired(oErrors, "coat":u).
        IF cMontage EQ "" THEN AddRequired(oErrors, "montage":u).
        IF cFilter EQ "" THEN AddRequired(oErrors, "filter":u).
        IF cDriver EQ "" THEN AddRequired(oErrors, "driver":u).
        IF lMonKleur AND cMonKleur EQ "" THEN
            AddError(oErrors, "KEUZE_ONTBREEKT":u, "monKleur":u, "Kies een montagekleur.":u).

        IF poBody:Has("aantal":u) AND NOT poBody:IsNull("aantal":u) THEN dAantal = poBody:GetDecimal("aantal":u).
        IF dAantal LE 0 THEN
            AddError(oErrors, "AANTAL_ONGELDIG":u, "aantal":u, "Aantal moet groter zijn dan 0.":u).

        /* custom colours */
        DO i = 1 TO 3:
            cPart = ENTRY(i, "hinge,skirt,coat":u).
            IF ENTRY(i, cHinge + "|":u + cSkirt + "|":u + cCoat, "|":u) EQ "80":u THEN oColorParts:Add(cPart).
        END.
        IF oColorParts:Length GT 0 AND poBody:Has("kleurTbd":u) THEN lTbd = poBody:GetLogical("kleurTbd":u).
        DO i = 1 TO 3:
            cPart = ENTRY(i, "hinge,skirt,coat":u).
            IF ENTRY(i, cHinge + "|":u + cSkirt + "|":u + cCoat, "|":u) NE "80":u THEN NEXT.
            IF lTbd THEN cKleur[i] = "TBD;;;":u.
            ELSE cKleur[i] = ColorCode(ObjectOf(oColorsIn, cPart), cPart, oErrors).
        END.

        /* main article */
        IF cType NE "" AND cIp NE "" AND cLed NE "" AND cBundel NE "" AND cBody NE ""
            AND cHinge NE "" AND cSkirt NE "" AND cCoat NE "" THEN
        DO:
            cCode = SUBSTITUTE("&1.&2&3&4.":u, cType, cIp, cLed, cBundel) + cBody + cHinge + cSkirt + cCoat.
            IF NOT IsSiktaSpot(cCode) THEN
                AddError(oErrors, "ARTIKEL_ONTBREEKT":u, "type":u,
                    SUBSTITUTE("Er bestaat geen SIKTA-verkoopartikel &1.":u, cCode)).
        END.

        dProposed = ProposedDiscount().
        dKorting = dProposed.
        IF poBody:Has("korting":u) AND NOT poBody:IsNull("korting":u) THEN dKorting = poBody:GetDecimal("korting":u).
        IF dKorting LT 0 OR dKorting GT 100 THEN
            AddError(oErrors, "KORTING_ONGELDIG":u, "korting":u, "Korting moet tussen 0 en 100 liggen.":u).

        EMPTY TEMP-TABLE ttVoorstel.
        IF cCode NE "" AND IsSiktaSpot(cCode) THEN
            Propose(1, "spot":u, cCode, dAantal, dKorting, oErrors).

        /* accessories in V12 order: montage, extra, filter, driver */
        IF cMontage NE "" AND (NOT lMonKleur OR cMonKleur NE "") THEN
        DO:
            FIND FIRST bSpot NO-LOCK WHERE bSpot.categorie EQ "Montage":u AND bSpot.waarde EQ cMontage NO-ERROR.
            IF AVAILABLE bSpot AND bSpot.artnr NE "" THEN
                Propose(2, "montage":u,
                    (IF cMonKleur NE "" THEN SUBSTRING(bSpot.artnr, 1, LENGTH(bSpot.artnr) - 2) + cMonKleur
                     ELSE bSpot.artnr),
                    dAantal, AccessoryDiscount(dKorting), oErrors).
        END.
        IF lMonKleur AND cMonExtra NE "" AND cMonExtra NE "0":u THEN
        DO:
            FIND FIRST bExtra NO-LOCK WHERE bExtra.SiktaType EQ cType AND bExtra.waarde EQ cMonExtra NO-ERROR.
            IF AVAILABLE bExtra AND bExtra.artnr NE "" THEN
                Propose(3, "montageExtra":u, bExtra.artnr, dAantal, AccessoryDiscount(dKorting), oErrors).
            ELSE
                AddError(oErrors, "MAPPING_ONTBREEKT":u, "monExtra":u, "Geen artikel voor deze extra montage.":u).
        END.
        IF cFilter NE "" AND cFilter NE "0":u THEN
        DO:
            /* V12 ignores the IP value here; refuse when that would be ambiguous. */
            FIND FIRST bFilter NO-LOCK WHERE bFilter.SiktaType EQ cType AND bFilter.waarde EQ cFilter NO-ERROR.
            IF AVAILABLE bFilter AND CAN-FIND(FIRST siktaFilters WHERE siktaFilters.SiktaType EQ cType
                    AND siktaFilters.waarde EQ cFilter AND siktaFilters.artnr NE bFilter.artnr) THEN
                AddError(oErrors, "MAPPING_DUBBEL":u, "filter":u,
                    "Dit filter verwijst naar meerdere artikels. Laat de filtertabel nakijken.":u).
            ELSE IF AVAILABLE bFilter AND bFilter.artnr NE "" THEN
                Propose(4, "filter":u, bFilter.artnr, dAantal, AccessoryDiscount(dKorting), oErrors).
            ELSE
                AddError(oErrors, "MAPPING_ONTBREEKT":u, "filter":u, "Geen artikel voor dit filter.":u).
        END.
        IF cDriver NE "" AND cDriver NE "0":u THEN
        DO:
            FIND FIRST bDriver NO-LOCK WHERE bDriver.lichtkleur EQ cLed AND bDriver.waarde EQ cDriver NO-ERROR.
            IF AVAILABLE bDriver AND bDriver.artnr NE "" THEN
                Propose(5, "driver":u, bDriver.artnr, dAantal, AccessoryDiscount(dKorting), oErrors).
            ELSE
                AddError(oErrors, "MAPPING_ONTBREEKT":u, "driver":u, "Geen artikel voor deze driver.":u).
        END.

        IF cCode NE "" THEN
            cOmschr = NEW SiktaKleurBE():Omschrijving(cCode, cKleur[1], cKleur[2], cKleur[3]).

        oOut = NEW JsonObject().
        oOut:Add("type":u, cType).
        oOut:Add("ip":u, cIp).
        oOut:Add("led":u, cLed).
        oOut:Add("bundel":u, cBundel).
        oOut:Add("body":u, cBody).
        oOut:Add("hinge":u, cHinge).
        oOut:Add("skirt":u, cSkirt).
        oOut:Add("coat":u, cCoat).
        oOut:Add("montage":u, cMontage).
        oOut:Add("monKleur":u, cMonKleur).
        oOut:Add("monExtra":u, cMonExtra).
        oOut:Add("filter":u, cFilter).
        oOut:Add("driver":u, cDriver).

        oResult = NEW JsonObject().
        oResult:Add("teVerwijderen":u, ReplacedLines(poBody)).
        oResult:Add("options":u, oOptions).
        oResult:Add("choice":u, oOut).
        oResult:Add("cleared":u, oCleared).
        oResult:Add("errors":u, oErrors).
        oResult:Add("colorParts":u, oColorParts).
        oResult:Add("colorOptions":u, ColorOptions()).
        oResult:Add("kleurTbd":u, lTbd).
        oResult:Add("artnr":u, cCode).
        oResult:Add("omschrijving":u, cOmschr).
        oResult:Add("aantal":u, dAantal).
        oResult:Add("korting":u, dKorting).
        oResult:Add("voorgesteldeKorting":u, dProposed).
        oResult:Add("lines":u, LinesJson(dAantal)).
        oResult:Add("stuklijst":u, BillOfMaterials(cCode, dAantal)).
        oResult:Add("token":u, Fingerprint(poBody, dAantal, cKleur[1] + cKleur[2] + cKleur[3])).
        RETURN oResult.
    END METHOD.

    /* "soort;kode;afwerking;techniek", validated against the LED colour tables. */
    METHOD PRIVATE CHARACTER ColorCode(INPUT poColor AS JsonObject, INPUT pcPart AS CHARACTER,
        INPUT poErrors AS JsonArray):

        DEFINE VARIABLE cSoortKl AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKode    AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cAfw     AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTechn   AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lValid   AS LOGICAL   NO-UNDO.
        DEFINE BUFFER bTechniek FOR led_laktechniek.

        ASSIGN
            cSoortKl = TextOf(poColor, "soort":u)
            cKode    = TRIM(TextOf(poColor, "kode":u))
            cAfw     = TextOf(poColor, "afwerking":u)
            cTechn   = TextOf(poColor, "techniek":u).

        lValid = cKode NE "" AND INDEX(cKode, ";":u) EQ 0
            AND CAN-FIND(FIRST led_kleursoort WHERE led_kleursoort.kode EQ cSoortKl)
            AND CAN-FIND(FIRST led_kleurafwerking WHERE led_kleurafwerking.kleursoort EQ cSoortKl
                AND led_kleurafwerking.kode EQ cAfw).
        IF lValid THEN
        DO:
            FIND FIRST bTechniek NO-LOCK WHERE bTechniek.kleurafwerking EQ cAfw
                AND bTechniek.kode EQ cTechn AND INDEX(bTechniek.kleursoort, cSoortKl) GT 0 NO-ERROR.
            lValid = AVAILABLE bTechniek.
        END.
        IF lValid AND cSoortKl EQ "SP":u THEN lValid = CAN-FIND(FIRST led_SP WHERE led_SP.kode EQ cKode).
        IF lValid AND cSoortKl EQ "SC":u THEN lValid = CAN-FIND(FIRST led_sc WHERE led_sc.sc EQ cKode).

        IF NOT lValid THEN
        DO:
            AddError(poErrors, "KLEUR_ONVOLLEDIG":u, pcPart,
                SUBSTITUTE("Vul de speciale kleur voor &1 volledig en geldig in.":u, pcPart)).
            RETURN "".
        END.
        RETURN SUBSTITUTE("&1;&2;&3;&4":u, cSoortKl, cKode, cAfw, cTechn).
    END METHOD.

    METHOD PRIVATE JsonObject ColorJson(INPUT pcColor AS CHARACTER):
        DEFINE VARIABLE oColor AS JsonObject NO-UNDO.

        oColor = NEW JsonObject().
        oColor:Add("soort":u, ENTRY(1, pcColor, ";":u)).
        oColor:Add("kode":u, ENTRY(2, pcColor, ";":u)).
        oColor:Add("afwerking":u, ENTRY(3, pcColor, ";":u)).
        oColor:Add("techniek":u, ENTRY(4, pcColor, ";":u)).
        RETURN oColor.
    END METHOD.

    METHOD PRIVATE JsonObject ColorOptions():
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oList   AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oItem   AS JsonObject NO-UNDO.

        oResult = NEW JsonObject().

        oList = NEW JsonArray().
        FOR EACH led_kleursoort NO-LOCK:
            AddOption(oList, led_kleursoort.kode, led_kleursoort.omschr).
        END.
        oResult:Add("soorten":u, oList).

        oList = NEW JsonArray().
        FOR EACH led_kleurafwerking NO-LOCK BY led_kleurafwerking.standaard DESCENDING:
            oItem = NEW JsonObject().
            oItem:Add("code":u, led_kleurafwerking.kode).
            oItem:Add("label":u, led_kleurafwerking.omschr).
            oItem:Add("soort":u, led_kleurafwerking.kleursoort).
            oList:Add(oItem).
        END.
        oResult:Add("afwerkingen":u, oList).

        oList = NEW JsonArray().
        FOR EACH led_laktechniek NO-LOCK:
            oItem = NEW JsonObject().
            oItem:Add("code":u, led_laktechniek.kode).
            oItem:Add("label":u, led_laktechniek.omschr).
            oItem:Add("afwerking":u, led_laktechniek.kleurafwerking).
            oItem:Add("soorten":u, led_laktechniek.kleursoort).
            oList:Add(oItem).
        END.
        oResult:Add("technieken":u, oList).

        oList = NEW JsonArray().
        FOR EACH led_SP NO-LOCK:
            oItem = NEW JsonObject().
            oItem:Add("code":u, led_SP.kode).
            oItem:Add("label":u, led_SP.omschrijving).
            oItem:Add("hex":u, led_SP.hexKleur).
            oList:Add(oItem).
        END.
        oResult:Add("specialPowder":u, oList).

        oList = NEW JsonArray().
        FOR EACH led_sc NO-LOCK:
            AddOption(oList, led_sc.sc, led_sc.omschrijving).
        END.
        oResult:Add("specialCustom":u, oList).

        RETURN oResult.
    END METHOD.

    /*--------------------------------------------------------------------------
        Prices
    --------------------------------------------------------------------------*/

    /* V12 proposes CprijsI of the first SIKTA spot article, quantity 1. */
    METHOD PRIVATE DECIMAL ProposedDiscount():
        DEFINE VARIABLE oPricing AS PricingEngineBE NO-UNDO.
        DEFINE VARIABLE hPrice   AS HANDLE          NO-UNDO.
        DEFINE BUFFER bArtikel FOR artikel.

        FIND FIRST bArtikel NO-LOCK WHERE bArtikel.led-type EQ "Spot":u AND bArtikel.led-kenmerk EQ "SIKTA":u NO-ERROR.
        IF NOT AVAILABLE bArtikel THEN RETURN 0.0.
        oPricing = NEW PricingEngineBE().
        hPrice = oPricing:BerekenPrijs(bArtikel.artnr, iKlnr, 1, cTypeKorting, dDocKorting, cSoort, FALSE,
            bArtikel.uitverkoop).
        hPrice:DEFAULT-BUFFER-HANDLE:FIND-FIRST().
        RETURN hPrice:DEFAULT-BUFFER-HANDLE::korting.
    END METHOD.

    METHOD PRIVATE DECIMAL AccessoryDiscount(INPUT pdSpotKorting AS DECIMAL):
        CASE cTypeKorting:
            WHEN "K3":u THEN RETURN 0.0.
            WHEN "K4":u OR WHEN "K5":u THEN RETURN dDocKorting.
            OTHERWISE RETURN pdSpotKorting.
        END CASE.
    END METHOD.

    METHOD PRIVATE VOID Propose(INPUT piVolgorde AS INTEGER, INPUT pcRol AS CHARACTER, INPUT pcArtnr AS CHARACTER,
        INPUT pdAantal AS DECIMAL, INPUT pdKorting AS DECIMAL, INPUT poErrors AS JsonArray):

        DEFINE VARIABLE oPricing AS PricingEngineBE NO-UNDO.
        DEFINE VARIABLE hPrice   AS HANDLE          NO-UNDO.
        DEFINE VARIABLE hRow     AS HANDLE          NO-UNDO.
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE BUFFER bSyspara FOR syspara.
        DEFINE BUFFER bActie   FOR actie.

        FIND FIRST bArtikel NO-LOCK WHERE bArtikel.artnr EQ pcArtnr NO-ERROR.
        IF NOT AVAILABLE bArtikel THEN
        DO:
            AddError(poErrors, "ARTIKEL_ONTBREEKT":u, pcRol, SUBSTITUTE("Artikel &1 bestaat niet.":u, pcArtnr)).
            RETURN.
        END.

        oPricing = NEW PricingEngineBE().
        hPrice = oPricing:BerekenPrijs(pcArtnr, iKlnr, pdAantal, cTypeKorting, dDocKorting, cSoort, FALSE,
            bArtikel.uitverkoop).
        hRow = hPrice:DEFAULT-BUFFER-HANDLE.
        hRow:FIND-FIRST().
        FIND FIRST bSyspara NO-LOCK NO-ERROR.

        CREATE ttVoorstel.
        ASSIGN
            ttVoorstel.volgorde = piVolgorde
            ttVoorstel.rol      = pcRol
            ttVoorstel.artnr    = bArtikel.artnr
            ttVoorstel.omschr   = (IF cTaal EQ "F":u THEN bArtikel.omschr-f ELSE bArtikel.omschr-n)
            ttVoorstel.vprijs   = hRow::vprijs
            ttVoorstel.aprijs   = hRow::aprijs
            ttVoorstel.korting  = pdKorting
            ttVoorstel.btwKode  = (IF bArtikel.btw-kode EQ "" THEN "3":u ELSE bArtikel.btw-kode)
            ttVoorstel.recupel  = (IF AVAILABLE bSyspara AND bSyspara.swRecupel THEN bArtikel.recupel ELSE 0).

        /* an active promotion price cancels the accessory discount */
        IF piVolgorde GT 1 AND CAN-FIND(FIRST bActie WHERE bActie.artnr EQ pcArtnr
                AND bActie.vdatum LE TODAY AND bActie.tdatum GE TODAY AND bActie.vprijs NE 0) THEN
            ttVoorstel.korting = 0.
    END METHOD.

    METHOD PRIVATE JsonArray LinesJson(INPUT pdAantal AS DECIMAL):
        DEFINE VARIABLE oList AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oLine AS JsonObject NO-UNDO.

        oList = NEW JsonArray().
        FOR EACH ttVoorstel BY ttVoorstel.volgorde:
            oLine = NEW JsonObject().
            oLine:Add("rol":u, ttVoorstel.rol).
            oLine:Add("artnr":u, ttVoorstel.artnr).
            oLine:Add("omschrijving":u, ttVoorstel.omschr).
            oLine:Add("aantal":u, pdAantal).
            oLine:Add("verkoopprijs":u, ttVoorstel.vprijs).
            oLine:Add("korting":u, ttVoorstel.korting).
            oLine:Add("bedrag":u, FormPricingBE:LineAmount(pdAantal, ttVoorstel.vprijs, 0, ttVoorstel.korting)).
            oList:Add(oLine).
        END.
        RETURN oList.
    END METHOD.

    METHOD PRIVATE JsonArray BillOfMaterials(INPUT pcArtnr AS CHARACTER, INPUT pdAantal AS DECIMAL):
        DEFINE VARIABLE oList AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oLine AS JsonObject NO-UNDO.
        DEFINE BUFFER bArtlijn FOR artlijn.
        DEFINE BUFFER bArtikel FOR artikel.

        oList = NEW JsonArray().
        FOR EACH bArtlijn NO-LOCK WHERE bArtlijn.artnr EQ pcArtnr BY bArtlijn.lijnnr:
            FIND FIRST bArtikel NO-LOCK WHERE bArtikel.artnr EQ bArtlijn.l-artnr NO-ERROR.
            oLine = NEW JsonObject().
            oLine:Add("artnr":u, bArtlijn.l-artnr).
            oLine:Add("omschrijving":u, (IF AVAILABLE bArtikel THEN bArtikel.omschr-n ELSE bArtlijn.omschr)).
            oLine:Add("aantal":u, bArtlijn.aantal * pdAantal).
            oList:Add(oLine).
        END.
        RETURN oList.
    END METHOD.

    /* Accessory lines that an edit replaces; also reports blocked documents early. */
    METHOD PRIVATE JsonArray ReplacedLines(INPUT poBody AS JsonObject):
        DEFINE VARIABLE oList    AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oItem    AS JsonObject NO-UNDO.
        DEFINE VARIABLE cArtnr   AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cKleur   AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cDelete  AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cOld     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE iSubgroep AS INTEGER   NO-UNDO.
        DEFINE VARIABLE iGroep   AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iLijnnr  AS INTEGER    NO-UNDO.
        DEFINE VARIABLE i        AS INTEGER    NO-UNDO.
        DEFINE BUFFER bOfflijn FOR offlijn.
        DEFINE BUFFER bBonlijn FOR bonlijn.

        oList = NEW JsonArray().
        IF NOT poBody:Has("lijnnr":u) OR poBody:IsNull("lijnnr":u) THEN RETURN oList.

        CheckEditable(poBody:GetInteger("lijnnr":u), OUTPUT cArtnr, OUTPUT cKleur, OUTPUT iSubgroep,
            OUTPUT iGroep, OUTPUT cDelete).
        DO i = 1 TO NUM-ENTRIES(cDelete):
            iLijnnr = INTEGER(ENTRY(i, cDelete)).
            IF cDoc EQ "offerte":u THEN
            DO:
                FIND FIRST bOfflijn NO-LOCK WHERE bOfflijn.offnr EQ iNr AND bOfflijn.versie EQ iVersie
                    AND bOfflijn.lijnnr EQ iLijnnr.
                cOld = bOfflijn.artnr.
            END.
            ELSE
            DO:
                FIND FIRST bBonlijn NO-LOCK WHERE bBonlijn.bonnr EQ iNr AND bBonlijn.lijnnr EQ iLijnnr.
                cOld = bBonlijn.artnr.
            END.
            oItem = NEW JsonObject().
            oItem:Add("lijnnr":u, iLijnnr).
            oItem:Add("artnr":u, cOld).
            oList:Add(oItem).
        END.
        RETURN oList.
    END METHOD.

    /* Fingerprint of the document lines plus the proposal. It changes after a
       save, so a repeated confirm cannot create a second configuration. */
    METHOD PRIVATE CHARACTER Fingerprint(INPUT poBody AS JsonObject, INPUT pdAantal AS DECIMAL, INPUT pcKleuren AS CHARACTER):
        DEFINE VARIABLE lcState AS LONGCHAR NO-UNDO.
        DEFINE BUFFER bOfflijn FOR offlijn.
        DEFINE BUFFER bBonlijn FOR bonlijn.

        lcState = SUBSTITUTE("&1|&2|&3|&4|&5|":u, cDoc, iNr, iVersie, pdAantal, pcKleuren)
            + (IF poBody:Has("lijnnr":u) AND NOT poBody:IsNull("lijnnr":u)
               THEN STRING(poBody:GetInteger("lijnnr":u)) ELSE "new":u).

        IF cDoc EQ "offerte":u THEN
            FOR EACH bOfflijn NO-LOCK WHERE bOfflijn.offnr EQ iNr AND bOfflijn.versie EQ iVersie BY bOfflijn.lijnnr:
                lcState = lcState + SUBSTITUTE("#&1;&2;&3;&4;&5;&6":u, bOfflijn.lijnnr, bOfflijn.artnr,
                    bOfflijn.aantal, bOfflijn.vprijs, bOfflijn.korting, bOfflijn.subgroepnr).
            END.
        ELSE
            FOR EACH bBonlijn NO-LOCK WHERE bBonlijn.bonnr EQ iNr BY bBonlijn.lijnnr:
                lcState = lcState + SUBSTITUTE("#&1;&2;&3;&4;&5;&6":u, bBonlijn.lijnnr, bBonlijn.artnr,
                    bBonlijn.aantal, bBonlijn.vprijs, bBonlijn.korting, bBonlijn.subgroepnr).
            END.

        FOR EACH ttVoorstel BY ttVoorstel.volgorde:
            lcState = lcState + SUBSTITUTE("@&1;&2;&3":u, ttVoorstel.artnr, ttVoorstel.vprijs, ttVoorstel.korting).
        END.

        RETURN STRING(HEX-ENCODE(SHA1-DIGEST(lcState))).
    END METHOD.

    /*--------------------------------------------------------------------------
        Reopen helper
    --------------------------------------------------------------------------*/

    METHOD PRIVATE VOID Classify(INPUT pcArtnr AS CHARACTER, INPUT pcType AS CHARACTER, INPUT pcLed AS CHARACTER,
        INPUT-OUTPUT pcMontage AS CHARACTER, INPUT-OUTPUT pcMonKleur AS CHARACTER,
        INPUT-OUTPUT pcMonExtra AS CHARACTER, INPUT-OUTPUT pcFilter AS CHARACTER,
        INPUT-OUTPUT pcDriver AS CHARACTER, INPUT poUnknown AS JsonArray):

        DEFINE VARIABLE iPrefix AS INTEGER NO-UNDO.
        DEFINE BUFFER bDriver FOR siktaDrivers.
        DEFINE BUFFER bFilter FOR siktaFilters.
        DEFINE BUFFER bExtra  FOR siktaExtra.
        DEFINE BUFFER bSpot   FOR siktaspot.
        DEFINE BUFFER bColor  FOR siktaspot.

        FIND FIRST bDriver NO-LOCK WHERE bDriver.lichtkleur EQ pcLed AND bDriver.artnr EQ pcArtnr NO-ERROR.
        IF AVAILABLE bDriver THEN
        DO:
            pcDriver = bDriver.waarde.
            RETURN.
        END.
        FIND FIRST bFilter NO-LOCK WHERE bFilter.SiktaType EQ pcType AND bFilter.artnr EQ pcArtnr NO-ERROR.
        IF AVAILABLE bFilter THEN
        DO:
            pcFilter = bFilter.waarde.
            RETURN.
        END.
        FIND FIRST bExtra NO-LOCK WHERE bExtra.SiktaType EQ pcType AND bExtra.artnr EQ pcArtnr NO-ERROR.
        IF AVAILABLE bExtra THEN
        DO:
            pcMonExtra = bExtra.waarde.
            RETURN.
        END.
        FOR EACH bSpot NO-LOCK WHERE bSpot.categorie EQ "Montage":u AND bSpot.artnr NE "":
            IF bSpot.artnr EQ pcArtnr THEN
            DO:
                pcMontage = bSpot.waarde.
                RETURN.
            END.
            iPrefix = LENGTH(bSpot.artnr) - 2.
            FOR EACH bColor NO-LOCK WHERE bColor.categorie EQ "MonKleur":u:
                IF SUBSTRING(bSpot.artnr, 1, iPrefix) + bColor.waarde EQ pcArtnr THEN
                DO:
                    ASSIGN pcMontage = bSpot.waarde pcMonKleur = bColor.waarde.
                    RETURN.
                END.
            END.
        END.
        poUnknown:Add(pcArtnr).
    END METHOD.

    /*--------------------------------------------------------------------------
        Saving (runs inside Confirm's transaction)
    --------------------------------------------------------------------------*/

    METHOD PRIVATE JsonObject SaveConfiguration(INPUT poBody AS JsonObject, INPUT poPreview AS JsonObject):

        DEFINE VARIABLE oOfflijnBE  AS OfflijnBE   NO-UNDO.
        DEFINE VARIABLE oBonLijnBE  AS BonLijnBE   NO-UNDO.
        DEFINE VARIABLE oChoice     AS JsonObject  NO-UNDO.
        DEFINE VARIABLE oResult     AS JsonObject  NO-UNDO.
        DEFINE VARIABLE oLijnen     AS JsonArray   NO-UNDO.
        DEFINE VARIABLE cKleur      AS CHARACTER   NO-UNDO EXTENT 5.
        DEFINE VARIABLE cSpotArtnr  AS CHARACTER   NO-UNDO.
        DEFINE VARIABLE cSpotOmschr AS CHARACTER   NO-UNDO.
        DEFINE VARIABLE cOfferteTekst AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOldArtnr   AS CHARACTER   NO-UNDO.
        DEFINE VARIABLE cOldKleur   AS CHARACTER   NO-UNDO.
        DEFINE VARIABLE cDelete     AS CHARACTER   NO-UNDO.
        DEFINE VARIABLE iSpotLijnnr AS INTEGER     NO-UNDO.
        DEFINE VARIABLE iSubgroep   AS INTEGER     NO-UNDO.
        DEFINE VARIABLE iGroep      AS INTEGER     NO-UNDO.
        DEFINE VARIABLE iLijnnr     AS INTEGER     NO-UNDO.
        DEFINE VARIABLE i           AS INTEGER     NO-UNDO.
        DEFINE VARIABLE lTbd        AS LOGICAL     NO-UNDO.
        DEFINE VARIABLE lEdit       AS LOGICAL     NO-UNDO.
        DEFINE BUFFER bArtikel FOR artikel.

        ASSIGN
            oChoice = poPreview:GetJsonObject("choice":u)
            lTbd    = poPreview:GetLogical("kleurTbd":u)
            oLijnen = NEW JsonArray()
            oOfflijnBE = NEW OfflijnBE()
            oBonLijnBE = NEW BonLijnBE().

        DO i = 1 TO 3:
            IF TextOf(oChoice, ENTRY(i, "hinge,skirt,coat":u)) NE "80":u THEN NEXT.
            IF lTbd THEN cKleur[i] = "TBD;;;":u.
            ELSE cKleur[i] = ColorCode(ObjectOf(ObjectOf(poBody, "colors":u), ENTRY(i, "hinge,skirt,coat":u)),
                ENTRY(i, "hinge,skirt,coat":u), NEW JsonArray()).
        END.

        lEdit = poBody:Has("lijnnr":u) AND NOT poBody:IsNull("lijnnr":u).
        IF lEdit THEN
        DO:
            iSpotLijnnr = poBody:GetInteger("lijnnr":u).
            CheckEditable(iSpotLijnnr, OUTPUT cOldArtnr, OUTPUT cOldKleur, OUTPUT iSubgroep, OUTPUT iGroep,
                OUTPUT cDelete).
        END.
        IF iSubgroep EQ 0 THEN iSubgroep = NextSubgroup().

        /* custom colour article; an unchanged colour variant is reused */
        cSpotArtnr = poPreview:GetCharacter("artnr":u).
        cSpotOmschr = "".
        cOfferteTekst = "".
        IF cKleur[1] + cKleur[2] + cKleur[3] NE "" AND NOT lTbd THEN
        DO:
            IF INDEX(cOldArtnr, "_":u) GT 0 AND ENTRY(1, cOldArtnr, "_":u) EQ cSpotArtnr
                AND cOldKleur EQ cKleur[1] + "|":u + cKleur[2] + "|":u + cKleur[3] THEN
                cSpotArtnr = cOldArtnr.
            ELSE
                cSpotArtnr = NEW SiktaKleurBE():MaakVariant(cSpotArtnr, cKleur[1], cKleur[2], cKleur[3]).
        END.

        FIND FIRST bArtikel NO-LOCK WHERE bArtikel.artnr EQ cSpotArtnr NO-ERROR.
        ASSIGN
            cSpotOmschr   = (IF cTaal EQ "F":u THEN bArtikel.omschr-f ELSE bArtikel.omschr-n)
            cOfferteTekst = (IF lTbd THEN poPreview:GetCharacter("omschrijving":u) ELSE bArtikel.omschr-off).

        IF cDoc EQ "offerte":u THEN
            DO i = 1 TO NUM-ENTRIES(cDelete):
                oOfflijnBE:DeleteOfflijn(iNr, iVersie, INTEGER(ENTRY(i, cDelete))).
            END.
        ELSE
            DO i = 1 TO NUM-ENTRIES(cDelete):
                oBonLijnBE:DeleteBonLijn(iNr, INTEGER(ENTRY(i, cDelete))).
            END.

        iLijnnr = iSpotLijnnr.
        FOR EACH ttVoorstel BY ttVoorstel.volgorde:
            IF ttVoorstel.volgorde EQ 1 THEN
                ASSIGN ttVoorstel.artnr  = cSpotArtnr
                       ttVoorstel.omschr = cSpotOmschr.

            IF cDoc EQ "offerte":u THEN
                iLijnnr = SaveOfflijn(lEdit AND ttVoorstel.volgorde EQ 1,
                    (IF ttVoorstel.volgorde EQ 1 THEN iSpotLijnnr ELSE FreeAfter(iLijnnr)),
                    poPreview:GetDecimal("aantal":u), iGroep, iSubgroep,
                    (IF ttVoorstel.volgorde EQ 1 THEN cOfferteTekst ELSE ""),
                    cKleur[1], cKleur[2], cKleur[3]).
            ELSE
                iLijnnr = SaveBonlijn(lEdit AND ttVoorstel.volgorde EQ 1,
                    (IF ttVoorstel.volgorde EQ 1 THEN iSpotLijnnr ELSE FreeAfter(iLijnnr)),
                    poPreview:GetDecimal("aantal":u), iGroep, iSubgroep,
                    cKleur[1], cKleur[2], cKleur[3]).

            oLijnen:Add(iLijnnr).
        END.

        oResult = NEW JsonObject().
        oResult:Add("artnr":u, cSpotArtnr).
        oResult:Add("subgroepnr":u, iSubgroep).
        oResult:Add("lijnnrs":u, oLijnen).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID CheckEditable(INPUT piLijnnr AS INTEGER, OUTPUT pcArtnr AS CHARACTER,
        OUTPUT pcKleur AS CHARACTER, OUTPUT piSubgroep AS INTEGER, OUTPUT piGroep AS INTEGER,
        OUTPUT pcDelete AS CHARACTER):

        DEFINE BUFFER bOfflijn FOR offlijn.
        DEFINE BUFFER bBonlijn FOR bonlijn.
        DEFINE BUFFER bOther   FOR bonlijn.

        IF cDoc EQ "offerte":u THEN
        DO:
            FIND FIRST bOfflijn NO-LOCK WHERE bOfflijn.offnr EQ iNr AND bOfflijn.versie EQ iVersie
                AND bOfflijn.lijnnr EQ piLijnnr NO-ERROR.
            IF NOT AVAILABLE bOfflijn THEN UNDO, THROW NEW AppError("Lijn niet gevonden.":u, 404).
            IF bOfflijn.stempel EQ "D":u THEN
                UNDO, THROW NEW AppError("Deze lijn is reeds volledig geleverd.":u, 409).
            ASSIGN pcArtnr    = bOfflijn.artnr
                   pcKleur    = bOfflijn.SiktaKleurKodes[1] + "|":u + bOfflijn.SiktaKleurKodes[2] + "|":u
                                + bOfflijn.SiktaKleurKodes[3]
                   piSubgroep = bOfflijn.subgroepnr
                   piGroep    = bOfflijn.groepnr.
            IF piSubgroep NE 0 THEN
                FOR EACH bOfflijn NO-LOCK WHERE bOfflijn.offnr EQ iNr AND bOfflijn.versie EQ iVersie
                    AND bOfflijn.subgroepnr EQ piSubgroep AND bOfflijn.lijnnr NE piLijnnr:
                    pcDelete = pcDelete + (IF pcDelete EQ "" THEN "" ELSE ",":u) + STRING(bOfflijn.lijnnr).
                END.
        END.
        ELSE
        DO:
            FIND FIRST bBonlijn NO-LOCK WHERE bBonlijn.bonnr EQ iNr AND bBonlijn.lijnnr EQ piLijnnr NO-ERROR.
            IF NOT AVAILABLE bBonlijn THEN UNDO, THROW NEW AppError("Lijn niet gevonden.":u, 404).
            ASSIGN pcArtnr    = bBonlijn.artnr
                   pcKleur    = bBonlijn.SiktaKleurKodes[1] + "|":u + bBonlijn.SiktaKleurKodes[2] + "|":u
                                + bBonlijn.SiktaKleurKodes[3]
                   piSubgroep = bBonlijn.subgroepnr
                   piGroep    = bBonlijn.groepnr.
            IF piGroep NE 0 AND CAN-FIND(FIRST bOther WHERE bOther.bonnr EQ iNr AND bOther.groepnr EQ piGroep
                    AND bOther.subtotaal) THEN
                UNDO, THROW NEW AppError("Deze configuratie staat in een groep met subtotaal; wijzig ze in LunaV12.":u, 409).
            FOR EACH bBonlijn NO-LOCK WHERE bBonlijn.bonnr EQ iNr
                AND (bBonlijn.lijnnr EQ piLijnnr OR (piSubgroep NE 0 AND bBonlijn.subgroepnr EQ piSubgroep)):
                IF bBonlijn.stempel EQ "D":u THEN
                    UNDO, THROW NEW AppError("Deze lijn is reeds volledig geleverd.":u, 409).
                IF bBonlijn.lijnnr NE piLijnnr AND bBonlijn.te-leveren LT bBonlijn.aantal THEN
                    UNDO, THROW NEW AppError("Een accessoire van deze configuratie is reeds gedeeltelijk geleverd. Wijzig ze in LunaV12.":u, 409).
                IF bBonlijn.swSikta AND bBonlijn.montage-datum NE ? THEN
                    UNDO, THROW NEW AppError("Deze SIKTA spot werd reeds gemonteerd. Aanpassing is niet meer mogelijk.":u, 409).
                IF CAN-FIND(FIRST bonlijn_productie WHERE bonlijn_productie.bonnr EQ iNr
                        AND bonlijn_productie.blijnnr EQ bBonlijn.lijnnr AND bonlijn_productie.besteld NE 0) THEN
                    UNDO, THROW NEW AppError("Voor deze configuratie zijn al productie-onderdelen besteld.":u, 409).
                IF bBonlijn.besteld NE 0 OR CAN-FIND(FIRST ordlijn WHERE ordlijn.bonnr EQ iNr
                        AND ordlijn.blijnnr EQ bBonlijn.lijnnr) THEN
                    UNDO, THROW NEW AppError("Voor deze configuratie loopt een bestelling bij de leverancier. Wijzig ze in LunaV12.":u, 409).
                IF bBonlijn.swLed AND CAN-FIND(FIRST bOther WHERE bOther.bonnr EQ iNr
                        AND bOther.groepnr EQ bBonlijn.groepnr AND bOther.montage
                        AND (bOther.prebesteld NE 0 OR bOther.besteld NE 0)) THEN
                    UNDO, THROW NEW AppError("Deze configuratie is reeds in productievoorbereiding of montage.":u, 409).
                IF bBonlijn.lijnnr NE piLijnnr THEN
                    pcDelete = pcDelete + (IF pcDelete EQ "" THEN "" ELSE ",":u) + STRING(bBonlijn.lijnnr).
            END.
        END.

        IF NOT IsSiktaSpot(pcArtnr) THEN
            UNDO, THROW NEW AppError("Deze lijn is geen SIKTA spot.":u, 400).
    END METHOD.

    METHOD PRIVATE INTEGER NextSubgroup():
        DEFINE VARIABLE iMax AS INTEGER NO-UNDO.
        DEFINE BUFFER bOfflijn FOR offlijn.
        DEFINE BUFFER bBonlijn FOR bonlijn.

        /* the document header is locked by Confirm */
        IF cDoc EQ "offerte":u THEN
            FOR EACH bOfflijn NO-LOCK WHERE bOfflijn.offnr EQ iNr AND bOfflijn.versie EQ iVersie:
                iMax = MAXIMUM(iMax, bOfflijn.subgroepnr).
            END.
        ELSE
            FOR EACH bBonlijn NO-LOCK WHERE bBonlijn.bonnr EQ iNr:
                iMax = MAXIMUM(iMax, bBonlijn.subgroepnr).
            END.
        RETURN iMax + 1.
    END METHOD.

    /* Line number right after piLijnnr when free and still before the next
       line, so accessories stay behind their spot; 0 = append. */
    METHOD PRIVATE INTEGER FreeAfter(INPUT piLijnnr AS INTEGER):
        DEFINE BUFFER bOfflijn FOR offlijn.
        DEFINE BUFFER bBonlijn FOR bonlijn.

        IF cDoc EQ "offerte":u THEN
        DO:
            FIND FIRST bOfflijn NO-LOCK WHERE bOfflijn.offnr EQ iNr AND bOfflijn.versie EQ iVersie
                AND bOfflijn.lijnnr GT piLijnnr NO-ERROR.
            IF AVAILABLE bOfflijn AND bOfflijn.lijnnr GT piLijnnr + 1 THEN RETURN piLijnnr + 1.
        END.
        ELSE
        DO:
            FIND FIRST bBonlijn NO-LOCK WHERE bBonlijn.bonnr EQ iNr AND bBonlijn.lijnnr GT piLijnnr NO-ERROR.
            IF AVAILABLE bBonlijn AND bBonlijn.lijnnr GT piLijnnr + 1 THEN RETURN piLijnnr + 1.
        END.
        RETURN 0.
    END METHOD.

    METHOD PRIVATE INTEGER SaveOfflijn(INPUT plUpdate AS LOGICAL, INPUT piLijnnr AS INTEGER,
        INPUT pdAantal AS DECIMAL, INPUT piGroep AS INTEGER, INPUT piSubgroep AS INTEGER,
        INPUT pcOfferteTekst AS CHARACTER, INPUT pcHinge AS CHARACTER, INPUT pcSkirt AS CHARACTER,
        INPUT pcCoat AS CHARACTER):

        DEFINE VARIABLE oBE      AS OfflijnBE  NO-UNDO.
        DEFINE VARIABLE oBody    AS JsonObject NO-UNDO.
        DEFINE VARIABLE hResult  AS HANDLE     NO-UNDO.
        DEFINE VARIABLE iLijnnr  AS INTEGER    NO-UNDO.
        DEFINE VARIABLE dMeerMin AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE lSubtotaalGroep AS LOGICAL NO-UNDO.
        DEFINE BUFFER bOfflijn FOR offlijn.
        DEFINE BUFFER bOfferte FOR offerte.

        oBE = NEW OfflijnBE().

        IF plUpdate THEN
        DO:
            FIND FIRST bOfflijn NO-LOCK WHERE bOfflijn.offnr EQ iNr AND bOfflijn.versie EQ iVersie
                AND bOfflijn.lijnnr EQ piLijnnr NO-ERROR.
            dMeerMin = bOfflijn.meer_min.
        END.
        lSubtotaalGroep = piGroep NE 0 AND CAN-FIND(FIRST bOfflijn WHERE bOfflijn.offnr EQ iNr
            AND bOfflijn.versie EQ iVersie AND bOfflijn.groepnr EQ piGroep AND bOfflijn.subtotaal).

        oBody = NEW JsonObject().
        oBody:Add("artnr":u, ttVoorstel.artnr).
        oBody:Add("omschrijving":u, ttVoorstel.omschr).
        IF pcOfferteTekst NE "" THEN oBody:Add("omschrijvingOfferte":u, pcOfferteTekst).
        oBody:Add("aantal":u, pdAantal).
        oBody:Add("teLeveren":u, pdAantal).
        oBody:Add("verkoopprijs":u, ttVoorstel.vprijs).
        oBody:Add("aankoopprijs":u, ttVoorstel.aprijs).
        oBody:Add("korting":u, ttVoorstel.korting).
        oBody:Add("btwKode":u, ttVoorstel.btwKode).
        oBody:Add("recupel":u, ttVoorstel.recupel).
        oBody:Add("totaalRecupel":u, pdAantal * ttVoorstel.recupel).
        oBody:Add("bruto":u, (IF lSubtotaalGroep THEN 0 ELSE pdAantal * ttVoorstel.vprijs + dMeerMin)).
        oBody:Add("bedrag":u, (IF lSubtotaalGroep THEN 0
            ELSE FormPricingBE:LineAmount(pdAantal, ttVoorstel.vprijs, dMeerMin, ttVoorstel.korting))).
        oBody:Add("groepnr":u, piGroep).
        oBody:Add("subgroepnr":u, piSubgroep).

        IF plUpdate THEN
            hResult = oBE:UpdateOfflijn(iNr, iVersie, piLijnnr, oBody).
        ELSE
        DO:
            IF piLijnnr GT 0 THEN oBody:Add("lijnnr":u, piLijnnr).
            hResult = oBE:CreateOfflijn(iNr, iVersie, oBody).
        END.
        hResult:DEFAULT-BUFFER-HANDLE:FIND-FIRST().
        iLijnnr = hResult:DEFAULT-BUFFER-HANDLE::lijnnr.

        FIND FIRST bOfferte NO-LOCK WHERE bOfferte.offnr EQ iNr AND bOfferte.versie EQ iVersie.
        FIND FIRST bOfflijn EXCLUSIVE-LOCK WHERE bOfflijn.offnr EQ iNr AND bOfflijn.versie EQ iVersie
            AND bOfflijn.lijnnr EQ iLijnnr.
        /* assign per extent: a scalar assignment would fill all five */
        ASSIGN
            bOfflijn.swSikta            = TRUE
            bOfflijn.SiktaKleurKodes[1] = (IF ttVoorstel.volgorde EQ 1 THEN pcHinge ELSE "")
            bOfflijn.SiktaKleurKodes[2] = (IF ttVoorstel.volgorde EQ 1 THEN pcSkirt ELSE "")
            bOfflijn.SiktaKleurKodes[3] = (IF ttVoorstel.volgorde EQ 1 THEN pcCoat ELSE "")
            bOfflijn.SiktaKleurKodes[4] = ""
            bOfflijn.SiktaKleurKodes[5] = ""
            bOfflijn.klnr               = bOfferte.klnr
            bOfflijn.offerte-datum      = bOfferte.datum.
        RELEASE bOfflijn.

        RETURN iLijnnr.
    END METHOD.

    METHOD PRIVATE INTEGER SaveBonlijn(INPUT plUpdate AS LOGICAL, INPUT piLijnnr AS INTEGER,
        INPUT pdAantal AS DECIMAL, INPUT piGroep AS INTEGER, INPUT piSubgroep AS INTEGER,
        INPUT pcHinge AS CHARACTER, INPUT pcSkirt AS CHARACTER, INPUT pcCoat AS CHARACTER):

        DEFINE VARIABLE oBE      AS BonLijnBE  NO-UNDO.
        DEFINE VARIABLE oBody    AS JsonObject NO-UNDO.
        DEFINE VARIABLE hResult  AS HANDLE     NO-UNDO.
        DEFINE VARIABLE iLijnnr  AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iSub     AS INTEGER    NO-UNDO.
        DEFINE VARIABLE dMeerMin AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dRest    AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dTeLeveren AS DECIMAL  NO-UNDO.
        DEFINE BUFFER bBon     FOR bon.
        DEFINE BUFFER bBonlijn FOR bonlijn.
        DEFINE BUFFER bArtikel FOR artikel.

        oBE = NEW BonLijnBE().
        FIND FIRST bBon EXCLUSIVE-LOCK WHERE bBon.bonnr EQ iNr.

        IF plUpdate THEN
        DO:
            FIND FIRST bBonlijn EXCLUSIVE-LOCK WHERE bBonlijn.bonnr EQ iNr AND bBonlijn.lijnnr EQ piLijnnr.
            dMeerMin = bBonlijn.meer_min.
            /* V12 keeps the delivered quantity when the line quantity changes */
            dTeLeveren = MAXIMUM(0, bBonlijn.te-leveren + pdAantal - bBonlijn.aantal).
            IF bBonlijn.artnr NE ttVoorstel.artnr OR pdAantal LT bBonlijn.gereserv THEN
                NEW BonBE():ReleaseReservationForLijn(BUFFER bBonlijn, BUFFER bBon).
            ELSE IF bBonlijn.aantal NE pdAantal THEN
                FOR EACH bonlijn_productie EXCLUSIVE-LOCK WHERE bonlijn_productie.bonnr EQ iNr
                    AND bonlijn_productie.blijnnr EQ piLijnnr:
                    DELETE bonlijn_productie.
                END.
        END.

        oBody = NEW JsonObject().
        oBody:Add("artnr":u, ttVoorstel.artnr).
        oBody:Add("omschrijving":u, ttVoorstel.omschr).
        oBody:Add("aantal":u, pdAantal).
        oBody:Add("teLeveren":u, (IF plUpdate THEN dTeLeveren ELSE pdAantal)).
        oBody:Add("verkoopprijs":u, ttVoorstel.vprijs).
        oBody:Add("vprijs":u, ttVoorstel.vprijs).
        oBody:Add("aprijs":u, ttVoorstel.aprijs).
        oBody:Add("korting":u, ttVoorstel.korting).
        oBody:Add("btwKode":u, ttVoorstel.btwKode).
        oBody:Add("bedrag":u, FormPricingBE:LineAmount(pdAantal, ttVoorstel.vprijs, dMeerMin, ttVoorstel.korting)).
        oBody:Add("klnr":u, bBon.klnr).
        oBody:Add("groepnr":u, piGroep).
        oBody:Add("subgroepnr":u, piSubgroep).
        IF NOT plUpdate THEN oBody:Add("stempel":u, "O":u).

        IF plUpdate THEN
            hResult = oBE:UpdateBonLijn(iNr, piLijnnr, oBody).
        ELSE
            hResult = oBE:CreateBonLijnInternal(iNr, oBody, piLijnnr).
        hResult:DEFAULT-BUFFER-HANDLE:FIND-FIRST().
        iLijnnr = hResult:DEFAULT-BUFFER-HANDLE::lijnnr.

        FIND FIRST bBon EXCLUSIVE-LOCK WHERE bBon.bonnr EQ iNr.
        FIND FIRST bBonlijn EXCLUSIVE-LOCK WHERE bBonlijn.bonnr EQ iNr AND bBonlijn.lijnnr EQ iLijnnr.
        FIND FIRST bArtikel NO-LOCK WHERE bArtikel.artnr EQ ttVoorstel.artnr.
        ASSIGN
            bBonlijn.swSikta            = TRUE
            bBonlijn.SiktaKleurKodes[1] = (IF ttVoorstel.volgorde EQ 1 THEN pcHinge ELSE "")
            bBonlijn.SiktaKleurKodes[2] = (IF ttVoorstel.volgorde EQ 1 THEN pcSkirt ELSE "")
            bBonlijn.SiktaKleurKodes[3] = (IF ttVoorstel.volgorde EQ 1 THEN pcCoat ELSE "")
            bBonlijn.SiktaKleurKodes[4] = ""
            bBonlijn.SiktaKleurKodes[5] = ""
            bBonlijn.recupel            = ttVoorstel.recupel
            bBonlijn.totaal-recupel     = ROUND(pdAantal * ttVoorstel.recupel, 2)
            bBonlijn.swProductie        = bArtikel.soort AND NOT bArtikel.swExProductie.
        IF NOT plUpdate THEN
            ASSIGN bBonlijn.lev-dat     = bBon.lev-dat
                   bBonlijn.bestel-dat  = bBon.bestel-datum
                   bBonlijn.project-dat = bBon.project-datum.

        IF plUpdate THEN
            NEW BonLijnAutoReserveringBE():ReserveerBijCreate(BUFFER bBonlijn, BUFFER bBon).

        /* V12 copies the direct BOM of a SIKTA spot into production lines */
        dRest = bBonlijn.te-leveren - bBonlijn.gereserv - bBonlijn.besteld.
        IF ttVoorstel.volgorde EQ 1 AND bBonlijn.swProductie AND dRest GT 0
            AND NOT CAN-FIND(FIRST bonlijn_productie WHERE bonlijn_productie.bonnr EQ iNr
                AND bonlijn_productie.blijnnr EQ iLijnnr) THEN
            FOR EACH artlijn NO-LOCK WHERE artlijn.artnr EQ bBonlijn.artnr:
                iSub = iSub + 1.
                CREATE bonlijn_productie.
                ASSIGN bonlijn_productie.bonnr   = iNr
                       bonlijn_productie.blijnnr = iLijnnr
                       bonlijn_productie.lijnnr  = iSub
                       bonlijn_productie.artnr   = artlijn.l-artnr
                       bonlijn_productie.omschr  = artlijn.omschr
                       bonlijn_productie.aantal  = artlijn.aantal * dRest.
            END.

        IF bBon.type EQ "ORDERBEVESTIGING":u THEN
            OrderbevestigingPrintTotals:RefreshStoredOpenBon(BUFFER bBon, BUFFER bBonlijn, FALSE).

        RELEASE bBonlijn.
        RETURN iLijnnr.
    END METHOD.

END CLASS.
