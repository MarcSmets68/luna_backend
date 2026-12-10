USING Progress.Lang.*.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.ProductieEtiketBE:

    METHOD PRIVATE CHARACTER SafeChar(INPUT pcValue AS CHARACTER):
        IF pcValue EQ ? THEN RETURN "":u.
        RETURN TRIM(pcValue).
    END METHOD.

    METHOD PRIVATE CHARACTER StripDecorators(INPUT pcValue AS CHARACTER):
        DEFINE VARIABLE cText AS CHARACTER NO-UNDO.
        cText = SafeChar(pcValue).
        IF LENGTH(cText) GE 4 AND SUBSTRING(cText, 1, 2) EQ "* ":u AND SUBSTRING(cText, LENGTH(cText) - 1, 2) EQ " *":u THEN
            RETURN TRIM(SUBSTRING(cText, 3, LENGTH(cText) - 4)).
        IF LENGTH(cText) GT 4 AND SUBSTRING(cText, 1, 1) EQ "*":u AND SUBSTRING(cText, LENGTH(cText), 1) EQ "*":u THEN
            RETURN TRIM(SUBSTRING(cText, 2, LENGTH(cText) - 2)).
        RETURN cText.
    END METHOD.

    METHOD PRIVATE CHARACTER FormatDateIso(INPUT pdDate AS DATE):
        IF pdDate EQ ? THEN RETURN "":u.
        RETURN STRING(YEAR(pdDate), "9999":u) + "-":u
            + STRING(MONTH(pdDate), "99":u) + "-":u
            + STRING(DAY(pdDate), "99":u).
    END METHOD.

    METHOD PRIVATE CHARACTER FormatDateEu(INPUT pdDate AS DATE):
        IF pdDate EQ ? THEN RETURN "":u.
        RETURN STRING(DAY(pdDate), "99":u) + "/":u
            + STRING(MONTH(pdDate), "99":u) + "/":u
            + STRING(YEAR(pdDate), "9999":u).
    END METHOD.

    METHOD PRIVATE CHARACTER FormatDateCompact(INPUT pdDate AS DATE):
        IF pdDate EQ ? THEN RETURN "":u.
        RETURN STRING(YEAR(pdDate), "9999":u)
            + STRING(MONTH(pdDate), "99":u)
            + STRING(DAY(pdDate), "99":u).
    END METHOD.

    METHOD PRIVATE CHARACTER FormatBonGroepDisplay(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER):
        RETURN STRING(piBonnr, "9999999":u) + "-":u + STRING(piGroepnr, "999":u).
    END METHOD.

    METHOD PRIVATE CHARACTER FormatBonGroepBarcode(INPUT pcPrefix AS CHARACTER, INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER):
        RETURN pcPrefix + STRING(piBonnr, "9999999":u) + "-":u + STRING(piGroepnr, "999":u).
    END METHOD.

    METHOD PRIVATE CHARACTER ResolveSubRef(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER):
        DEFINE BUFFER bLed FOR bon_led.
        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 0
            AND bLed.lijnnr EQ 1 NO-ERROR.
        IF AVAILABLE bLed THEN RETURN StripDecorators(bLed.opm).
        RETURN "":u.
    END METHOD.

    METHOD PRIVATE CHARACTER ResolveProfielCode(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER):
        DEFINE BUFFER bLed FOR bon_led.
        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 1 NO-ERROR.
        IF AVAILABLE bLed THEN RETURN SafeChar(bLed.artnr).
        RETURN "":u.
    END METHOD.

    METHOD PRIVATE CHARACTER ResolveProfielOmschrijving(INPUT pcProfielArtnr AS CHARACTER):
        DEFINE BUFFER bArt FOR artikel.
        IF pcProfielArtnr EQ "":u THEN RETURN "":u.
        FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ pcProfielArtnr NO-ERROR.
        IF AVAILABLE bArt THEN RETURN SafeChar(bArt.omschr-n).
        RETURN "":u.
    END METHOD.

    METHOD PRIVATE CHARACTER ResolveProfielKleur(INPUT pcProfielArtnr AS CHARACTER):
        DEFINE BUFFER bProf FOR art_profiel.
        DEFINE BUFFER bKleur FOR led_profkleur.
        IF pcProfielArtnr EQ "":u THEN RETURN "":u.
        FIND FIRST bProf NO-LOCK WHERE bProf.artnr EQ pcProfielArtnr NO-ERROR.
        IF NOT AVAILABLE bProf THEN RETURN "":u.
        FIND FIRST bKleur NO-LOCK WHERE bKleur.kode EQ bProf.kleur NO-ERROR.
        IF AVAILABLE bKleur THEN RETURN SafeChar(bKleur.omschr).
        RETURN SafeChar(bProf.kleur).
    END METHOD.

    METHOD PRIVATE DECIMAL ResolveLiveVoorraad(INPUT pcArtnr AS CHARACTER):
        DEFINE BUFFER bArt FOR artikel.
        IF pcArtnr EQ "":u THEN RETURN 0.
        FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ pcArtnr NO-ERROR.
        IF AVAILABLE bArt AND bArt.aantal NE ? THEN RETURN bArt.aantal.
        RETURN 0.
    END METHOD.

    METHOD PRIVATE DECIMAL ResolveLiveGereserveerd(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER, INPUT pcArtnr AS CHARACTER):
        DEFINE BUFFER bLijn FOR bonlijn.
        DEFINE VARIABLE dTotaal AS DECIMAL NO-UNDO INITIAL 0.
        IF pcArtnr EQ "":u THEN RETURN 0.
        FOR EACH bLijn NO-LOCK WHERE bLijn.bonnr EQ piBonnr
                AND bLijn.groepnr EQ piGroepnr
                AND bLijn.artnr EQ pcArtnr:
            IF bLijn.gereserv NE ? THEN dTotaal = dTotaal + bLijn.gereserv.
        END.
        RETURN dTotaal.
    END METHOD.

    METHOD PRIVATE CHARACTER ResolveKleurSpecial(INPUT pcKode AS CHARACTER):
        DEFINE BUFFER bSoort FOR led_kleursoort.
        DEFINE BUFFER bSp FOR led_sp.
        DEFINE BUFFER bSc FOR led_sc.
        DEFINE BUFFER bAfw FOR led_kleurafwerking.
        DEFINE BUFFER bLak FOR led_laktechniek.
        DEFINE VARIABLE cParts AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSoort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKleur AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cAfw AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cLak AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOut AS CHARACTER NO-UNDO.

        cParts = SafeChar(pcKode).
        IF cParts EQ "":u OR NUM-ENTRIES(cParts, ".":u) LT 2 THEN RETURN cParts.

        cSoort = ENTRY(1, cParts, ".":u).
        cKleur = ENTRY(2, cParts, ".":u).
        IF NUM-ENTRIES(cParts, ".":u) GE 3 THEN cAfw = ENTRY(3, cParts, ".":u).
        IF NUM-ENTRIES(cParts, ".":u) GE 4 THEN cLak = ENTRY(4, cParts, ".":u).

        FIND FIRST bSoort NO-LOCK WHERE bSoort.kode EQ cSoort NO-ERROR.
        cOut = IF AVAILABLE bSoort THEN SafeChar(bSoort.omschr) ELSE cSoort.

        IF cSoort EQ "SP":u THEN DO:
            FIND FIRST bSp NO-LOCK WHERE bSp.kode EQ cKleur NO-ERROR.
            IF AVAILABLE bSp THEN cOut = cOut + " ":u + SafeChar(bSp.omschrijving).
            ELSE cOut = cOut + " ":u + cKleur.
        END.
        ELSE IF cSoort EQ "SC":u THEN DO:
            FIND FIRST bSc NO-LOCK WHERE bSc.kleurkode EQ cKleur NO-ERROR.
            IF AVAILABLE bSc THEN cOut = cOut + " ":u + SafeChar(bSc.omschrijving).
            ELSE cOut = cOut + " ":u + cKleur.
        END.
        ELSE cOut = cOut + " ":u + cKleur.

        IF cAfw NE "":u THEN DO:
            FIND FIRST bAfw NO-LOCK WHERE bAfw.kode EQ cAfw NO-ERROR.
            IF AVAILABLE bAfw THEN cOut = cOut + " ":u + SafeChar(bAfw.omschr).
        END.
        IF cLak NE "":u THEN DO:
            FIND FIRST bLak NO-LOCK WHERE bLak.kode EQ cLak NO-ERROR.
            IF AVAILABLE bLak THEN cOut = cOut + " ":u + SafeChar(bLak.omschr).
        END.
        RETURN TRIM(cOut).
    END METHOD.

    METHOD PRIVATE CHARACTER ResolveSiktaOmschrijving(INPUT pcArtnr AS CHARACTER, INPUT pcKleurKodes AS CHARACTER, INPUT pcFallback AS CHARACTER):
        DEFINE BUFFER bSpotArt FOR siktaspot_artikel.
        DEFINE BUFFER bSpot FOR siktaspot.
        DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cRest AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOmschr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cCode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSpec AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cIp AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iIdx AS INTEGER NO-UNDO.

        IF pcArtnr EQ "":u OR NUM-ENTRIES(pcArtnr, ".":u) LT 3 THEN RETURN pcFallback.
        cType = ENTRY(1, pcArtnr, ".":u) + ".":u + ENTRY(2, pcArtnr, ".":u).
        cRest = ENTRY(3, pcArtnr, ".":u).

        FIND FIRST bSpotArt NO-LOCK WHERE bSpotArt.categorie EQ "Type":u
            AND bSpotArt.type EQ cType NO-ERROR.
        IF NOT AVAILABLE bSpotArt THEN RETURN pcFallback.
        cOmschr = SafeChar(bSpotArt.omschr).

        /* IP-waarde (bv. positie 1..2 van cRest indien bekend in siktaspot) */
        IF LENGTH(cRest) GE 2 THEN DO:
            cIp = SUBSTRING(cRest, 1, 2).
            FIND FIRST bSpot NO-LOCK WHERE bSpot.categorie EQ "IP":u
                AND bSpot.waarde EQ cIp NO-ERROR.
            IF AVAILABLE bSpot THEN
                cOmschr = REPLACE(cOmschr, "#IP#":u, SafeChar(bSpot.omschr)).
        END.

        /* Eventuele speciale kleurkodes (#Color#) */
        IF pcKleurKodes NE "":u THEN DO:
            cSpec = "":u.
            DO iIdx = 1 TO NUM-ENTRIES(pcKleurKodes, "|":u):
                cCode = TRIM(ENTRY(iIdx, pcKleurKodes, "|":u)).
                IF cCode NE "":u THEN
                    cSpec = cSpec + (IF cSpec NE "":u THEN " / ":u ELSE "":u) + ResolveKleurSpecial(cCode).
            END.
            IF cSpec NE "":u THEN
                cOmschr = REPLACE(cOmschr, "#Color#":u, cSpec).
        END.

        IF INDEX(cOmschr, "#":u) GT 0 AND pcFallback NE "":u THEN RETURN pcFallback.
        RETURN TRIM(cOmschr).
    END METHOD.

    METHOD PRIVATE JsonObject ResolveBonHeader(INPUT piBonnr AS INTEGER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE VARIABLE oBon AS JsonObject NO-UNDO.
        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).
        oBon = NEW JsonObject().
        oBon:Add("bonnr":u, bBon.bonnr).
        oBon:Add("klant":u, SafeChar(bBon.naam)).
        oBon:Add("klantnr":u, bBon.klnr).
        oBon:Add("referentie":u, SafeChar(bBon.u-ref)).
        oBon:Add("locatie":u, SafeChar(bBon.magazijn)).
        oBon:Add("datum":u, FormatDateEu(bBon.datum)).
        oBon:Add("levDatum":u, FormatDateEu(bBon.lev-dat)).
        oBon:Add("vertegenwoordiger":u, SafeChar(bBon.vrtgw)).
        oBon:Add("transport":u, SafeChar(bBon.transport)).
        oBon:Add("plaatsingWijze":u, SafeChar(bBon.plaatsing-wijze)).
        oBon:Add("plaatsingPrijs":u, SafeChar(bBon.plaatsing-prijs)).
        RETURN oBon.
    END METHOD.

    METHOD PRIVATE INTEGER FindSpotBonlijn(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER, INPUT piLijnnr AS INTEGER):
        DEFINE BUFFER bLijn FOR bonlijn.
        DEFINE BUFFER bArt FOR artikel.
        DEFINE BUFFER bSpotType FOR siktaspot.
        DEFINE VARIABLE iFallback AS INTEGER NO-UNDO INITIAL 0.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKenmerk AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lIsSpot AS LOGICAL NO-UNDO.

        IF piLijnnr GT 0 THEN DO:
            FIND FIRST bLijn NO-LOCK WHERE bLijn.bonnr EQ piBonnr
                AND bLijn.groepnr EQ piGroepnr
                AND bLijn.lijnnr EQ piLijnnr NO-ERROR.
            IF AVAILABLE bLijn THEN RETURN bLijn.lijnnr.
            RETURN 0.
        END.

        FOR EACH bLijn NO-LOCK WHERE bLijn.bonnr EQ piBonnr
                AND bLijn.groepnr EQ piGroepnr
                AND bLijn.artnr NE "":u
            BY bLijn.lijnnr:
            cArtnr = SafeChar(bLijn.artnr).
            cKenmerk = "":u.
            lIsSpot = FALSE.
            FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ cArtnr NO-ERROR.
            IF AVAILABLE bArt THEN DO:
                cKenmerk = CAPS(SafeChar(bArt.led-kenmerk)).
                IF LOOKUP(cKenmerk, "SIKTA,FUR,PENTAN":u) GT 0 THEN lIsSpot = TRUE.
            END.
            IF NOT lIsSpot AND (cArtnr BEGINS "NOMALED.FUR":u OR cArtnr BEGINS "NOMALED.PENTAN":u OR cArtnr BEGINS "SIKTA":u) THEN
                lIsSpot = TRUE.
            IF NOT lIsSpot AND CAN-FIND(FIRST bSpotType NO-LOCK WHERE bSpotType.categorie EQ "Type":u
                AND bSpotType.waarde NE "":u AND cArtnr BEGINS bSpotType.waarde) THEN
                lIsSpot = TRUE.
            IF lIsSpot THEN DO:
                IF AVAILABLE bArt AND CAPS(SafeChar(bArt.led-type)) EQ "SPOT":u THEN RETURN bLijn.lijnnr.
                IF iFallback EQ 0 THEN iFallback = bLijn.lijnnr.
            END.
        END.
        RETURN iFallback.
    END METHOD.

    METHOD PRIVATE CHARACTER ResolveSpotType(INPUT pcSpotType AS CHARACTER, INPUT pcArtnr AS CHARACTER):
        DEFINE BUFFER bArt FOR artikel.
        DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
        cType = CAPS(SafeChar(pcSpotType)).
        IF cType NE "":u THEN RETURN cType.
        IF pcArtnr BEGINS "NOMALED.FUR":u THEN RETURN "FUR":u.
        IF pcArtnr BEGINS "NOMALED.PENTAN":u THEN RETURN "PENTAN":u.
        FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ pcArtnr NO-ERROR.
        IF AVAILABLE bArt THEN DO:
            IF CAPS(SafeChar(bArt.led-kenmerk)) EQ "FUR":u THEN RETURN "FUR":u.
            IF CAPS(SafeChar(bArt.led-kenmerk)) EQ "PENTAN":u THEN RETURN "PENTAN":u.
        END.
        RETURN "SIKTA":u.
    END METHOD.

    METHOD PUBLIC JsonObject GetEtiket(
        INPUT pcSoort AS CHARACTER,
        INPUT piBonnr AS INTEGER,
        INPUT piGroepnr AS INTEGER,
        INPUT piLijnnr AS INTEGER,
        INPUT pcActor AS CHARACTER,
        INPUT pcSpotType AS CHARACTER,
        INPUT piAantal AS INTEGER):

        CASE CAPS(SafeChar(pcSoort)):
            WHEN "LED":u THEN RETURN GetLedEtiket(piBonnr, piGroepnr).
            WHEN "CE":u THEN RETURN GetCeEtiket(piBonnr, piGroepnr).
            WHEN "SPOT-CE":u THEN RETURN GetSpotCeEtiket(piBonnr, piGroepnr, piLijnnr, pcSpotType).
            WHEN "QC":u THEN RETURN GetQcEtiket(piBonnr, piGroepnr, pcActor).
            WHEN "SIKTA":u THEN RETURN GetSiktaEtiket(piBonnr, piGroepnr, piLijnnr).
            WHEN "BOX":u THEN RETURN GetBoxEtiket(piBonnr, piGroepnr).
            WHEN "SPOT-BOX":u THEN RETURN GetSpotBoxEtiket(piBonnr, piGroepnr, piLijnnr, pcSpotType).
            WHEN "TEKENING":u THEN RETURN GetTekeningEtiket(piBonnr, piGroepnr).
            WHEN "PREPRODUCTIE":u THEN RETURN GetPreProductieEtiket(piBonnr, piGroepnr, piAantal).
            WHEN "ZAAGBON":u THEN RETURN GetZaagbon(piBonnr, piGroepnr).
            WHEN "MONTAGEBON":u THEN RETURN GetMontagebon(piBonnr, piGroepnr).
            OTHERWISE UNDO, THROW NEW AppError("Onbekende etikettensoort: ":u + SafeChar(pcSoort), 400).
        END CASE.
    END METHOD.

    /* 1. EtiketLed.p (DYMO 101x54 mm) */
    METHOD PUBLIC JsonObject GetLedEtiket(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bLed FOR bon_led.
        DEFINE BUFFER bStrip FOR bon_led.
        DEFINE BUFFER bArtLed FOR art_led.
        DEFINE BUFFER bProf FOR art_profiel.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE cSubRef AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cProfielArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cProfielType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSturing AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKleur AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iSpanning AS INTEGER NO-UNDO.
        DEFINE VARIABLE dVermogenPerMeter AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iVolgnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iIdx AS INTEGER NO-UNDO.
        DEFINE VARIABLE iAantal AS INTEGER NO-UNDO.

        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).

        cSubRef = ResolveSubRef(piBonnr, piGroepnr).
        cProfielArtnr = ResolveProfielCode(piBonnr, piGroepnr).
        FIND FIRST bProf NO-LOCK WHERE bProf.artnr EQ cProfielArtnr NO-ERROR.
        cProfielType = IF AVAILABLE bProf THEN SafeChar(bProf.profieltype) ELSE cProfielArtnr.

        FIND FIRST bStrip NO-LOCK WHERE bStrip.bonnr EQ piBonnr
            AND bStrip.groepnr EQ piGroepnr
            AND bStrip.led_lijn EQ 6
            AND bStrip.lijnnr GT 0 NO-ERROR.
        IF AVAILABLE bStrip THEN DO:
            FIND FIRST bArtLed NO-LOCK WHERE bArtLed.artnr EQ bStrip.artnr NO-ERROR.
            IF AVAILABLE bArtLed THEN DO:
                cSturing = SafeChar(bArtLed.led-sturing).
                cKleur = SafeChar(bArtLed.lichtkleur).
                iSpanning = IF bArtLed.led-spanning NE ? THEN bArtLed.led-spanning ELSE 24.
                dVermogenPerMeter = IF bArtLed.led-vermogen NE ? THEN bArtLed.led-vermogen ELSE 0.
            END.
        END.
        IF cSturing EQ "":u THEN cSturing = "Mono":u.
        IF iSpanning EQ 0 THEN iSpanning = 24.

        oItems = NEW JsonArray().
        iVolgnr = 0.
        FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
                AND bLed.groepnr EQ piGroepnr
                AND bLed.led_lijn EQ 3
                AND bLed.lijnnr GT 0
            BY bLed.lijnnr:
            iAantal = IF bLed.aantal NE ? AND bLed.aantal GT 0 THEN bLed.aantal ELSE 1.
            DO iIdx = 1 TO iAantal:
                iVolgnr = iVolgnr + 1.
                oItem = NEW JsonObject().
                oItem:Add("volgnr":u, iVolgnr).
                oItem:Add("productienummer":u, STRING(piBonnr) + "-":u + STRING(piGroepnr) + "-":u + STRING(iVolgnr)).
                oItem:Add("lijnnr":u, bLed.lijnnr).
                oItem:Add("lengte":u, IF bLed.lengte NE ? THEN bLed.lengte ELSE 0).
                oItem:Add("vermogen":u, ROUND((IF bLed.lengte NE ? THEN bLed.lengte ELSE 0) * dVermogenPerMeter, 2)).
                oItem:Add("sturing":u, cSturing).
                oItem:Add("kleur":u, cKleur).
                oItem:Add("spanning":u, iSpanning).
                oItem:Add("profieltype":u, cProfielType).
                oItem:Add("opgeslagenSerienummer":u, SafeChar(bLed.opm)).
                oItems:Add(oItem).
            END.
        END.

        oResult = NEW JsonObject().
        oResult:Add("soort":u, "led":u).
        oResult:Add("formaat":u, "DYMO_101x54":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("bonnr":u, bBon.bonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("klant":u, SafeChar(bBon.naam)).
        oResult:Add("referentie":u, SafeChar(bBon.u-ref)).
        oResult:Add("subreferentie":u, cSubRef).
        oResult:Add("profiel":u, cProfielArtnr).
        oResult:Add("profieltype":u, cProfielType).
        oResult:Add("etiketten":u, oItems).
        RETURN oResult.
    END METHOD.

    /* 2. EtiketCE.p (GoDex 100x10 mm) */
    METHOD PUBLIC JsonObject GetCeEtiket(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bLed FOR bon_led.
        DEFINE BUFFER bStrip FOR bon_led.
        DEFINE BUFFER bProf FOR art_profiel.
        DEFINE BUFFER bArtLed FOR art_led.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE cProfielArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lCeLabel AS LOGICAL NO-UNDO INITIAL TRUE.
        DEFINE VARIABLE lVoedingInProfiel AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lGeenCe AS LOGICAL NO-UNDO.
        DEFINE VARIABLE cKleur AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cCri AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dVermogenPerMeter AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotVermogen AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iVolgnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iIdx AS INTEGER NO-UNDO.
        DEFINE VARIABLE iAantal AS INTEGER NO-UNDO.

        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).

        cProfielArtnr = ResolveProfielCode(piBonnr, piGroepnr).
        FIND FIRST bProf NO-LOCK WHERE bProf.artnr EQ cProfielArtnr NO-ERROR.
        IF AVAILABLE bProf THEN lCeLabel = bProf.CElabel.

        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 11
            AND bLed.lijnnr GE 100
            AND bLed.switch1 NO-ERROR.
        lVoedingInProfiel = AVAILABLE bLed.

        FIND FIRST bStrip NO-LOCK WHERE bStrip.bonnr EQ piBonnr
            AND bStrip.groepnr EQ piGroepnr
            AND bStrip.led_lijn EQ 6
            AND bStrip.lijnnr GT 0 NO-ERROR.
        IF AVAILABLE bStrip THEN DO:
            FIND FIRST bArtLed NO-LOCK WHERE bArtLed.artnr EQ bStrip.artnr NO-ERROR.
            IF AVAILABLE bArtLed THEN DO:
                cKleur = SafeChar(bArtLed.lichtkleur).
                cCri = SafeChar(bArtLed.cri).
                dVermogenPerMeter = IF bArtLed.led-vermogen NE ? THEN bArtLed.led-vermogen ELSE 0.
            END.
        END.
        lGeenCe = (cKleur EQ "":u AND dVermogenPerMeter EQ 0).

        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 0
            AND bLed.lijnnr EQ 45 NO-ERROR.
        IF AVAILABLE bLed AND bLed.lengte NE ? THEN dTotVermogen = bLed.lengte.

        oItems = NEW JsonArray().
        iVolgnr = 0.
        FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
                AND bLed.groepnr EQ piGroepnr
                AND bLed.led_lijn EQ 3
                AND bLed.lijnnr GT 0
            BY bLed.lijnnr:
            iAantal = IF bLed.aantal NE ? AND bLed.aantal GT 0 THEN bLed.aantal ELSE 1.
            DO iIdx = 1 TO iAantal:
                iVolgnr = iVolgnr + 1.
                oItem = NEW JsonObject().
                oItem:Add("volgnr":u, iVolgnr).
                oItem:Add("barcode":u, STRING(piBonnr) + "-":u + STRING(piGroepnr)).
                oItem:Add("serienummerTekst":u, "*":u + STRING(piBonnr) + "-":u + STRING(piGroepnr) + "-":u + STRING(iVolgnr) + "*":u).
                oItem:Add("datum":u, FormatDateEu(TODAY)).
                oItem:Add("vermogen":u, IF dVermogenPerMeter GT 0 AND bLed.lengte NE ? THEN ROUND(bLed.lengte * dVermogenPerMeter, 2) ELSE dTotVermogen).
                oItem:Add("voedingInProfiel":u, lVoedingInProfiel).
                oItem:Add("zonderVoeding":u, NOT lVoedingInProfiel).
                oItem:Add("geenCeGegevens":u, lGeenCe).
                oItem:Add("kleur":u, cKleur).
                oItem:Add("cri":u, cCri).
                oItem:Add("website":u, "www.NOMALED.be":u).
                oItems:Add(oItem).
            END.
        END.

        oResult = NEW JsonObject().
        oResult:Add("soort":u, "ce":u).
        oResult:Add("formaat":u, "GODEX_100x10":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("bonnr":u, bBon.bonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("profiel":u, cProfielArtnr).
        oResult:Add("ceLabelActief":u, lCeLabel).
        oResult:Add("etiketten":u, oItems).
        RETURN oResult.
    END METHOD.

    /* 3. EtiketSpotCE.p (GoDex 100x10 mm) */
    METHOD PUBLIC JsonObject GetSpotCeEtiket(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER, INPUT piLijnnr AS INTEGER, INPUT pcSpotType AS CHARACTER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bLijn FOR bonlijn.
        DEFINE BUFFER bArt FOR artikel.
        DEFINE BUFFER bSpot FOR siktaspot.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cCode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cIp AS CHARACTER NO-UNDO INITIAL "IP20":u.
        DEFINE VARIABLE cCri AS CHARACTER NO-UNDO INITIAL "CRI90+":u.
        DEFINE VARIABLE cKleur AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cVermogen AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cStroom AS CHARACTER NO-UNDO INITIAL "350mA CC":u.
        DEFINE VARIABLE lVierDraads AS LOGICAL NO-UNDO.
        DEFINE VARIABLE iSubGroep AS INTEGER NO-UNDO.
        DEFINE VARIABLE iAantal AS INTEGER NO-UNDO INITIAL 1.
        DEFINE VARIABLE iFoundLijn AS INTEGER NO-UNDO.
        DEFINE VARIABLE cLed AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cLedCode AS CHARACTER NO-UNDO.

        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).

        iFoundLijn = FindSpotBonlijn(piBonnr, piGroepnr, piLijnnr).
        IF iFoundLijn LE 0 THEN
            UNDO, THROW NEW AppError("Spot-bonlijn niet gevonden in groep ":u + STRING(piGroepnr) + " op bon ":u + STRING(piBonnr) + ".":u, 404).
        FIND FIRST bLijn NO-LOCK WHERE bLijn.bonnr EQ piBonnr
            AND bLijn.groepnr EQ piGroepnr
            AND bLijn.lijnnr EQ iFoundLijn NO-ERROR.
        IF NOT AVAILABLE bLijn THEN
            UNDO, THROW NEW AppError("Bonlijn niet gevonden op bon ":u + STRING(piBonnr) + ".":u, 404).

        cArtnr = SafeChar(bLijn.artnr).
        cType = ResolveSpotType(pcSpotType, cArtnr).
        iSubGroep = IF bLijn.subgroepnr NE ? AND bLijn.subgroepnr GT 0 THEN bLijn.subgroepnr ELSE piGroepnr.
        IF bLijn.aantal NE ? AND bLijn.aantal GT 0 THEN iAantal = INTEGER(ROUND(bLijn.aantal, 0)).

        /* V12 EtiketSpotCE.p mapping voor IP, CRI, lichtkleur, vermogen en stroom */
        IF cType EQ "SIKTA":u THEN DO:
            IF LENGTH(cArtnr) GE 8 THEN DO:
                cLed = SUBSTRING(cArtnr, 6, 3).
                cIp = IF SUBSTRING(cLed, 1, 1) EQ "1":u THEN "IP20":u ELSE "IP40":u.
                cLedCode = SUBSTRING(cLed, 2, 2).
                CASE cLedCode:
                    WHEN "02":u THEN ASSIGN cCri = "CRI97":u cKleur = "2700K":u cVermogen = "6,4W":u cStroom = "350mA CC":u.
                    WHEN "03":u THEN ASSIGN cCri = "CRI97":u cKleur = "3000K":u cVermogen = "6,4W":u cStroom = "350mA CC":u.
                    WHEN "04":u THEN ASSIGN cCri = "CRI97":u cKleur = "4000K":u cVermogen = "6,4W":u cStroom = "350mA CC":u.
                    WHEN "12":u THEN ASSIGN cCri = "CRI97":u cKleur = "2700K":u cVermogen = "8,8W":u cStroom = "500mA CC":u.
                    WHEN "13":u THEN ASSIGN cCri = "CRI97":u cKleur = "3000K":u cVermogen = "8,8W":u cStroom = "500mA CC":u.
                    WHEN "14":u THEN ASSIGN cCri = "CRI97":u cKleur = "4000K":u cVermogen = "8,8W":u cStroom = "500mA CC":u.
                    WHEN "70":u THEN ASSIGN cCri = "CRI90+":u cKleur = "3000K-1800K":u cVermogen = "6W":u cStroom = "350mA CC":u.
                    WHEN "71":u THEN ASSIGN cCri = "CRI95+":u cKleur = "2700K-1800K":u cVermogen = "6W":u cStroom = "350mA CC":u.
                    WHEN "80":u THEN ASSIGN cCri = "CRI98":u cKleur = "1800K-4000K":u cVermogen = "9,1W":u cStroom = "500mA CC":u lVierDraads = TRUE.
                    WHEN "90":u THEN ASSIGN cCri = "CRI98":u cKleur = "2700K-6500K":u cVermogen = "9,1W":u cStroom = "500mA CC":u lVierDraads = TRUE.
                END CASE.
            END.
            IF cVermogen EQ "":u THEN DO:
                IF NUM-ENTRIES(cArtnr, ".":u) GE 3 THEN DO:
                    cCode = ENTRY(3, cArtnr, ".":u).
                    IF LENGTH(cCode) GE 2 THEN DO:
                        FIND FIRST bSpot NO-LOCK WHERE bSpot.categorie EQ "IP":u
                            AND bSpot.waarde EQ SUBSTRING(cCode, 1, 2) NO-ERROR.
                        IF AVAILABLE bSpot THEN cIp = SafeChar(bSpot.omschr).
                    END.
                    IF INDEX(cArtnr, ".80":u) GT 0 OR INDEX(cArtnr, ".90":u) GT 0 THEN
                        ASSIGN cVermogen = "9,1W":u cStroom = "500mA CC":u lVierDraads = TRUE.
                END.
                IF NUM-ENTRIES(cArtnr, ".":u) GE 4 THEN DO:
                    cKleur = ENTRY(4, cArtnr, ".":u).
                    IF cKleur EQ "80":u OR cKleur EQ "90":u THEN lVierDraads = TRUE.
                END.
                FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ cArtnr NO-ERROR.
                IF AVAILABLE bArt AND INDEX(CAPS(bArt.omschr-n), "500MA":u) GT 0 THEN
                    cStroom = "500mA CC":u.
                IF cVermogen EQ "":u THEN cVermogen = IF cStroom BEGINS "500mA":u THEN "8,8W":u ELSE "6,4W":u.
            END.
        END.
        ELSE IF cType EQ "FUR":u THEN DO:
            cIp = "IP20":u.
            cCri = "CRI90+":u.
            cKleur = IF INDEX(cArtnr, "2700":u) GT 0 THEN "2700K":u
                ELSE IF INDEX(cArtnr, "3000":u) GT 0 THEN "3000K":u
                ELSE "":u.
            cVermogen = "1W":u.
            cStroom = "350mA CC":u.
        END.
        ELSE DO:
            IF NUM-ENTRIES(cArtnr, ".":u) GE 3 THEN DO:
                cCode = ENTRY(3, cArtnr, ".":u).
                IF LENGTH(cCode) GE 2 THEN DO:
                    FIND FIRST bSpot NO-LOCK WHERE bSpot.categorie EQ "IP":u
                        AND bSpot.waarde EQ SUBSTRING(cCode, 1, 2) NO-ERROR.
                    IF AVAILABLE bSpot THEN cIp = SafeChar(bSpot.omschr).
                END.
                IF INDEX(cArtnr, ".80":u) GT 0 OR INDEX(cArtnr, ".90":u) GT 0 THEN
                    lVierDraads = TRUE.
            END.
            IF NUM-ENTRIES(cArtnr, ".":u) GE 4 THEN DO:
                cKleur = ENTRY(4, cArtnr, ".":u).
                IF cKleur EQ "80":u OR cKleur EQ "90":u THEN lVierDraads = TRUE.
            END.
            FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ cArtnr NO-ERROR.
            IF AVAILABLE bArt AND INDEX(CAPS(bArt.omschr-n), "500MA":u) GT 0 THEN
                cStroom = "500mA CC":u.
            IF cVermogen EQ "":u THEN cVermogen = "1W":u.
        END.

        oResult = NEW JsonObject().
        oResult:Add("soort":u, "spot-ce":u).
        oResult:Add("formaat":u, "GODEX_100x10":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("bonnr":u, bBon.bonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("subgroepnr":u, iSubGroep).
        oResult:Add("lijnnr":u, bLijn.lijnnr).
        oResult:Add("spotType":u, cType).
        oResult:Add("artnr":u, cArtnr).
        oResult:Add("omschrijving":u, SafeChar(bLijn.omschr)).
        oResult:Add("aantal":u, iAantal).
        oResult:Add("ip":u, cIp).
        oResult:Add("cri":u, cCri).
        oResult:Add("lichtkleur":u, cKleur).
        oResult:Add("vermogen":u, cVermogen).
        oResult:Add("stroom":u, cStroom).
        oResult:Add("vierDraads":u, lVierDraads).
        oResult:Add("datum":u, FormatDateEu(TODAY)).
        oResult:Add("barcode":u, STRING(piBonnr) + "-":u + STRING(iSubGroep)).
        oResult:Add("waarschuwing":u, "Do not connect under voltage":u).
        oResult:Add("website":u, "www.nomaled.be":u).
        RETURN oResult.
    END METHOD.

    /* 4. EtiketQC.p (DYMO 101x54 mm) */
    METHOD PUBLIC JsonObject GetQcEtiket(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER, INPUT pcActor AS CHARACTER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE cProfiel AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSubRef AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cUser AS CHARACTER NO-UNDO.

        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).

        cProfiel = ResolveProfielCode(piBonnr, piGroepnr).
        cSubRef = ResolveSubRef(piBonnr, piGroepnr).
        cUser = IF SafeChar(pcActor) NE "":u THEN SafeChar(pcActor) ELSE "LUNA":u.

        oResult = NEW JsonObject().
        oResult:Add("soort":u, "qc":u).
        oResult:Add("formaat":u, "DYMO_101x54":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("bonnr":u, bBon.bonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("klant":u, SafeChar(bBon.naam)).
        oResult:Add("referentie":u, SafeChar(bBon.u-ref)).
        oResult:Add("subreferentie":u, cSubRef).
        oResult:Add("orderTekst":u, "Order ":u + STRING(bBon.bonnr) + "-":u + STRING(piGroepnr)).
        oResult:Add("profiel":u, cProfiel).
        oResult:Add("gebruikerDatum":u, cUser + "/":u + FormatDateCompact(TODAY)).
        RETURN oResult.
    END METHOD.

    /* 5. EtiketSikta.p (DYMO 101x54 mm) */
    METHOD PUBLIC JsonObject GetSiktaEtiket(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER, INPUT piLijnnr AS INTEGER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bLijn FOR bonlijn.
        DEFINE BUFFER bVolg FOR bonlijn.
        DEFINE BUFFER bArt FOR artikel.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oExtra AS JsonArray NO-UNDO.
        DEFINE VARIABLE cOmschr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iAantal AS INTEGER NO-UNDO INITIAL 1.
        DEFINE VARIABLE iFoundLijn AS INTEGER NO-UNDO.

        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).

        iFoundLijn = FindSpotBonlijn(piBonnr, piGroepnr, piLijnnr).
        IF iFoundLijn LE 0 THEN
            UNDO, THROW NEW AppError("Spot-bonlijn niet gevonden in groep ":u + STRING(piGroepnr) + " op bon ":u + STRING(piBonnr) + ".":u, 404).
        FIND FIRST bLijn NO-LOCK WHERE bLijn.bonnr EQ piBonnr
            AND bLijn.groepnr EQ piGroepnr
            AND bLijn.lijnnr EQ iFoundLijn NO-ERROR.
        IF NOT AVAILABLE bLijn THEN
            UNDO, THROW NEW AppError("Bonlijn niet gevonden op bon ":u + STRING(piBonnr) + ".":u, 404).

        cOmschr = ResolveSiktaOmschrijving(
            SafeChar(bLijn.artnr),
            SafeChar(bLijn.SiktaKleurKodes[1]) + "|":u + SafeChar(bLijn.SiktaKleurKodes[2]) + "|":u + SafeChar(bLijn.SiktaKleurKodes[3]) + "|":u + SafeChar(bLijn.SiktaKleurKodes[4]) + "|":u + SafeChar(bLijn.SiktaKleurKodes[5]),
            SafeChar(bLijn.omschr)).
        IF bLijn.aantal NE ? AND bLijn.aantal GT 0 THEN iAantal = INTEGER(ROUND(bLijn.aantal, 0)).

        oExtra = NEW JsonArray().
        FOR EACH bVolg NO-LOCK WHERE bVolg.bonnr EQ piBonnr
                AND bVolg.lijnnr GT bLijn.lijnnr
            BY bVolg.lijnnr:
            FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bVolg.artnr NO-ERROR.
            IF NOT AVAILABLE bArt OR CAPS(SafeChar(bArt.led-kenmerk)) NE "SIKTA":u THEN LEAVE.
            IF CAPS(SafeChar(bArt.led-type)) EQ "SPOT":u THEN LEAVE.
            oExtra:Add("+ ":u + SafeChar(bVolg.omschr)).
        END.

        oResult = NEW JsonObject().
        oResult:Add("soort":u, "sikta":u).
        oResult:Add("formaat":u, "DYMO_101x54":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("bonnr":u, bBon.bonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("lijnnr":u, bLijn.lijnnr).
        oResult:Add("artnr":u, SafeChar(bLijn.artnr)).
        oResult:Add("omschrijving":u, cOmschr).
        oResult:Add("extraRegels":u, oExtra).
        oResult:Add("aantal":u, iAantal).
        RETURN oResult.
    END METHOD.

    /* 6. LstBoxLabel.p (DYMO 101x54 mm) */
    METHOD PUBLIC JsonObject GetBoxEtiket(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).

        oResult = NEW JsonObject().
        oResult:Add("soort":u, "box":u).
        oResult:Add("formaat":u, "DYMO_101x54":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("bonnr":u, bBon.bonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("klant":u, SafeChar(bBon.naam)).
        oResult:Add("referentie":u, SafeChar(bBon.u-ref)).
        oResult:Add("subreferentie":u, ResolveSubRef(piBonnr, piGroepnr)).
        oResult:Add("bonGroepWeergave":u, FormatBonGroepDisplay(bBon.bonnr, piGroepnr)).
        oResult:Add("barcode":u, FormatBonGroepBarcode("B":u, bBon.bonnr, piGroepnr)).
        oResult:Add("labelTekst":u, "BOXLABEL":u).
        oResult:Add("badgeLetter":u, "B":u).
        RETURN oResult.
    END METHOD.

    /* 7. LstSpotBoxLabel.p (DYMO 101x54 mm) */
    METHOD PUBLIC JsonObject GetSpotBoxEtiket(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER, INPUT piLijnnr AS INTEGER, INPUT pcSpotType AS CHARACTER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bLijn FOR bonlijn.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSubRef AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iSubGroep AS INTEGER NO-UNDO.
        DEFINE VARIABLE lSwLed AS LOGICAL NO-UNDO.
        DEFINE VARIABLE iFoundLijn AS INTEGER NO-UNDO.

        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).

        iFoundLijn = FindSpotBonlijn(piBonnr, piGroepnr, piLijnnr).
        IF iFoundLijn LE 0 THEN
            UNDO, THROW NEW AppError("Spot-bonlijn niet gevonden in groep ":u + STRING(piGroepnr) + " op bon ":u + STRING(piBonnr) + ".":u, 404).
        FIND FIRST bLijn NO-LOCK WHERE bLijn.bonnr EQ piBonnr
            AND bLijn.groepnr EQ piGroepnr
            AND bLijn.lijnnr EQ iFoundLijn NO-ERROR.
        IF NOT AVAILABLE bLijn THEN
            UNDO, THROW NEW AppError("Bonlijn niet gevonden op bon ":u + STRING(piBonnr) + ".":u, 404).

        iSubGroep = IF bLijn.subgroepnr NE ? AND bLijn.subgroepnr GT 0 THEN bLijn.subgroepnr ELSE piGroepnr.
        lSwLed = bLijn.swLed.
        cType = ResolveSpotType(pcSpotType, SafeChar(bLijn.artnr)).
        cSubRef = ResolveSubRef(piBonnr, piGroepnr).

        oResult = NEW JsonObject().
        oResult:Add("soort":u, "spot-box":u).
        oResult:Add("formaat":u, "DYMO_101x54":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("bonnr":u, bBon.bonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("subgroepnr":u, iSubGroep).
        oResult:Add("spotType":u, cType).
        oResult:Add("klant":u, SafeChar(bBon.naam)).
        oResult:Add("referentie":u, SafeChar(bBon.u-ref)).
        oResult:Add("subreferentie":u, cSubRef).
        oResult:Add("bonGroepWeergave":u, FormatBonGroepDisplay(bBon.bonnr, iSubGroep)).
        oResult:Add("barcode":u, FormatBonGroepBarcode("S":u, bBon.bonnr, iSubGroep)).
        oResult:Add("labelTekst":u, cType + " BOXLABEL":u).
        oResult:Add("badgeLetter":u, SUBSTRING(cType, 1, 1)).
        oResult:Add("heeftLedProductie":u, lSwLed).
        oResult:Add("prodGroep":u, IF lSwLed THEN "PROD ":u + STRING(piGroepnr) ELSE "":u).
        RETURN oResult.
    END METHOD.

    /* 8. LstProductietekeningLabel.p (DYMO 101x54 mm) */
    METHOD PUBLIC JsonObject GetTekeningEtiket(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).

        oResult = NEW JsonObject().
        oResult:Add("soort":u, "tekening":u).
        oResult:Add("formaat":u, "DYMO_101x54":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("bonnr":u, bBon.bonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("klant":u, SafeChar(bBon.naam)).
        oResult:Add("referentie":u, SafeChar(bBon.u-ref)).
        oResult:Add("subreferentie":u, ResolveSubRef(piBonnr, piGroepnr)).
        oResult:Add("profiel":u, ResolveProfielCode(piBonnr, piGroepnr)).
        oResult:Add("bonGroepWeergave":u, FormatBonGroepDisplay(bBon.bonnr, piGroepnr)).
        oResult:Add("barcode":u, FormatBonGroepBarcode("T":u, bBon.bonnr, piGroepnr)).
        oResult:Add("labelTekst":u, "TEKENING":u).
        oResult:Add("badgeLetter":u, "T":u).
        RETURN oResult.
    END METHOD.

    /* 9. LstPréProductieLabel.p (DYMO 101x54 mm) */
    METHOD PUBLIC JsonObject GetPreProductieEtiket(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER, INPUT piAantal AS INTEGER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE iCopies AS INTEGER NO-UNDO.

        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).

        iCopies = IF piAantal GT 0 THEN piAantal ELSE 1.
        oResult = NEW JsonObject().
        oResult:Add("soort":u, "preproductie":u).
        oResult:Add("formaat":u, "DYMO_101x54":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("bonnr":u, bBon.bonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("aantal":u, iCopies).
        oResult:Add("klant":u, SafeChar(bBon.naam)).
        oResult:Add("referentie":u, SafeChar(bBon.u-ref)).
        oResult:Add("subreferentie":u, ResolveSubRef(piBonnr, piGroepnr)).
        oResult:Add("profiel":u, ResolveProfielCode(piBonnr, piGroepnr)).
        oResult:Add("bonGroepWeergave":u, FormatBonGroepDisplay(bBon.bonnr, piGroepnr)).
        oResult:Add("barcode":u, FormatBonGroepBarcode("P":u, bBon.bonnr, piGroepnr)).
        oResult:Add("labelTekst":u, "PRÉPRODUCTIE":u).
        oResult:Add("badgeLetter":u, "P":u).
        RETURN oResult.
    END METHOD.

    /* 10. LstZaagBon.p (A4 liggend) */
    METHOD PUBLIC JsonObject GetZaagbon(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bLed FOR bon_led.
        DEFINE BUFFER bArt FOR artikel.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRegels AS JsonArray NO-UNDO.
        DEFINE VARIABLE oMaten AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE cProfiel AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cInfo AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lComplex AS LOGICAL NO-UNDO.

        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bBon THEN
            UNDO, THROW NEW AppError("Bon ":u + STRING(piBonnr) + " niet gevonden.":u, 404).

        cProfiel = ResolveProfielCode(piBonnr, piGroepnr).

        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 0
            AND bLed.lijnnr EQ 32
            AND bLed.switch1 NO-ERROR.
        lComplex = AVAILABLE bLed.

        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 5
            AND bLed.lijnnr EQ 1 NO-ERROR.
        IF AVAILABLE bLed THEN cInfo = SafeChar(bLed.opm).

        oRegels = NEW JsonArray().

        /* Profiel (led_lijn = 1) + Lengtes (led_lijn = 3) */
        FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
                AND bLed.groepnr EQ piGroepnr
                AND bLed.led_lijn EQ 1
            BY bLed.lijnnr:
            FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bLed.artnr NO-ERROR.
            oRow = NEW JsonObject().
            oRow:Add("type":u, "Profiel":u).
            oRow:Add("artnr":u, SafeChar(bLed.artnr)).
            oRow:Add("omschrijving":u, IF AVAILABLE bArt THEN SafeChar(bArt.omschr-n) ELSE "":u).
            oRow:Add("aantal":u, IF bLed.aantal NE ? THEN bLed.aantal ELSE 0).
            oRow:Add("lengte":u, IF bLed.lengte NE ? THEN bLed.lengte ELSE 0).
            oRow:Add("voorraad":u, IF AVAILABLE bArt AND bArt.aantal NE ? THEN bArt.aantal ELSE 0).
            oRow:Add("magazijn":u, IF AVAILABLE bArt THEN SafeChar(bArt.magazijn) ELSE "":u).
            oRegels:Add(oRow).
        END.

        /* Covers (led_lijn = 7) */
        FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
                AND bLed.groepnr EQ piGroepnr
                AND bLed.led_lijn EQ 7
                AND bLed.lijnnr GT 0
            BY bLed.lijnnr:
            FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bLed.artnr NO-ERROR.
            oRow = NEW JsonObject().
            oRow:Add("type":u, "Cover":u).
            oRow:Add("artnr":u, SafeChar(bLed.artnr)).
            oRow:Add("omschrijving":u, IF AVAILABLE bArt THEN SafeChar(bArt.omschr-n) ELSE "":u).
            oRow:Add("aantal":u, IF bLed.aantal NE ? THEN bLed.aantal ELSE 0).
            oRow:Add("lengte":u, IF bLed.lengte NE ? THEN bLed.lengte ELSE 0).
            oRow:Add("voorraad":u, IF AVAILABLE bArt AND bArt.aantal NE ? THEN bArt.aantal ELSE 0).
            oRow:Add("magazijn":u, IF AVAILABLE bArt THEN SafeChar(bArt.magazijn) ELSE "":u).
            oRegels:Add(oRow).
        END.

        /* Reflectorprofielen (led_lijn = 6, reflector = true) */
        FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
                AND bLed.groepnr EQ piGroepnr
                AND bLed.led_lijn EQ 6
                AND bLed.reflector
            BY bLed.lijnnr:
            FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bLed.artnr NO-ERROR.
            oRow = NEW JsonObject().
            oRow:Add("type":u, "Reflector":u).
            oRow:Add("artnr":u, SafeChar(bLed.artnr)).
            oRow:Add("omschrijving":u, IF AVAILABLE bArt THEN SafeChar(bArt.omschr-n) ELSE "":u).
            oRow:Add("aantal":u, IF bLed.aantal NE ? THEN bLed.aantal ELSE 0).
            oRow:Add("lengte":u, IF bLed.lengte NE ? THEN bLed.lengte ELSE 0).
            oRow:Add("voorraad":u, IF AVAILABLE bArt AND bArt.aantal NE ? THEN bArt.aantal ELSE 0).
            oRow:Add("magazijn":u, IF AVAILABLE bArt THEN SafeChar(bArt.magazijn) ELSE "":u).
            oRegels:Add(oRow).
        END.

        /* Zaagmaten uit led_lijn = 3 */
        oMaten = NEW JsonArray().
        FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
                AND bLed.groepnr EQ piGroepnr
                AND bLed.led_lijn EQ 3
                AND bLed.lijnnr GT 0
            BY bLed.lijnnr:
            oRow = NEW JsonObject().
            oRow:Add("lijnnr":u, bLed.lijnnr).
            oRow:Add("aantal":u, IF bLed.aantal NE ? THEN bLed.aantal ELSE 0).
            oRow:Add("lengte":u, IF bLed.lengte NE ? THEN bLed.lengte ELSE 0).
            oRow:Add("opm":u, SafeChar(bLed.opm)).
            oMaten:Add(oRow).
        END.

        oResult = NEW JsonObject().
        oResult:Add("soort":u, "zaagbon":u).
        oResult:Add("formaat":u, "A4_LANDSCAPE":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("bonnr":u, bBon.bonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("bonGroepWeergave":u, FormatBonGroepDisplay(bBon.bonnr, piGroepnr)).
        oResult:Add("barcode":u, "Z":u + STRING(bBon.bonnr, "9999999":u) + " - ":u + STRING(piGroepnr, "999":u)).
        oResult:Add("klant":u, SafeChar(bBon.naam)).
        oResult:Add("referentie":u, SafeChar(bBon.u-ref)).
        oResult:Add("subreferentie":u, ResolveSubRef(piBonnr, piGroepnr)).
        oResult:Add("profiel":u, cProfiel).
        oResult:Add("profielOmschrijving":u, ResolveProfielOmschrijving(cProfiel)).
        oResult:Add("profielKleur":u, ResolveProfielKleur(cProfiel)).
        oResult:Add("complexeConfiguratie":u, lComplex).
        oResult:Add("info":u, cInfo).
        oResult:Add("datum":u, FormatDateEu(TODAY)).
        oResult:Add("regels":u, oRegels).
        oResult:Add("zaagmaten":u, oMaten).
        RETURN oResult.
    END METHOD.

    /* 11. LstMontage.p (A4 liggend, STRIKT ALLEEN LEZEN - nooit bon_led.opm of voorraad/gereserv overschrijven!) */
    METHOD PUBLIC JsonObject GetMontagebon(INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER):
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bLijn FOR bonlijn.
        DEFINE BUFFER bLed FOR bon_led.
        DEFINE BUFFER bArt FOR artikel.
        DEFINE BUFFER bMont FOR led_montage.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oBon AS JsonObject NO-UNDO.
        DEFINE VARIABLE oInfo AS JsonObject NO-UNDO.
        DEFINE VARIABLE oMontage AS JsonObject NO-UNDO.
        DEFINE VARIABLE oArtikels AS JsonArray NO-UNDO.
        DEFINE VARIABLE oAfmetingen AS JsonArray NO-UNDO.
        DEFINE VARIABLE oComponenten AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE cProfiel AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cUniekNummer AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cMontageType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOrientatie AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cPositie AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cMontageOpm AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lSemiMontage AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lVoedingInProfiel AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lWrc AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lComplex AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSerienummersAanwezig AS LOGICAL NO-UNDO.
        DEFINE VARIABLE dTotLengte AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iAantalProfielen AS INTEGER NO-UNDO.
        DEFINE VARIABLE iCircuits AS INTEGER NO-UNDO.
        DEFINE VARIABLE dTotVermogen AS DECIMAL NO-UNDO.
        DEFINE VARIABLE cSectie AS CHARACTER NO-UNDO.

        oBon = ResolveBonHeader(piBonnr).
        cProfiel = ResolveProfielCode(piBonnr, piGroepnr).

        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 0
            AND bLed.lijnnr EQ 2 NO-ERROR.
        IF AVAILABLE bLed THEN cUniekNummer = StripDecorators(bLed.opm).

        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 0
            AND bLed.lijnnr EQ 32
            AND bLed.switch1 NO-ERROR.
        lComplex = AVAILABLE bLed.

        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 11
            AND bLed.lijnnr GE 100
            AND bLed.switch1 NO-ERROR.
        lVoedingInProfiel = AVAILABLE bLed.

        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 0
            AND bLed.lijnnr EQ 60
            AND bLed.switch1 NO-ERROR.
        lWrc = AVAILABLE bLed.

        /* Montagegegevens (led_lijn = 2, 5) */
        FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
                AND bLed.groepnr EQ piGroepnr
                AND bLed.led_lijn EQ 2
                AND bLed.lijnnr GT 0:
            CASE bLed.lijnnr:
                WHEN 1 THEN cMontageType = SafeChar(bLed.artnr).
                WHEN 2 THEN cOrientatie = SafeChar(bLed.artnr).
                WHEN 3 THEN cPositie = SafeChar(bLed.artnr).
            END CASE.
        END.
        FIND FIRST bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
            AND bLed.groepnr EQ piGroepnr
            AND bLed.led_lijn EQ 5 NO-ERROR.
        IF AVAILABLE bLed THEN DO:
            cMontageOpm = SafeChar(bLed.opm).
            FIND FIRST bMont NO-LOCK WHERE bMont.artnr EQ bLed.artnr NO-ERROR.
            IF AVAILABLE bMont AND bMont.swSemi THEN lSemiMontage = TRUE.
        END.

        /* Samenvattingsinfo (led_lijn = 0, lijnnr 40..45) */
        FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
                AND bLed.groepnr EQ piGroepnr
                AND bLed.led_lijn EQ 0
                AND bLed.lijnnr GE 40
                AND bLed.lijnnr LT 50:
            CASE bLed.lijnnr:
                WHEN 40 THEN dTotLengte = IF bLed.lengte NE ? THEN bLed.lengte ELSE 0.
                WHEN 41 THEN iAantalProfielen = IF bLed.aantal NE ? THEN bLed.aantal ELSE 0.
                WHEN 42 THEN iCircuits = IF bLed.aantal NE ? THEN bLed.aantal ELSE 0.
                WHEN 45 THEN dTotVermogen = IF bLed.lengte NE ? THEN bLed.lengte ELSE 0.
            END CASE.
        END.

        /* Bonlijnen (ARTIKELS) */
        oArtikels = NEW JsonArray().
        FOR EACH bLijn NO-LOCK WHERE bLijn.bonnr EQ piBonnr
                AND bLijn.groepnr EQ piGroepnr
                AND NOT bLijn.kolomtitel
                AND NOT bLijn.infolijn
                AND NOT bLijn.subtotaal
            BY bLijn.lijnnr:
            oRow = NEW JsonObject().
            oRow:Add("lijnnr":u, bLijn.lijnnr).
            oRow:Add("artnr":u, SafeChar(bLijn.artnr)).
            oRow:Add("omschrijving":u, SafeChar(bLijn.omschr)).
            oRow:Add("aantal":u, IF bLijn.aantal NE ? THEN bLijn.aantal ELSE 0).
            oRow:Add("gereserveerd":u, IF bLijn.gereserv NE ? THEN bLijn.gereserv ELSE 0).
            oRow:Add("voorraad":u, ResolveLiveVoorraad(SafeChar(bLijn.artnr))).
            oArtikels:Add(oRow).
        END.

        /* Aantal + afmetingen (led_lijn = 3) — LEEST bestaande bon_led.opm, OVERSCHRIJFT NOOIT! */
        oAfmetingen = NEW JsonArray().
        FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
                AND bLed.groepnr EQ piGroepnr
                AND bLed.led_lijn EQ 3
                AND bLed.lijnnr GT 0
            BY bLed.lijnnr:
            IF SafeChar(bLed.opm) NE "":u THEN lSerienummersAanwezig = TRUE.
            oRow = NEW JsonObject().
            oRow:Add("lijnnr":u, bLed.lijnnr).
            oRow:Add("aantal":u, IF bLed.aantal NE ? THEN bLed.aantal ELSE 0).
            oRow:Add("lengte":u, IF bLed.lengte NE ? THEN bLed.lengte ELSE 0).
            oRow:Add("opgeslagenSerienummer":u, SafeChar(bLed.opm)).
            oRow:Add("barcode":u, STRING(piBonnr) + "-":u + STRING(piGroepnr) + "-":u + STRING(bLed.lijnnr)).
            oAfmetingen:Add(oRow).
        END.

        /* Componenten (led_lijn 4, 6, 7, 8, 9, 10, 11, 12, 13, 14) met LIVE voorraad & reservatie (NO-LOCK) */
        oComponenten = NEW JsonArray().
        FOR EACH bLed NO-LOCK WHERE bLed.bonnr EQ piBonnr
                AND bLed.groepnr EQ piGroepnr
                AND LOOKUP(STRING(bLed.led_lijn), "4,6,7,8,9,10,11,12,13,14":u) GT 0
                AND bLed.lijnnr GT 0
            BY bLed.led_lijn BY bLed.lijnnr:
            CASE bLed.led_lijn:
                WHEN 4  THEN cSectie = "Extra draadlengte":u.
                WHEN 6  THEN cSectie = "LED-strip":u.
                WHEN 7  THEN cSectie = "Cover":u.
                WHEN 8  THEN cSectie = "Eindstuk":u.
                WHEN 9  THEN cSectie = "Bevestiging":u.
                WHEN 10 THEN cSectie = "Toebehoren":u.
                WHEN 11 THEN cSectie = "Voeding":u.
                WHEN 12 THEN cSectie = "Sturing":u.
                WHEN 13 THEN cSectie = "Extra artikel":u.
                WHEN 14 THEN cSectie = "Spot":u.
                OTHERWISE cSectie = "Onderdeel":u.
            END CASE.
            FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bLed.artnr NO-ERROR.
            oRow = NEW JsonObject().
            oRow:Add("sectie":u, cSectie).
            oRow:Add("ledLijn":u, bLed.led_lijn).
            oRow:Add("lijnnr":u, bLed.lijnnr).
            oRow:Add("artnr":u, SafeChar(bLed.artnr)).
            oRow:Add("omschrijving":u, IF AVAILABLE bArt THEN SafeChar(bArt.omschr-n) ELSE "":u).
            oRow:Add("aantal":u, IF bLed.aantal NE ? THEN bLed.aantal ELSE 0).
            oRow:Add("lengte":u, IF bLed.lengte NE ? THEN bLed.lengte ELSE 0).
            oRow:Add("compartiment":u, SafeChar(bLed.comp)).
            oRow:Add("circuit":u, IF bLed.circuit NE ? THEN bLed.circuit ELSE 0).
            oRow:Add("sturing":u, SafeChar(bLed.sturing)).
            oRow:Add("opm":u, SafeChar(bLed.opm)).
            oRow:Add("voorraad":u, ResolveLiveVoorraad(SafeChar(bLed.artnr))).
            oRow:Add("gereserveerd":u, ResolveLiveGereserveerd(piBonnr, piGroepnr, SafeChar(bLed.artnr))).
            oComponenten:Add(oRow).
        END.

        oInfo = NEW JsonObject().
        oInfo:Add("aantalProfielen":u, iAantalProfielen).
        oInfo:Add("totaleLengte":u, dTotLengte).
        oInfo:Add("aantalCircuits":u, iCircuits).
        oInfo:Add("totaalVermogen":u, dTotVermogen).

        oMontage = NEW JsonObject().
        oMontage:Add("type":u, cMontageType).
        oMontage:Add("orientatie":u, cOrientatie).
        oMontage:Add("positieKabel":u, cPositie).
        oMontage:Add("opmerking":u, cMontageOpm).
        oMontage:Add("semiMontage":u, lSemiMontage).
        oMontage:Add("voedingInProfiel":u, lVoedingInProfiel).
        oMontage:Add("waterRepellent":u, lWrc).
        oMontage:Add("complexeConfiguratie":u, lComplex).

        oResult = NEW JsonObject().
        oResult:Add("soort":u, "montagebon":u).
        oResult:Add("formaat":u, "A4_LANDSCAPE":u).
        oResult:Add("alleenLezen":u, TRUE).
        oResult:Add("serienummersAlleenLezen":u, TRUE).
        oResult:Add("serienummersAanwezig":u, lSerienummersAanwezig).
        oResult:Add("v12Afwijking":u, "Alleen lezen: bestaande serienummers (bon_led.opm) worden ongewijzigd getoond en bij herdruk nooit herberekend; actuele voorraad en reservatie worden live gelezen zonder terugschrijven naar bon_led.":u).
        oResult:Add("bonnr":u, piBonnr).
        oResult:Add("groepnr":u, piGroepnr).
        oResult:Add("barcode":u, STRING(piBonnr) + "-":u + STRING(piGroepnr)).
        oResult:Add("profielnummer":u, cUniekNummer).
        oResult:Add("profiel":u, cProfiel).
        oResult:Add("profielOmschrijving":u, ResolveProfielOmschrijving(cProfiel)).
        oResult:Add("profielKleur":u, ResolveProfielKleur(cProfiel)).
        oResult:Add("subreferentie":u, ResolveSubRef(piBonnr, piGroepnr)).
        oResult:Add("bon":u, oBon).
        oResult:Add("samenvatting":u, oInfo).
        oResult:Add("montage":u, oMontage).
        oResult:Add("artikels":u, oArtikels).
        oResult:Add("afmetingen":u, oAfmetingen).
        oResult:Add("componenten":u, oComponenten).
        RETURN oResult.
    END METHOD.

END CLASS.
