USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.
USING Luna.BusinessLogic.BonBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.OrderbevestigingBE:

    DEFINE TEMP-TABLE ttBon NO-UNDO LIKE bon.
    DEFINE TEMP-TABLE ttVoor NO-UNDO LIKE bon.
    DEFINE TEMP-TABLE ttLijn NO-UNDO LIKE bonlijn.
    DEFINE TEMP-TABLE ttArtikel NO-UNDO
        FIELD artnr LIKE artikel.artnr
        FIELD samengesteld LIKE artikel.soort
        INDEX idx IS UNIQUE PRIMARY artnr.
    DEFINE TEMP-TABLE ttBoeking NO-UNDO
        FIELD artnr LIKE artikel.artnr
        FIELD volgorde AS INTEGER
        FIELD besteldDelta AS DECIMAL
        FIELD pbesteldDelta AS DECIMAL
        INDEX idx IS UNIQUE PRIMARY artnr volgorde.
    DEFINE VARIABLE iBoeking AS INTEGER NO-UNDO.
    DEFINE TEMP-TABLE ttBtw NO-UNDO
        FIELD volgorde AS INTEGER
        FIELD kode LIKE btw-kode.kode
        FIELD basis AS DECIMAL
        FIELD recupel AS DECIMAL
        INDEX idx IS UNIQUE PRIMARY volgorde
        INDEX byCode IS UNIQUE kode.

    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        cFlag = OS-GETENV("DOCUMENTEN_WRITES_ENABLED":u).
        RETURN cFlag NE ? AND CAPS(TRIM(cFlag)) EQ "TRUE":u.
    END METHOD.

    METHOD PUBLIC STATIC VOID RequireWrites():
        IF NOT IsWritesEnabled() THEN
            UNDO, THROW NEW AppError("Definitief maken is uitgeschakeld.":u, 403).
    END METHOD.

    METHOD PRIVATE VOID AddArtikel(BUFFER pbArtikel FOR artikel, INPUT pdBesteld AS DECIMAL,
        INPUT pdPbesteld AS DECIMAL):
        FIND ttArtikel WHERE ttArtikel.artnr EQ pbArtikel.artnr NO-ERROR.
        IF NOT AVAILABLE ttArtikel THEN DO:
            CREATE ttArtikel.
            ASSIGN ttArtikel.artnr = pbArtikel.artnr ttArtikel.samengesteld = pbArtikel.soort.
        END.
        ELSE IF ttArtikel.samengesteld NE pbArtikel.soort THEN
            UNDO, THROW NEW AppError("Artikelsamenstelling werd gewijzigd. Lees de bon opnieuw.":u, 409).
        iBoeking = iBoeking + 1.
        CREATE ttBoeking.
        ASSIGN ttBoeking.artnr = pbArtikel.artnr ttBoeking.volgorde = iBoeking
               ttBoeking.besteldDelta = pdBesteld ttBoeking.pbesteldDelta = pdPbesteld.
    END METHOD.

    METHOD PRIVATE VOID PlanArtikelen():
        DEFINE BUFFER bSubtotaal FOR ttLijn.
        DEFINE BUFFER bHoofd FOR artikel.
        DEFINE BUFFER bComponent FOR artikel.
        DEFINE BUFFER bOnderdeel FOR artikel.
        DEFINE BUFFER bOnderlijn FOR artlijn.
        DEFINE VARIABLE dGroep AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.

        EMPTY TEMP-TABLE ttArtikel.
        EMPTY TEMP-TABLE ttBoeking.
        iBoeking = 0.
        FOR EACH ttLijn WHERE ttLijn.hold EQ FALSE BY ttLijn.lijnnr:
            FIND bHoofd NO-LOCK WHERE bHoofd.artnr EQ ttLijn.artnr AND bHoofd.stock EQ TRUE NO-ERROR.
            IF NOT AVAILABLE bHoofd THEN NEXT.
            AddArtikel(BUFFER bHoofd, ttLijn.te-leveren, 0).
            IF bHoofd.soort NE TRUE THEN NEXT.

            dGroep = 1.
            IF ttLijn.groepnr NE 0 THEN DO:
                FIND FIRST bSubtotaal WHERE bSubtotaal.bonnr EQ ttLijn.bonnr
                    AND bSubtotaal.groepnr EQ ttLijn.groepnr AND bSubtotaal.subtotaal EQ TRUE NO-ERROR.
                IF AVAILABLE bSubtotaal AND bSubtotaal.off_aantal NE 0 THEN dGroep = bSubtotaal.off_aantal.
            END.
            FOR EACH artlijn NO-LOCK WHERE artlijn.artnr EQ bHoofd.artnr:
                FIND bComponent NO-LOCK WHERE bComponent.artnr EQ artlijn.l-artnr AND bComponent.stock EQ TRUE NO-ERROR.
                IF NOT AVAILABLE bComponent THEN NEXT.
                dAantal = ttLijn.te-leveren * artlijn.aantal.
                IF bComponent.soort NE TRUE THEN
                    AddArtikel(BUFFER bComponent, 0, IF artlijn.swVast THEN artlijn.aantal * dGroep ELSE dAantal).
                ELSE DO:
                    AddArtikel(BUFFER bComponent, 0, dAantal).
                    FOR EACH bOnderlijn NO-LOCK WHERE bOnderlijn.artnr EQ bComponent.artnr:
                        FIND bOnderdeel NO-LOCK WHERE bOnderdeel.artnr EQ bOnderlijn.l-artnr AND bOnderdeel.stock EQ TRUE NO-ERROR.
                        IF AVAILABLE bOnderdeel THEN
                            AddArtikel(BUFFER bOnderdeel, 0, bOnderlijn.aantal *
                                (IF artlijn.swVast THEN artlijn.aantal * dGroep ELSE dAantal)).
                    END.
                END.
            END.
        END.
    END METHOD.

    METHOD PRIVATE VOID BerekenBesteltellers(BUFFER pbArtikel FOR artikel, INPUT plExpected AS LOGICAL,
        OUTPUT pdBesteld AS DECIMAL, OUTPUT pdPbesteld AS DECIMAL):
        ASSIGN pdBesteld = pbArtikel.besteld-kl pdPbesteld = pbArtikel.pbesteld-kl.
        IF plExpected THEN DO:
            FOR EACH ttBoeking WHERE ttBoeking.artnr EQ pbArtikel.artnr BY ttBoeking.volgorde:
                ASSIGN pdBesteld = ROUND(pdBesteld + ttBoeking.besteldDelta, 3)
                       pdPbesteld = ROUND(pdPbesteld + ttBoeking.pbesteldDelta, 3).
            END.
        END.
    END METHOD.

    METHOD PRIVATE VOID CalculateTotals(INPUT plAfgehaald AS LOGICAL, INPUT plBtw AS LOGICAL,
        OUTPUT pdNetto AS DECIMAL):
        DEFINE VARIABLE dRegel AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dRecupel AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotRecupel AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKost AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKorting AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotKorting AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotBasis AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotBtw AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKvk AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iCodes AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iTaal AS INTEGER NO-UNDO.

        EMPTY TEMP-TABLE ttBtw.
        pdNetto = 0.
        FOR EACH ttLijn BY ttLijn.lijnnr:
            IF plAfgehaald THEN DO:
                IF ttLijn.afgehaald EQ 0 THEN NEXT.
                ASSIGN dRegel = ROUND(ttLijn.afgehaald * (ttLijn.vprijs * (1 - (ttLijn.korting / 100))), 2)
                       dRecupel = ROUND(ttLijn.afgehaald * ttLijn.recupel, 2).
                IF dRegel + dRecupel EQ 0 THEN NEXT.
            END.
            ELSE DO:
                ASSIGN dRegel = ttLijn.bedrag dRecupel = ttLijn.totaal-recupel.
                IF dRegel NE 0 THEN dKost = dKost + ROUND(ttLijn.aantal * ttLijn.aprijs, 2).
            END.
            ASSIGN pdNetto = pdNetto + dRegel dTotRecupel = dTotRecupel + dRecupel.
            IF NOT plBtw OR dRegel + dRecupel EQ 0 THEN NEXT.
            IF ttLijn.btw-kode EQ "" OR ttLijn.btw-kode EQ ? THEN
                UNDO, THROW NEW AppError("BTW-code ontbreekt op een bonlijn.":u, 409).
            FIND ttBtw WHERE ttBtw.kode EQ ttLijn.btw-kode NO-ERROR.
            IF NOT AVAILABLE ttBtw THEN DO:
                iCodes = iCodes + 1.
                IF iCodes GT EXTENT(ttBon.btwkode) THEN
                    UNDO, THROW NEW AppError("Meer dan twee BTW-codes; de bon kan niet definitief worden gemaakt.":u, 409).
                CREATE ttBtw.
                ASSIGN ttBtw.kode = ttLijn.btw-kode ttBtw.volgorde = iCodes.
            END.
            ASSIGN ttBtw.basis = ttBtw.basis + dRegel ttBtw.recupel = ttBtw.recupel + dRecupel.
        END.

        IF plBtw THEN DO:
            iTaal = LOOKUP(ttBon.taal, "N,F,E,D":u).
            DO i = 1 TO EXTENT(ttBon.btwkode):
                FIND ttBtw WHERE ttBtw.volgorde EQ i NO-ERROR.
                IF NOT AVAILABLE ttBtw THEN DO:
                    IF NOT plAfgehaald THEN
                        ASSIGN ttBon.btwkode[i] = "" ttBon.btwtekst[i] = ""
                               ttBon.btwbasis[i] = 0 ttBon.btwbedrag[i] = 0.
                    NEXT.
                END.
                FIND btw-kode NO-LOCK WHERE btw-kode.kode EQ ttBtw.kode NO-ERROR.
                IF NOT AVAILABLE btw-kode THEN
                    UNDO, THROW NEW AppError("Onbekende BTW-code op een bonlijn.":u, 409).
                ASSIGN
                    dKorting = IF plAfgehaald THEN 0 ELSE ttBtw.basis * ttBon.korting / 100
                    dTotKorting = dTotKorting + dKorting
                    dRegel = ttBtw.basis - dKorting + ttBtw.recupel
                    dRecupel = ROUND(dRegel * btw-kode.btw / 100, 2)
                    dTotBasis = dTotBasis + dRegel
                    dTotBtw = dTotBtw + dRecupel.
                IF NOT plAfgehaald THEN
                    ASSIGN ttBon.btwkode[i] = ttBtw.kode
                           ttBon.btwtekst[i] = IF iTaal GT 0 THEN btw-kode.vomschr[iTaal] ELSE ""
                           ttBon.btwbasis[i] = dRegel ttBon.btwbedrag[i] = dRecupel.
            END.
        END.
        ELSE DO:
            ASSIGN dTotKorting = IF plAfgehaald THEN 0 ELSE pdNetto * ttBon.korting / 100
                   dTotBasis = pdNetto - dTotKorting + dTotRecupel.
            IF NOT plAfgehaald THEN
                DO i = 1 TO EXTENT(ttBon.btwkode):
                    ASSIGN ttBon.btwkode[i] = "" ttBon.btwtekst[i] = ""
                           ttBon.btwbasis[i] = 0 ttBon.btwbedrag[i] = 0.
                END.
        END.
        dKvk = ROUND(pdNetto * ttBon.kort-kont / 100, 2).
        IF plAfgehaald THEN
            ASSIGN ttBon.n-bedrag2 = pdNetto ttBon.recupel-bedrag2 = dTotRecupel
                   ttBon.b-bedrag2 = dTotBasis + dTotBtw ttBon.kvk-bedrag2 = dKvk.
        ELSE
            ASSIGN ttBon.n-bedrag = dTotBasis - dTotRecupel ttBon.recupel-bedrag = dTotRecupel
                   ttBon.kort-bedrag = -1 * dTotKorting ttBon.a-bedrag = dKost
                   ttBon.b-bedrag = dTotBasis + dTotBtw ttBon.kvk-bedrag = dKvk ttBon.tot-btw = dTotBtw.
    END METHOD.

    METHOD PRIVATE VOID ReadLijnen(INPUT piBonnr AS INTEGER, INPUT plLock AS LOGICAL):
        EMPTY TEMP-TABLE ttLijn.
        FOR EACH bonlijn NO-LOCK WHERE bonlijn.bonnr EQ piBonnr BY bonlijn.lijnnr:
            IF plLock THEN DO:
                FIND CURRENT bonlijn SHARE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bonlijn OR NOT AVAILABLE bonlijn THEN
                    UNDO, THROW NEW AppError("Een bonlijn is gewijzigd of in gebruik. Lees de bon opnieuw.":u, 409).
            END.
            CREATE ttLijn.
            BUFFER-COPY bonlijn TO ttLijn.
        END.
    END METHOD.

    METHOD PRIVATE DECIMAL Bereken(BUFFER pbBon FOR bon, INPUT plLock AS LOGICAL,
        OUTPUT pdNettofac AS DECIMAL):
        DEFINE VARIABLE dAfgehaald AS DECIMAL NO-UNDO.

        EMPTY TEMP-TABLE ttBon.
        CREATE ttBon.
        BUFFER-COPY pbBon TO ttBon.
        FIND btw-reg NO-LOCK WHERE btw-reg.kode EQ pbBon.btw-reg NO-ERROR.
        IF NOT AVAILABLE btw-reg THEN
            UNDO, THROW NEW AppError("Onbekend BTW-regime op de bon.":u, 409).
        CalculateTotals(FALSE, btw-reg.sw1 EQ TRUE, OUTPUT pdNettofac).
        CalculateTotals(TRUE, btw-reg.sw1 EQ TRUE, OUTPUT dAfgehaald).
        ttBon.voorschot = 0.
        FOR EACH voorschot NO-LOCK WHERE voorschot.klnr EQ pbBon.klnr AND voorschot.bonnr EQ pbBon.bonnr BY voorschot.lijnnr:
            IF plLock THEN DO:
                FIND CURRENT voorschot SHARE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED voorschot OR NOT AVAILABLE voorschot THEN
                    UNDO, THROW NEW AppError("Een voorschot is gewijzigd of in gebruik. Lees de bon opnieuw.":u, 409).
            END.
            ttBon.voorschot = ttBon.voorschot + voorschot.bedrag.
        END.

        ttBon.stempel = "V":u.
        IF CAN-FIND(FIRST ttLijn WHERE ttLijn.stempel EQ "D":u) THEN ttBon.stempel = "B":u.
        IF ttBon.type NE "HERSTELLING":u AND NOT CAN-FIND(FIRST ttLijn WHERE ttLijn.stempel NE "D":u) THEN
            ttBon.stempel = "D":u.
        RETURN BonBE:ConvertToOrderCurrency(pdNettofac, pbBon.munt).
    END METHOD.

    METHOD PRIVATE JsonObject Snapshot(INPUT phBon AS HANDLE, INPUT pdKlantBesteld AS DECIMAL,
        INPUT plExpected AS LOGICAL):
        DEFINE VARIABLE oSnapshot AS JsonObject NO-UNDO.
        DEFINE VARIABLE oBon AS JsonArray NO-UNDO.
        DEFINE VARIABLE oLijnen AS JsonArray NO-UNDO.
        DEFINE VARIABLE oArtikelen AS JsonArray NO-UNDO.
        DEFINE VARIABLE oArtikel AS JsonObject NO-UNDO.
        DEFINE VARIABLE dBesteld AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dPbesteld AS DECIMAL NO-UNDO.
        DEFINE BUFFER bArtikel FOR artikel.

        ASSIGN oSnapshot = NEW JsonObject() oBon = NEW JsonArray()
               oLijnen = NEW JsonArray() oArtikelen = NEW JsonArray().
        phBon:WRITE-JSON("JsonArray":u, oBon).
        TEMP-TABLE ttLijn:HANDLE:WRITE-JSON("JsonArray":u, oLijnen).
        FOR EACH ttArtikel BY ttArtikel.artnr:
            FIND bArtikel NO-LOCK WHERE bArtikel.artnr EQ ttArtikel.artnr NO-ERROR.
            IF NOT AVAILABLE bArtikel THEN
                UNDO, THROW NEW AppError("Artikel werd gewijzigd. Lees de bon opnieuw.":u, 409).
            BerekenBesteltellers(BUFFER bArtikel, plExpected, OUTPUT dBesteld, OUTPUT dPbesteld).
            oArtikel = NEW JsonObject().
            oArtikel:Add("artnr":u, bArtikel.artnr).
            oArtikel:Add("besteld-kl":u, dBesteld).
            oArtikel:Add("pbesteld-kl":u, dPbesteld).
            oArtikelen:Add(oArtikel).
        END.
        oSnapshot:Add("bon":u, oBon).
        oSnapshot:Add("bonlijn":u, oLijnen).
        oSnapshot:Add("klant.besteld":u, pdKlantBesteld).
        oSnapshot:Add("artikel":u, oArtikelen).
        RETURN oSnapshot.
    END METHOD.

    METHOD PRIVATE JsonObject Evidence(BUFFER pbBon FOR bon, BUFFER pbKlant FOR klant,
        INPUT pdDelta AS DECIMAL, INPUT pdNettofac AS DECIMAL):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE lcState AS LONGCHAR NO-UNDO.

        EMPTY TEMP-TABLE ttVoor.
        CREATE ttVoor.
        BUFFER-COPY pbBon TO ttVoor.
        oResult = NEW JsonObject().
        oResult:Add("before":u, Snapshot(TEMP-TABLE ttVoor:HANDLE, pbKlant.besteld, FALSE)).
        IF pbBon.stempel EQ "O":u THEN DO:
            oResult:Add("nettofac":u, pdNettofac).
            oResult:Add("expected":u, Snapshot(TEMP-TABLE ttBon:HANDLE, pbKlant.besteld + pdDelta, TRUE)).
            oResult:Write(lcState).
            oResult:Add("approval":u, STRING(HEX-ENCODE(SHA1-DIGEST(lcState)))).
        END.
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject Inspect(INPUT piBonnr AS INTEGER):
        DEFINE VARIABLE dDelta AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dNettofac AS DECIMAL NO-UNDO.

        FIND bon NO-LOCK WHERE bon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bon THEN UNDO, THROW NEW AppError("Bon niet gevonden.":u, 404).
        FIND klant NO-LOCK WHERE klant.klnr EQ bon.klnr NO-ERROR.
        IF NOT AVAILABLE klant THEN UNDO, THROW NEW AppError("Klant van de bon bestaat niet.":u, 409).
        ReadLijnen(piBonnr, FALSE).
        PlanArtikelen().
        IF bon.stempel EQ "O":u THEN dDelta = Bereken(BUFFER bon, FALSE, OUTPUT dNettofac).
        RETURN Evidence(BUFFER bon, BUFFER klant, dDelta, dNettofac).
    END METHOD.

    METHOD PUBLIC JsonObject Finaliseer(INPUT piBonnr AS INTEGER, INPUT pcApproval AS CHARACTER):
        DEFINE VARIABLE dDelta AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dNettofac AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dBesteld AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dPbesteld AS DECIMAL NO-UNDO.
        DEFINE VARIABLE oEvidence AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE BUFFER bBerekendeBon FOR ttBon.

        RequireWrites().
        DO FOR bBon, bKlant, bArtikel, bBerekendeBon TRANSACTION:
            FIND bBon WHERE bBon.bonnr EQ piBonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bBon THEN UNDO, THROW NEW AppError("Bon is in gebruik. Lees de bon opnieuw.":u, 409).
            IF NOT AVAILABLE bBon THEN UNDO, THROW NEW AppError("Bon niet gevonden.":u, 404).
            IF bBon.stempel NE "O":u THEN
                UNDO, THROW NEW AppError("De orderbevestiging is niet meer open. Lees de bon opnieuw.":u, 409).

            ReadLijnen(piBonnr, TRUE).
            FIND bKlant WHERE bKlant.klnr EQ bBon.klnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bKlant THEN UNDO, THROW NEW AppError("Klant is in gebruik. Lees de bon opnieuw.":u, 409).
            IF NOT AVAILABLE bKlant THEN UNDO, THROW NEW AppError("Klant van de bon bestaat niet.":u, 409).
            dDelta = Bereken(BUFFER bBon, TRUE, OUTPUT dNettofac).
            PlanArtikelen().

            FOR EACH ttArtikel BY ttArtikel.artnr:
                FIND bArtikel WHERE bArtikel.artnr EQ ttArtikel.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bArtikel OR NOT AVAILABLE bArtikel THEN
                    UNDO, THROW NEW AppError("Artikel is gewijzigd of in gebruik. Lees de bon opnieuw.":u, 409).
                IF bArtikel.stock NE TRUE OR bArtikel.soort NE ttArtikel.samengesteld THEN
                    UNDO, THROW NEW AppError("Artikelsamenstelling werd gewijzigd. Lees de bon opnieuw.":u, 409).
            END.
            IF pcApproval NE "" AND pcApproval NE ? THEN DO:
                oEvidence = Evidence(BUFFER bBon, BUFFER bKlant, dDelta, dNettofac).
                IF oEvidence:GetCharacter("approval":u) NE pcApproval THEN
                    UNDO, THROW NEW AppError("De bon wijkt af van de goedgekeurde testmomentopname.":u, 409).
            END.
            FIND FIRST bBerekendeBon WHERE bBerekendeBon.bonnr EQ bBon.bonnr NO-ERROR.
            IF NOT AVAILABLE bBerekendeBon THEN
                UNDO, THROW NEW AppError("De berekende orderbevestiging ontbreekt.":u, 500).

            FOR EACH ttArtikel BY ttArtikel.artnr:
                FIND bArtikel WHERE bArtikel.artnr EQ ttArtikel.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bArtikel OR NOT AVAILABLE bArtikel THEN
                    UNDO, THROW NEW AppError("Artikel is gewijzigd of in gebruik. Lees de bon opnieuw.":u, 409).
                BerekenBesteltellers(BUFFER bArtikel, TRUE, OUTPUT dBesteld, OUTPUT dPbesteld).
                ASSIGN bArtikel.besteld-kl = dBesteld bArtikel.pbesteld-kl = dPbesteld.
            END.
            ASSIGN bKlant.besteld = bKlant.besteld + dDelta
                   bBon.stempel = bBerekendeBon.stempel
                   bBon.n-bedrag = bBerekendeBon.n-bedrag bBon.recupel-bedrag = bBerekendeBon.recupel-bedrag
                   bBon.kort-bedrag = bBerekendeBon.kort-bedrag bBon.a-bedrag = bBerekendeBon.a-bedrag
                   bBon.b-bedrag = bBerekendeBon.b-bedrag bBon.voorschot = bBerekendeBon.voorschot
                   bBon.kvk-bedrag = bBerekendeBon.kvk-bedrag bBon.tot-btw = bBerekendeBon.tot-btw
                   bBon.n-bedrag2 = bBerekendeBon.n-bedrag2 bBon.recupel-bedrag2 = bBerekendeBon.recupel-bedrag2
                   bBon.b-bedrag2 = bBerekendeBon.b-bedrag2 bBon.kvk-bedrag2 = bBerekendeBon.kvk-bedrag2.
            DO i = 1 TO EXTENT(bBon.btwkode):
                ASSIGN bBon.btwkode[i] = bBerekendeBon.btwkode[i] bBon.btwtekst[i] = bBerekendeBon.btwtekst[i]
                       bBon.btwbasis[i] = bBerekendeBon.btwbasis[i] bBon.btwbedrag[i] = bBerekendeBon.btwbedrag[i].
            END.
            oResult = NEW JsonObject().
            oResult:Add("bonnr":u, piBonnr).
            oResult:Add("stempel":u, bBon.stempel).
        END.
        RETURN oResult.
    END METHOD.
END CLASS.
