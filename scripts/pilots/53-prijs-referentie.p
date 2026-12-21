BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE TEMP-TABLE ttBtw NO-UNDO
    FIELD kode AS CHARACTER
    FIELD netto AS DECIMAL
    FIELD recupel AS DECIMAL
    INDEX idx IS UNIQUE kode.

DEFINE TEMP-TABLE ttAfBtw NO-UNDO
    FIELD kode AS CHARACTER
    FIELD basis AS DECIMAL
    INDEX idx IS UNIQUE kode.

DEFINE VARIABLE lBtw AS LOGICAL NO-UNDO.
DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
DEFINE VARIABLE cKortArt AS CHARACTER NO-UNDO.
DEFINE VARIABLE lKortArt AS LOGICAL NO-UNDO.
DEFINE VARIABLE dKortPct AS DECIMAL NO-UNDO.
DEFINE VARIABLE dKortVast AS DECIMAL NO-UNDO.
DEFINE VARIABLE dKvkPct AS DECIMAL NO-UNDO.
DEFINE VARIABLE dKost AS DECIMAL NO-UNDO.
DEFINE VARIABLE dAfNet AS DECIMAL NO-UNDO.
DEFINE VARIABLE dAfRec AS DECIMAL NO-UNDO.
DEFINE VARIABLE dAfBtw AS DECIMAL NO-UNDO.
DEFINE VARIABLE dAfLijn AS DECIMAL NO-UNDO.
DEFINE VARIABLE dAfLijnRec AS DECIMAL NO-UNDO.
DEFINE VARIABLE iOffnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iVersie AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonnr AS INTEGER NO-UNDO.
DEFINE VARIABLE dLijn AS DECIMAL NO-UNDO.
DEFINE VARIABLE dLijnRec AS DECIMAL NO-UNDO.
DEFINE VARIABLE dReferentiePrijs AS DECIMAL NO-UNDO.
DEFINE VARIABLE dReferentieKost AS DECIMAL NO-UNDO.
DEFINE VARIABLE dReferentieKorting AS DECIMAL NO-UNDO.
DEFINE VARIABLE cKlantSoort AS CHARACTER NO-UNDO.
DEFINE VARIABLE lReprice AS LOGICAL NO-UNDO.

{53-prijs-4500.i}

IF NUM-ENTRIES(SESSION:PARAMETER) LT 3 OR NUM-ENTRIES(SESSION:PARAMETER) GT 4 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Gebruik -param offnr,versie,bonnr[,herprijs].":u).
ASSIGN iOffnr = INTEGER(ENTRY(1, SESSION:PARAMETER))
       iVersie = INTEGER(ENTRY(2, SESSION:PARAMETER))
       iBonnr = INTEGER(ENTRY(3, SESSION:PARAMETER)).
IF NUM-ENTRIES(SESSION:PARAMETER) EQ 4 THEN lReprice = ENTRY(4, SESSION:PARAMETER) EQ "herprijs":u.
FIND FIRST syspara NO-LOCK.
cKortArt = syspara.kort-artnr.
EXPORT DELIMITER ";" "peildatum" TODAY "margeformule" syspara.berekening "recupel" syspara.swRecupel.

IF iOffnr NE 0 THEN DO:
    FIND FIRST offerte NO-LOCK WHERE offerte.offnr EQ iOffnr AND offerte.versie EQ iVersie.
    FIND FIRST btw-regime NO-LOCK WHERE btw-regime.kode EQ offerte.btw-reg.
    ASSIGN lBtw = btw-regime.sw1 cType = offerte.type-korting
        dKortPct = offerte.korting dKortVast = offerte.kort-bedrag dKvkPct = offerte.kort-kont.
    FIND FIRST klant NO-LOCK WHERE klant.klnr EQ offerte.klnr.
    cKlantSoort = IF cType EQ "K2":u THEN klant.soort2 ELSE klant.soort.
    EXPORT DELIMITER ";" "offerte" iOffnr iVersie offerte.btw-reg offerte.munt cType.
    FOR EACH offlijn OF offerte NO-LOCK WHERE NOT offlijn.variante BY offlijn.lijnnr:
        IF cKortArt NE "" AND cKortArt EQ offlijn.artnr THEN lKortArt = TRUE.
        ASSIGN dReferentiePrijs = offlijn.vprijs dReferentieKost = offlijn.aprijs dReferentieKorting = offlijn.korting.
        IF lReprice AND offlijn.artnr NE "" AND NOT offlijn.subtotaal AND NOT offlijn.kolomtitel
            AND NOT offlijn.infolijn AND offlijn.artnr NE cKortArt THEN DO:
            RUN Herprijs(offlijn.artnr, offerte.klnr, offerte.soort, cKlantSoort, offlijn.aantal,
                offlijn.groepnr NE 0, offlijn.uitverkoop, OUTPUT dReferentiePrijs, OUTPUT dReferentieKost,
                OUTPUT dReferentieKorting).
            IF cType EQ "K4":u THEN dReferentieKorting = offlijn.korting.
        END.
        ASSIGN dLijn = 0 dLijnRec = offlijn.totaal-recupel.
        IF NOT offlijn.kolomtitel AND NOT offlijn.infolijn AND
            (offlijn.groepnr EQ 0 OR offlijn.subtotaal) THEN
            dLijn = ROUND((offlijn.aantal * dReferentiePrijs + offlijn.meer_min) * (1 - dReferentieKorting / 100), 2).
        RUN Groepeer(offlijn.btw-kode, dLijn, dLijnRec).
        IF dLijn NE 0 OR (dReferentiePrijs EQ 0 AND offlijn.groepnr EQ 0 AND offlijn.subgroepnr EQ 0) THEN
            dKost = dKost + offlijn.aantal * dReferentieKost.
        EXPORT DELIMITER ";" "lijn" offlijn.lijnnr offlijn.artnr offlijn.aantal dReferentiePrijs
            dReferentieKost dReferentieKorting offlijn.btw-kode dLijn dLijnRec.
    END.
    RUN Totalen(FALSE).
END.

IF iBonnr NE 0 THEN DO:
    EMPTY TEMP-TABLE ttBtw.
    FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ iBonnr.
    FIND FIRST btw-regime NO-LOCK WHERE btw-regime.kode EQ bon.btw-reg.
    ASSIGN lBtw = btw-regime.sw1 cType = "K5":u dKortPct = bon.korting dKortVast = 0
        dKvkPct = bon.kort-kont dKost = 0.
    EXPORT DELIMITER ";" "bon" iBonnr bon.btw-reg bon.munt bon.stempel.
    FOR EACH bonlijn OF bon NO-LOCK BY bonlijn.lijnnr:
        ASSIGN dLijn = 0 dLijnRec = bonlijn.totaal-recupel.
        IF NOT bonlijn.kolomtitel AND NOT bonlijn.infolijn AND
            (bonlijn.groepnr EQ 0 OR bonlijn.subtotaal) THEN
            dLijn = ROUND((bonlijn.aantal * bonlijn.vprijs + bonlijn.meer_min) * (1 - bonlijn.korting / 100), 2).
        RUN Groepeer(bonlijn.btw-kode, dLijn, dLijnRec).
        IF dLijn NE 0 THEN dKost = dKost + ROUND(bonlijn.aantal * bonlijn.aprijs, 2).
        IF bonlijn.afgehaald NE 0 THEN DO:
            ASSIGN dAfLijn = ROUND(bonlijn.afgehaald * (bonlijn.vprijs * (1 - bonlijn.korting / 100)), 2)
                dAfLijnRec = ROUND(bonlijn.afgehaald * bonlijn.recupel, 2).
            IF dAfLijn + dAfLijnRec NE 0 THEN DO:
                ASSIGN dAfNet = dAfNet + dAfLijn dAfRec = dAfRec + dAfLijnRec.
                IF lBtw THEN DO:
                    FIND ttAfBtw WHERE ttAfBtw.kode EQ bonlijn.btw-kode NO-ERROR.
                    IF NOT AVAILABLE ttAfBtw THEN DO:
                        CREATE ttAfBtw.
                        ttAfBtw.kode = bonlijn.btw-kode.
                    END.
                    ttAfBtw.basis = ttAfBtw.basis + dAfLijn + dAfLijnRec.
                END.
            END.
        END.
        EXPORT DELIMITER ";" "lijn" bonlijn.lijnnr bonlijn.artnr bonlijn.aantal bonlijn.vprijs
            bonlijn.aprijs bonlijn.korting bonlijn.btw-kode dLijn dLijnRec bonlijn.afgehaald.
    END.
    RUN Totalen(TRUE).
    IF CAN-FIND(FIRST ttAfBtw) THEN DO:
        IF CAN-FIND(FIRST ttAfBtw WHERE ttAfBtw.kode EQ "" OR ttAfBtw.kode EQ ?) THEN
            UNDO, THROW NEW Progress.Lang.AppError("Ontbrekende BTW-code op afgehaalde regel.":u, 400).
        FOR EACH ttAfBtw:
            FIND FIRST btw-kode NO-LOCK WHERE btw-kode.kode EQ ttAfBtw.kode.
            dAfBtw = dAfBtw + ROUND(ttAfBtw.basis * btw-kode.btw / 100, 2).
        END.
    END.
    EXPORT DELIMITER ";" "afgehaald-netto-recupel-btw-incl-kvk"
        dAfNet dAfRec dAfBtw (dAfNet + dAfRec + dAfBtw) ROUND(dAfNet * dKvkPct / 100, 2).
END.

PROCEDURE Groepeer:
    DEFINE INPUT PARAMETER pcCode AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pdNetto AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pdRecupel AS DECIMAL NO-UNDO.
    IF pdNetto EQ 0 AND pdRecupel EQ 0 THEN RETURN.
    FIND FIRST ttBtw WHERE ttBtw.kode EQ (IF lBtw THEN pcCode ELSE "") NO-ERROR.
    IF NOT AVAILABLE ttBtw THEN DO:
        CREATE ttBtw.
        ttBtw.kode = IF lBtw THEN pcCode ELSE "".
    END.
    ASSIGN ttBtw.netto = ttBtw.netto + pdNetto ttBtw.recupel = ttBtw.recupel + pdRecupel.
END PROCEDURE.

{53-prijs-herprijs.i}

PROCEDURE Totalen:
    DEFINE INPUT PARAMETER plBon AS LOGICAL NO-UNDO.
    DEFINE VARIABLE dNet AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dRuw AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dRec AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dVat AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dKort AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dGrondslag AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dBtw AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dVerkoop AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dMargeA AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dMargeV AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dMarge AS DECIMAL NO-UNDO.
    DEFINE VARIABLE iGroepen AS INTEGER NO-UNDO.
    FOR EACH ttBtw:
        iGroepen = iGroepen + 1.
        IF iGroepen GT 2 THEN UNDO, THROW NEW Progress.Lang.AppError("Meer dan twee BTW-codes (DB-12).":u, 400).
        dKort = IF cType EQ "K5":u THEN ttBtw.netto * dKortPct / 100
            ELSE IF cType EQ "K3":u AND NOT lKortArt THEN dKortVast ELSE 0.
        ASSIGN dGrondslag = ttBtw.netto - dKort + ttBtw.recupel dBtw = 0.
        IF lBtw THEN DO:
            FIND FIRST btw-kode NO-LOCK WHERE btw-kode.kode EQ ttBtw.kode.
            dBtw = ROUND(dGrondslag * btw-kode.btw / 100, 2).
            EXPORT DELIMITER ";" "btw" ttBtw.kode btw-kode.btw dGrondslag dBtw.
        END.
        ASSIGN dNet = dNet + ttBtw.netto - dKort dRuw = dRuw + ttBtw.netto
            dRec = dRec + ttBtw.recupel dVat = dVat + dBtw.
    END.
    ASSIGN dVerkoop = dNet + (IF syspara.swRecupel THEN dRec ELSE 0)
        dMargeA = IF dKost NE 0 THEN 100 * dVerkoop / dKost - 100 ELSE ?
        dMargeV = IF dVerkoop NE 0 THEN 100 * (dVerkoop - dKost) / dVerkoop ELSE ?
        dMarge = IF syspara.berekening EQ "Marge op aankoop":u THEN dMargeA ELSE dMargeV.
    EXPORT DELIMITER ";" "netto-korting-recupel-btw-incl-kvk-aankoop-marge-kleur"
        ROUND(dNet, 2) ROUND(dRuw - dNet, 2) dRec dVat ROUND(dNet + dRec + dVat, 2)
        ROUND((IF plBon THEN dRuw ELSE dNet) * dKvkPct / 100, 2) dKost ROUND(dMarge, 2)
        (IF dMarge EQ ? THEN 0 ELSE IF dMarge LE 30 THEN 12 ELSE IF dMarge GE 50 THEN 9 ELSE 0).
    EXPORT DELIMITER ";" "marge-aankoop-verkoop" ROUND(dMargeA, 2) ROUND(dMargeV, 2).
END PROCEDURE.
