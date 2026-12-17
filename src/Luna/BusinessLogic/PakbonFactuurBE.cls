USING Progress.Lang.AppError.
USING Luna.BusinessLogic.OntvangstPickBE.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.ArtlogDocnr.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.PakbonFactuurBE:
    DEFINE PRIVATE TEMP-TABLE ttBron NO-UNDO
        FIELD paknr LIKE paklijn.paknr
        FIELD plijnnr LIKE paklijn.lijnnr
        FIELD restant LIKE paklijn.te-leveren
        FIELD aantal LIKE paklijn.te-leveren
        INDEX bron IS PRIMARY UNIQUE paknr plijnnr.

    DEFINE PRIVATE TEMP-TABLE ttKop NO-UNDO LIKE factuur.
    DEFINE PRIVATE TEMP-TABLE ttLijn NO-UNDO LIKE faclijn
        FIELD bronGroep LIKE paklijn.groepnr.

    METHOD PUBLIC STATIC LOGICAL IsFinalisatieEnabled():
        RETURN Luna.BusinessLogic.HandelsdocumentFinalisatieGate:Toegestaan(
            "factuur":u, "FACTUUR_DEFINITIEF_WRITES_ENABLED":u, ?).
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cPilot AS CHARACTER NO-UNDO.
        cPilot = OS-GETENV("LUNA_MARCTEST_HANDELSDOCUMENT_PILOT":u).
        IF cPilot NE ? AND cPilot NE "" THEN RETURN FALSE.
        cFlag = OS-GETENV("PAKBON_FACTUUR_WRITES_ENABLED":u).
        RETURN cFlag NE ? AND UPPER(TRIM(cFlag)) EQ "TRUE":u.
    END METHOD.

    METHOD PUBLIC STATIC VOID RequireWritesEnabled():
        IF NOT IsWritesEnabled() THEN
            UNDO, THROW NEW AppError("Facturatie vanuit pakbon is uitgeschakeld.":u, 403).
    END METHOD.


    METHOD PUBLIC STATIC VOID LockStandalone(INPUT piFacnr AS INTEGER):
        DEFINE BUFFER bFactuur FOR factuur.
        DEFINE BUFFER bLijn FOR faclijn.
        FIND bFactuur WHERE bFactuur.facnr EQ piFacnr AND bFactuur.type
            SHARE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bFactuur THEN
            UNDO, THROW NEW AppError("Factuur is in gebruik.":u, 409).
        IF NOT AVAILABLE bFactuur THEN
            UNDO, THROW NEW AppError("Factuur niet gevonden.":u, 404).
        IF CAN-FIND(FIRST bLijn WHERE bLijn.facnr EQ piFacnr AND bLijn.type EQ "P":u AND bLijn.paknr GT 0) THEN
            UNDO, THROW NEW AppError("Gebruik de pakbonfacturatie voor dit document.":u, 409).
    END METHOD.
    METHOD PUBLIC JsonObject GetConfig():
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE BUFFER bSys FOR syspara.
        oResult = NEW JsonObject().
        oResult:Add("writesEnabled":u, Luna.BusinessLogic.HandelsdocumentFinalisatieGate:Toegestaan(
            "pakbon-factuur":u, "PAKBON_FACTUUR_WRITES_ENABLED":u, ?)).
        FIND FIRST bSys NO-LOCK NO-ERROR.
        oResult:Add("proformaEnabled":u, AVAILABLE bSys AND bSys.swProforma EQ TRUE).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE LOGICAL IsSelecteerbaar(BUFFER bPak FOR pakbon, BUFFER bSys FOR syspara):
        RETURN bPak.validatie EQ TRUE AND LOOKUP(bPak.stempel, "V,B":u) GT 0
            AND NOT (bPak.swProforma AND bPak.facnr GT 0)
            AND (bSys.swAfhaallijst EQ FALSE OR LOOKUP(bSys.klant, "Lichthuis,Reigel":u) GT 0
                OR bPak.afgehaald EQ TRUE).
    END METHOD.

    METHOD PRIVATE LOGICAL IsSelecteerbareLijn(BUFFER bLijn FOR paklijn):
        DEFINE BUFFER bGroep FOR paklijn.
        IF bLijn.kolomtitel OR bLijn.infolijn THEN
            RETURN CAN-FIND(FIRST bGroep WHERE bGroep.paknr EQ bLijn.paknr
                AND bGroep.groepnr EQ bLijn.groepnr AND bGroep.stempel NE "D":u
                AND bGroep.te-leveren NE ? AND bGroep.te-leveren GT 0
                AND NOT bGroep.kolomtitel AND NOT bGroep.infolijn).
        RETURN bLijn.stempel NE "D":u AND bLijn.te-leveren NE ? AND bLijn.te-leveren GT 0.
    END METHOD.

    METHOD PUBLIC JsonObject GetBronnen(INPUT piKlnr AS INTEGER):
        DEFINE BUFFER bPak FOR pakbon.
        DEFINE BUFFER bLijn FOR paklijn.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oPak AS JsonObject NO-UNDO.
        DEFINE VARIABLE oLijn AS JsonObject NO-UNDO.
        DEFINE VARIABLE aPaks AS JsonArray NO-UNDO.
        DEFINE VARIABLE aLijnen AS JsonArray NO-UNDO.

        IF piKlnr EQ ? OR piKlnr LE 0 THEN
            UNDO, THROW NEW AppError("Kies eerst een klant.":u, 400).
        FIND FIRST bSys NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bSys THEN
            UNDO, THROW NEW AppError("Systeemparameters ontbreken.":u, 409).

        aPaks = NEW JsonArray().
        FOR EACH bPak NO-LOCK WHERE bPak.klnr EQ piKlnr AND bPak.validatie EQ TRUE
            AND (bPak.stempel EQ "V":u OR bPak.stempel EQ "B":u) BY bPak.paknr DESCENDING:
            IF NOT IsSelecteerbaar(BUFFER bPak, BUFFER bSys) THEN NEXT.
            aLijnen = NEW JsonArray().
            FOR EACH bLijn NO-LOCK WHERE bLijn.paknr EQ bPak.paknr BY bLijn.lijnnr:
                IF NOT IsSelecteerbareLijn(BUFFER bLijn) THEN NEXT.
                oLijn = NEW JsonObject().
                oLijn:Add("lijnnr":u, bLijn.lijnnr).
                oLijn:Add("artnr":u, bLijn.artnr).
                oLijn:Add("omschrijving":u, bLijn.omschr).
                oLijn:Add("bonnr":u, bLijn.bonnr).
                oLijn:Add("blijnnr":u, bLijn.blijnnr).
                oLijn:Add("groepnr":u, bLijn.groepnr).
                oLijn:Add("restant":u, bLijn.te-leveren).
                oLijn:Add("maximum":u, IF bLijn.kolomtitel OR bLijn.infolijn THEN 1 ELSE bLijn.te-leveren).
                oLijn:Add("structuur":u, bLijn.kolomtitel OR bLijn.infolijn OR bLijn.subtotaal).
                oLijn:Add("prijs":u, bLijn.vprijs).
                oLijn:Add("korting":u, bLijn.korting).
                aLijnen:Add(oLijn).
            END.
            IF aLijnen:Length EQ 0 THEN NEXT.
            oPak = NEW JsonObject().
            oPak:Add("paknr":u, bPak.paknr).
            oPak:Add("datum":u, bPak.datum).
            oPak:Add("stempel":u, bPak.stempel).
            oPak:Add("munt":u, bPak.munt).
            oPak:Add("btwRegime":u, bPak.btw-reg).
            oPak:Add("vperiode":u, bPak.vperiode).
            oPak:Add("vrtgw":u, bPak.vrtgw).
            oPak:Add("project":u, bPak.project).
            oPak:Add("referte":u, bPak.u-ref).
            oPak:Add("opmerking":u, bPak.opm).
            oPak:Add("leverNaam":u, bPak.lnaam).
            oPak:Add("leverAdres":u, bPak.ladres).
            oPak:Add("leverPostnr":u, bPak.lpostnr).
            oPak:Add("leverStad":u, bPak.lstad).
            oPak:Add("regels":u, aLijnen).
            aPaks:Add(oPak).
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, aPaks).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID LeesSelectie(INPUT poBody AS JsonObject):
        DEFINE VARIABLE aRegels AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRegel AS JsonObject NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iPak AS INTEGER NO-UNDO.
        DEFINE VARIABLE iLijn AS INTEGER NO-UNDO.
        DEFINE VARIABLE dRest AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.

        EMPTY TEMP-TABLE ttBron.
        aRegels = poBody:GetJsonArray("regels":u).
        IF aRegels:Length LT 1 OR aRegels:Length GT 500 THEN
            UNDO, THROW NEW AppError("Kies 1 tot 500 pakbonregels.":u, 400).
        DO i = 1 TO aRegels:Length:
            oRegel = aRegels:GetJsonObject(i).
            iPak = oRegel:GetInteger("paknr":u).
            iLijn = oRegel:GetInteger("lijnnr":u).
            dRest = oRegel:GetDecimal("restant":u).
            dAantal = oRegel:GetDecimal("aantal":u).
            IF iPak EQ ? OR iPak LE 0 OR iLijn EQ ? OR iLijn LE 0 OR dRest EQ ?
                OR dRest LT 0 OR dAantal EQ ? OR dAantal LE 0 OR dAantal NE ROUND(dAantal, 3) THEN
                UNDO, THROW NEW AppError("Ongeldige pakbonregel of hoeveelheid.":u, 400).
            FIND ttBron WHERE ttBron.paknr EQ iPak AND ttBron.plijnnr EQ iLijn NO-ERROR.
            IF NOT AVAILABLE ttBron THEN CREATE ttBron.
            ASSIGN ttBron.paknr = iPak ttBron.plijnnr = iLijn ttBron.restant = dRest ttBron.aantal = dAantal.
        END.

        CATCH oJsonError AS Progress.Json.JsonError:
            UNDO, THROW NEW AppError("Ongeldige pakbonselectie.":u, 400).
        END CATCH.
    END METHOD.


    METHOD PRIVATE DATE Vervaldatum(INPUT pdDatum AS DATE, INPUT pdTermijn AS DECIMAL):
        DEFINE VARIABLE iDag AS INTEGER NO-UNDO.
        DEFINE VARIABLE dMaand AS DATE NO-UNDO.
        iDag = INTEGER((pdTermijn * 100) MODULO 100).
        IF iDag GT 31 AND iDag NE 99 THEN RETURN pdDatum.
        IF iDag EQ 0 THEN RETURN pdDatum + INTEGER(TRUNCATE(pdTermijn, 0)).
        dMaand = DATE(MONTH(pdDatum), 1, YEAR(pdDatum)).
        RETURN MINIMUM(dMaand + iDag - 1, ADD-INTERVAL(dMaand, 1, "months":u) - 1)
            + INTEGER(TRUNCATE(pdTermijn, 0)).
    END METHOD.

    METHOD PRIVATE VOID Bereken():
        DEFINE BUFFER bRegime FOR btw-regime.
        DEFINE BUFFER bBtw FOR btw-kode.
        DEFINE BUFFER bTermijn FOR btermijn.
        DEFINE VARIABLE iTaal AS INTEGER NO-UNDO.
        DEFINE VARIABLE iSlot AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE dNetto AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dRecup AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKorting AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dBasis AS DECIMAL EXTENT 2 NO-UNDO.
        DEFINE VARIABLE dSlotRecup AS DECIMAL EXTENT 2 NO-UNDO.

        FIND bRegime WHERE bRegime.kode EQ ttKop.btw-reg NO-LOCK NO-ERROR.
        FIND bTermijn WHERE bTermijn.kode EQ ttKop.vperiode NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bRegime OR NOT AVAILABLE bTermijn OR bTermijn.termijn EQ ? THEN
            UNDO, THROW NEW AppError("Het BTW-regime of de betaaltermijn ontbreekt.":u, 400).
        iTaal = MAXIMUM(1, LOOKUP(ttKop.taal, "N,F,E,D":u)).
        ASSIGN ttKop.btwkode = "" ttKop.btwtekst = "" ttKop.btwbasis = 0 ttKop.btwbedrag = 0.
        FOR EACH ttLijn BY ttLijn.lijnnr:
            ASSIGN dNetto = dNetto + ttLijn.bedrag
                dRecup = dRecup + ttLijn.totaal-recupel.
            IF bRegime.sw1 NE TRUE OR ttLijn.bedrag + ttLijn.totaal-recupel EQ 0 THEN NEXT.
            IF ttLijn.btw-kode EQ ? OR TRIM(ttLijn.btw-kode) EQ "" THEN
                UNDO, THROW NEW AppError("Een factureerbare regel heeft geen BTW-code.":u, 400).
            FIND bBtw WHERE bBtw.kode EQ ttLijn.btw-kode NO-LOCK NO-ERROR.
            IF NOT AVAILABLE bBtw OR bBtw.btw EQ ? THEN
                UNDO, THROW NEW AppError("Onbekende BTW-code.":u, 400).
            iSlot = 0.
            DO i = 1 TO 2:
                IF ttKop.btwkode[i] EQ "" OR ttKop.btwkode[i] EQ ttLijn.btw-kode THEN DO:
                    iSlot = i.
                    LEAVE.
                END.
            END.
            IF iSlot EQ 0 THEN
                UNDO, THROW NEW AppError("Een factuur mag hoogstens twee BTW-codes bevatten.":u, 400).
            ASSIGN ttKop.btwkode[iSlot] = ttLijn.btw-kode
                ttKop.btwtekst[iSlot] = bBtw.vomschr[iTaal]
                ttKop.btwbedrag[iSlot] = bBtw.btw
                dBasis[iSlot] = dBasis[iSlot] + ttLijn.bedrag
                dSlotRecup[iSlot] = dSlotRecup[iSlot] + ttLijn.totaal-recupel.
        END.
        ASSIGN dKorting = dNetto * ttKop.korting / 100
            ttKop.vervaldat = Vervaldatum(ttKop.datum, bTermijn.termijn)
            ttKop.kvk-bedrag = ROUND(dNetto * ttKop.kort-kont / 100, 2)
            ttKop.n-bedrag = ROUND(dNetto - dKorting + dRecup, 2) - dRecup
            ttKop.recupel-bedrag = dRecup ttKop.kort-bedrag = 0 - dKorting
            ttKop.tot-btw = 0.
        DO i = 1 TO 2:
            ASSIGN ttKop.btwbasis[i] = dBasis[i] * (1 - ttKop.korting / 100) + dSlotRecup[i]
                ttKop.btwbedrag[i] = ROUND(ttKop.btwbasis[i] * ttKop.btwbedrag[i] / 100, 2)
                ttKop.tot-btw = ttKop.tot-btw + ttKop.btwbedrag[i].
        END.
        ASSIGN ttKop.b-bedrag = ROUND(dNetto - dKorting + dRecup, 2) + ttKop.tot-btw
            ttKop.totaal = ttKop.b-bedrag - ttKop.voorschot.
    END METHOD.

    METHOD PRIVATE INTEGER VolgendFactuurnummer():
        DEFINE BUFFER bFactuur FOR factuur.
        FIND LAST bFactuur USE-INDEX factuur-x1 NO-LOCK NO-ERROR.
        RETURN IF AVAILABLE bFactuur THEN bFactuur.facnr + 1 ELSE 1.
    END METHOD.

    METHOD PRIVATE VOID BouwRegels(INPUT piKlnr AS INTEGER, INPUT pcKlantMunt AS CHARACTER, BUFFER bSys FOR syspara,
        INPUT plPilot AS LOGICAL):
        DEFINE BUFFER bPak FOR pakbon.
        DEFINE BUFFER bLijn FOR paklijn.
        DEFINE BUFFER bBonLijn FOR bonlijn.
        DEFINE BUFFER bActie FOR actie.
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE BUFFER bGroepLijn FOR ttLijn.
        DEFINE BUFFER bSub FOR ttLijn.
        DEFINE VARIABLE dSubPrijs AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dSubInkoop AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iGroep AS INTEGER NO-UNDO.
        DEFINE VARIABLE iRegel AS INTEGER NO-UNDO.
        DEFINE VARIABLE lArtikel AS LOGICAL NO-UNDO.
        DEFINE VARIABLE cMunt AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cPakMunt AS CHARACTER NO-UNDO.

        FOR EACH ttBron BREAK BY ttBron.paknr BY ttBron.plijnnr:
            IF FIRST-OF(ttBron.paknr) THEN DO:
                FIND bPak WHERE bPak.paknr EQ ttBron.paknr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bPak THEN
                    UNDO, THROW NEW AppError("Pakbon is in gebruik.":u, 409).
                IF NOT AVAILABLE bPak OR bPak.klnr NE piKlnr OR NOT IsSelecteerbaar(BUFFER bPak, BUFFER bSys) THEN
                    UNDO, THROW NEW AppError("Pakbon kan niet meer worden geselecteerd voor deze klant.":u, 409).
                cPakMunt = IF bPak.munt EQ "" THEN pcKlantMunt ELSE bPak.munt.
                IF cPakMunt EQ ? OR TRIM(cPakMunt) EQ "" THEN
                    UNDO, THROW NEW AppError("De munt van de pakbon ontbreekt.":u, 400).
                IF cMunt EQ "" THEN cMunt = cPakMunt.
                ELSE IF cMunt NE cPakMunt THEN
                    UNDO, THROW NEW AppError("Selecteer alleen pakbonnen met dezelfde munt.":u, 400).
            END.
            FIND bLijn WHERE bLijn.paknr EQ ttBron.paknr AND bLijn.lijnnr EQ ttBron.plijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bLijn THEN
                UNDO, THROW NEW AppError("Pakbonregel is in gebruik.":u, 409).
            IF NOT AVAILABLE bLijn OR NOT IsSelecteerbareLijn(BUFFER bLijn)
                OR bLijn.te-leveren NE ttBron.restant
                OR ttBron.aantal GT (IF bLijn.kolomtitel OR bLijn.infolijn THEN 1 ELSE bLijn.te-leveren) THEN
                UNDO, THROW NEW AppError("Het factureerbare restant is gewijzigd. Vernieuw de selectie.":u, 409).
            IF plPilot AND (bPak.u-ref EQ "ZTEST zonder orderbron":u AND bPak.facnr EQ 0
                AND bPak.munt EQ "EUR":u AND bPak.plaatsing-wijze NE "Te plaatsen":u AND bPak.projectnr EQ 0
                AND bLijn.bonnr EQ 0 AND bLijn.blijnnr EQ 0 AND bLijn.artnr EQ "123.206227":u
                AND bLijn.aantal EQ 1 AND NOT bLijn.kolomtitel AND NOT bLijn.infolijn AND NOT bLijn.subtotaal
                AND NOT bLijn.swLed AND NOT bLijn.swSikta AND bLijn.groepnr EQ 0
                AND NOT CAN-FIND(FIRST paklijn WHERE paklijn.paknr EQ bPak.paknr AND paklijn.lijnnr NE bLijn.lijnnr)
                AND NOT CAN-FIND(FIRST voorschot WHERE voorschot.paknr EQ bPak.paknr
                    AND voorschot.klnr EQ piKlnr)) NE TRUE THEN
                UNDO, THROW NEW AppError("Pakbon voldoet niet aan de pilotvoorwaarden.":u, 409).
            IF bLijn.bonnr GT 0 AND bLijn.blijnnr GT 0 THEN DO:
                FIND bBonLijn WHERE bBonLijn.bonnr EQ bLijn.bonnr AND bBonLijn.lijnnr EQ bLijn.blijnnr
                    SHARE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bBonLijn THEN
                    UNDO, THROW NEW AppError("De orderregel is in gebruik.":u, 409).
                IF NOT AVAILABLE bBonLijn OR bBonLijn.artnr NE bLijn.artnr THEN
                    UNDO, THROW NEW AppError("De bronorderregel ontbreekt of is gewijzigd.":u, 409).
                RELEASE bBonLijn.
            END.
            ELSE IF NOT bLijn.kolomtitel AND NOT bLijn.infolijn
                AND (bLijn.bonnr NE 0 OR bLijn.blijnnr NE 0) THEN
                UNDO, THROW NEW AppError("Pakbonregel zonder orderbron.":u, 409).

            iRegel = iRegel + 1000.
            CREATE ttLijn.
            BUFFER-COPY bLijn EXCEPT lijnnr TO ttLijn.
            ASSIGN ttLijn.facnr = 0 ttLijn.lijnnr = iRegel ttLijn.plijnnr = bLijn.lijnnr
                ttLijn.klnr = piKlnr ttLijn.type = "P":u ttLijn.fac-datum = TODAY
                ttLijn.paknummers = STRING(bLijn.paknr) ttLijn.stempel = "":u
                ttLijn.aantal = ttBron.aantal ttLijn.bedrag = 0 ttLijn.totaal-recupel = 0
                ttLijn.bedrag-recupel = 0.
            IF bLijn.groepnr GT 0 THEN DO:
                FIND FIRST bGroepLijn WHERE bGroepLijn.facnr EQ 0 AND bGroepLijn.bonnr EQ bLijn.bonnr
                    AND bGroepLijn.paknr EQ bLijn.paknr AND bGroepLijn.lijnnr LT iRegel
                    AND bGroepLijn.bronGroep EQ bLijn.groepnr NO-ERROR.
                IF AVAILABLE bGroepLijn THEN ttLijn.groepnr = bGroepLijn.groepnr.
                ELSE ASSIGN iGroep = iGroep + 1 ttLijn.groepnr = iGroep.
            END.
            ttLijn.bronGroep = bLijn.groepnr.
            IF bLijn.kolomtitel OR (bLijn.infolijn AND NOT bLijn.montage) THEN NEXT.
            lArtikel = lArtikel OR NOT bLijn.subtotaal.
            FIND FIRST bActie WHERE bActie.artnr EQ bLijn.artnr AND bActie.vdatum LE TODAY
                AND bActie.tdatum GE TODAY NO-LOCK NO-ERROR.
            IF AVAILABLE bActie AND bActie.vprijs NE 0 THEN
                ASSIGN ttLijn.vprijs = bActie.vprijs ttLijn.korting = 0.
            IF bSys.swRecupel AND NOT bLijn.subtotaal THEN DO:
                FIND bArtikel WHERE bArtikel.artnr EQ bLijn.artnr NO-LOCK NO-ERROR.
                IF AVAILABLE bArtikel AND NOT bArtikel.afzonderlijk THEN ttLijn.recupel = bArtikel.recupel.
            END.
            ELSE ttLijn.recupel = 0.
            IF ttLijn.vprijs EQ ? OR ttLijn.korting EQ ? OR ttLijn.recupel EQ ? OR ttLijn.meer_min EQ ? THEN
                UNDO, THROW NEW AppError("Pakbonregel bevat geen geldige prijsgegevens.":u, 400).
            ASSIGN ttLijn.totaal-recupel = ROUND(ttLijn.aantal * ttLijn.recupel, 2)
                ttLijn.bedrag = ROUND((ttLijn.aantal * ttLijn.vprijs + ttLijn.meer_min)
                    * (1 - ttLijn.korting / 100), 2)
                ttLijn.bedrag-recupel = ttLijn.bedrag + ttLijn.totaal-recupel.
            IF ttLijn.subtotaal THEN ttLijn.brutoprijs = ttLijn.vprijs.
        END.
        IF NOT lArtikel THEN
            UNDO, THROW NEW AppError("Selecteer minstens één factureerbare artikelregel.":u, 400).
        FOR EACH bSub WHERE bSub.groepnr GT 0 AND bSub.subtotaal:
            ASSIGN dSubPrijs = 0 dSubInkoop = 0.
            FOR EACH ttLijn WHERE ttLijn.groepnr EQ bSub.groepnr AND NOT ttLijn.subtotaal:
                IF NOT ttLijn.swStdPrijs AND NOT ttLijn.kolomtitel AND NOT (ttLijn.infolijn AND NOT ttLijn.montage) THEN
                    ASSIGN dSubPrijs = dSubPrijs + ttLijn.aantal * ttLijn.vprijs * (1 - ttLijn.korting / 100)
                        dSubInkoop = dSubInkoop + ttLijn.aantal * ttLijn.aprijs.
                ASSIGN ttLijn.bedrag = 0 ttLijn.bedrag-recupel = 0.
            END.
            ASSIGN bSub.vprijs = dSubPrijs / bSub.aantal bSub.brutoprijs = bSub.vprijs
                bSub.aprijs = dSubInkoop / bSub.aantal
                bSub.bedrag = ROUND((dSubPrijs + bSub.meer_min) * (1 - bSub.korting / 100), 2)
                bSub.bedrag-recupel = bSub.bedrag.
        END.
    END METHOD.

    METHOD PRIVATE VOID BoekBronnen(INPUT piKlnr AS INTEGER, INPUT piDoc AS INTEGER,
        INPUT plProforma AS LOGICAL, BUFFER bSys FOR syspara):
        DEFINE BUFFER bPak FOR pakbon.
        DEFINE BUFFER bLijn FOR paklijn.
        DEFINE BUFFER bRest FOR paklijn.
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bAfhaal FOR afhaallijst.

        FOR EACH ttBron BY ttBron.paknr BY ttBron.plijnnr:
            FIND bLijn WHERE bLijn.paknr EQ ttBron.paknr AND bLijn.lijnnr EQ ttBron.plijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bLijn THEN
                UNDO, THROW NEW AppError("Pakbonregel niet meer beschikbaar.":u, 409).
            IF bLijn.kolomtitel OR bLijn.infolijn THEN
                ASSIGN bLijn.te-leveren = 0 bLijn.stempel = "D":u.
            ELSE
                ASSIGN bLijn.te-leveren = bLijn.te-leveren - ttBron.aantal
                    bLijn.stempel = IF bLijn.te-leveren EQ 0 THEN "D":u ELSE "B":u.
        END.
        FOR EACH ttLijn WHERE ttLijn.bonnr GT 0 BREAK BY ttLijn.bonnr:
            IF NOT FIRST-OF(ttLijn.bonnr) THEN NEXT.
            FIND bBon WHERE bBon.bonnr EQ ttLijn.bonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bBon OR bBon.klnr NE piKlnr THEN
                UNDO, THROW NEW AppError("Bronorder ontbreekt, is gewijzigd of is in gebruik.":u, 409).
            ASSIGN bBon.facnr = piDoc bBon.swProforma = plProforma.
        END.
        FOR EACH ttBron BREAK BY ttBron.paknr:
            IF NOT FIRST-OF(ttBron.paknr) THEN NEXT.
            FIND bPak WHERE bPak.paknr EQ ttBron.paknr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bPak THEN
                UNDO, THROW NEW AppError("Pakbon is niet meer beschikbaar.":u, 409).
            ASSIGN bPak.facnr = piDoc bPak.swProforma = plProforma
                bPak.stempel = IF CAN-FIND(FIRST bRest WHERE bRest.paknr EQ bPak.paknr
                    AND bRest.te-leveren NE 0 AND NOT bRest.kolomtitel AND NOT bRest.infolijn)
                    THEN "B":u ELSE "D":u.
            IF bSys.swAfhaallijst THEN DO:
            FIND FIRST bAfhaal WHERE bAfhaal.paknr EQ bPak.paknr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bAfhaal THEN
                    UNDO, THROW NEW AppError("De afhaallijst is in gebruik.":u, 409).
                IF AVAILABLE bAfhaal THEN bAfhaal.afgehandeld-datum = TODAY.
            END.
        END.
    END METHOD.


    METHOD PRIVATE VOID SchrijfFactuur(BUFFER bFac FOR factuur):
        DEFINE BUFFER bLijn FOR faclijn.
        DEFINE BUFFER bLed FOR fac_led.
        DEFINE BUFFER bBonLed FOR bon_led.
        DEFINE BUFFER bEerder FOR ttLijn.
        CREATE bFac.
        BUFFER-COPY ttKop TO bFac.
        VALIDATE bFac.
        FOR EACH ttLijn BY ttLijn.lijnnr:
            CREATE bLijn.
            BUFFER-COPY ttLijn TO bLijn ASSIGN bLijn.facnr = bFac.facnr.
            IF NOT ttLijn.swLed OR CAN-FIND(FIRST bEerder WHERE bEerder.groepnr EQ ttLijn.groepnr
                AND bEerder.bonnr EQ ttLijn.bonnr AND bEerder.swLed AND bEerder.lijnnr LT ttLijn.lijnnr) THEN NEXT.
            FOR EACH bBonLed NO-LOCK WHERE bBonLed.bonnr EQ ttLijn.bonnr
                AND bBonLed.groepnr EQ ttLijn.bronGroep:
                CREATE bLed.
                BUFFER-COPY bBonLed EXCEPT groepnr doc-lijnnr TO bLed
                    ASSIGN bLed.facnr = bFac.facnr bLed.groepnr = ttLijn.groepnr bLed.lijnnr = ttLijn.lijnnr
                    bLed.doc-lijnnr = ttLijn.lijnnr.
            END.
        END.
    END METHOD.

    METHOD PRIVATE DECIMAL KoppelPakbonVoorschotten(INPUT piKlnr AS INTEGER, INPUT piDoc AS INTEGER,
        INPUT plProforma AS LOGICAL, INPUT pcMunt AS CHARACTER, INPUT pdBruto AS DECIMAL):
        DEFINE BUFFER bPak FOR pakbon.
        DEFINE BUFFER bVs FOR voorschot.
        DEFINE VARIABLE dTotaal AS DECIMAL NO-UNDO.

        FOR EACH ttBron BREAK BY ttBron.paknr:
            IF NOT FIRST-OF(ttBron.paknr) THEN NEXT.
            FIND bPak WHERE bPak.paknr EQ ttBron.paknr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bPak THEN
                UNDO, THROW NEW AppError("Pakbon gewijzigd of in gebruik.":u, 409).
            FOR EACH bVs NO-LOCK WHERE bVs.klnr EQ piKlnr AND bVs.paknr EQ ttBron.paknr
                AND bVs.facnr EQ 0 BY bVs.lijnnr:
                FIND CURRENT bVs EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF NOT AVAILABLE bVs OR bVs.klnr NE piKlnr OR bVs.paknr NE ttBron.paknr
                    OR bVs.facnr NE 0 THEN
                    UNDO, THROW NEW AppError("Voorschot gewijzigd of in gebruik.":u, 409).
                IF bPak.stempel NE "D":u THEN
                    UNDO, THROW NEW AppError("Een deelverwerking met pakbonvoorschot vereist toewijzing in V12.":u, 409).
                IF bVs.swFactuur OR bVs.swLichtstudie OR bVs.munt NE pcMunt OR bVs.bedrag EQ ? OR bVs.bedrag LE 0 THEN
                    UNDO, THROW NEW AppError("Dit voorschot vereist verrekening in V12.":u, 409).
                ASSIGN bVs.facnr = piDoc bVs.swProforma = plProforma dTotaal = dTotaal + bVs.bedrag.
            END.
        END.
        IF dTotaal GT pdBruto THEN
            UNDO, THROW NEW AppError("Het pakbonvoorschot overschrijdt het bruto bedrag.":u, 409).
        RETURN dTotaal.
    END METHOD.

    METHOD PRIVATE VOID BetaalStatus(BUFFER bFac FOR factuur, BUFFER bBetaal FOR betaal):
        DEFINE BUFFER bBet FOR betlijn.
        DEFINE VARIABLE dBetaald AS DECIMAL NO-UNDO.
        DEFINE VARIABLE lVoorschot AS LOGICAL NO-UNDO.
        FOR EACH bBet NO-LOCK WHERE bBet.facnr EQ bFac.facnr:
            ASSIGN dBetaald = dBetaald + bBet.bet-bedrag
                lVoorschot = lVoorschot OR bBet.bwijze EQ "VS":u.
        END.
        ASSIGN bBetaal.saldo = bBetaal.bedrag - dBetaald
            bBetaal.swBetaald = bBetaal.saldo LE 0
            bFac.swBetaald = bBetaal.swBetaald
            bFac.stempel = IF bFac.swBetaald OR lVoorschot THEN "B":u ELSE "V":u
            bFac.bdatum = IF bFac.stempel EQ "B":u THEN TODAY ELSE ?.
    END METHOD.

    METHOD PRIVATE VOID Verwerk(BUFFER bFac FOR factuur):
        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bBetaal FOR betaal.
        DEFINE BUFFER bBet FOR betlijn.
        DEFINE BUFFER bVs FOR voorschot.
        IF bFac.stempel NE "O":u THEN
            UNDO, THROW NEW AppError("Alleen een open factuur kan worden verwerkt.":u, 409).
        FIND bKlant WHERE bKlant.klnr EQ bFac.klnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF NOT AVAILABLE bKlant THEN
            UNDO, THROW NEW AppError("Klant ontbreekt of is in gebruik.":u, 409).
        IF CAN-FIND(FIRST bBetaal WHERE bBetaal.facnr EQ bFac.facnr)
            OR CAN-FIND(FIRST bBet WHERE bBet.facnr EQ bFac.facnr) THEN
            UNDO, THROW NEW AppError("Betaalgegevens bestaan al.":u, 409).
        bFac.voorschot = 0.
        FOR EACH bVs NO-LOCK WHERE bVs.klnr EQ bFac.klnr AND bVs.facnr EQ bFac.facnr AND NOT bVs.swProforma:
            IF bVs.swFactuur OR bVs.swLichtstudie THEN
                UNDO, THROW NEW AppError("Deze fiscale voorschot- of lichtstudieverrekening vereist controle in V12.":u, 409).
            bFac.voorschot = bFac.voorschot + bVs.bedrag.
        END.
        CREATE bBetaal.
        ASSIGN bBetaal.facnr = bFac.facnr bBetaal.datum = bFac.datum bBetaal.type = bFac.type
            bBetaal.klnr = bFac.klnr bBetaal.vervaldat = bFac.vervaldat bBetaal.munt = bFac.munt
            bBetaal.bedrag = bFac.b-bedrag bBetaal.aanm = FALSE
            bFac.totaal = bFac.b-bedrag - bFac.voorschot bKlant.to-boekhouding = TRUE.
        IF bFac.voorschot NE 0 THEN DO:
            CREATE bBet.
            ASSIGN bBet.facnr = bFac.facnr bBet.lijnnr = 1 bBet.bdatum = TODAY
                bBet.bet-bedrag = bFac.voorschot bBet.bwijze = "VS":u.
        END.
        BetaalStatus(BUFFER bFac, BUFFER bBetaal).
        IF bFac.swBetaald THEN Commissie(BUFFER bFac, TRUE).
    END METHOD.

    METHOD PRIVATE VOID Commissie(BUFFER bFac FOR factuur, INPUT plToevoegen AS LOGICAL):
        DEFINE BUFFER bLijn FOR faclijn.
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bBonLijn FOR bonlijn.
        FOR EACH bLijn NO-LOCK WHERE bLijn.facnr EQ bFac.facnr AND bLijn.bonnr GT 0 AND bLijn.blijnnr GT 0
            AND NOT bLijn.kolomtitel AND NOT bLijn.infolijn BY bLijn.bonnr BY bLijn.blijnnr:
            FIND bBon WHERE bBon.bonnr EQ bLijn.bonnr NO-LOCK NO-ERROR.
            IF NOT AVAILABLE bBon OR bBon.commissie EQ 0 THEN NEXT.
            FIND bBonLijn WHERE bBonLijn.bonnr EQ bLijn.bonnr AND bBonLijn.lijnnr EQ bLijn.blijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bBonLijn THEN
                UNDO, THROW NEW AppError("Commissieorderregel ontbreekt of is in gebruik.":u, 409).
            IF plToevoegen THEN
                bBonLijn.aantal-commissie = MINIMUM(bBonLijn.aantal, bBonLijn.aantal-commissie + bLijn.aantal).
            ELSE DO:
                IF bBonLijn.aantal-commissie NE bLijn.aantal
                    OR CAN-FIND(FIRST faclijn WHERE faclijn.bonnr EQ bLijn.bonnr AND faclijn.blijnnr EQ bLijn.blijnnr
                        AND faclijn.facnr NE bFac.facnr) THEN
                    UNDO, THROW NEW AppError("Het aandeel in de commissie kan niet veilig worden teruggezet.":u, 409).
                bBonLijn.aantal-commissie = 0.
            END.
        END.
    END METHOD.

    METHOD PRIVATE JsonObject Resultaat(INPUT piNummer AS INTEGER, INPUT pcStempel AS CHARACTER,
        INPUT plProforma AS LOGICAL):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        oResult = NEW JsonObject().
        oResult:Add("facnr":u, piNummer).
        oResult:Add("stempel":u, pcStempel).
        oResult:Add("proforma":u, plProforma).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject Maak(INPUT poBody AS JsonObject, INPUT plProforma AS LOGICAL):
        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bPak FOR pakbon.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE BUFFER bFac FOR factuur.
        DEFINE BUFFER bProf FOR proforma.
        DEFINE BUFFER bProfLijn FOR proflijn.
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE BUFFER bPlaats FOR plaatsing.
        DEFINE BUFFER bPost FOR post.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iDoc AS INTEGER NO-UNDO.
        DEFINE VARIABLE iPilotFac AS INTEGER NO-UNDO.
        DEFINE VARIABLE cRef AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cStatus AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lVerwerk AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lVerbergReferte AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lPilot AS LOGICAL NO-UNDO.
        DEFINE VARIABLE dVoorschot AS DECIMAL NO-UNDO.

        lPilot = NOT IsWritesEnabled().
        IF lPilot AND (plProforma OR NOT Luna.BusinessLogic.HandelsdocumentFinalisatieGate:Toegestaan(
            "pakbon-factuur":u, "PAKBON_FACTUUR_WRITES_ENABLED":u, ?)) THEN RequireWritesEnabled().
        LeesSelectie(poBody).
        iKlnr = poBody:GetInteger("klnr":u).
        IF poBody:Has("verwerken":u) THEN lVerwerk = poBody:GetLogical("verwerken":u).
        IF poBody:Has("zonderRegelreferte":u) THEN lVerbergReferte = poBody:GetLogical("zonderRegelreferte":u).
        IF lPilot THEN DO:
            FIND FIRST ttBron.
            IF (iKlnr EQ 11790 AND lVerwerk AND ttBron.restant EQ 1 AND ttBron.aantal EQ 1
                AND poBody:GetJsonArray("regels":u):Length EQ 1)
                NE TRUE THEN
                UNDO, THROW NEW AppError("Facturatie vanuit pakbon is uitgeschakeld.":u, 403).
            IF NOT Luna.BusinessLogic.HandelsdocumentFinalisatieGate:Toegestaan(
                "pakbon-factuur":u, "PAKBON_FACTUUR_WRITES_ENABLED":u, ttBron.paknr) THEN
                UNDO, THROW NEW AppError("Facturatie vanuit pakbon is uitgeschakeld.":u, 403).
            iPilotFac = poBody:GetInteger("pilotFacnr":u).
        END.
        EMPTY TEMP-TABLE ttKop.
        EMPTY TEMP-TABLE ttLijn.
        DO TRANSACTION:
            FIND bKlant WHERE bKlant.klnr EQ iKlnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bKlant THEN
                UNDO, THROW NEW AppError("Klant is in gebruik.":u, 409).
            IF NOT AVAILABLE bKlant THEN
                UNDO, THROW NEW AppError("Klant bestaat niet.":u, 404).
            FIND FIRST bSys NO-LOCK NO-ERROR.
            IF NOT AVAILABLE bSys THEN
                UNDO, THROW NEW AppError("Systeemparameters ontbreken.":u, 409).
            IF plProforma AND NOT bSys.swProforma THEN
                UNDO, THROW NEW AppError("Proforma is niet actief voor deze installatie.":u, 409).
            CREATE ttKop.
            BouwRegels(iKlnr, bKlant.munt, BUFFER bSys, lPilot).
            FIND FIRST ttBron.
            FIND bPak WHERE bPak.paknr EQ ttBron.paknr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bPak THEN
                UNDO, THROW NEW AppError("De eerste pakbon is niet meer beschikbaar.":u, 409).
            BUFFER-COPY bPak TO ttKop.
            ASSIGN ttKop.type = TRUE ttKop.klnr = iKlnr ttKop.datum = TODAY ttKop.stempel = "O":u
                ttKop.naam = bKlant.naam ttKop.naam1 = bKlant.naam1 ttKop.adres = bKlant.adres
                ttKop.postnr = bKlant.postnr ttKop.stad = bKlant.stad ttKop.land = bKlant.land
                ttKop.btw-reg = bKlant.btw-reg ttKop.btw-nr = bKlant.btw-nr ttKop.taal = bKlant.taal
                ttKop.vrtgw = IF bPak.vrtgw EQ "" THEN bKlant.vrtgw ELSE bPak.vrtgw
                ttKop.vperiode = IF bPak.vperiode EQ "" THEN bKlant.btermijn ELSE bPak.vperiode
                ttKop.munt = IF bPak.munt EQ "" THEN bKlant.munt ELSE bPak.munt
                ttKop.voorschot = 0 ttKop.swBetaald = FALSE ttKop.boekhouding = FALSE
                ttKop.batchnr = 0 ttKop.plaatsing = bPak.plaatsing-wijze EQ "Te plaatsen":u
                ttKop.swNoReferte = lVerbergReferte.
            IF poBody:Has("referte":u) THEN ttKop.u-ref = TRIM(poBody:GetCharacter("referte":u)).
            IF ttKop.vrtgw EQ ? OR TRIM(ttKop.vrtgw) EQ "" THEN
                UNDO, THROW NEW AppError("Vertegenwoordiger ontbreekt.":u, 400).
            IF bSys.swNomaled AND (ttKop.u-ref EQ ? OR TRIM(ttKop.u-ref) EQ "") THEN
                UNDO, THROW NEW AppError("Referentie is verplicht.":u, 400).
            IF ttKop.korting EQ ? OR ttKop.kort-kont EQ ? THEN
                UNDO, THROW NEW AppError("Ongeldige documentkorting.":u, 400).
            IF lVerbergReferte THEN
                FOR EACH ttLijn:
                    ttLijn.u-ref = "":u.
                END.
            Bereken().

            IF plProforma THEN DO:
                FIND LAST bProf USE-INDEX proforma-x1 NO-LOCK NO-ERROR.
                iDoc = IF AVAILABLE bProf THEN bProf.facnr + 1 ELSE 1.
                CREATE bProf.
                BUFFER-COPY ttKop EXCEPT facnr stempel TO bProf ASSIGN bProf.facnr = iDoc bProf.stempel = "V":u.
                VALIDATE bProf.
                FOR EACH ttLijn BY ttLijn.lijnnr:
                    CREATE bProfLijn.
                    BUFFER-COPY ttLijn EXCEPT facnr TO bProfLijn ASSIGN bProfLijn.facnr = iDoc.
                END.
                cStatus = bProf.stempel.
            END.
            ELSE DO:
                ASSIGN iDoc = VolgendFactuurnummer() ttKop.facnr = iDoc.
                IF lPilot AND (iDoc EQ iPilotFac AND iDoc GE 1 AND iDoc LE 9999999 AND iDoc MODULO 10000 NE 0) NE TRUE THEN
                    UNDO, THROW NEW AppError("Factuurnummer wijkt af van het pilotplan.":u, 409).
                SchrijfFactuur(BUFFER bFac).
            END.
            BoekBronnen(iKlnr, iDoc, plProforma, BUFFER bSys).
            dVoorschot = KoppelPakbonVoorschotten(iKlnr, iDoc, plProforma, ttKop.munt, ttKop.b-bedrag).
            IF plProforma THEN
                ASSIGN bProf.voorschot = dVoorschot bProf.totaal = bProf.b-bedrag - dVoorschot.
            ELSE DO:
                ASSIGN bFac.voorschot = dVoorschot bFac.totaal = bFac.b-bedrag - dVoorschot.
                IF lVerwerk THEN Verwerk(BUFFER bFac).
                cStatus = bFac.stempel.
            END.
            IF ttKop.land NE "BE":u AND ttKop.lstad NE "" AND NOT CAN-FIND(FIRST bPost WHERE
                bPost.land EQ ttKop.land AND bPost.stad EQ ttKop.lstad) THEN DO:
                IF lPilot THEN UNDO, THROW NEW AppError("Adres vereist een nieuwe postrij buiten de pilot.":u, 409).
                CREATE bPost.
                ASSIGN bPost.land = ttKop.land bPost.stad = ttKop.lstad bPost.postnr = ttKop.lpostnr.
            END.
            CREATE bBel.
            ASSIGN bBel.facnr = iDoc bBel.swProforma = plProforma bBel.klnr = iKlnr
                bBel.plaatsing = ttKop.plaatsing bBel.b-bedrag = ttKop.b-bedrag.
            IF bSys.swAfhaallijst OR (bSys.swAflevernota AND bPak.afgehaald) THEN
                bBel.aanm-datum1 = IF ttKop.vervaldat LE TODAY THEN TODAY + 14 ELSE ttKop.vervaldat.
            IF ttKop.plaatsing AND NOT plProforma THEN DO:
                FIND FIRST ttLijn WHERE ttLijn.bonnr GT 0 NO-ERROR.
                IF AVAILABLE ttLijn THEN DO:
                    FIND FIRST bPlaats WHERE bPlaats.bonnr EQ ttLijn.bonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED bPlaats THEN
                        UNDO, THROW NEW AppError("De plaatsing is in gebruik.":u, 409).
                    IF AVAILABLE bPlaats THEN DO:
                        cRef = IF bPlaats.facnummers EQ "" THEN STRING(iDoc)
                            ELSE bPlaats.facnummers + ",":u + STRING(iDoc).
                        IF LENGTH(cRef) GT 60 THEN
                            UNDO, THROW NEW AppError("Er is geen ruimte meer in de plaatsingsreferentie.":u, 409).
                        bPlaats.facnummers = cRef.
                    END.
                END.
            END.
        END.
        RETURN Resultaat(iDoc, cStatus, plProforma).

        CATCH oJsonError AS Progress.Json.JsonError:
            UNDO, THROW NEW AppError("Ongeldige factuurgegevens.":u, 400).
        END CATCH.
        CATCH oDbError AS Progress.Lang.SysError:
            IF oDbError:GetMessageNum(1) EQ 132 THEN
                UNDO, THROW NEW AppError("Documentnummer in gebruik. Vernieuw de selectie en probeer opnieuw.":u, 409).
            UNDO, THROW oDbError.
        END CATCH.
    END METHOD.


    METHOD PRIVATE VOID LockFactuur(INPUT piFacnr AS INTEGER, BUFFER bFac FOR factuur):
        DEFINE BUFFER bLijn FOR faclijn.
        FIND bFac WHERE bFac.facnr EQ piFacnr AND bFac.type EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bFac THEN
            UNDO, THROW NEW AppError("Factuur is in gebruik.":u, 409).
        IF NOT AVAILABLE bFac THEN
            UNDO, THROW NEW AppError("Factuur niet gevonden.":u, 404).
        IF NOT CAN-FIND(FIRST bLijn WHERE bLijn.facnr EQ piFacnr AND bLijn.type EQ "P":u AND bLijn.paknr GT 0)
            OR CAN-FIND(FIRST bLijn WHERE bLijn.facnr EQ piFacnr AND (bLijn.type NE "P":u OR bLijn.paknr LE 0)) THEN
            UNDO, THROW NEW AppError("Deze actie ondersteunt uitsluitend facturen met pakbonregels.":u, 409).
    END METHOD.

    METHOD PUBLIC JsonObject GetStand(INPUT piFacnr AS INTEGER):
        DEFINE BUFFER bFac FOR factuur.
        DEFINE BUFFER bLijn FOR faclijn.
        DEFINE BUFFER bBetaal FOR betaal.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        FIND bFac WHERE bFac.facnr EQ piFacnr AND bFac.type NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bFac THEN
            UNDO, THROW NEW AppError("Factuur niet gevonden.":u, 404).
        FIND bBetaal WHERE bBetaal.facnr EQ piFacnr NO-LOCK NO-ERROR.
        FIND FIRST bSys NO-LOCK NO-ERROR.
        oResult = NEW JsonObject().
        oResult:Add("pakbonFactuur":u, CAN-FIND(FIRST bLijn WHERE bLijn.facnr EQ piFacnr
            AND bLijn.type EQ "P":u AND bLijn.paknr GT 0)
            AND NOT CAN-FIND(FIRST bLijn WHERE bLijn.facnr EQ piFacnr AND (bLijn.type NE "P":u OR bLijn.paknr LE 0))).
        oResult:Add("writesEnabled":u, IsWritesEnabled()).
        oResult:Add("aflevernotaBeschikbaar":u, AVAILABLE bSys AND bSys.swAflevernota AND bFac.aflevdat EQ ?
            AND LOOKUP(bFac.stempel, "V,B":u) GT 0).
        oResult:Add("saldo":u, IF AVAILABLE bBetaal THEN bBetaal.saldo ELSE ?).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID LockBetaal(INPUT piFacnr AS INTEGER, BUFFER bBetaal FOR betaal):
        FIND bBetaal WHERE bBetaal.facnr EQ piFacnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF NOT AVAILABLE bBetaal THEN
            UNDO, THROW NEW AppError("Betaalgegevens ontbreken of zijn in gebruik.":u, 409).
    END METHOD.

    METHOD PRIVATE VOID LockBellijst(INPUT piFacnr AS INTEGER, BUFFER bBel FOR bellijst):
        FIND bBel WHERE NOT bBel.swProforma AND bBel.facnr EQ piFacnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bBel THEN
            UNDO, THROW NEW AppError("Bellijst is in gebruik.":u, 409).
    END METHOD.

    METHOD PRIVATE VOID DateerBons(INPUT piFacnr AS INTEGER, INPUT pdDatum AS DATE):
        DEFINE BUFFER bIndex FOR bon.
        DEFINE BUFFER bBon FOR bon.
        FOR EACH bIndex NO-LOCK WHERE NOT bIndex.swProforma AND bIndex.facnr EQ piFacnr
            AND bIndex.stempel EQ "D":u BY bIndex.bonnr:
            FIND bBon WHERE bBon.bonnr EQ bIndex.bonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bBon OR bBon.swProforma OR bBon.facnr NE piFacnr OR bBon.stempel NE "D":u THEN
                UNDO, THROW NEW AppError("Bronorder gewijzigd of in gebruik.":u, 409).
            bBon.aflevdat = pdDatum.
        END.
    END METHOD.

    METHOD PRIVATE VOID RegistreerBetaling(BUFFER bFac FOR factuur, INPUT poBody AS JsonObject):
        DEFINE BUFFER bBetaal FOR betaal.
        DEFINE BUFFER bBet FOR betlijn.
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE VARIABLE dBedrag AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dVerwachtSaldo AS DECIMAL NO-UNDO.
        DEFINE VARIABLE cWijze AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cReferte AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLijn AS INTEGER NO-UNDO.
        DEFINE VARIABLE lAfgehaald AS LOGICAL NO-UNDO.

        dBedrag = poBody:GetDecimal("bedrag":u).
        dVerwachtSaldo = poBody:GetDecimal("saldo":u).
        cWijze = TRIM(poBody:GetCharacter("wijze":u)).
        cReferte = TRIM(poBody:GetCharacter("referte":u)).
        lAfgehaald = poBody:GetLogical("afgehaald":u).
        IF dBedrag EQ ? OR dBedrag LE 0 OR dBedrag NE ROUND(dBedrag, 2)
            OR cWijze EQ ? OR cWijze EQ "" OR cWijze EQ "VS":u OR lAfgehaald EQ ? THEN
            UNDO, THROW NEW AppError("Vul een positief betaalbedrag en een betaalwijze in.":u, 400).
        IF LOOKUP(bFac.stempel, "V,B":u) EQ 0 OR bFac.swBetaald THEN
            UNDO, THROW NEW AppError("De factuur heeft geen open betaling.":u, 409).
        LockBetaal(bFac.facnr, BUFFER bBetaal).
        IF dVerwachtSaldo EQ ? OR dVerwachtSaldo NE bBetaal.saldo THEN
            UNDO, THROW NEW AppError("Het saldo is gewijzigd. Vernieuw de factuur.":u, 409).
        IF dBedrag GT bBetaal.saldo THEN
            UNDO, THROW NEW AppError("Het betaalbedrag overschrijdt het open saldo.":u, 409).
        FIND LAST bBet WHERE bBet.facnr EQ bFac.facnr USE-INDEX betlijn-x1 NO-LOCK NO-ERROR.
        iLijn = IF AVAILABLE bBet THEN bBet.lijnnr + 1 ELSE 1.
        CREATE bBet.
        ASSIGN bBet.facnr = bFac.facnr bBet.lijnnr = iLijn bBet.bdatum = TODAY
            bBet.bet-bedrag = dBedrag bBet.bwijze = cWijze bBet.naam = cReferte.
        BetaalStatus(BUFFER bFac, BUFFER bBetaal).
        IF bFac.swBetaald THEN Commissie(BUFFER bFac, TRUE).
        LockBellijst(bFac.facnr, BUFFER bBel).
        IF AVAILABLE bBel THEN
            ASSIGN bBel.afgehandeld-datum = TODAY
                bBel.swNogNietAfgehaald = NOT lAfgehaald AND bFac.aflevdat EQ ?.
        IF lAfgehaald OR bFac.aflevdat NE ? THEN DateerBons(bFac.facnr, TODAY).
    END METHOD.

    METHOD PRIVATE JsonObject Aflevernota(BUFFER bFac FOR factuur):
        DEFINE BUFFER bSys FOR syspara.
        DEFINE BUFFER bLev FOR levering.
        DEFINE BUFFER bLevLijn FOR leverlijn.
        DEFINE BUFFER bLijn FOR faclijn.
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE VARIABLE iNummer AS INTEGER NO-UNDO.
        DEFINE VARIABLE cMagazijn AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oNota AS JsonObject NO-UNDO.

        FIND FIRST bSys NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bSys OR NOT bSys.swAflevernota OR bFac.aflevdat NE ? OR bFac.stempel EQ "O":u THEN
            UNDO, THROW NEW AppError("Aflevernota is niet beschikbaar voor deze factuur.":u, 409).
        IF CAN-FIND(FIRST bLevLijn WHERE bLevLijn.facnr EQ bFac.facnr AND NOT bLevLijn.swProforma
            AND bLevLijn.paknr EQ 0) THEN
            UNDO, THROW NEW AppError("Er is al een aflevernota voor deze factuur.":u, 409).
        FIND LAST bLev USE-INDEX levering-x1 NO-LOCK NO-ERROR.
        iNummer = IF AVAILABLE bLev THEN bLev.bonnr + 1 ELSE 1.
        FIND FIRST bLijn WHERE bLijn.facnr EQ bFac.facnr AND bLijn.paknr GT 0 NO-LOCK NO-ERROR.
        FIND bBon WHERE bBon.bonnr EQ bLijn.bonnr NO-LOCK NO-ERROR.
        cMagazijn = IF AVAILABLE bBon THEN bBon.magazijn ELSE bFac.magazijn.
        CREATE bLev.
        ASSIGN bLev.bonnr = iNummer bLev.stempel = "V":u bLev.datum = TODAY bLev.klnr = bFac.klnr
            bLev.naam = IF bFac.lnaam NE "" AND bFac.lnaam NE ? THEN bFac.lnaam ELSE bFac.naam
            bLev.naam1 = IF bFac.lnaam NE "" AND bFac.lnaam NE ? THEN bFac.lnaam1 ELSE bFac.naam1
            bLev.adres = IF bFac.ladres NE "" AND bFac.ladres NE ? THEN bFac.ladres ELSE bFac.adres
            bLev.postnr = IF bFac.lpostnr NE "" AND bFac.lpostnr NE ? THEN bFac.lpostnr ELSE bFac.postnr
            bLev.stad = IF bFac.lstad NE "" AND bFac.lstad NE ? THEN bFac.lstad ELSE bFac.stad
            bLev.vrtgw = bFac.vrtgw bLev.taal = bFac.taal bLev.bwijze = ""
            bLev.cheque-naam = "" bLev.referentie = "" bLev.opm = "".
        VALIDATE bLev.
        CREATE bLevLijn.
        ASSIGN bLevLijn.bonnr = iNummer bLevLijn.lijnnr = 1000 bLevLijn.swProforma = FALSE
            bLevLijn.facnr = bFac.facnr bLevLijn.b-bedrag = bFac.b-bedrag bLevLijn.voorschot = bFac.voorschot
            bLevLijn.munt = bFac.munt bLevLijn.magazijn = cMagazijn
            bFac.aflevdat = bLev.datum bFac.id = bLev.vrtgw.
        DateerBons(bFac.facnr, bLev.datum).
        IF NOT bFac.plaatsing THEN DO:
            LockBellijst(bFac.facnr, BUFFER bBel).
            IF AVAILABLE bBel THEN
                ASSIGN bBel.bel-datum1 = IF bBel.bel-datum1 EQ ? THEN TODAY ELSE bBel.bel-datum1
                    bBel.bel-datum2 = IF bBel.bel-datum2 EQ ? THEN TODAY ELSE bBel.bel-datum2
                    bBel.bel-datum3 = IF bBel.bel-datum3 EQ ? THEN TODAY ELSE bBel.bel-datum3
                    bBel.aanm-datum1 = IF bFac.vervaldat LE TODAY THEN TODAY + 14 ELSE bFac.vervaldat.
        END.
        oNota = NEW JsonObject().
        oNota:Add("nummer":u, bLev.bonnr).
        oNota:Add("datum":u, bLev.datum).
        oNota:Add("naam":u, bLev.naam).
        oNota:Add("naam1":u, bLev.naam1).
        oNota:Add("adres":u, bLev.adres).
        oNota:Add("postnr":u, bLev.postnr).
        oNota:Add("stad":u, bLev.stad).
        RETURN oNota.
    END METHOD.

    METHOD PRIVATE VOID AnnuleerBetaling(BUFFER bFac FOR factuur):
        DEFINE BUFFER bBetaal FOR betaal.
        DEFINE BUFFER bBet FOR betlijn.
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE BUFFER bScan FOR betlijn.
        IF bFac.stempel NE "B":u THEN
            UNDO, THROW NEW AppError("Deze factuur heeft geen te annuleren betaalstatus.":u, 409).
        LockBetaal(bFac.facnr, BUFFER bBetaal).
        IF bFac.swBetaald THEN Commissie(BUFFER bFac, FALSE).
        FOR EACH bScan NO-LOCK WHERE bScan.facnr EQ bFac.facnr AND bScan.bwijze EQ "VS":u BY bScan.lijnnr:
            FIND bBet WHERE bBet.facnr EQ bScan.facnr AND bBet.lijnnr EQ bScan.lijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bBet OR bBet.bwijze NE "VS":u THEN
                UNDO, THROW NEW AppError("Betaallijn gewijzigd of in gebruik.":u, 409).
            DELETE bBet.
        END.
        BetaalStatus(BUFFER bFac, BUFFER bBetaal).
        IF bFac.swBetaald THEN
            UNDO, THROW NEW AppError("Bestaande niet-voorschotbetalingen vereffenen nog steeds de factuur.":u, 409).
        ASSIGN bFac.stempel = "V":u bFac.bdatum = ?.
        LockBellijst(bFac.facnr, BUFFER bBel).
        IF AVAILABLE bBel THEN bBel.afgehandeld-datum = ?.
    END METHOD.

    METHOD PRIVATE VOID MaakOpen(BUFFER bFac FOR factuur):
        DEFINE BUFFER bBetaal FOR betaal.
        DEFINE BUFFER bBet FOR betlijn.
        IF bFac.stempel NE "V":u OR bFac.swBetaald OR bFac.boekhouding OR bFac.aflevdat NE ? THEN
            UNDO, THROW NEW AppError("Deze verwerking kan niet ongedaan worden gemaakt.":u, 409).
        LockBetaal(bFac.facnr, BUFFER bBetaal).
        IF CAN-FIND(FIRST bBet WHERE bBet.facnr EQ bFac.facnr) THEN
            UNDO, THROW NEW AppError("Er bestaan nog betalingen.":u, 409).
        DELETE bBetaal.
        ASSIGN bFac.stempel = "O":u bFac.n-bedrag = 0 bFac.b-bedrag = 0
            bFac.recupel-bedrag = 0 bFac.kort-bedrag = 0 bFac.kvk-bedrag = 0
            bFac.tot-btw = 0 bFac.btwkode = "" bFac.btwtekst = "" bFac.btwbasis = 0
            bFac.btwbedrag = 0 bFac.voorschot = 0 bFac.totaal = 0.
    END METHOD.

    METHOD PRIVATE VOID Herbereken(BUFFER bFac FOR factuur, INPUT plFinaliseer AS LOGICAL):
        DEFINE BUFFER bLijn FOR faclijn.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE VARIABLE lIntiKorting AS LOGICAL NO-UNDO.
        DEFINE VARIABLE dBrutoVerschil AS DECIMAL NO-UNDO.
        IF plFinaliseer AND bFac.korting EQ 0 THEN DO:
            FIND FIRST bSys NO-LOCK NO-ERROR.
            lIntiKorting = AVAILABLE bSys AND bSys.klant EQ "INTI":u.
        END.
        EMPTY TEMP-TABLE ttKop.
        EMPTY TEMP-TABLE ttLijn.
        CREATE ttKop.
        BUFFER-COPY bFac TO ttKop.
        FOR EACH bLijn NO-LOCK WHERE bLijn.facnr EQ bFac.facnr BY bLijn.lijnnr:
            IF plFinaliseer THEN DO:
                FIND CURRENT bLijn EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bLijn OR NOT AVAILABLE bLijn THEN
                    UNDO, THROW NEW AppError("Een factuurregel is gewijzigd of in gebruik.":u, 409).
                IF bLijn.paknr EQ ? OR bLijn.bedrag EQ ? OR bLijn.totaal-recupel EQ ? THEN
                    UNDO, THROW NEW AppError("Een factuurregel bevat onbekende bron- of bedraggegevens.":u, 409).
                IF bLijn.subtotaal THEN bLijn.brutoprijs = bLijn.vprijs.
                IF lIntiKorting AND bLijn.bedrag NE 0 THEN
                    dBrutoVerschil = dBrutoVerschil + ROUND(bLijn.aantal * bLijn.vprijs + bLijn.meer_min, 2)
                        - bLijn.bedrag.
            END.
            CREATE ttLijn.
            BUFFER-COPY bLijn TO ttLijn.
        END.
        IF NOT CAN-FIND(FIRST ttLijn) THEN
            UNDO, THROW NEW AppError("De factuur bevat geen regels.":u, 409).
        Bereken().
        IF lIntiKorting THEN ttKop.kort-bedrag = 0 - dBrutoVerschil.
        BUFFER-COPY ttKop TO bFac.
    END METHOD.

    METHOD PRIVATE VOID BoekProductieMutatie(BUFFER bArtikel FOR artikel, INPUT pdAantal AS DECIMAL,
        INPUT pcDoc AS CHARACTER, INPUT pcOpm AS CHARACTER, INPUT pcKode AS CHARACTER):
        DEFINE BUFFER bMunt FOR munt.
        DEFINE BUFFER bLever FOR lever.
        FIND bMunt WHERE bMunt.kode EQ bArtikel.munt NO-LOCK NO-ERROR.
        FIND bLever WHERE bLever.levnr EQ bArtikel.levnr NO-LOCK NO-ERROR.
        bArtikel.aantal = bArtikel.aantal + pdAantal.
        OntvangstPickBE:LogArtikel(BUFFER bArtikel, pcDoc, bArtikel.levnr,
            (IF AVAILABLE bLever THEN bLever.naam ELSE ""), "P":u, pdAantal, bArtikel.aprijs,
            bArtikel.munt, (IF AVAILABLE bMunt THEN bMunt.koers ELSE 1), "", pcOpm, pcKode, 0).
    END METHOD.

    METHOD PRIVATE VOID BoekAutomatischeProductie(BUFFER bArtikel FOR artikel, INPUT pdAantal AS DECIMAL,
        INPUT pcDoc AS CHARACTER, INPUT pcKode AS CHARACTER):
        DEFINE BUFFER bSamenstelling FOR artlijn.
        DEFINE BUFFER bOnderdeel FOR artikel.
        DEFINE VARIABLE dOnderdeel AS DECIMAL NO-UNDO.

        BoekProductieMutatie(BUFFER bArtikel, pdAantal, pcDoc, "PRODUCTIE":u, pcKode).
        FOR EACH bSamenstelling OF bArtikel NO-LOCK BY bSamenstelling.l-artnr:
            FIND bOnderdeel WHERE bOnderdeel.artnr EQ bSamenstelling.l-artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bOnderdeel OR NOT AVAILABLE bOnderdeel THEN
                UNDO, THROW NEW AppError("Een productieonderdeel ontbreekt of is in gebruik.":u, 409).
            dOnderdeel = 0 - (IF bSamenstelling.swVast THEN bSamenstelling.aantal ELSE bSamenstelling.aantal * pdAantal).
            IF dOnderdeel EQ ? THEN
                UNDO, THROW NEW AppError("Een productieonderdeel heeft een onbekend aantal.":u, 409).
            BoekProductieMutatie(BUFFER bOnderdeel, dOnderdeel, pcDoc,
                "PRODUCTIE - ":u + bArtikel.artnr, pcKode).
            RELEASE bOnderdeel.
        END.
    END METHOD.

    METHOD PRIVATE VOID BoekDirecteVoorraad(BUFFER bFac FOR factuur, INPUT pcKode AS CHARACTER):
        DEFINE BUFFER bLijn FOR faclijn.
        DEFINE BUFFER bArt FOR artikel.
        DEFINE BUFFER bMunt FOR munt.
        DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.

        cDoc = ArtlogDocnr:Format((IF bFac.type THEN "FAC":u ELSE "CRE":u), bFac.facnr).
        FOR EACH bLijn NO-LOCK WHERE bLijn.facnr EQ bFac.facnr AND bLijn.paknr EQ 0
            AND bLijn.artnr NE "" BY bLijn.artnr BY bLijn.lijnnr:
            FIND bArt WHERE bArt.artnr EQ bLijn.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bArt THEN
                UNDO, THROW NEW AppError("Artikel is in gebruik. Lees de factuur opnieuw.":u, 409).
            IF NOT AVAILABLE bArt OR NOT bArt.stock THEN NEXT.
            IF bLijn.aantal EQ ? THEN
                UNDO, THROW NEW AppError("Deze voorraadboeking vereist controle in V12.":u, 409).
            dAantal = IF bFac.type THEN 0 - bLijn.aantal ELSE bLijn.aantal.
            IF bArt.soort AND bArt.swAutoProductie THEN DO:
                BoekAutomatischeProductie(BUFFER bArt, dAantal, ArtlogDocnr:Format("FAC":u, bFac.facnr), pcKode).
                RELEASE bArt.
                NEXT.
            END.
            FIND bMunt WHERE bMunt.kode EQ bArt.munt NO-LOCK NO-ERROR.
            IF bArt.toonzaal THEN bArt.winkel = bArt.winkel + dAantal.
            ELSE bArt.aantal = bArt.aantal + dAantal.
            IF bArt.uitverkoop AND bArt.winkel LE 0 THEN bArt.uitverkoop = FALSE.
            OntvangstPickBE:LogArtikel(BUFFER bArt, cDoc, bFac.klnr, bFac.naam, "V":u, dAantal,
                bArt.aprijs, bArt.munt, (IF AVAILABLE bMunt THEN bMunt.koers ELSE 1),
                "":u, (IF bArt.soort THEN "GEMENGD":u ELSE "":u), pcKode, 0, bLijn.omschr).
            RELEASE bArt.
        END.
    END METHOD.

    METHOD PUBLIC JsonObject Finaliseer(INPUT piFacnr AS INTEGER, INPUT pcKode AS CHARACTER):
        DEFINE BUFFER bFac FOR factuur.
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE BUFFER bLijn FOR faclijn.
        DEFINE BUFFER bPak FOR pakbon.
        DEFINE VARIABLE cStatus AS CHARACTER NO-UNDO.

        IF piFacnr EQ ? OR NOT Luna.BusinessLogic.HandelsdocumentFinalisatieGate:Toegestaan(
            "factuur":u, "FACTUUR_DEFINITIEF_WRITES_ENABLED":u, piFacnr) THEN
            UNDO, THROW NEW AppError("Factuur definitief maken is uitgeschakeld.":u, 403).
        DO FOR bFac, bBel TRANSACTION:
            FIND bFac WHERE bFac.facnr EQ piFacnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bFac THEN UNDO, THROW NEW AppError("Factuur is in gebruik.":u, 409).
            IF NOT AVAILABLE bFac THEN UNDO, THROW NEW AppError("Factuur niet gevonden.":u, 404).
            IF bFac.stempel NE "O":u THEN
                UNDO, THROW NEW AppError("Alleen een open factuur kan definitief worden gemaakt.":u, 409).
            IF bFac.type EQ ? OR bFac.datum EQ ? OR bFac.korting EQ ? OR bFac.kort-kont EQ ? THEN
                UNDO, THROW NEW AppError("Onbekend type, datum of korting op de factuur.":u, 409).
            Herbereken(BUFFER bFac, TRUE).
            Verwerk(BUFFER bFac).
            BoekDirecteVoorraad(BUFFER bFac, pcKode).
            LockBellijst(piFacnr, BUFFER bBel).
            FIND FIRST bSys NO-LOCK NO-ERROR.
            IF AVAILABLE bBel AND AVAILABLE bSys AND bBel.aanm-datum1 EQ ? AND
                (bSys.swAfhaallijst OR (bSys.swAflevernota AND
                    CAN-FIND(FIRST bLijn WHERE bLijn.facnr EQ piFacnr AND bLijn.paknr GT 0
                        AND CAN-FIND(FIRST bPak WHERE bPak.paknr EQ bLijn.paknr AND bPak.afgehaald)))) THEN
                bBel.aanm-datum1 = IF bFac.vervaldat LE TODAY THEN TODAY + 14 ELSE bFac.vervaldat.
            cStatus = bFac.stempel.
        END.
        RETURN Resultaat(piFacnr, cStatus, FALSE).
    END METHOD.

    METHOD PUBLIC JsonObject Actie(INPUT piFacnr AS INTEGER, INPUT pcActie AS CHARACTER,
        INPUT poBody AS JsonObject):
        DEFINE BUFFER bFac FOR factuur.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE cStatus AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oNota AS JsonObject NO-UNDO.

        RequireWritesEnabled().
        DO TRANSACTION:
            LockFactuur(piFacnr, BUFFER bFac).
            CASE pcActie:
                WHEN "verwerken":u THEN DO:
                    IF bFac.stempel NE "O":u THEN
                        UNDO, THROW NEW AppError("Alleen een open factuur kan worden verwerkt.":u, 409).
                    Herbereken(BUFFER bFac, FALSE).
                    Verwerk(BUFFER bFac).
                END.
                WHEN "betalen":u THEN RegistreerBetaling(BUFFER bFac, poBody).
                WHEN "aflevernota":u THEN oNota = Aflevernota(BUFFER bFac).
                WHEN "annuleer-betaling":u THEN AnnuleerBetaling(BUFFER bFac).
                WHEN "annuleer-verwerking":u THEN MaakOpen(BUFFER bFac).
                WHEN "verwijderen":u THEN Verwijder(BUFFER bFac).
                OTHERWISE UNDO, THROW NEW AppError("Onbekende factuuractie.":u, 404).
            END CASE.
            cStatus = IF AVAILABLE bFac THEN bFac.stempel ELSE "":u.
        END.
        oResult = Resultaat(piFacnr, cStatus, FALSE).
        IF VALID-OBJECT(oNota) THEN DO:
            oResult:Add("leveringnr":u, oNota:GetInteger("nummer":u)).
            oResult:Add("aflevernota":u, oNota).
        END.
        RETURN oResult.

        CATCH oJsonError AS Progress.Json.JsonError:
            UNDO, THROW NEW AppError("Ongeldige gegevens voor deze actie.":u, 400).
        END CATCH.
        CATCH oDbError AS Progress.Lang.SysError:
            IF oDbError:GetMessageNum(1) EQ 132 THEN
                UNDO, THROW NEW AppError("Nummer is inmiddels in gebruik.":u, 409).
            UNDO, THROW oDbError.
        END CATCH.
    END METHOD.


    METHOD PRIVATE VOID Verwijder(BUFFER bFac FOR factuur):
        DEFINE BUFFER bLijn FOR faclijn.
        DEFINE BUFFER bScan FOR faclijn.
        DEFINE BUFFER bAndere FOR faclijn.
        DEFINE BUFFER bLed FOR fac_led.
        DEFINE BUFFER bPak FOR pakbon.
        DEFINE BUFFER bPakLijn FOR paklijn.
        DEFINE BUFFER bAfhaal FOR afhaallijst.
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE BUFFER bProf FOR proforma.
        DEFINE BUFFER bVs FOR voorschot.
        DEFINE BUFFER bPlaats FOR plaatsing.

        IF LOOKUP(bFac.stempel, "O,D":u) EQ 0 OR bFac.swBetaald OR bFac.boekhouding OR bFac.aflevdat NE ?
            OR CAN-FIND(FIRST betaal WHERE betaal.facnr EQ bFac.facnr)
            OR CAN-FIND(FIRST betlijn WHERE betlijn.facnr EQ bFac.facnr) THEN
            UNDO, THROW NEW AppError("Alleen een open factuur zonder uitgifte- of betaalgegevens kan worden verwijderd.":u, 409).
        IF CAN-FIND(FIRST bProf WHERE bProf.factuur EQ bFac.facnr) THEN
            UNDO, THROW NEW AppError("Herstel een geconverteerde proforma in V12.":u, 409).
        IF bFac.plaatsing OR CAN-FIND(FIRST bVs WHERE bVs.klnr EQ bFac.klnr AND NOT bVs.swProforma
            AND (bVs.facnr EQ bFac.facnr OR bVs.vFacnr EQ bFac.facnr)) THEN
            UNDO, THROW NEW AppError("De factuur heeft plaatsings- of voorschotkoppelingen.":u, 409).
        FOR EACH bScan NO-LOCK WHERE bScan.facnr EQ bFac.facnr BREAK BY bScan.paknr BY bScan.plijnnr:
            IF NOT FIRST-OF(bScan.plijnnr) OR bScan.kolomtitel OR bScan.infolijn OR bScan.subtotaal
                OR bScan.groepnr NE 0 OR bScan.aantal LE 0 THEN
                UNDO, THROW NEW AppError("Structuur- of samengevoegde bronregels zijn niet veilig automatisch te herstellen.":u, 409).
            IF FIRST-OF(bScan.paknr) THEN DO:
                FIND bPak WHERE bPak.paknr EQ bScan.paknr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF NOT AVAILABLE bPak OR bPak.facnr NE bFac.facnr OR bPak.swProforma
                    OR CAN-FIND(FIRST bAndere WHERE bAndere.paknr EQ bScan.paknr AND bAndere.facnr GT bFac.facnr) THEN
                    UNDO, THROW NEW AppError("Pakbon is inmiddels elders gebruikt of in gebruik.":u, 409).
            END.
            FIND bPakLijn WHERE bPakLijn.paknr EQ bScan.paknr AND bPakLijn.lijnnr EQ bScan.plijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bPakLijn OR bPakLijn.bonnr NE bScan.bonnr OR bPakLijn.blijnnr NE bScan.blijnnr
                OR bPakLijn.artnr NE bScan.artnr OR bPakLijn.te-leveren EQ ?
                OR bPakLijn.te-leveren + bScan.aantal GT bPakLijn.aantal THEN
                UNDO, THROW NEW AppError("De oorspronkelijke hoeveelheid kan niet veilig worden hersteld.":u, 409).
            ASSIGN bPakLijn.te-leveren = bPakLijn.te-leveren + bScan.aantal bPakLijn.stempel = "":u.
            IF LAST-OF(bScan.paknr) THEN DO:
                ASSIGN bPak.facnr = 0 bPak.swProforma = FALSE bPak.stempel = "B":u.
                FIND FIRST bAfhaal WHERE bAfhaal.paknr EQ bPak.paknr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bAfhaal THEN
                    UNDO, THROW NEW AppError("Afhaallijst is in gebruik.":u, 409).
                IF AVAILABLE bAfhaal THEN bAfhaal.afgehandeld-datum = ?.
            END.
        END.
        FOR EACH bLed NO-LOCK WHERE bLed.facnr EQ bFac.facnr:
            FIND CURRENT bLed EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bLed THEN
                UNDO, THROW NEW AppError("LED-regel gewijzigd of in gebruik.":u, 409).
            DELETE bLed.
        END.
        FOR EACH bLijn NO-LOCK WHERE bLijn.facnr EQ bFac.facnr:
            FIND CURRENT bLijn EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF NOT AVAILABLE bLijn THEN
                UNDO, THROW NEW AppError("Factuurregel gewijzigd of in gebruik.":u, 409).
            DELETE bLijn.
        END.
        LockBellijst(bFac.facnr, BUFFER bBel).
        IF AVAILABLE bBel THEN DELETE bBel.
        DELETE bFac.
    END METHOD.

    METHOD PUBLIC JsonObject GetProformas(INPUT piKlnr AS INTEGER):
        DEFINE BUFFER bProf FOR proforma.
        DEFINE BUFFER bLijn FOR proflijn.
        DEFINE VARIABLE aItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        aItems = NEW JsonArray().
        FOR EACH bProf NO-LOCK WHERE bProf.klnr EQ piKlnr AND bProf.factuur EQ 0
            AND bProf.stempel NE "O":u AND bProf.stempel NE "D":u BY bProf.facnr DESCENDING:
            IF NOT CAN-FIND(FIRST bLijn WHERE bLijn.facnr EQ bProf.facnr AND bLijn.type EQ "P":u
                AND bLijn.paknr GT 0) THEN NEXT.
            oItem = NEW JsonObject().
            oItem:Add("facnr":u, bProf.facnr).
            oItem:Add("datum":u, bProf.datum).
            oItem:Add("referte":u, bProf.u-ref).
            oItem:Add("totaal":u, bProf.totaal).
            oItem:Add("munt":u, bProf.munt).
            aItems:Add(oItem).
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, aItems).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject Converteer(INPUT poBody AS JsonObject):
        DEFINE BUFFER bProf FOR proforma.
        DEFINE BUFFER bProfLijn FOR proflijn.
        DEFINE BUFFER bFac FOR factuur.
        DEFINE BUFFER bPak FOR pakbon.
        DEFINE BUFFER bPakLijn FOR paklijn.
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bBel FOR bellijst.
        DEFINE BUFFER bVs FOR voorschot.
        DEFINE BUFFER bVsScan FOR voorschot.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE VARIABLE iProf AS INTEGER NO-UNDO.
        DEFINE VARIABLE iDoc AS INTEGER NO-UNDO.

        RequireWritesEnabled().
        iProf = poBody:GetInteger("proformanr":u).
        EMPTY TEMP-TABLE ttKop.
        EMPTY TEMP-TABLE ttLijn.
        DO TRANSACTION:
            FIND FIRST bSys NO-LOCK NO-ERROR.
            IF NOT AVAILABLE bSys OR NOT bSys.swProforma THEN
                UNDO, THROW NEW AppError("Proforma is niet actief voor deze installatie.":u, 409).
            FIND bProf WHERE bProf.facnr EQ iProf EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bProf THEN
                UNDO, THROW NEW AppError("Proforma is in gebruik.":u, 409).
            IF NOT AVAILABLE bProf THEN
                UNDO, THROW NEW AppError("Proforma niet gevonden.":u, 404).
            IF bProf.factuur NE 0 OR LOOKUP(bProf.stempel, "O,D":u) GT 0 OR NOT bProf.type THEN
                UNDO, THROW NEW AppError("Proforma kan niet worden omgezet.":u, 409).
            IF bProf.plaatsing THEN
                UNDO, THROW NEW AppError("Proforma met plaatsing vereist omzetting in V12.":u, 409).
            FOR EACH bProfLijn NO-LOCK WHERE bProfLijn.facnr EQ iProf BY bProfLijn.paknr BY bProfLijn.plijnnr:
                IF bProfLijn.type NE "P":u OR bProfLijn.paknr LE 0 THEN
                    UNDO, THROW NEW AppError("Proforma bevat regels buiten de pakbonketen.":u, 409).
                FIND bPak WHERE bPak.paknr EQ bProfLijn.paknr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF NOT AVAILABLE bPak OR NOT bPak.validatie OR bPak.klnr NE bProf.klnr
                    OR NOT bPak.swProforma OR bPak.facnr NE iProf THEN
                    UNDO, THROW NEW AppError("Proforma heeft geen actuele pakbonkoppeling.":u, 409).
                FIND bPakLijn WHERE bPakLijn.paknr EQ bPak.paknr AND bPakLijn.lijnnr EQ bProfLijn.plijnnr
                    SHARE-LOCK NO-WAIT NO-ERROR.
                IF NOT AVAILABLE bPakLijn OR bPakLijn.bonnr NE bProfLijn.bonnr
                    OR bPakLijn.blijnnr NE bProfLijn.blijnnr OR bPakLijn.artnr NE bProfLijn.artnr THEN
                    UNDO, THROW NEW AppError("Een bronregel is gewijzigd of in gebruik.":u, 409).
                CREATE ttLijn.
                BUFFER-COPY bProfLijn EXCEPT facnr TO ttLijn ASSIGN ttLijn.facnr = 0 ttLijn.fac-datum = TODAY
                    ttLijn.bronGroep = bPakLijn.groepnr.
            END.
            IF NOT CAN-FIND(FIRST ttLijn) THEN
                UNDO, THROW NEW AppError("Proforma heeft geen pakbonregels.":u, 409).
            iDoc = VolgendFactuurnummer().
            CREATE ttKop.
            BUFFER-COPY bProf EXCEPT facnr TO ttKop ASSIGN ttKop.facnr = iDoc ttKop.datum = TODAY
                ttKop.stempel = "O":u ttKop.swBetaald = FALSE ttKop.boekhouding = FALSE ttKop.bdatum = ?
                ttKop.vervaldat = IF bProf.vervaldat EQ ? THEN TODAY ELSE MAXIMUM(TODAY, bProf.vervaldat).
            SchrijfFactuur(BUFFER bFac).
            FOR EACH ttLijn BREAK BY ttLijn.paknr:
                IF NOT FIRST-OF(ttLijn.paknr) THEN NEXT.
                FIND bPak WHERE bPak.paknr EQ ttLijn.paknr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF NOT AVAILABLE bPak THEN
                    UNDO, THROW NEW AppError("Pakbon gewijzigd of in gebruik.":u, 409).
                ASSIGN bPak.facnr = iDoc bPak.swProforma = FALSE.
            END.
            FOR EACH ttLijn WHERE ttLijn.bonnr GT 0 BREAK BY ttLijn.bonnr:
                IF NOT FIRST-OF(ttLijn.bonnr) THEN NEXT.
                FIND bBon WHERE bBon.bonnr EQ ttLijn.bonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF NOT AVAILABLE bBon OR bBon.klnr NE bProf.klnr OR NOT bBon.swProforma OR bBon.facnr NE iProf THEN
                    UNDO, THROW NEW AppError("Orderkoppeling gewijzigd of in gebruik.":u, 409).
                ASSIGN bBon.facnr = iDoc bBon.swProforma = FALSE.
            END.
            FOR EACH bVsScan NO-LOCK WHERE bVsScan.klnr EQ bProf.klnr
                AND bVsScan.swProforma AND bVsScan.facnr EQ iProf BY bVsScan.lijnnr:
                FIND bVs WHERE ROWID(bVs) EQ ROWID(bVsScan) EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF NOT AVAILABLE bVs OR NOT bVs.swProforma OR bVs.facnr NE iProf THEN
                    UNDO, THROW NEW AppError("Voorschot gewijzigd of in gebruik.":u, 409).
                ASSIGN bVs.swProforma = FALSE bVs.facnr = iDoc.
            END.
            FIND bBel WHERE bBel.swProforma AND bBel.facnr EQ iProf EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bBel THEN
                UNDO, THROW NEW AppError("Bellijst is in gebruik.":u, 409).
            IF AVAILABLE bBel THEN ASSIGN bBel.facnr = iDoc bBel.swProforma = FALSE.
            ASSIGN bProf.factuur = iDoc bProf.stempel = "D":u.
        END.
        RETURN Resultaat(iDoc, "O":u, FALSE).

        CATCH oJsonError AS Progress.Json.JsonError:
            UNDO, THROW NEW AppError("Ongeldig proformanummer.":u, 400).
        END CATCH.
        CATCH oDbError AS Progress.Lang.SysError:
            IF oDbError:GetMessageNum(1) EQ 132 THEN
                UNDO, THROW NEW AppError("Factuurnummer is in gebruik. Probeer opnieuw.":u, 409).
            UNDO, THROW oDbError.
        END CATCH.
    END METHOD.

END CLASS.
