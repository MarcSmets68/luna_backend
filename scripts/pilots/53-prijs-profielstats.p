BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE TEMP-TABLE ttStat NO-UNDO
    FIELD document AS CHARACTER
    FIELD maat AS CHARACTER
    FIELD waarde AS CHARACTER CASE-SENSITIVE
    FIELD aantal AS INTEGER
    FIELD voorbeeld AS CHARACTER
    INDEX idx IS UNIQUE document maat waarde.

DEFINE TEMP-TABLE ttCodes NO-UNDO
    FIELD kode AS CHARACTER
    INDEX idx IS UNIQUE kode.

DEFINE TEMP-TABLE ttArtikel NO-UNDO
    FIELD artnr AS CHARACTER
    FIELD recupel AS LOGICAL
    FIELD samengesteld AS LOGICAL
    FIELD actie AS LOGICAL
    INDEX idx IS UNIQUE artnr.

DEFINE TEMP-TABLE ttNetto NO-UNDO
    FIELD artnr AS CHARACTER
    FIELD soort AS CHARACTER
    FIELD aantal AS DECIMAL
    FIELD bestaat AS LOGICAL
    INDEX idx IS UNIQUE artnr soort aantal.

DEFINE TEMP-TABLE ttKlant NO-UNDO
    FIELD klnr AS INTEGER
    FIELD soort AS CHARACTER INITIAL ?
    FIELD soort2 AS CHARACTER INITIAL ?
    FIELD kvk AS LOGICAL
    INDEX idx IS UNIQUE klnr.

DEFINE BUFFER bArtikel FOR artikel.
DEFINE BUFFER bKlant FOR klant.
DEFINE BUFFER bBtw FOR btw-regime.
DEFINE BUFFER bArtikelCache FOR ttArtikel.
DEFINE BUFFER bKlantCache FOR ttKlant.
DEFINE VARIABLE cDocument AS CHARACTER NO-UNDO.
DEFINE VARIABLE cVoorbeeld AS CHARACTER NO-UNDO.
DEFINE VARIABLE lRecupel AS LOGICAL NO-UNDO.
DEFINE VARIABLE lNetto AS LOGICAL NO-UNDO.
DEFINE VARIABLE lActie AS LOGICAL NO-UNDO.
DEFINE VARIABLE lSamen AS LOGICAL NO-UNDO.
DEFINE VARIABLE lMeer AS LOGICAL NO-UNDO.
DEFINE VARIABLE lAfgehaald AS LOGICAL NO-UNDO.
DEFINE VARIABLE lKvk AS LOGICAL NO-UNDO.
DEFINE VARIABLE iGelezen AS INTEGER NO-UNDO.

{53-prijs-venster.i}

FIND FIRST syspara NO-LOCK.
EXPORT DELIMITER ";" "peildatum" dPeil "venster" iVenster "swNettoPrijs" syspara.swNettoPrijs
    "swPrijsSamengesteld" syspara.swPrijsSamengesteld "swRecupel" syspara.swRecupel.
PUT UNFORMATTED "WEEK53 stats offertes start offnr " iOffMin ".." iOffMax SKIP.
cDocument = "offerte":u.
FOR EACH offerte NO-LOCK USE-INDEX offerte-x1
    WHERE offerte.offnr GE iOffMin AND offerte.offnr LE iOffMax
    BY offerte.offnr DESCENDING BY offerte.versie DESCENDING:
    cVoorbeeld = STRING(offerte.offnr) + "/":u + STRING(offerte.versie).
    RUN BeginDocument(offerte.klnr, offerte.munt, offerte.btw-reg).
    RUN Tel("type-korting":u, offerte.type-korting).
    RUN Tel("document.soort":u, offerte.soort).
    lKvk = lKvk OR offerte.kort-kont GT 0 OR offerte.kvk-bedrag NE 0.
    FOR EACH offlijn NO-LOCK USE-INDEX offlijn-x1
        WHERE offlijn.offnr EQ offerte.offnr AND offlijn.versie EQ offerte.versie AND NOT offlijn.variante:
        RUN LeesLijn(offlijn.btw-kode, offlijn.bedrag, offlijn.totaal-recupel, offlijn.meer_min,
            (IF offlijn.subtotaal OR offlijn.kolomtitel OR offlijn.infolijn THEN "" ELSE offlijn.artnr),
            offerte.soort, offlijn.aantal).
    END.
    RUN TelKenmerken.
END.
RUN LeesBonnen("bon":u, iBonMin[1], iBonMax[1]).
RUN LeesBonnen("weborder":u, iBonMin[2], iBonMax[2]).

EXPORT DELIMITER ";" "document" "kenmerk" "waarde" "aantal_documenten" "voorbeeldsleutel".
FOR EACH ttStat BY ttStat.document BY ttStat.maat BY ttStat.waarde:
    EXPORT DELIMITER ";" ttStat.
END.
PUT UNFORMATTED "WEEK53_STATS_OK" SKIP.

PROCEDURE LeesBonnen:
    DEFINE INPUT PARAMETER pcDocument AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER piMin AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER piMax AS INTEGER NO-UNDO.

    cDocument = pcDocument.
    PUT UNFORMATTED "WEEK53 stats " cDocument " start bonnr " piMin ".." piMax SKIP.
    FOR EACH bon NO-LOCK USE-INDEX bon-x1 WHERE bon.bonnr GE piMin AND bon.bonnr LE piMax BY bon.bonnr DESCENDING:
        cVoorbeeld = STRING(bon.bonnr).
        RUN BeginDocument(bon.klnr, bon.munt, bon.btw-reg).
        RUN Tel("stempel":u, bon.stempel).
        RUN Tel("document.soort":u, bon.soort).
        RUN Tel("kopkorting":u, STRING(bon.korting NE 0)).
        lKvk = lKvk OR bon.kort-kont GT 0 OR bon.kvk-bedrag NE 0.
        FOR EACH bonlijn NO-LOCK USE-INDEX bonlijn-x1 WHERE bonlijn.bonnr EQ bon.bonnr:
            RUN LeesLijn(bonlijn.btw-kode, bonlijn.bedrag, bonlijn.totaal-recupel, bonlijn.meer_min,
                (IF bonlijn.subtotaal OR bonlijn.kolomtitel OR bonlijn.infolijn THEN "" ELSE bonlijn.artnr),
                (IF bonlijn.groepnr EQ 0 THEN bon.soort ELSE ""), bonlijn.aantal).
            IF bonlijn.afgehaald NE 0 THEN lAfgehaald = TRUE.
        END.
        RUN TelKenmerken.
    END.
END PROCEDURE.

PROCEDURE BeginDocument:
    DEFINE INPUT PARAMETER piKlant AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER pcMunt AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER piBtw AS INTEGER NO-UNDO.
    DEFINE VARIABLE cRegime AS CHARACTER NO-UNDO INITIAL "?".

    ASSIGN lRecupel = FALSE lNetto = FALSE lActie = FALSE lSamen = FALSE lMeer = FALSE
           lAfgehaald = FALSE iGelezen = iGelezen + 1.
    EMPTY TEMP-TABLE ttCodes.
    IF iGelezen MODULO 250 EQ 0 THEN
        PUT UNFORMATTED "WEEK53 stats scanned " iGelezen " last " cDocument " " cVoorbeeld " elapsed-ms " ETIME SKIP.
    FIND bKlantCache WHERE bKlantCache.klnr EQ piKlant NO-ERROR.
    IF NOT AVAILABLE bKlantCache THEN DO:
        CREATE bKlantCache.
        bKlantCache.klnr = piKlant.
        FIND FIRST bKlant NO-LOCK USE-INDEX klant-x1 WHERE bKlant.klnr EQ piKlant NO-ERROR.
        IF AVAILABLE bKlant THEN
            ASSIGN bKlantCache.soort = bKlant.soort bKlantCache.soort2 = bKlant.soort2
                   bKlantCache.kvk = bKlant.kort-kont GT 0.
    END.
    lKvk = bKlantCache.kvk.
    RUN Tel("klant.soort":u, bKlantCache.soort).
    RUN Tel("klant.soort2":u, bKlantCache.soort2).
    FIND FIRST bBtw NO-LOCK USE-INDEX btw-reg-x1 WHERE bBtw.kode EQ piBtw NO-ERROR.
    IF AVAILABLE bBtw THEN cRegime = STRING(bBtw.sw1).
    RUN Tel("munt/btw-reg/sw1":u, SUBSTITUTE("&1/&2/&3":u, STRING(pcMunt), STRING(piBtw), cRegime)).
END PROCEDURE.

PROCEDURE LeesLijn:
    DEFINE INPUT PARAMETER pcBtw AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pdBedrag AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pdRecupel AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pdMeer AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER pcArtikel AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcSoort AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pdAantal AS DECIMAL NO-UNDO.
    DEFINE VARIABLE cCode AS CHARACTER NO-UNDO.

    IF pdBedrag NE 0 OR pdRecupel NE 0 THEN DO:
        cCode = IF pcBtw EQ ? THEN "<onbekend>":u ELSE IF pcBtw EQ "" THEN "<leeg>":u ELSE pcBtw.
        IF NOT CAN-FIND(FIRST ttCodes WHERE ttCodes.kode EQ cCode) THEN DO:
            CREATE ttCodes.
            ttCodes.kode = cCode.
        END.
    END.
    IF pdRecupel NE 0 THEN lRecupel = TRUE.
    IF pdMeer NE 0 THEN lMeer = TRUE.
    IF pcArtikel EQ "" OR pcArtikel EQ ? THEN RETURN.
    FIND bArtikelCache WHERE bArtikelCache.artnr EQ pcArtikel NO-ERROR.
    IF NOT AVAILABLE bArtikelCache THEN DO:
        CREATE bArtikelCache.
        bArtikelCache.artnr = pcArtikel.
        FIND FIRST bArtikel NO-LOCK USE-INDEX artikel-x01 WHERE bArtikel.artnr EQ pcArtikel NO-ERROR.
        IF AVAILABLE bArtikel THEN
            ASSIGN bArtikelCache.recupel = bArtikel.recupel GT 0 bArtikelCache.samengesteld = bArtikel.soort.
        bArtikelCache.actie = CAN-FIND(FIRST actie WHERE actie.artnr EQ pcArtikel AND actie.vdatum LE dPeil
            AND actie.tdatum GE dPeil AND actie.vprijs NE 0 USE-INDEX actie-x1 NO-LOCK).
    END.
    IF bArtikelCache.recupel THEN lRecupel = TRUE.
    IF bArtikelCache.samengesteld THEN lSamen = TRUE.
    IF bArtikelCache.actie THEN lActie = TRUE.
    IF NOT lNetto AND pcSoort NE "" AND pcSoort NE ? THEN DO:
        FIND ttNetto WHERE ttNetto.artnr EQ pcArtikel AND ttNetto.soort EQ pcSoort
            AND ttNetto.aantal EQ pdAantal NO-ERROR.
        IF NOT AVAILABLE ttNetto THEN DO:
            CREATE ttNetto.
            ASSIGN ttNetto.artnr = pcArtikel ttNetto.soort = pcSoort ttNetto.aantal = pdAantal
                   ttNetto.bestaat = CAN-FIND(FIRST art_netto WHERE art_netto.artnr EQ pcArtikel
                       AND art_netto.soort EQ pcSoort AND art_netto.aantal EQ pdAantal USE-INDEX art_netto NO-LOCK).
        END.
        lNetto = ttNetto.bestaat.
    END.
END PROCEDURE.

PROCEDURE TelKenmerken:
    DEFINE VARIABLE cCodes AS CHARACTER NO-UNDO.
    FOR EACH ttCodes BY ttCodes.kode:
        cCodes = cCodes + (IF cCodes EQ "" THEN "" ELSE ",":u) + ttCodes.kode.
    END.
    RUN Tel("btw-codes":u, cCodes).
    RUN Tel("recupel":u, STRING(lRecupel)).
    RUN Tel("netto/actie":u, STRING(lNetto) + "/":u + STRING(lActie)).
    RUN Tel("samengesteld/meer_min/kvk/afgehaald":u, STRING(lSamen) + "/":u + STRING(lMeer)
        + "/":u + STRING(lKvk) + "/":u + STRING(lAfgehaald)).
END PROCEDURE.

PROCEDURE Tel:
    DEFINE INPUT PARAMETER pcMaat AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcWaarde AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cWaarde AS CHARACTER NO-UNDO.
    cWaarde = IF pcWaarde EQ ? THEN "<onbekend>":u ELSE IF pcWaarde EQ "" THEN "<leeg>":u ELSE pcWaarde.
    FIND ttStat WHERE ttStat.document EQ cDocument AND ttStat.maat EQ pcMaat AND ttStat.waarde EQ cWaarde NO-ERROR.
    IF NOT AVAILABLE ttStat THEN DO:
        CREATE ttStat.
        ASSIGN ttStat.document = cDocument ttStat.maat = pcMaat ttStat.waarde = cWaarde
               ttStat.voorbeeld = cVoorbeeld.
    END.
    ttStat.aantal = ttStat.aantal + 1.
END PROCEDURE.
