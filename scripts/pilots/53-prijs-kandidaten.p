BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE TEMP-TABLE ttKandidaat NO-UNDO
    FIELD profiel AS INTEGER
    FIELD offnr AS INTEGER
    FIELD versie AS INTEGER
    FIELD bonnr AS INTEGER
    INDEX idx IS UNIQUE profiel.

DEFINE BUFFER bKlant FOR klant.
DEFINE BUFFER bBtw FOR btw-regime.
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

{53-prijs-4500.i}

dPeil = TODAY.
IF SESSION:PARAMETER NE "" THEN dPeil = DATE(SESSION:PARAMETER).
FIND FIRST syspara NO-LOCK.
cKortArt = syspara.kort-artnr.

FOR EACH offerte NO-LOCK WHERE LOOKUP(offerte.type-korting, "K1,K2,K3,K4,K5":u) GT 0
    BY offerte.offnr DESCENDING BY offerte.versie DESCENDING:
    FIND FIRST bKlant NO-LOCK WHERE bKlant.klnr EQ offerte.klnr NO-ERROR.
    IF NOT AVAILABLE bKlant THEN NEXT.
    ASSIGN cBtw = "" iBon = 0 lArt = FALSE lVoorzet = FALSE lGroep = FALSE lMax = FALSE
        lKlant = FALSE lKortArt = FALSE lK3Regel = FALSE lSub = FALSE lUitzondering = FALSE
        lRecup = FALSE lNetto = FALSE lActie = FALSE.

    FOR EACH offlijn OF offerte NO-LOCK WHERE NOT offlijn.variante:
        IF offlijn.bedrag NE 0 OR offlijn.totaal-recupel NE 0 THEN RUN VoegBtw(offlijn.btw-kode, INPUT-OUTPUT cBtw).
        IF offlijn.artnr EQ cKortArt AND cKortArt NE "" THEN
            ASSIGN lKortArt = TRUE lK3Regel = lK3Regel OR (offlijn.aantal EQ -1 AND offlijn.btw-kode EQ "3":u).
        IF offlijn.subtotaal AND (offlijn.groepnr NE 0 OR offlijn.subgroepnr NE 0) THEN lSub = TRUE.
        IF offlijn.groepnr EQ 0 AND offlijn.subgroepnr EQ 0 AND offlijn.korting NE offerte.korting
            AND NOT offlijn.subtotaal AND NOT offlijn.kolomtitel AND NOT offlijn.infolijn THEN lUitzondering = TRUE.
        FIND FIRST artikel NO-LOCK WHERE artikel.artnr EQ offlijn.artnr NO-ERROR.
        IF NOT AVAILABLE artikel THEN NEXT.
        IF artikel.recupel GT 0 THEN lRecup = TRUE.
        iDot = INDEX(artikel.artnr, ".":u).
        cVoorzet = IF iDot GT 0 THEN SUBSTRING(artikel.artnr, 1, iDot) ELSE "".
        IF CAN-FIND(FIRST korting NO-LOCK WHERE korting.klnr EQ bKlant.soort AND korting.artnr EQ artikel.artnr) THEN lArt = TRUE.
        ELSE IF cVoorzet NE "" AND CAN-FIND(FIRST korting NO-LOCK WHERE korting.klnr EQ bKlant.soort
            AND korting.artnr EQ cVoorzet) THEN lVoorzet = TRUE.
        ELSE IF artikel.groep NE "" AND CAN-FIND(FIRST korting NO-LOCK WHERE korting.klnr EQ bKlant.soort
            AND korting.artnr EQ artikel.groep) THEN lGroep = TRUE.
        IF cVoorzet NE "" AND CAN-FIND(FIRST lever-voorzet NO-LOCK WHERE lever-voorzet.voorzetsel EQ cVoorzet
            AND lever-voorzet.maxKorting GT 0) THEN lMax = TRUE.
        IF CAN-FIND(FIRST korting NO-LOCK WHERE korting.klnr EQ STRING(bKlant.klnr)
            AND korting.artnr EQ artikel.artnr) THEN lKlant = TRUE.
        IF CAN-FIND(FIRST art_netto NO-LOCK WHERE art_netto.artnr EQ artikel.artnr
            AND art_netto.soort EQ offerte.soort AND art_netto.aantal EQ offlijn.aantal) THEN lNetto = TRUE.
        IF CAN-FIND(FIRST actie NO-LOCK WHERE actie.artnr EQ artikel.artnr AND actie.vdatum LE dPeil
            AND actie.tdatum GE dPeil AND actie.vprijs NE 0) THEN lActie = TRUE.
    END.
    FOR EACH bonlijn NO-LOCK WHERE bonlijn.offnr EQ offerte.offnr AND bonlijn.versie EQ offerte.versie:
        FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ bonlijn.bonnr NO-ERROR.
        IF AVAILABLE bon AND (offerte.type-korting NE "K5":u OR bon.korting EQ offerte.korting) THEN DO:
            iBon = bon.bonnr.
            LEAVE.
        END.
    END.

    CASE offerte.type-korting:
        WHEN "K1":u THEN IF iBon GT 0 AND lArt AND lVoorzet AND lGroep AND lMax THEN
            RUN Kies(1, offerte.offnr, offerte.versie, iBon).
        WHEN "K2":u THEN IF bKlant.soort2 NE bKlant.soort AND lKlant THEN
            RUN Kies(2, offerte.offnr, offerte.versie, iBon).
        WHEN "K3":u THEN DO:
            IF lK3Regel AND iBon GT 0 THEN RUN Kies(3, offerte.offnr, offerte.versie, iBon).
            IF NOT lKortArt AND offerte.kort-bedrag GT 0 AND NUM-ENTRIES(cBtw) EQ 2 THEN
                RUN Kies(4, offerte.offnr, offerte.versie, iBon).
        END.
        WHEN "K4":u THEN IF offerte.korting GT 0 AND lSub AND lUitzondering THEN
            RUN Kies(5, offerte.offnr, offerte.versie, iBon).
        WHEN "K5":u THEN IF offerte.korting GT 0 AND iBon GT 0 AND lRecup AND NUM-ENTRIES(cBtw) EQ 2 THEN
            RUN Kies(6, offerte.offnr, offerte.versie, iBon).
    END CASE.
    IF syspara.swNettoPrijs AND iBon GT 0 AND lNetto AND lActie THEN RUN Kies(7, offerte.offnr, offerte.versie, iBon).
    IF CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ 1)
        AND CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ 2)
        AND CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ 3)
        AND CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ 4)
        AND CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ 5)
        AND CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ 6)
        AND CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ 7) THEN LEAVE.
END.

FOR EACH bon NO-LOCK BY bon.bonnr DESCENDING:
    FIND FIRST bKlant NO-LOCK WHERE bKlant.klnr EQ bon.klnr NO-ERROR.
    IF NOT AVAILABLE bKlant THEN NEXT.
    FIND FIRST bBtw NO-LOCK WHERE bBtw.kode EQ bon.btw-reg NO-ERROR.
    IF bon.stempel EQ "O":u AND bon.korting NE 0
        AND (bon.munt NE "EUR":u OR (AVAILABLE bBtw AND NOT bBtw.sw1)) THEN RUN Kies(9, 0, 0, bon.bonnr).
    ASSIGN cBtw = "" lSamen = FALSE lMeer = FALSE lDeel = FALSE dBruto = 0 dKost = 0.
    FOR EACH bonlijn OF bon NO-LOCK:
        IF bonlijn.bedrag NE 0 OR bonlijn.totaal-recupel NE 0 THEN RUN VoegBtw(bonlijn.btw-kode, INPUT-OUTPUT cBtw).
        IF bonlijn.bedrag NE 0 THEN ASSIGN dBruto = dBruto + bonlijn.bedrag
            dKost = dKost + ROUND(bonlijn.aantal * bonlijn.aprijs, 2).
        lMeer = lMeer OR bonlijn.meer_min NE 0.
        lDeel = lDeel OR (bonlijn.afgehaald NE 0 AND bonlijn.afgehaald LT bonlijn.aantal).
        IF CAN-FIND(FIRST artikel NO-LOCK WHERE artikel.artnr EQ bonlijn.artnr AND artikel.soort) THEN lSamen = TRUE.
    END.
    IF syspara.swPrijsSamengesteld AND bKlant.kort-kont GT 0 AND lSamen AND lMeer AND lDeel THEN RUN Kies(8, 0, 0, bon.bonnr).
    IF dBruto GT 0 AND dKost GT 0 AND dBruto * (1 - bon.korting / 100) LE dKost * 1.3
        AND NUM-ENTRIES(cBtw) EQ 2 THEN RUN Kies(10, 0, 0, bon.bonnr).
    IF CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ 8)
        AND CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ 9)
        AND CAN-FIND(FIRST ttKandidaat WHERE ttKandidaat.profiel EQ 10) THEN LEAVE.
END.

EXPORT DELIMITER ";" "peildatum" dPeil "berekening" syspara.berekening "recupel" syspara.swRecupel.
EXPORT DELIMITER ";" "profiel" "offnr" "versie" "bonnr".
DO iDot = 1 TO 10:
    FIND FIRST ttKandidaat WHERE ttKandidaat.profiel EQ iDot NO-ERROR.
    IF AVAILABLE ttKandidaat THEN EXPORT DELIMITER ";" ttKandidaat.
    ELSE EXPORT DELIMITER ";" iDot "GEEN KANDIDAAT".
END.
PUT UNFORMATTED "WEEK53_CANDIDATES_OK" SKIP.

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
