BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE TEMP-TABLE ttKandidaat NO-UNDO
    FIELD profiel AS INTEGER
    FIELD offnr AS INTEGER
    FIELD versie AS INTEGER
    FIELD bonnr AS INTEGER
    INDEX idx IS UNIQUE profiel.

DEFINE TEMP-TABLE ttReden NO-UNDO
    FIELD profiel AS INTEGER
    FIELD kenmerk AS CHARACTER
    FIELD aantal AS INTEGER
    INDEX idx IS UNIQUE profiel kenmerk.

DEFINE TEMP-TABLE ttKlant NO-UNDO
    FIELD klnr AS INTEGER
    FIELD bestaat AS LOGICAL INITIAL FALSE
    FIELD soort AS CHARACTER
    FIELD soort2 AS CHARACTER
    FIELD kortKont AS DECIMAL
    INDEX idx IS UNIQUE klnr.

DEFINE TEMP-TABLE ttArtikel NO-UNDO
    FIELD artnr AS CHARACTER
    FIELD bestaat AS LOGICAL INITIAL FALSE
    FIELD groep AS CHARACTER
    FIELD profielgroep AS CHARACTER
    FIELD voorzet AS CHARACTER
    FIELD recupel AS DECIMAL
    FIELD samengesteld AS LOGICAL
    FIELD uitverkoop AS LOGICAL
    FIELD actie AS LOGICAL INITIAL ?
    INDEX idx IS UNIQUE artnr.

DEFINE TEMP-TABLE ttKorting NO-UNDO
    FIELD klantSleutel AS CHARACTER
    FIELD artikelSleutel AS CHARACTER
    FIELD groep AS LOGICAL
    FIELD bestaat AS LOGICAL
    INDEX idx IS UNIQUE klantSleutel artikelSleutel groep.

DEFINE TEMP-TABLE ttVoorzet NO-UNDO
    FIELD voorzet AS CHARACTER
    FIELD maxKorting AS LOGICAL
    INDEX idx IS UNIQUE voorzet.

DEFINE TEMP-TABLE ttNetto NO-UNDO
    FIELD artnr AS CHARACTER
    FIELD soort AS CHARACTER
    FIELD aantal AS DECIMAL
    FIELD bestaat AS LOGICAL
    INDEX idx IS UNIQUE artnr soort aantal.

DEFINE BUFFER bKlantCache FOR ttKlant.
DEFINE BUFFER bArtikelCache FOR ttArtikel.
DEFINE BUFFER bKlant FOR klant.
DEFINE BUFFER bArtikel FOR artikel.
DEFINE BUFFER bBtw FOR btw-regime.
DEFINE BUFFER bGekoppeldeBon FOR bon.
DEFINE BUFFER bOpenBon FOR bon.
DEFINE BUFFER bMunt FOR munt.
DEFINE VARIABLE cKortArt AS CHARACTER NO-UNDO.
DEFINE VARIABLE iProfiel AS INTEGER NO-UNDO.
DEFINE VARIABLE iOudVenster AS INTEGER NO-UNDO.
DEFINE VARIABLE lGevonden AS LOGICAL NO-UNDO EXTENT 10 INITIAL FALSE.

FUNCTION HeeftKorting RETURNS LOGICAL (INPUT pcKlant AS CHARACTER, INPUT pcArtikel AS CHARACTER,
    INPUT plGroep AS LOGICAL) FORWARD.
FUNCTION KlantHit RETURNS LOGICAL (INPUT pcKlant AS CHARACTER, INPUT plGroep AS LOGICAL) FORWARD.
FUNCTION HeeftMaximum RETURNS LOGICAL (INPUT pcVoorzet AS CHARACTER) FORWARD.
FUNCTION HeeftNetto RETURNS LOGICAL (INPUT pcArtikel AS CHARACTER, INPUT pcSoort AS CHARACTER, INPUT pdAantal AS DECIMAL) FORWARD.
FUNCTION IsValutaOfZonderBtw RETURNS LOGICAL (INPUT pcMunt AS CHARACTER, INPUT piRegime AS INTEGER) FORWARD.

{53-prijs-venster.i}

FIND FIRST syspara NO-LOCK.
cKortArt = syspara.kort-artnr.
IF NOT syspara.swPrijsSamengesteld THEN DO:
    RUN TelReden(8, "config-disabled:swPrijsSamengesteld":u, TRUE).
    PUT UNFORMATTED "WEEK53 profile 8 gap: swPrijsSamengesteld=no; not searched" SKIP.
END.

EXPORT DELIMITER ";" "peildatum" dPeil "berekening" syspara.berekening "recupel" syspara.swRecupel.
EXPORT DELIMITER ";" "profiel" "offnr" "versie" "bonnr".
RUN ZoekOffertes(iOffMin, iOffMax, FALSE).
RUN ZoekBonnen(iBonMin[1], iBonMax[1], FALSE).
RUN ZoekBonnen(iBonMin[2], iBonMax[2], FALSE).
DO iOudVenster = 1 TO iOuder:
    RUN ZoekOffertes(MAXIMUM(1, iOffMin - iOudVenster * iVenster),
        iOffMin - 1 - (iOudVenster - 1) * iVenster, TRUE).
    RUN ZoekBonnen(MAXIMUM(1, iBonMin[1] - iOudVenster * iVenster),
        iBonMin[1] - 1 - (iOudVenster - 1) * iVenster, TRUE).
    IF iBonMin[2] GT 5000001 THEN
        RUN ZoekBonnen(MAXIMUM(5000001, iBonMin[2] - iOudVenster * iVenster),
            iBonMin[2] - 1 - (iOudVenster - 1) * iVenster, TRUE).
END.
IF iOuder GT 0 AND NOT lGevonden[9] THEN RUN ZoekOpenBon.
DO iProfiel = 1 TO 10:
    FIND FIRST ttKandidaat WHERE ttKandidaat.profiel EQ iProfiel NO-ERROR.
    IF AVAILABLE ttKandidaat THEN
        EXPORT DELIMITER ";" ttKandidaat.
    ELSE DO:
        EXPORT DELIMITER ";" iProfiel "GEEN KANDIDAAT".
        PUT UNFORMATTED "WEEK53 profile " iProfiel " no match in window" SKIP.
    END.
END.
FOR EACH ttReden BY ttReden.profiel BY ttReden.kenmerk:
    PUT UNFORMATTED "PROFILE_REASON;" ttReden.profiel ";" ttReden.kenmerk ";" ttReden.aantal SKIP.
END.
PUT UNFORMATTED "WEEK53_CANDIDATES_OK" SKIP.

PROCEDURE ZoekOffertes:
    DEFINE INPUT PARAMETER piMin AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER piMax AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER plOuder AS LOGICAL NO-UNDO.
    DEFINE VARIABLE iAantal AS INTEGER NO-UNDO.
    DEFINE VARIABLE iStart AS INTEGER NO-UNDO.
    DEFINE VARIABLE iType AS INTEGER NO-UNDO.
    DEFINE VARIABLE iBon AS INTEGER NO-UNDO.
    DEFINE VARIABLE cSoort AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cKlantnr AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cBtw AS CHARACTER NO-UNDO.
    DEFINE VARIABLE lType AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lZeven AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lArt AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lVoorzet AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lGroep AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lMax AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lKlant AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lKortArt AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lK3Regel AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lSub AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lUitzondering AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lRecup AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lNetto AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lActie AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lGroepskorting AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lBtwRegime AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lOngeldigeBtw AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lVerkoopOverride AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lKlantOverride AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lProfielOverride AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lActieZonderPrijs AS LOGICAL NO-UNDO.

    iStart = ETIME.
    IF piMin GT piMax THEN RETURN.
    IF plOuder AND lGevonden[1] AND lGevonden[2] AND lGevonden[4]
        AND lGevonden[7] THEN RETURN.
    PUT UNFORMATTED "WEEK53 offertes start offnr " piMin ".." piMax SKIP.
    FOR EACH offerte NO-LOCK USE-INDEX offerte-x1
        WHERE offerte.offnr GE piMin AND offerte.offnr LE piMax
        BY offerte.offnr DESCENDING BY offerte.versie DESCENDING:
        iAantal = iAantal + 1.
        IF iAantal MODULO 250 EQ 0 THEN
            PUT UNFORMATTED "WEEK53 offertes scanned " iAantal " last " offerte.offnr "/" offerte.versie
                " elapsed-ms " (ETIME - iStart) SKIP.
        IF (lGevonden[1] AND lGevonden[2] AND lGevonden[3] AND lGevonden[4]
            AND lGevonden[5] AND lGevonden[6] AND lGevonden[7]) THEN LEAVE.

        iType = LOOKUP(offerte.type-korting, "K1,K2,K3,K4,K5":u).
        IF iType EQ ? THEN iType = 0.
        IF iType GE 4 THEN iType = iType + 1.
        ASSIGN lZeven = NOT lGevonden[7]
               lType = FALSE.
        IF iType GT 0 THEN lType = NOT lGevonden[iType].
        CASE iType:
            WHEN 3 THEN lType = (NOT plOuder AND NOT lGevonden[3] AND cKortArt NE "" AND cKortArt NE ?)
                OR NOT lGevonden[4].
            WHEN 5 OR WHEN 6 THEN lType = lType AND offerte.korting GT 0.
        END CASE.
        IF plOuder AND (iType EQ 5 OR iType EQ 6) THEN lType = FALSE.
        IF NOT lType AND NOT lZeven THEN NEXT.

        RUN LeesKlant(offerte.klnr).
        IF lType AND iType EQ 1 THEN DO:
            RUN TelReden(1, "evaluated-k1":u, TRUE).
            RUN TelReden(1, "missing-customer":u, NOT bKlantCache.bestaat).
            lType = bKlantCache.bestaat.
        END.
        IF lType AND iType EQ 2 AND NOT bKlantCache.bestaat THEN lType = FALSE.
        IF iType EQ 2 AND (bKlantCache.soort2 EQ ? OR bKlantCache.soort2 EQ bKlantCache.soort) THEN lType = FALSE.
        IF iType EQ 3 AND lType THEN DO:
            FIND FIRST bBtw NO-LOCK USE-INDEX btw-reg-x1 WHERE bBtw.kode EQ offerte.btw-reg NO-ERROR.
            lBtwRegime = AVAILABLE bBtw AND bBtw.sw1.
        END.
        IF NOT lType AND NOT lZeven THEN NEXT.
        ASSIGN cSoort = bKlantCache.soort cKlantnr = STRING(offerte.klnr)
               cBtw = "" iBon = 0 lArt = FALSE lVoorzet = FALSE lGroep = FALSE lMax = FALSE
               lKlant = FALSE lKortArt = FALSE lK3Regel = FALSE lSub = FALSE lUitzondering = FALSE
               lRecup = FALSE lNetto = FALSE lActie = FALSE lOngeldigeBtw = FALSE
               lVerkoopOverride = FALSE lKlantOverride = FALSE lProfielOverride = FALSE lActieZonderPrijs = FALSE.

        FOR EACH offlijn NO-LOCK USE-INDEX offlijn-x1
            WHERE offlijn.offnr EQ offerte.offnr AND offlijn.versie EQ offerte.versie AND NOT offlijn.variante:
            IF lType THEN CASE iType:
                WHEN 3 THEN DO:
                    IF offlijn.artnr EQ cKortArt AND cKortArt NE "" THEN
                        ASSIGN lKortArt = TRUE lK3Regel = lK3Regel OR (offlijn.aantal EQ -1 AND offlijn.btw-kode EQ "3":u).
                    IF NOT lGevonden[4] AND offlijn.bedrag + offlijn.totaal-recupel NE 0 THEN DO:
                        IF offlijn.btw-kode EQ "" OR offlijn.btw-kode EQ ? THEN lOngeldigeBtw = TRUE.
                        ELSE RUN VoegBtw(offlijn.btw-kode, INPUT-OUTPUT cBtw).
                    END.
                END.
                WHEN 5 THEN DO:
                    IF offlijn.subtotaal AND (offlijn.groepnr NE 0 OR offlijn.subgroepnr NE 0) THEN lSub = TRUE.
                    IF offlijn.groepnr EQ 0 AND offlijn.subgroepnr EQ 0 AND offlijn.korting NE offerte.korting
                        AND NOT offlijn.subtotaal AND NOT offlijn.kolomtitel AND NOT offlijn.infolijn THEN lUitzondering = TRUE.
                END.
                WHEN 6 THEN DO:
                    IF offlijn.bedrag NE 0 OR offlijn.totaal-recupel NE 0 THEN
                        RUN VoegBtw(offlijn.btw-kode, INPUT-OUTPUT cBtw).
                END.
            END CASE.

            IF offlijn.artnr NE "" AND offlijn.artnr NE ? AND NOT offlijn.subtotaal
                AND NOT offlijn.kolomtitel AND NOT offlijn.infolijn AND
                ((lType AND ((iType EQ 1 AND NOT (lArt AND lVoorzet AND lGroep AND lMax))
                    OR (iType EQ 2 AND NOT lKlant) OR (iType EQ 6 AND NOT lRecup)))
                OR (lZeven AND NOT (lNetto AND lActie))) THEN DO:
                RUN LeesArtikel(offlijn.artnr).
                IF bArtikelCache.bestaat THEN DO:
                    lGroepskorting = offlijn.groepnr NE 0 AND syspara.swAfzondKorting.
                    IF lType THEN CASE iType:
                        WHEN 1 THEN DO:
                            IF NOT lArt THEN lArt = HeeftKorting(cSoort, bArtikelCache.artnr, lGroepskorting).
                            IF NOT lVoorzet AND bArtikelCache.voorzet NE "" THEN
                                lVoorzet = HeeftKorting(cSoort, bArtikelCache.voorzet, lGroepskorting).
                            IF NOT lGroep AND bArtikelCache.groep NE "" THEN
                                lGroep = HeeftKorting(cSoort, bArtikelCache.groep, lGroepskorting).
                            IF NOT lMax AND bArtikelCache.voorzet NE "" THEN lMax = HeeftMaximum(bArtikelCache.voorzet).
                            IF bArtikelCache.uitverkoop AND offlijn.uitverkoop THEN lVerkoopOverride = TRUE.
                            IF NOT lKlantOverride THEN lKlantOverride = KlantHit(cKlantnr, lGroepskorting).
                            IF NOT lProfielOverride AND bArtikelCache.profielgroep NE "" THEN
                                lProfielOverride = HeeftKorting(cSoort, bArtikelCache.profielgroep, lGroepskorting).
                        END.
                        WHEN 2 THEN DO:
                            IF NOT lKlant THEN lKlant = KlantHit(cKlantnr, lGroepskorting).
                            IF bArtikelCache.uitverkoop AND offlijn.uitverkoop THEN lVerkoopOverride = TRUE.
                        END.
                        WHEN 6 THEN IF bArtikelCache.recupel GT 0 THEN lRecup = TRUE.
                    END CASE.
                    IF lZeven THEN DO:
                        IF NOT lActie THEN DO:
                            IF bArtikelCache.actie EQ ? THEN
                                bArtikelCache.actie = CAN-FIND(FIRST actie WHERE actie.artnr EQ bArtikelCache.artnr
                                    AND actie.vdatum LE dPeil AND actie.tdatum GE dPeil
                                    USE-INDEX actie-x1 NO-LOCK).
                            lActie = bArtikelCache.actie.
                            IF lActie THEN
                                lActieZonderPrijs = NOT CAN-FIND(FIRST actie WHERE actie.artnr EQ bArtikelCache.artnr
                                    AND actie.vdatum LE dPeil AND actie.tdatum GE dPeil AND actie.vprijs NE 0
                                    USE-INDEX actie-x1 NO-LOCK).
                        END.
                        IF NOT lNetto THEN
                            lNetto = HeeftNetto(bArtikelCache.artnr, offerte.soort, offlijn.aantal).
                    END.
                END.
            END.

            IF (NOT lZeven OR (lNetto AND lActie)) AND
                (NOT lType OR (iType EQ 1 AND lArt AND lVoorzet AND lGroep AND lMax)
                    OR (iType EQ 2 AND lKlant) OR (iType EQ 3 AND lK3Regel AND lGevonden[4])
                    OR (iType EQ 5 AND lSub AND lUitzondering)) THEN LEAVE.
        END.

        IF lType THEN CASE iType:
            WHEN 1 THEN DO:
                RUN TelReden(1, "missing-article-hit":u, NOT lArt).
                RUN TelReden(1, "missing-prefix-hit":u, NOT lVoorzet).
                RUN TelReden(1, "missing-group-hit":u, NOT lGroep).
                RUN TelReden(1, "missing-maxKorting":u, NOT lMax).
                RUN TelReden(1, "attribute-sale-override":u, lVerkoopOverride).
                RUN TelReden(1, "attribute-customer-override":u, lKlantOverride).
                RUN TelReden(1, "attribute-profile-group-hit":u, lProfielOverride).
                lType = lArt AND lVoorzet AND lGroep AND lMax.
            END.
            WHEN 2 THEN DO:
                RUN TelReden(2, "attribute-sale-override":u, lVerkoopOverride).
                lType = lKlant.
            END.
            WHEN 3 THEN DO:
                IF NOT lGevonden[4] THEN DO:
                    RUN TelReden(4, "evaluated-k3":u, TRUE).
                    RUN TelReden(4, "nonpositive-fixed-discount":u, NOT (offerte.kort-bedrag GT 0)).
                    RUN TelReden(4, "discount-article-present":u, lKortArt).
                    RUN TelReden(4, "not-two-vat-codes":u, NUM-ENTRIES(cBtw) NE 2).
                    RUN TelReden(4, "attribute-vat-regime-not-enabled":u, NOT lBtwRegime).
                    RUN TelReden(4, "attribute-blank-vat-code":u, lOngeldigeBtw).
                END.
                IF plOuder OR lGevonden[3] OR NOT lK3Regel THEN
                    ASSIGN iType = 4 lType = NOT lGevonden[4] AND offerte.kort-bedrag GT 0
                        AND NOT lKortArt AND NUM-ENTRIES(cBtw) EQ 2.
            END.
            WHEN 5 THEN lType = lSub AND lUitzondering.
            WHEN 6 THEN lType = lRecup AND NUM-ENTRIES(cBtw) EQ 2.
        END CASE.
        IF NOT lType AND NOT lZeven THEN NEXT.

        FOR EACH bonlijn NO-LOCK USE-INDEX bonlijn-x9
            WHERE bonlijn.offnr EQ offerte.offnr AND bonlijn.versie EQ offerte.versie:
            FIND FIRST bGekoppeldeBon NO-LOCK USE-INDEX bon-x1
                WHERE bGekoppeldeBon.bonnr EQ bonlijn.bonnr NO-ERROR.
            IF AVAILABLE bGekoppeldeBon THEN DO:
                iBon = bGekoppeldeBon.bonnr.
                IF iType EQ 6 AND lType THEN
                    RUN TelReden(6, "attribute-linked-order-discount-differs":u, bGekoppeldeBon.korting NE offerte.korting).
                LEAVE.
            END.
        END.
        IF iType EQ 1 AND NOT lGevonden[1] THEN
            RUN TelReden(1, "missing-linked-order-after-line-checks":u, lType AND iBon EQ 0).
        IF lZeven THEN DO:
            RUN TelReden(7, "evaluated-quotes":u, TRUE).
            RUN TelReden(7, "missing-exact-net-price":u, NOT lNetto).
            RUN TelReden(7, "missing-active-action":u, NOT lActie).
            RUN TelReden(7, "missing-linked-order":u, iBon EQ 0).
            RUN TelReden(7, "attribute-net-price-disabled":u, NOT syspara.swNettoPrijs).
            RUN TelReden(7, "attribute-first-active-action-has-no-nonzero-price":u, lActieZonderPrijs).
        END.
        lZeven = lZeven AND lNetto AND lActie.
        IF lType AND (iBon NE 0 OR iType EQ 2 OR iType EQ 4 OR iType EQ 5) THEN
            RUN Kies(iType, offerte.offnr, offerte.versie, iBon).
        IF lZeven AND iBon NE 0 THEN
            RUN Kies(7, offerte.offnr, offerte.versie, iBon).
    END.
    PUT UNFORMATTED "WEEK53 offertes done; scanned " iAantal " elapsed-ms " (ETIME - iStart) SKIP.
END PROCEDURE.

PROCEDURE ZoekBonnen:
    DEFINE INPUT PARAMETER piMin AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER piMax AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER plOuder AS LOGICAL NO-UNDO.
    DEFINE VARIABLE iAantal AS INTEGER NO-UNDO.
    DEFINE VARIABLE iStart AS INTEGER NO-UNDO.
    DEFINE VARIABLE cBtw AS CHARACTER NO-UNDO.
    DEFINE VARIABLE lAcht AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lNegen AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lTien AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lSamen AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lMeer AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lDeel AS LOGICAL NO-UNDO.
    DEFINE VARIABLE dBruto AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dKost AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dRecupel AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dVerkoop AS DECIMAL NO-UNDO.
    DEFINE VARIABLE lBtw AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lOngeldigeBtw AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lLaag AS LOGICAL NO-UNDO.
    DEFINE VARIABLE lValuta AS LOGICAL NO-UNDO.

    IF piMin GT piMax OR (plOuder AND lGevonden[9] AND lGevonden[10]
        AND (lGevonden[8] OR NOT syspara.swPrijsSamengesteld)) THEN RETURN.
    iStart = ETIME.
    PUT UNFORMATTED "WEEK53 bons start bonnr " piMin ".." piMax SKIP.
    FOR EACH bon NO-LOCK USE-INDEX bon-x1
        WHERE bon.bonnr GE piMin AND bon.bonnr LE piMax BY bon.bonnr DESCENDING:
        iAantal = iAantal + 1.
        IF iAantal MODULO 250 EQ 0 THEN
            PUT UNFORMATTED "WEEK53 bons scanned " iAantal " last " bon.bonnr " elapsed-ms " (ETIME - iStart) SKIP.
        IF (lGevonden[8] OR NOT syspara.swPrijsSamengesteld) AND lGevonden[9] AND lGevonden[10] THEN LEAVE.
        ASSIGN lAcht = NOT lGevonden[8] AND syspara.swPrijsSamengesteld
               lNegen = FALSE lTien = NOT lGevonden[10] lBtw = FALSE.
        IF lTien THEN DO:
            FIND FIRST bBtw NO-LOCK USE-INDEX btw-reg-x1 WHERE bBtw.kode EQ bon.btw-reg NO-ERROR.
            IF AVAILABLE bBtw THEN lBtw = bBtw.sw1.
        END.
        IF NOT lGevonden[9] THEN DO:
            lValuta = IsValutaOfZonderBtw(bon.munt, bon.btw-reg).
            RUN TelReden(9, "evaluated-orders":u, TRUE).
            RUN TelReden(9, "not-open":u, bon.stempel NE "O":u).
            RUN TelReden(9, "no-header-discount":u, NOT (bon.korting NE 0 AND bon.korting NE ?)).
            RUN TelReden(9, "no-foreign-currency-or-vat-exemption":u, NOT lValuta).
            RUN TelReden(9, "attribute-foreign-currency-not-in-munt":u,
                bon.munt NE "" AND bon.munt NE ? AND bon.munt NE "EUR":u
                AND NOT CAN-FIND(FIRST bMunt WHERE bMunt.kode EQ bon.munt USE-INDEX munt-x1 NO-LOCK)).
            lNegen = bon.stempel EQ "O":u AND bon.korting NE 0 AND bon.korting NE ? AND lValuta.
        END.
        IF lAcht THEN DO:
            RUN LeesKlant(bon.klnr).
            RUN TelReden(8, "evaluated-orders":u, TRUE).
            RUN TelReden(8, "no-customer-cash-discount":u, NOT (bKlantCache.bestaat AND bKlantCache.kortKont GT 0)).
            lAcht = bKlantCache.bestaat AND bKlantCache.kortKont GT 0.
        END.
        ASSIGN cBtw = "" lSamen = FALSE lMeer = FALSE lDeel = FALSE dBruto = 0 dKost = 0 dRecupel = 0
               lOngeldigeBtw = FALSE.
        IF (NOT lGevonden[8] AND syspara.swPrijsSamengesteld) OR lTien THEN DO:
            FOR EACH bonlijn NO-LOCK USE-INDEX bonlijn-x1 WHERE bonlijn.bonnr EQ bon.bonnr:
                IF NOT lGevonden[8] AND syspara.swPrijsSamengesteld THEN DO:
                    ASSIGN lMeer = lMeer OR bonlijn.meer_min NE 0
                           lDeel = lDeel OR bonlijn.afgehaald NE 0.
                    IF NOT lSamen AND bonlijn.artnr NE "" AND bonlijn.artnr NE ? THEN DO:
                        RUN LeesArtikel(bonlijn.artnr).
                        IF bArtikelCache.bestaat AND bArtikelCache.samengesteld THEN lSamen = TRUE.
                    END.
                END.
                IF lTien THEN DO:
                    IF bonlijn.bedrag + bonlijn.totaal-recupel NE 0 THEN DO:
                        IF bonlijn.btw-kode EQ "" OR bonlijn.btw-kode EQ ? THEN lOngeldigeBtw = TRUE.
                        ELSE RUN VoegBtw(bonlijn.btw-kode, INPUT-OUTPUT cBtw).
                    END.
                    dRecupel = dRecupel + bonlijn.totaal-recupel.
                    IF bonlijn.bedrag NE 0 THEN
                        ASSIGN dBruto = dBruto + bonlijn.bedrag
                               dKost = dKost + ROUND(bonlijn.aantal * bonlijn.aprijs, 2).
                END.
                IF lSamen AND lMeer AND lDeel AND NOT lTien THEN LEAVE.
            END.
        END.
        dVerkoop = dBruto * (1 - bon.korting / 100) + (IF syspara.swRecupel THEN dRecupel ELSE 0).
        IF NOT lGevonden[8] AND syspara.swPrijsSamengesteld THEN DO:
            RUN TelReden(8, "no-composite-article":u, NOT lSamen).
            RUN TelReden(8, "no-surcharge":u, NOT lMeer).
            RUN TelReden(8, "no-delivery":u, NOT lDeel).
        END.
        IF lTien THEN DO:
            lLaag = FALSE.
            IF dVerkoop NE 0 AND dVerkoop NE ? AND dKost NE 0 AND dKost NE ? THEN
                lLaag = (IF syspara.berekening EQ "Marge op aankoop":u THEN (dVerkoop / dKost - 1) * 100
                         ELSE (dVerkoop - dKost) / dVerkoop * 100) LE 30.
            RUN TelReden(10, "evaluated-orders":u, TRUE).
            RUN TelReden(10, "not-two-vat-codes":u, NUM-ENTRIES(cBtw) NE 2).
            RUN TelReden(10, "margin-not-calculable":u, dVerkoop EQ 0 OR dVerkoop EQ ? OR dKost EQ 0 OR dKost EQ ?).
            RUN TelReden(10, "margin-not-low-after-two-code-check":u, NUM-ENTRIES(cBtw) EQ 2 AND NOT lLaag).
            RUN TelReden(10, "attribute-vat-regime-not-enabled":u, NOT lBtw).
            RUN TelReden(10, "attribute-blank-vat-code":u, lOngeldigeBtw).
        END.
        IF lAcht AND lSamen AND lMeer AND lDeel THEN RUN Kies(8, 0, 0, bon.bonnr).
        IF lNegen THEN RUN Kies(9, 0, 0, bon.bonnr).
        IF lTien AND lLaag AND NUM-ENTRIES(cBtw) EQ 2 THEN
            RUN Kies(10, 0, 0, bon.bonnr).
    END.
    PUT UNFORMATTED "WEEK53 bons done; scanned " iAantal " elapsed-ms " (ETIME - iStart) SKIP.
END PROCEDURE.

PROCEDURE ZoekOpenBon:
    DEFINE VARIABLE iGecontroleerd AS INTEGER NO-UNDO.
    DEFINE VARIABLE lValuta AS LOGICAL NO-UNDO.

    PUT UNFORMATTED "WEEK53 profile 9: checking up to 2000 open orders" SKIP.
    FOR EACH bOpenBon NO-LOCK USE-INDEX bon-x2 WHERE bOpenBon.stempel EQ "O":u:
        iGecontroleerd = iGecontroleerd + 1.
        IF NOT ((bOpenBon.bonnr GE MAXIMUM(1, iBonMin[1] - iOuder * iVenster) AND bOpenBon.bonnr LE iBonMax[1])
            OR (bOpenBon.bonnr GE MAXIMUM(5000001, iBonMin[2] - iOuder * iVenster) AND bOpenBon.bonnr LE iBonMax[2])) THEN DO:
            lValuta = IsValutaOfZonderBtw(bOpenBon.munt, bOpenBon.btw-reg).
            RUN TelReden(9, "indexed-fallback-evaluated-open-orders":u, TRUE).
            RUN TelReden(9, "indexed-fallback-no-header-discount":u, NOT (bOpenBon.korting NE 0 AND bOpenBon.korting NE ?)).
            RUN TelReden(9, "indexed-fallback-no-foreign-currency-or-vat-exemption":u, NOT lValuta).
            IF bOpenBon.korting NE 0 AND bOpenBon.korting NE ? AND lValuta THEN DO:
                RUN Kies(9, 0, 0, bOpenBon.bonnr).
                LEAVE.
            END.
        END.
        IF iGecontroleerd GE 2000 THEN LEAVE.
    END.
    PUT UNFORMATTED "WEEK53 profile 9: checked " iGecontroleerd " open orders" SKIP.
END PROCEDURE.

FUNCTION IsValutaOfZonderBtw RETURNS LOGICAL (INPUT pcMunt AS CHARACTER, INPUT piRegime AS INTEGER):
    DEFINE BUFFER bRegime FOR btw-regime.
    FIND FIRST bRegime NO-LOCK USE-INDEX btw-reg-x1 WHERE bRegime.kode EQ piRegime NO-ERROR.
    IF AVAILABLE bRegime AND bRegime.sw1 EQ FALSE THEN RETURN TRUE.
    RETURN pcMunt NE "" AND pcMunt NE ? AND pcMunt NE "EUR":u.
END FUNCTION.

PROCEDURE LeesKlant:
    DEFINE INPUT PARAMETER piKlant AS INTEGER NO-UNDO.
    FIND bKlantCache WHERE bKlantCache.klnr EQ piKlant NO-ERROR.
    IF AVAILABLE bKlantCache THEN RETURN.
    CREATE bKlantCache.
    bKlantCache.klnr = piKlant.
    FIND FIRST bKlant NO-LOCK USE-INDEX klant-x1 WHERE bKlant.klnr EQ piKlant NO-ERROR.
    IF AVAILABLE bKlant THEN
        ASSIGN bKlantCache.bestaat = TRUE bKlantCache.soort = bKlant.soort
               bKlantCache.soort2 = bKlant.soort2 bKlantCache.kortKont = bKlant.kort-kont.
END PROCEDURE.

PROCEDURE LeesArtikel:
    DEFINE INPUT PARAMETER pcArtikel AS CHARACTER NO-UNDO.
    DEFINE VARIABLE iDot AS INTEGER NO-UNDO.
    DEFINE BUFFER bProfiel FOR art_profiel.
    FIND bArtikelCache WHERE bArtikelCache.artnr EQ pcArtikel NO-ERROR.
    IF AVAILABLE bArtikelCache THEN RETURN.
    CREATE bArtikelCache.
    bArtikelCache.artnr = pcArtikel.
    FIND FIRST bArtikel NO-LOCK USE-INDEX artikel-x01 WHERE bArtikel.artnr EQ pcArtikel NO-ERROR.
    IF AVAILABLE bArtikel THEN DO:
        iDot = INDEX(bArtikel.artnr, ".":u).
        ASSIGN bArtikelCache.bestaat = TRUE bArtikelCache.groep = bArtikel.groep bArtikelCache.recupel = bArtikel.recupel
               bArtikelCache.samengesteld = bArtikel.soort bArtikelCache.uitverkoop = bArtikel.uitverkoop
               bArtikelCache.voorzet = IF iDot GT 0 THEN SUBSTRING(bArtikel.artnr, 1, iDot) ELSE "".
        IF syspara.swLed THEN DO:
            FIND FIRST bProfiel WHERE bProfiel.artnr EQ pcArtikel USE-INDEX art_profiel-x1 NO-LOCK NO-ERROR.
            IF AVAILABLE bProfiel THEN bArtikelCache.profielgroep = bProfiel.profielgroep.
        END.
    END.
END PROCEDURE.

FUNCTION HeeftKorting RETURNS LOGICAL (INPUT pcKlant AS CHARACTER, INPUT pcArtikel AS CHARACTER,
    INPUT plGroep AS LOGICAL):
    FIND ttKorting WHERE ttKorting.klantSleutel EQ pcKlant AND ttKorting.artikelSleutel EQ pcArtikel
        AND ttKorting.groep EQ plGroep NO-ERROR.
    IF NOT AVAILABLE ttKorting THEN DO:
        CREATE ttKorting.
        ASSIGN ttKorting.klantSleutel = pcKlant ttKorting.artikelSleutel = pcArtikel ttKorting.groep = plGroep
               ttKorting.bestaat = CAN-FIND(FIRST korting WHERE korting.klnr EQ pcKlant
                   AND korting.artnr EQ pcArtikel AND korting.swGroep EQ plGroep USE-INDEX korting-x1 NO-LOCK).
    END.
    RETURN ttKorting.bestaat.
END FUNCTION.

FUNCTION KlantHit RETURNS LOGICAL (INPUT pcKlant AS CHARACTER, INPUT plGroep AS LOGICAL):
    RETURN HeeftKorting(pcKlant, bArtikelCache.artnr, plGroep)
        OR (bArtikelCache.profielgroep NE "" AND HeeftKorting(pcKlant, bArtikelCache.profielgroep, plGroep))
        OR HeeftKorting(pcKlant, bArtikelCache.voorzet, plGroep)
        OR HeeftKorting(pcKlant, bArtikelCache.groep, plGroep)
        OR HeeftKorting(pcKlant, "*":u, plGroep).
END FUNCTION.

FUNCTION HeeftMaximum RETURNS LOGICAL (INPUT pcVoorzet AS CHARACTER):
    DEFINE BUFFER bVoorzet FOR lever-voorzet.
    FIND ttVoorzet WHERE ttVoorzet.voorzet EQ pcVoorzet NO-ERROR.
    IF NOT AVAILABLE ttVoorzet THEN DO:
        CREATE ttVoorzet.
        ttVoorzet.voorzet = pcVoorzet.
        FIND FIRST bVoorzet WHERE bVoorzet.voorzetsel EQ pcVoorzet USE-INDEX lever-voorzet-x2 NO-LOCK NO-ERROR.
        IF AVAILABLE bVoorzet THEN ttVoorzet.maxKorting = bVoorzet.maxKorting GT 0.
    END.
    RETURN ttVoorzet.maxKorting.
END FUNCTION.

FUNCTION HeeftNetto RETURNS LOGICAL (INPUT pcArtikel AS CHARACTER, INPUT pcSoort AS CHARACTER, INPUT pdAantal AS DECIMAL):
    FIND ttNetto WHERE ttNetto.artnr EQ pcArtikel AND ttNetto.soort EQ pcSoort
        AND ttNetto.aantal EQ pdAantal NO-ERROR.
    IF NOT AVAILABLE ttNetto THEN DO:
        CREATE ttNetto.
        ASSIGN ttNetto.artnr = pcArtikel ttNetto.soort = pcSoort ttNetto.aantal = pdAantal
               ttNetto.bestaat = CAN-FIND(FIRST art_netto WHERE art_netto.artnr EQ pcArtikel
                   AND art_netto.soort EQ pcSoort AND art_netto.aantal EQ pdAantal USE-INDEX art_netto NO-LOCK).
    END.
    RETURN ttNetto.bestaat.
END FUNCTION.

PROCEDURE VoegBtw:
    DEFINE INPUT PARAMETER pcCode AS CHARACTER NO-UNDO.
    DEFINE INPUT-OUTPUT PARAMETER pcCodes AS CHARACTER NO-UNDO.
    IF pcCode NE ? AND pcCode NE "" AND LOOKUP(pcCode, pcCodes) EQ 0 THEN
        pcCodes = pcCodes + (IF pcCodes EQ "" THEN "" ELSE ",":u) + pcCode.
END PROCEDURE.

PROCEDURE Kies:
    DEFINE INPUT PARAMETER piProfiel AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER piOffnr AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER piVersie AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER piBonnr AS INTEGER NO-UNDO.
    IF CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ piProfiel) THEN RETURN.
    CREATE ttKandidaat.
    ASSIGN ttKandidaat.profiel = piProfiel ttKandidaat.offnr = piOffnr
        ttKandidaat.versie = piVersie ttKandidaat.bonnr = piBonnr
        lGevonden[piProfiel] = TRUE.
    PUT UNFORMATTED "WEEK53 profile " piProfiel " found" SKIP.
END PROCEDURE.

PROCEDURE TelReden:
    DEFINE INPUT PARAMETER piProfiel AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER pcKenmerk AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER plTel AS LOGICAL NO-UNDO.
    FIND ttReden WHERE ttReden.profiel EQ piProfiel AND ttReden.kenmerk EQ pcKenmerk NO-ERROR.
    IF NOT AVAILABLE ttReden THEN DO:
        CREATE ttReden.
        ASSIGN ttReden.profiel = piProfiel ttReden.kenmerk = pcKenmerk.
    END.
    IF plTel THEN ttReden.aantal = ttReden.aantal + 1.
END PROCEDURE.
