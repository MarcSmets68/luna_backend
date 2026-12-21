USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.ReservatiesBE:
    METHOD PRIVATE CHARACTER DecimalText(INPUT pdValue AS DECIMAL):
        IF pdValue EQ ? THEN RETURN ?.
        RETURN REPLACE(TRIM(STRING(pdValue, "->>>>>>>>>>>>>>>>>>>>>>>>9.9999999999":u)),
                       SESSION:NUMERIC-DECIMAL-POINT, ".":u).
    END METHOD.

    METHOD PUBLIC JsonObject GetOverzicht(INPUT pcArtnr AS CHARACTER,
                                          INPUT pcGroep AS CHARACTER,
                                          INPUT piKlnr AS INTEGER,
                                          INPUT piBonnr AS INTEGER):
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE BUFFER bBonlijn FOR bonlijn.
        DEFINE BUFFER bBon FOR bon.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oTotalen AS JsonObject NO-UNDO.
        DEFINE VARIABLE aArtikels AS JsonArray NO-UNDO.
        DEFINE VARIABLE oArtikel AS JsonObject NO-UNDO.
        DEFINE VARIABLE aRegels AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRegel AS JsonObject NO-UNDO.
        DEFINE VARIABLE iRegels AS INTEGER NO-UNDO.
        DEFINE VARIABLE dBonlijnGereserveerd AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaalArtikel AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaalBonlijn AS DECIMAL NO-UNDO.

        aArtikels = NEW JsonArray().

        FOR EACH bArtikel WHERE bArtikel.gereserveerd NE 0
            AND (pcArtnr EQ "":u OR bArtikel.artnr BEGINS pcArtnr) NO-LOCK BY bArtikel.artnr:
            IF pcGroep NE "":u AND bArtikel.groep NE pcGroep THEN NEXT.

            ASSIGN aRegels = NEW JsonArray()
                   dBonlijnGereserveerd = 0.

            FOR EACH bBonlijn WHERE bBonlijn.artnr EQ bArtikel.artnr
                AND bBonlijn.gereserv NE 0
                AND (piBonnr EQ 0 OR bBonlijn.bonnr EQ piBonnr) NO-LOCK,
                FIRST bBon WHERE bBon.bonnr EQ bBonlijn.bonnr
                    AND (piKlnr EQ 0 OR bBon.klnr EQ piKlnr) NO-LOCK:
                oRegel = NEW JsonObject().
                oRegel:Add("bonnr":u, bBonlijn.bonnr).
                oRegel:Add("lijnnr":u, bBonlijn.lijnnr).
                oRegel:Add("bonDatum":u, bBonlijn.bon-datum).
                oRegel:Add("klnr":u, bBon.klnr).
                oRegel:Add("klantNaam":u, bBon.naam).
                oRegel:Add("gereserveerd":u, DecimalText(bBonlijn.gereserv)).
                aRegels:Add(oRegel).
                dBonlijnGereserveerd = dBonlijnGereserveerd + bBonlijn.gereserv.
            END.

            IF aRegels:Length EQ 0 AND (piKlnr NE 0 OR piBonnr NE 0) THEN NEXT.

            oArtikel = NEW JsonObject().
            oArtikel:Add("artnr":u, bArtikel.artnr).
            oArtikel:Add("omschrijving":u, bArtikel.omschr-n).
            oArtikel:Add("groep":u, bArtikel.groep).
            oArtikel:Add("voorraad":u, DecimalText(bArtikel.aantal)).
            oArtikel:Add("gereserveerd":u, DecimalText(bArtikel.gereserveerd)).
            oArtikel:Add("bonlijnGereserveerd":u, DecimalText(dBonlijnGereserveerd)).
            oArtikel:Add("verschil":u, DecimalText(bArtikel.gereserveerd - dBonlijnGereserveerd)).
            oArtikel:Add("aantalRegels":u, aRegels:Length).
            oArtikel:Add("regels":u, aRegels).
            aArtikels:Add(oArtikel).

            ASSIGN iRegels = iRegels + aRegels:Length
                   dTotaalArtikel = dTotaalArtikel + bArtikel.gereserveerd
                   dTotaalBonlijn = dTotaalBonlijn + dBonlijnGereserveerd.
        END.

        oTotalen = NEW JsonObject().
        oTotalen:Add("artikelGereserveerd":u, DecimalText(dTotaalArtikel)).
        oTotalen:Add("bonlijnGereserveerd":u, DecimalText(dTotaalBonlijn)).
        oTotalen:Add("verschil":u, DecimalText(dTotaalArtikel - dTotaalBonlijn)).
        oResult = NEW JsonObject().
        oResult:Add("aantalArtikels":u, aArtikels:Length).
        oResult:Add("aantalRegels":u, iRegels).
        oResult:Add("totalen":u, oTotalen).
        oResult:Add("artikels":u, aArtikels).
        RETURN oResult.
    END METHOD.
END CLASS.
