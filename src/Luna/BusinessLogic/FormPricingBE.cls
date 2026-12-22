USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.
USING Luna.BusinessLogic.BtwBerekeningBE.
USING Luna.BusinessLogic.PricingEngineBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.FormPricingBE:

    DEFINE PRIVATE TEMP-TABLE ttGroep NO-UNDO
        FIELD groepnr AS INTEGER
        FIELD verkoop AS DECIMAL
        FIELD aankoop AS DECIMAL
        INDEX ix IS UNIQUE groepnr.

    DEFINE PRIVATE TEMP-TABLE ttGroepPrijs NO-UNDO
        FIELD regel AS INTEGER
        FIELD verkoop AS DECIMAL
        FIELD aankoop AS DECIMAL
        INDEX ix IS UNIQUE regel.

    METHOD PRIVATE DECIMAL Amount(INPUT poRow AS JsonObject, INPUT pcField AS CHARACTER):
        IF NOT poRow:Has(pcField) OR poRow:IsNull(pcField) THEN RETURN 0.
        RETURN poRow:GetDecimal(pcField).
    END METHOD.

    METHOD PRIVATE CHARACTER ValueOf(INPUT poRow AS JsonObject, INPUT pcField AS CHARACTER):
        IF NOT poRow:Has(pcField) OR poRow:IsNull(pcField) THEN RETURN "".
        RETURN poRow:GetCharacter(pcField).
    END METHOD.

    METHOD PRIVATE LOGICAL Flag(INPUT poRow AS JsonObject, INPUT pcField AS CHARACTER):
        IF NOT poRow:Has(pcField) OR poRow:IsNull(pcField) THEN RETURN FALSE.
        RETURN poRow:GetLogical(pcField).
    END METHOD.

    METHOD PUBLIC STATIC DECIMAL LineAmount(INPUT pdAantal AS DECIMAL, INPUT pdPrijs AS DECIMAL,
        INPUT pdMeerMin AS DECIMAL, INPUT pdKorting AS DECIMAL):
        RETURN ROUND((pdAantal * pdPrijs + pdMeerMin) * (1 - pdKorting / 100), 2).
    END METHOD.

    METHOD PUBLIC STATIC DECIMAL ToBaseCurrency(INPUT pdBedrag AS DECIMAL, INPUT pcMunt AS CHARACTER):
        DEFINE BUFFER bMunt FOR munt.
        FIND FIRST bMunt NO-LOCK WHERE bMunt.kode EQ pcMunt NO-ERROR.
        IF NOT AVAILABLE bMunt THEN RETURN 0.
        RETURN ROUND(pdBedrag * bMunt.koers, bMunt.afrond).
    END METHOD.

    METHOD PUBLIC STATIC VOID RefreshOfferte(BUFFER pbOfferte FOR offerte):
        DEFINE BUFFER bLine FOR offlijn.
        DEFINE VARIABLE oRequest AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
        DEFINE VARIABLE oLine AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oPricing AS Luna.BusinessLogic.FormPricingBE NO-UNDO.

        ASSIGN oRequest = NEW JsonObject() oRows = NEW JsonArray() oPricing = NEW Luna.BusinessLogic.FormPricingBE().
        oRequest:Add("klnr":u, pbOfferte.klnr).
        oRequest:Add("btwReg":u, pbOfferte.btw-reg).
        oRequest:Add("kortKont":u, pbOfferte.kort-kont).
        oRequest:Add("typeKorting":u, IF LOOKUP(pbOfferte.type-korting, "K1,K2,K3,K4,K5":u) GT 0
            THEN pbOfferte.type-korting ELSE "K1":u).
        oRequest:Add("korting":u, pbOfferte.korting).
        oRequest:Add("kortBedrag":u, pbOfferte.kort-bedrag).
        FOR EACH bLine OF pbOfferte NO-LOCK WHERE NOT bLine.variante:
            oLine = StoredLine(bLine.artnr, bLine.btw-kode, bLine.aantal, bLine.vprijs, bLine.aprijs,
                bLine.korting, bLine.bedrag, bLine.totaal-recupel, bLine.kolomtitel, bLine.infolijn).
            oRows:Add(oLine).
        END.
        oRequest:Add("regels":u, oRows).
        oResult = oPricing:Calculate(oRequest).
        ASSIGN pbOfferte.n-bedrag = oResult:GetDecimal("netto":u)
               pbOfferte.tot-korting = IF pbOfferte.type-korting EQ "K5":u
                                       THEN 0 - oResult:GetDecimal("kortingBedrag":u) ELSE 0
               pbOfferte.b-bedrag = oResult:GetDecimal("inclBtw":u)
               pbOfferte.tot-btw = oResult:GetDecimal("btw":u)
               pbOfferte.recupel-bedrag = oResult:GetDecimal("recupel":u)
               pbOfferte.kvk-bedrag = oResult:GetDecimal("kvk":u).
        FINALLY:
            IF VALID-OBJECT(oPricing) THEN DELETE OBJECT oPricing.
        END FINALLY.
    END METHOD.

    METHOD PUBLIC STATIC JsonObject StoredLine(INPUT pcArt AS CHARACTER, INPUT pcBtw AS CHARACTER,
        INPUT pdAantal AS DECIMAL, INPUT pdPrijs AS DECIMAL, INPUT pdKost AS DECIMAL,
        INPUT pdKorting AS DECIMAL, INPUT pdBedrag AS DECIMAL, INPUT pdRecupel AS DECIMAL,
        INPUT plKolomtitel AS LOGICAL, INPUT plInfolijn AS LOGICAL):
        DEFINE VARIABLE oLine AS JsonObject NO-UNDO.
        oLine = NEW JsonObject().
        oLine:Add("artnr":u, pcArt).
        oLine:Add("btwKode":u, pcBtw).
        oLine:Add("aantal":u, pdAantal).
        oLine:Add("vprijs":u, pdPrijs).
        oLine:Add("aprijs":u, pdKost).
        oLine:Add("korting":u, pdKorting).
        oLine:Add("bedrag":u, pdBedrag).
        oLine:Add("totaalRecupel":u, pdRecupel).
        oLine:Add("vastBedrag":u, TRUE).
        oLine:Add("kolomtitel":u, plKolomtitel).
        oLine:Add("infolijn":u, plInfolijn).
        RETURN oLine.
    END METHOD.

    METHOD PUBLIC JsonObject Calculate(INPUT poRequest AS JsonObject):
        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE BUFFER bReg FOR btw-regime.
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE VARIABLE oVat AS BtwBerekeningBE NO-UNDO.
        DEFINE VARIABLE oPrice AS PricingEngineBE NO-UNDO.
        DEFINE VARIABLE hInput AS HANDLE NO-UNDO.
        DEFINE VARIABLE hLine AS HANDLE NO-UNDO.
        DEFINE VARIABLE hResult AS HANDLE NO-UNDO.
        DEFINE VARIABLE hTotal AS HANDLE NO-UNDO.
        DEFINE VARIABLE hPrice AS HANDLE NO-UNDO.
        DEFINE VARIABLE hGroup AS HANDLE NO-UNDO.
        DEFINE VARIABLE hQuery AS HANDLE NO-UNDO.
        DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
        DEFINE VARIABLE oLines AS JsonArray NO-UNDO.
        DEFINE VARIABLE oGroups AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE oLine AS JsonObject NO-UNDO.
        DEFINE VARIABLE oGroup AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iRegime AS INTEGER NO-UNDO.
        DEFINE VARIABLE iColor AS INTEGER NO-UNDO.
        DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cVatType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cCode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cArt AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSoort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cDiscountArt AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lBon AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lVat AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lMarkup AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lRecupMargin AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lHasDiscountArt AS LOGICAL NO-UNDO.
        DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dPrijs AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKost AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKostTotaal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dRecup AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dRecupTotaal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dRecupUnit AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKort AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dDocumentKort AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dVasteKort AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dBedrag AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dBasis AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dNetto AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dVerkoop AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dMarge AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKvkPct AS DECIMAL NO-UNDO.
        DEFINE VARIABLE lGroepLid AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lVastBedrag AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSubtotaal AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lKortingLocked AS LOGICAL NO-UNDO.
        DEFINE VARIABLE iKortingsregel AS INTEGER NO-UNDO.
        DEFINE VARIABLE iGroep AS INTEGER NO-UNDO.

        ASSIGN
            lBon = ValueOf(poRequest, "document":u) EQ "bon":u
            cType = ValueOf(poRequest, "typeKorting":u)
            cSoort = ValueOf(poRequest, "soort":u)
            iKlnr = INTEGER(Amount(poRequest, "klnr":u))
            dDocumentKort = Amount(poRequest, "korting":u)
            dVasteKort = Amount(poRequest, "kortBedrag":u)
            oRows = poRequest:GetJsonArray("regels":u)
            oLines = NEW JsonArray()
            oGroups = NEW JsonArray()
            oVat = NEW BtwBerekeningBE()
            oPrice = NEW PricingEngineBE()
            hInput = oVat:GetInvoerLijnenHandle()
            hLine = hInput:DEFAULT-BUFFER-HANDLE.

        IF cType EQ "" THEN cType = "K1":u.
        IF LOOKUP(cType, "K1,K2,K3,K4,K5":u) EQ 0 THEN
            UNDO, THROW NEW AppError("Ongeldig kortingstype.":u, 400).

        FIND FIRST bKlant NO-LOCK WHERE bKlant.klnr EQ iKlnr NO-ERROR.
        IF AVAILABLE bKlant THEN
            ASSIGN iRegime = bKlant.btw-reg dKvkPct = bKlant.kort-kont.
        IF poRequest:Has("btwReg":u) THEN iRegime = INTEGER(Amount(poRequest, "btwReg":u)).
        IF poRequest:Has("kortKont":u) THEN dKvkPct = Amount(poRequest, "kortKont":u).
        FIND FIRST bReg NO-LOCK WHERE bReg.kode EQ iRegime NO-ERROR.
        lVat = IF AVAILABLE bReg THEN bReg.sw1 ELSE TRUE.
        IF poRequest:Has("swRegime":u) THEN lVat = Flag(poRequest, "swRegime":u).

        FIND FIRST bSys NO-LOCK NO-ERROR.
        IF AVAILABLE bSys THEN
            ASSIGN cDiscountArt = bSys.kort-artnr
                   lMarkup = bSys.berekening EQ "Marge op aankoop":u
                   lRecupMargin = bSys.swRecupel.

        IF NOT lBon AND cType EQ "K3":u AND Flag(poRequest, "kortingsregel":u) THEN DO:
            IF cDiscountArt EQ "" OR cDiscountArt EQ ? THEN
                UNDO, THROW NEW AppError("Geen kortingsartikel ingesteld.":u, 400).
            DO i = 1 TO oRows:Length:
                oRow = oRows:GetJsonObject(i).
                IF ValueOf(oRow, "artnr":u) EQ cDiscountArt AND NOT Flag(oRow, "variante":u) THEN LEAVE.
            END.
            IF i GT oRows:Length THEN DO:
                oRow = NEW JsonObject().
                oRow:Add("artnr":u, cDiscountArt).
                oRows:Add(oRow).
            END.
            iKortingsregel = i.
        END.

        EMPTY TEMP-TABLE ttGroep.
        EMPTY TEMP-TABLE ttGroepPrijs.
        IF NOT lBon AND cType EQ "K4":u THEN DO i = 1 TO oRows:Length:
            oRow = oRows:GetJsonObject(i).
            iGroep = INTEGER(Amount(oRow, "groepnr":u)).
            IF iGroep EQ 0 OR Flag(oRow, "subtotaal":u) OR Flag(oRow, "swStdPrijs":u)
                OR Flag(oRow, "variante":u) OR Flag(oRow, "infolijn":u)
                OR Flag(oRow, "kolomtitel":u) OR Flag(oRow, "titel":u) THEN NEXT.
            FIND ttGroep WHERE ttGroep.groepnr EQ iGroep NO-ERROR.
            IF NOT AVAILABLE ttGroep THEN DO:
                CREATE ttGroep.
                ttGroep.groepnr = iGroep.
            END.
            ASSIGN dAantal = Amount(oRow, "aantal":u)
                   dPrijs = Amount(oRow, "vprijs":u)
                   dKost = Amount(oRow, "aprijs":u)
                   cArt = ValueOf(oRow, "artnr":u).
            IF NOT Flag(oRow, "vastBedrag":u) THEN DO:
                IF Flag(oRow, "prijsInclusiefBtw":u) THEN dPrijs = ROUND(dPrijs / 1.21, 2).
                ELSE IF cArt NE "" AND Flag(oRow, "herprijs":u) THEN DO:
                    hResult = oPrice:BerekenPrijs(cArt, iKlnr, dAantal, cType, dDocumentKort,
                        cSoort, Flag(oRow, "groep":u), NOT oRow:Has("uitverkoop":u) OR Flag(oRow, "uitverkoop":u)).
                    hPrice = hResult:DEFAULT-BUFFER-HANDLE.
                    hPrice:FIND-FIRST().
                    ASSIGN dPrijs = hPrice:BUFFER-FIELD("vprijs":u):BUFFER-VALUE
                           dKost = hPrice:BUFFER-FIELD("aprijs":u):BUFFER-VALUE.
                    CREATE ttGroepPrijs.
                    ASSIGN ttGroepPrijs.regel = i
                           ttGroepPrijs.verkoop = dPrijs
                           ttGroepPrijs.aankoop = dKost.
                END.
            END.
            ASSIGN ttGroep.verkoop = ttGroep.verkoop + dAantal * dPrijs
                   ttGroep.aankoop = ttGroep.aankoop + dAantal * dKost.
        END.

        DO i = 1 TO oRows:Length:
            ASSIGN oRow = oRows:GetJsonObject(i)
                   cArt = ValueOf(oRow, "artnr":u)
                   cCode = ValueOf(oRow, "btwKode":u)
                   dAantal = Amount(oRow, "aantal":u)
                   dPrijs = Amount(oRow, "vprijs":u)
                   dKost = Amount(oRow, "aprijs":u)
                   dKort = Amount(oRow, "korting":u)
                   dRecupUnit = Amount(oRow, "recupel":u)
                   lVastBedrag = Flag(oRow, "vastBedrag":u)
                   lKortingLocked = FALSE
                   lSubtotaal = Flag(oRow, "subtotaal":u)
                   lGroepLid = NOT lSubtotaal AND (Flag(oRow, "groepLid":u) OR Amount(oRow, "groepnr":u) NE 0).
            IF NOT lVastBedrag AND Flag(oRow, "prijsInclusiefBtw":u) THEN dPrijs = ROUND(dPrijs / 1.21, 2).

            IF i EQ iKortingsregel THEN
            DO:
                ASSIGN dAantal = -1 dPrijs = dVasteKort dKost = 0 dKort = 0
                    cCode = "3":u dRecupUnit = 0 dRecup = 0 dBedrag = 0 - dVasteKort
                    lHasDiscountArt = TRUE dBasis = dBasis + dBedrag.
                IF dBedrag NE 0 THEN DO:
                    hLine:BUFFER-CREATE().
                    ASSIGN hLine:BUFFER-FIELD("btwKode":u):BUFFER-VALUE = cCode
                           hLine:BUFFER-FIELD("bedrag":u):BUFFER-VALUE = dBedrag.
                END.
            END.
            ELSE IF NOT Flag(oRow, "variante":u) AND (lVastBedrag OR (NOT Flag(oRow, "infolijn":u)
                AND NOT Flag(oRow, "kolomtitel":u) AND NOT Flag(oRow, "titel":u))) THEN
            DO:
                FIND ttGroepPrijs WHERE ttGroepPrijs.regel EQ i NO-ERROR.
                IF AVAILABLE ttGroepPrijs THEN
                    ASSIGN dPrijs = ttGroepPrijs.verkoop
                           dKost = ttGroepPrijs.aankoop.
                ELSE IF NOT lVastBedrag AND NOT lSubtotaal AND cArt NE "" AND Flag(oRow, "herprijs":u)
                    AND NOT Flag(oRow, "prijsInclusiefBtw":u) THEN
                DO:
                    hResult = oPrice:BerekenPrijs(cArt, iKlnr, dAantal, cType, dDocumentKort,
                        cSoort, Flag(oRow, "groep":u), NOT oRow:Has("uitverkoop":u) OR Flag(oRow, "uitverkoop":u)).
                    hPrice = hResult:DEFAULT-BUFFER-HANDLE.
                    hPrice:FIND-FIRST().
                    ASSIGN dPrijs = hPrice:BUFFER-FIELD("vprijs":u):BUFFER-VALUE
                           dKort = hPrice:BUFFER-FIELD("korting":u):BUFFER-VALUE
                           dKost = hPrice:BUFFER-FIELD("aprijs":u):BUFFER-VALUE
                           lKortingLocked = hPrice:BUFFER-FIELD("kortingLocked":u):BUFFER-VALUE.
                END.
                IF cArt NE "" THEN
                DO:
                    IF NOT lVastBedrag THEN
                    DO:
                        FIND FIRST bArtikel NO-LOCK WHERE bArtikel.artnr EQ cArt NO-ERROR.
                        IF AVAILABLE bArtikel THEN
                        DO:
                            IF cCode EQ "" THEN cCode = bArtikel.btw-kode.
                            IF NOT oRow:Has("recupel":u) AND lRecupMargin THEN dRecupUnit = bArtikel.recupel.
                        END.
                    END.
                    IF cArt EQ cDiscountArt THEN lHasDiscountArt = TRUE.
                END.

                IF NOT lBon AND cType EQ "K4":u AND NOT lVastBedrag THEN DO:
                    IF lGroepLid THEN dKort = 0.
                    ELSE IF NOT lKortingLocked AND NOT Flag(oRow, "handmatigeKorting":u) THEN
                        dKort = IF lSubtotaal THEN dDocumentKort ELSE oPrice:BeperkKorting(cArt, dDocumentKort).
                    IF lSubtotaal AND Amount(oRow, "groepnr":u) NE 0 THEN DO:
                        FIND ttGroep WHERE ttGroep.groepnr EQ INTEGER(Amount(oRow, "groepnr":u)) NO-ERROR.
                        IF AVAILABLE ttGroep THEN
                            ASSIGN dPrijs = ttGroep.verkoop dKost = ttGroep.aankoop dRecupUnit = 0.
                    END.
                END.

                dBedrag = IF lVastBedrag THEN Amount(oRow, "bedrag":u)
                          ELSE IF lGroepLid THEN 0
                          ELSE LineAmount(dAantal, dPrijs, Amount(oRow, "meerMin":u), dKort).
                dRecup = IF oRow:Has("totaalRecupel":u) THEN Amount(oRow, "totaalRecupel":u)
                         ELSE ROUND(dAantal * dRecupUnit, 2).
                IF NOT lBon AND cType EQ "K4":u AND lSubtotaal AND NOT lVastBedrag
                    AND Amount(oRow, "groepnr":u) NE 0 THEN dRecup = 0.

                IF NOT lGroepLid OR dRecup NE 0 OR dBedrag NE 0 THEN
                DO:
                    IF dBedrag NE 0 OR dRecup NE 0 THEN
                    DO:
                        hLine:BUFFER-CREATE().
                        ASSIGN hLine:BUFFER-FIELD("btwKode":u):BUFFER-VALUE = cCode
                               hLine:BUFFER-FIELD("bedrag":u):BUFFER-VALUE = dBedrag
                               hLine:BUFFER-FIELD("totaalRecupel":u):BUFFER-VALUE = dRecup.
                    END.
                    ASSIGN dBasis = dBasis + dBedrag
                           dRecupTotaal = dRecupTotaal + dRecup.
                END.
                IF dBedrag NE 0 OR (NOT lBon AND dPrijs EQ 0 AND NOT lGroepLid) THEN
                    dKostTotaal = dKostTotaal + (IF lBon THEN ROUND(dAantal * dKost, 2) ELSE dAantal * dKost).
            END.
            ELSE ASSIGN dBedrag = 0 dRecup = 0.

            oLine = NEW JsonObject().
            oLine:Add("artnr":u, cArt).
            oLine:Add("aantal":u, dAantal).
            oLine:Add("kortingsregel":u, i EQ iKortingsregel).
            oLine:Add("vprijs":u, dPrijs).
            oLine:Add("aprijs":u, dKost).
            oLine:Add("korting":u, dKort).
            oLine:Add("btwKode":u, cCode).
            oLine:Add("recupel":u, dRecupUnit).
            oLine:Add("totaalRecupel":u, dRecup).
            oLine:Add("bedrag":u, dBedrag).
            oLine:Add("bedragRecupel":u, dBedrag + dRecup).
            oLines:Add(oLine).
        END.

        cVatType = IF lBon OR cType EQ "K5":u THEN "K5":u
                   ELSE IF cType EQ "K3":u AND NOT lHasDiscountArt THEN "K3":u ELSE "".
        hResult = oVat:BerekenBtw(hInput, lVat, TRUE, cVatType, dVasteKort, dDocumentKort).
        hTotal = hResult:GET-BUFFER-HANDLE("ttBtwTotaal":u).
        hTotal:FIND-FIRST().
        dNetto = hTotal:BUFFER-FIELD("totaalBasis":u):BUFFER-VALUE - dRecupTotaal.
        dVerkoop = dNetto + (IF lRecupMargin THEN dRecupTotaal ELSE 0).
        IF lMarkup AND dKostTotaal NE 0 THEN dMarge = 100 * dVerkoop / dKostTotaal - 100.
        ELSE IF NOT lMarkup AND dVerkoop NE 0 THEN dMarge = 100 * (dVerkoop - dKostTotaal) / dVerkoop.
        ELSE dMarge = ?.
        iColor = IF dMarge EQ ? THEN 0 ELSE IF dMarge LE 30 THEN 12 ELSE IF dMarge GE 50 THEN 9 ELSE 0.

        hGroup = hResult:GET-BUFFER-HANDLE("ttBtwGroep":u).
        CREATE QUERY hQuery.
        hQuery:SET-BUFFERS(hGroup).
        hQuery:QUERY-PREPARE("FOR EACH ttBtwGroep":u).
        hQuery:QUERY-OPEN().
        hQuery:GET-FIRST().
        DO WHILE NOT hQuery:QUERY-OFF-END:
            oGroup = NEW JsonObject().
            oGroup:Add("btwKode":u, STRING(hGroup:BUFFER-FIELD("btwKode":u):BUFFER-VALUE)).
            oGroup:Add("percentage":u, DECIMAL(hGroup:BUFFER-FIELD("percentage":u):BUFFER-VALUE)).
            oGroup:Add("basis":u, DECIMAL(hGroup:BUFFER-FIELD("basis":u):BUFFER-VALUE)).
            oGroup:Add("btwBedrag":u, DECIMAL(hGroup:BUFFER-FIELD("btwBedrag":u):BUFFER-VALUE)).
            oGroups:Add(oGroup).
            hQuery:GET-NEXT().
        END.

        oResult = NEW JsonObject().
        oResult:Add("regels":u, oLines).
        oResult:Add("btwGroepen":u, oGroups).
        oResult:Add("netto":u, dNetto).
        oResult:Add("nettoVoorKorting":u, dBasis).
        oResult:Add("kortingBedrag":u, dBasis - dNetto).
        oResult:Add("recupel":u, dRecupTotaal).
        oResult:Add("btw":u, DECIMAL(hTotal:BUFFER-FIELD("totBtw":u):BUFFER-VALUE)).
        oResult:Add("inclBtw":u, DECIMAL(hTotal:BUFFER-FIELD("totaalInclBtw":u):BUFFER-VALUE)).
        oResult:Add("kvk":u, ROUND((IF lBon THEN dBasis ELSE dNetto) * dKvkPct / 100, 2)).
        oResult:Add("aankoop":u, dKostTotaal).
        IF lBon AND ValueOf(poRequest, "munt":u) NE "" THEN
            oResult:Add("besteldInBasismunt":u, ToBaseCurrency(dBasis, ValueOf(poRequest, "munt":u))).
        IF dMarge EQ ? THEN oResult:AddNull("marge":u).
        ELSE oResult:Add("marge":u, ROUND(dMarge, 2)).
        oResult:Add("margeKleur":u, iColor).
        RETURN oResult.

        FINALLY:
            IF VALID-HANDLE(hQuery) THEN DELETE OBJECT hQuery.
            IF VALID-OBJECT(oVat) THEN DELETE OBJECT oVat.
            IF VALID-OBJECT(oPrice) THEN DELETE OBJECT oPrice.
        END FINALLY.
    END METHOD.
END CLASS.
