BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE TEMP-TABLE ttKandidaat NO-UNDO
    FIELD profiel AS INTEGER
    FIELD offnr AS INTEGER
    FIELD versie AS INTEGER
    FIELD bonnr AS INTEGER
    INDEX idx IS UNIQUE profiel.

DEFINE BUFFER bKlant FOR klant.
DEFINE BUFFER bBtw FOR btw-regime.
DEFINE BUFFER bOffEinde FOR offerte.
DEFINE BUFFER bBonEinde FOR bon.
DEFINE VARIABLE dPeil AS DATE NO-UNDO.
DEFINE VARIABLE cKortArt AS CHARACTER NO-UNDO.
DEFINE VARIABLE cBtw AS CHARACTER NO-UNDO.
DEFINE VARIABLE cVoorzet AS CHARACTER NO-UNDO.
DEFINE VARIABLE iDot AS INTEGER NO-UNDO.
DEFINE VARIABLE iBon AS INTEGER NO-UNDO.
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
DEFINE VARIABLE lSamen AS LOGICAL NO-UNDO.
DEFINE VARIABLE lMeer AS LOGICAL NO-UNDO.
DEFINE VARIABLE lDeel AS LOGICAL NO-UNDO.
DEFINE VARIABLE dBruto AS DECIMAL NO-UNDO.
DEFINE VARIABLE dKost AS DECIMAL NO-UNDO.
DEFINE VARIABLE iProfiel AS INTEGER NO-UNDO.
DEFINE VARIABLE iVenster AS INTEGER NO-UNDO INITIAL 2000.
DEFINE VARIABLE iOffMin AS INTEGER NO-UNDO.
DEFINE VARIABLE iOffMax AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonMin AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonMax AS INTEGER NO-UNDO.
DEFINE VARIABLE cType AS CHARACTER NO-UNDO.

{53-prijs-4500.i}

OUTPUT TO TERMINAL UNBUFFERED.
dPeil = TODAY.
IF SESSION:PARAMETER NE "" THEN DO:
    IF ENTRY(1, SESSION:PARAMETER) NE "" THEN dPeil = DATE(ENTRY(1, SESSION:PARAMETER)).
    IF NUM-ENTRIES(SESSION:PARAMETER) EQ 2 THEN iVenster = INTEGER(ENTRY(2, SESSION:PARAMETER)).
    IF NUM-ENTRIES(SESSION:PARAMETER) GT 2 OR iVenster EQ ? OR iVenster LT 1 OR iVenster GT 20000 THEN
        UNDO, THROW NEW Progress.Lang.AppError("Gebruik [peildatum][,venster 1-20000].":u).
END.
FIND FIRST syspara NO-LOCK.
cKortArt = syspara.kort-artnr.

PUT UNFORMATTED "WEEK53 bounds: reading latest offerte and bon keys" SKIP.
FIND LAST bOffEinde USE-INDEX offerte-x1 NO-LOCK NO-ERROR.
IF AVAILABLE bOffEinde THEN iOffMax = bOffEinde.offnr.
FIND LAST bBonEinde USE-INDEX bon-x1 NO-LOCK NO-ERROR.
IF AVAILABLE bBonEinde THEN iBonMax = bBonEinde.bonnr.
ASSIGN iOffMin = MAXIMUM(1, iOffMax - iVenster + 1)
       iBonMin = MAXIMUM(1, iBonMax - iVenster + 1).

EXPORT DELIMITER ";" "peildatum" dPeil "berekening" syspara.berekening "recupel" syspara.swRecupel.
EXPORT DELIMITER ";" "profiel" "offnr" "versie" "bonnr".
DO iProfiel = 1 TO 10:
    IF iProfiel LE 7 THEN DO:
        PUT UNFORMATTED "WEEK53 profile " iProfiel " start offnr " iOffMin ".." iOffMax SKIP.
        RUN ZoekOfferte(iProfiel).
    END.
    ELSE DO:
        PUT UNFORMATTED "WEEK53 profile " iProfiel " start bonnr " iBonMin ".." iBonMax SKIP.
        RUN ZoekBon(iProfiel).
    END.
    FIND FIRST ttKandidaat WHERE ttKandidaat.profiel EQ iProfiel NO-ERROR.
    IF AVAILABLE ttKandidaat THEN DO:
        EXPORT DELIMITER ";" ttKandidaat.
        PUT UNFORMATTED "WEEK53 profile " iProfiel " found" SKIP.
    END.
    ELSE DO:
        EXPORT DELIMITER ";" iProfiel "GEEN KANDIDAAT".
        PUT UNFORMATTED "WEEK53 profile " iProfiel " no match in window" SKIP.
    END.
END.
PUT UNFORMATTED "WEEK53_CANDIDATES_OK" SKIP.
OUTPUT CLOSE.

PROCEDURE ZoekOfferte:
    DEFINE INPUT PARAMETER piProfiel AS INTEGER NO-UNDO.
    IF piProfiel EQ 7 AND NOT syspara.swNettoPrijs THEN RETURN.
    cType = IF piProfiel LT 7 THEN ENTRY(piProfiel, "K1,K2,K3,K3,K4,K5":u) ELSE "".
    FOR EACH offerte NO-LOCK USE-INDEX offerte-x1
    WHERE offerte.offnr GE iOffMin AND offerte.offnr LE iOffMax
    BY offerte.offnr DESCENDING BY offerte.versie DESCENDING:
        IF (piProfiel LT 7 AND offerte.type-korting NE cType)
            OR (piProfiel EQ 7 AND LOOKUP(offerte.type-korting, "K1,K2,K3,K4,K5":u) EQ 0)
            OR (piProfiel EQ 4 AND offerte.kort-bedrag LE 0)
            OR ((piProfiel EQ 5 OR piProfiel EQ 6) AND offerte.korting LE 0)
            OR CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.offnr EQ offerte.offnr) THEN NEXT.
        FIND FIRST bKlant NO-LOCK USE-INDEX klant-x1 WHERE bKlant.klnr EQ offerte.klnr NO-ERROR.
        IF NOT AVAILABLE bKlant THEN NEXT.
        IF piProfiel EQ 2 AND bKlant.soort2 EQ bKlant.soort THEN NEXT.
        ASSIGN cBtw = "" iBon = 0 lArt = FALSE lVoorzet = FALSE lGroep = FALSE lMax = FALSE
            lKlant = FALSE lKortArt = FALSE lK3Regel = FALSE lSub = FALSE lUitzondering = FALSE
            lRecup = FALSE lNetto = FALSE lActie = FALSE.

        FOR EACH offlijn NO-LOCK USE-INDEX offlijn-x1
            WHERE offlijn.offnr EQ offerte.offnr AND offlijn.versie EQ offerte.versie AND NOT offlijn.variante:
            IF offlijn.bedrag NE 0 OR offlijn.totaal-recupel NE 0 THEN RUN VoegBtw(offlijn.btw-kode, INPUT-OUTPUT cBtw).
            IF offlijn.artnr EQ cKortArt AND cKortArt NE "" THEN
                ASSIGN lKortArt = TRUE lK3Regel = lK3Regel OR (offlijn.aantal EQ -1 AND offlijn.btw-kode EQ "3":u).
            IF offlijn.subtotaal AND (offlijn.groepnr NE 0 OR offlijn.subgroepnr NE 0) THEN lSub = TRUE.
            IF offlijn.groepnr EQ 0 AND offlijn.subgroepnr EQ 0 AND offlijn.korting NE offerte.korting
                AND NOT offlijn.subtotaal AND NOT offlijn.kolomtitel AND NOT offlijn.infolijn THEN lUitzondering = TRUE.
            IF piProfiel EQ 3 OR piProfiel EQ 4 OR piProfiel EQ 5 THEN NEXT.
            FIND FIRST artikel NO-LOCK USE-INDEX artikel-x01 WHERE artikel.artnr EQ offlijn.artnr NO-ERROR.
            IF NOT AVAILABLE artikel THEN NEXT.
            IF artikel.recupel GT 0 THEN lRecup = TRUE.
            iDot = INDEX(artikel.artnr, ".":u).
            cVoorzet = IF iDot GT 0 THEN SUBSTRING(artikel.artnr, 1, iDot) ELSE "".
            IF piProfiel EQ 1 THEN DO:
                IF CAN-FIND(FIRST korting WHERE korting.klnr EQ bKlant.soort
                    AND korting.artnr EQ artikel.artnr USE-INDEX korting-x1 NO-LOCK) THEN lArt = TRUE.
                ELSE IF cVoorzet NE "" AND CAN-FIND(FIRST korting WHERE korting.klnr EQ bKlant.soort
                    AND korting.artnr EQ cVoorzet USE-INDEX korting-x1 NO-LOCK) THEN lVoorzet = TRUE.
                ELSE IF artikel.groep NE "" AND CAN-FIND(FIRST korting WHERE korting.klnr EQ bKlant.soort
                    AND korting.artnr EQ artikel.groep USE-INDEX korting-x1 NO-LOCK) THEN lGroep = TRUE.
                IF NOT lMax AND cVoorzet NE "" AND CAN-FIND(FIRST lever-voorzet
                    WHERE lever-voorzet.voorzetsel EQ cVoorzet AND lever-voorzet.maxKorting GT 0
                    USE-INDEX lever-voorzet-x2 NO-LOCK) THEN lMax = TRUE.
                IF lArt AND lVoorzet AND lGroep AND lMax THEN LEAVE.
            END.
            IF piProfiel EQ 2 AND CAN-FIND(FIRST korting WHERE korting.klnr EQ STRING(bKlant.klnr)
                AND korting.artnr EQ artikel.artnr USE-INDEX korting-x1 NO-LOCK) THEN lKlant = TRUE.
            IF lKlant THEN LEAVE.
            IF piProfiel EQ 7 AND NOT lNetto AND CAN-FIND(FIRST art_netto WHERE art_netto.artnr EQ artikel.artnr
                AND art_netto.soort EQ offerte.soort AND art_netto.aantal EQ offlijn.aantal
                USE-INDEX art_netto NO-LOCK) THEN lNetto = TRUE.
            IF piProfiel EQ 7 AND NOT lActie AND CAN-FIND(FIRST actie WHERE actie.artnr EQ artikel.artnr AND actie.vdatum LE dPeil
                AND actie.tdatum GE dPeil AND actie.vprijs NE 0 USE-INDEX actie-x1 NO-LOCK) THEN lActie = TRUE.
            IF lNetto AND lActie THEN LEAVE.
        END.
        CASE piProfiel:
            WHEN 1 THEN IF NOT (lArt AND lVoorzet AND lGroep AND lMax) THEN NEXT.
            WHEN 2 THEN IF NOT lKlant THEN NEXT.
            WHEN 3 THEN IF NOT lK3Regel THEN NEXT.
            WHEN 4 THEN IF lKortArt OR NUM-ENTRIES(cBtw) NE 2 THEN NEXT.
            WHEN 5 THEN IF NOT (lSub AND lUitzondering) THEN NEXT.
            WHEN 6 THEN IF NOT lRecup OR NUM-ENTRIES(cBtw) NE 2 THEN NEXT.
            WHEN 7 THEN IF NOT (lNetto AND lActie) THEN NEXT.
        END CASE.
        FOR EACH bonlijn NO-LOCK USE-INDEX bonlijn-x9
            WHERE bonlijn.offnr EQ offerte.offnr AND bonlijn.versie EQ offerte.versie:
            IF CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.bonnr EQ bonlijn.bonnr) THEN NEXT.
            FIND FIRST bon NO-LOCK USE-INDEX bon-x1 WHERE bon.bonnr EQ bonlijn.bonnr NO-ERROR.
            IF AVAILABLE bon AND (offerte.type-korting NE "K5":u OR bon.korting EQ offerte.korting) THEN DO:
                iBon = bon.bonnr.
                LEAVE.
            END.
        END.

        IF iBon EQ 0 AND LOOKUP(STRING(piProfiel), "1,3,6,7":u) GT 0 THEN NEXT.
        RUN Kies(piProfiel, offerte.offnr, offerte.versie, iBon).
        RETURN.
    END.
END PROCEDURE.

PROCEDURE ZoekBon:
    DEFINE INPUT PARAMETER piProfiel AS INTEGER NO-UNDO.
    IF piProfiel EQ 8 AND NOT syspara.swPrijsSamengesteld THEN RETURN.
    FOR EACH bon NO-LOCK USE-INDEX bon-x1 WHERE bon.bonnr GE iBonMin AND bon.bonnr LE iBonMax BY bon.bonnr DESCENDING:
        IF CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.bonnr EQ bon.bonnr) THEN NEXT.
        IF piProfiel EQ 9 THEN DO:
            IF bon.stempel NE "O":u OR bon.korting EQ 0 THEN NEXT.
            FIND FIRST bBtw NO-LOCK USE-INDEX btw-reg-x1 WHERE bBtw.kode EQ bon.btw-reg NO-ERROR.
            IF bon.munt NE "EUR":u OR (AVAILABLE bBtw AND NOT bBtw.sw1) THEN DO:
                RUN Kies(piProfiel, 0, 0, bon.bonnr).
                RETURN.
            END.
            NEXT.
        END.
        FIND FIRST bKlant NO-LOCK USE-INDEX klant-x1 WHERE bKlant.klnr EQ bon.klnr NO-ERROR.
        IF NOT AVAILABLE bKlant THEN NEXT.
        IF piProfiel EQ 8 AND bKlant.kort-kont LE 0 THEN NEXT.
        ASSIGN cBtw = "" lSamen = FALSE lMeer = FALSE lDeel = FALSE dBruto = 0 dKost = 0.
        FOR EACH bonlijn NO-LOCK USE-INDEX bonlijn-x1 WHERE bonlijn.bonnr EQ bon.bonnr:
            IF piProfiel EQ 8 THEN DO:
                lMeer = lMeer OR bonlijn.meer_min NE 0.
                lDeel = lDeel OR (bonlijn.afgehaald NE 0 AND bonlijn.afgehaald LT bonlijn.aantal).
                IF NOT lSamen AND CAN-FIND(FIRST artikel
                    WHERE artikel.artnr EQ bonlijn.artnr AND artikel.soort USE-INDEX artikel-x01 NO-LOCK) THEN lSamen = TRUE.
                IF lSamen AND lMeer AND lDeel THEN LEAVE.
                NEXT.
            END.
            IF bonlijn.bedrag NE 0 OR bonlijn.totaal-recupel NE 0 THEN RUN VoegBtw(bonlijn.btw-kode, INPUT-OUTPUT cBtw).
            IF bonlijn.bedrag NE 0 THEN ASSIGN dBruto = dBruto + bonlijn.bedrag
                dKost = dKost + ROUND(bonlijn.aantal * bonlijn.aprijs, 2).
            IF NUM-ENTRIES(cBtw) GT 2 THEN LEAVE.
        END.
        IF (piProfiel EQ 8 AND lSamen AND lMeer AND lDeel)
            OR (piProfiel EQ 10 AND dBruto GT 0 AND dKost GT 0
                AND dBruto * (1 - bon.korting / 100) LE dKost * 1.3 AND NUM-ENTRIES(cBtw) EQ 2) THEN DO:
            RUN Kies(piProfiel, 0, 0, bon.bonnr).
            RETURN.
        END.
    END.
END PROCEDURE.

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
    IF CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ piProfiel)
        OR (piBonnr GT 0 AND CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.bonnr EQ piBonnr))
        OR (piOffnr GT 0 AND CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.offnr EQ piOffnr)) THEN RETURN.
    CREATE ttKandidaat.
    ASSIGN ttKandidaat.profiel = piProfiel ttKandidaat.offnr = piOffnr
        ttKandidaat.versie = piVersie ttKandidaat.bonnr = piBonnr.
END PROCEDURE.
