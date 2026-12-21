USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.InventarisverschillenBE:
    METHOD PRIVATE CHARACTER DecimalText(INPUT pdValue AS DECIMAL):
        IF pdValue EQ ? THEN RETURN ?.
        RETURN REPLACE(TRIM(STRING(pdValue, "->>>>>>>>>>>>>>>>>>>>>>>>9.9999999999":u)),
                       SESSION:NUMERIC-DECIMAL-POINT, ".":u).
    END METHOD.

    METHOD PUBLIC JsonObject GetOverzicht(INPUT pcArtnr AS CHARACTER,
                                          INPUT pcGroep AS CHARACTER,
                                          INPUT pdMinPercAantal AS DECIMAL,
                                          INPUT pdMinPercWaarde AS DECIMAL,
                                          INPUT plAlleenVerschillen AS LOGICAL):
        DEFINE BUFFER bInventaris FOR Inventaris.
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oTotalen AS JsonObject NO-UNDO.
        DEFINE VARIABLE aRegels AS JsonArray NO-UNDO.
        DEFINE VARIABLE oRegel AS JsonObject NO-UNDO.
        DEFINE VARIABLE dGeteld AS DECIMAL NO-UNDO.
        DEFINE VARIABLE cTellers AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dVerschil AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dBoekwaarde AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dWaardeVerschil AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dPercAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dPercWaarde AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaalVoorraad AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaalGeteld AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaalVerschil AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaalWaardeVerschil AS DECIMAL NO-UNDO.

        aRegels = NEW JsonArray().

        FOR EACH bInventaris NO-LOCK BREAK BY bInventaris.artnr:
            IF FIRST-OF(bInventaris.artnr) THEN
                ASSIGN dGeteld = 0
                       cTellers = "":u.

            ASSIGN dGeteld = dGeteld + bInventaris.aantal
                   cTellers = cTellers + bInventaris.id + ",":u.

            IF NOT LAST-OF(bInventaris.artnr) THEN NEXT.
            FIND FIRST bArtikel WHERE bArtikel.artnr EQ bInventaris.artnr NO-LOCK NO-ERROR.
            IF NOT AVAILABLE bArtikel THEN NEXT.
            IF pcGroep NE "":u AND bArtikel.groep NE pcGroep THEN NEXT.
            IF pcArtnr NE "":u
                AND NOT bArtikel.artnr BEGINS pcArtnr
                AND (bArtikel.omschr-n EQ ? OR INDEX(CAPS(bArtikel.omschr-n), CAPS(pcArtnr)) EQ 0) THEN NEXT.

            ASSIGN dVerschil = bArtikel.aantal - dGeteld
                   dBoekwaarde = bArtikel.aantal * bArtikel.aprijs
                   dWaardeVerschil = dVerschil * bArtikel.aprijs
                   dPercAantal = IF bArtikel.aantal EQ 0 THEN ? ELSE ABSOLUTE(dVerschil / bArtikel.aantal * 100)
                   dPercWaarde = IF dBoekwaarde EQ 0 THEN ?
                                 ELSE ABSOLUTE((dBoekwaarde - dGeteld * bArtikel.aprijs) / dBoekwaarde * 100).

            IF plAlleenVerschillen AND (dVerschil EQ ? OR dVerschil EQ 0) THEN NEXT.
            IF (pdMinPercAantal NE 0 OR pdMinPercWaarde NE 0)
                AND (dPercAantal EQ ? OR dPercWaarde EQ ?
                    OR dPercAantal LT pdMinPercAantal OR dPercWaarde LT pdMinPercWaarde) THEN NEXT.

            oRegel = NEW JsonObject().
            oRegel:Add("groep":u, bArtikel.groep).
            oRegel:Add("artnr":u, bArtikel.artnr).
            oRegel:Add("omschrijving":u, bArtikel.omschr-n).
            oRegel:Add("voorraad":u, DecimalText(bArtikel.aantal)).
            oRegel:Add("geteld":u, DecimalText(dGeteld)).
            oRegel:Add("verschil":u, DecimalText(dVerschil)).
            oRegel:Add("aprijs":u, DecimalText(bArtikel.aprijs)).
            oRegel:Add("waardeVerschil":u, DecimalText(dWaardeVerschil)).
            oRegel:Add("percAantal":u, DecimalText(dPercAantal)).
            oRegel:Add("percWaarde":u, DecimalText(dPercWaarde)).
            oRegel:Add("tellers":u, SUBSTRING(cTellers, 1, LENGTH(cTellers) - 1)).
            aRegels:Add(oRegel).

            ASSIGN dTotaalVoorraad = dTotaalVoorraad + bArtikel.aantal
                   dTotaalGeteld = dTotaalGeteld + dGeteld
                   dTotaalVerschil = dTotaalVerschil + dVerschil
                   dTotaalWaardeVerschil = dTotaalWaardeVerschil + dWaardeVerschil.
        END.

        oTotalen = NEW JsonObject().
        oTotalen:Add("voorraad":u, DecimalText(dTotaalVoorraad)).
        oTotalen:Add("geteld":u, DecimalText(dTotaalGeteld)).
        oTotalen:Add("verschil":u, DecimalText(dTotaalVerschil)).
        oTotalen:Add("waardeVerschil":u, DecimalText(dTotaalWaardeVerschil)).
        oResult = NEW JsonObject().
        oResult:Add("aantalLijnen":u, aRegels:Length).
        oResult:Add("totalen":u, oTotalen).
        oResult:Add("regels":u, aRegels).
        RETURN oResult.
    END METHOD.
END CLASS.
