USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.ArtlogDocnr.
USING Luna.BusinessLogic.OntvangstPickBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.PakbonPickBE:

    DEFINE TEMP-TABLE ttBon NO-UNDO FIELD bonnr AS INTEGER INDEX ixBon IS PRIMARY UNIQUE bonnr.

    METHOD PRIVATE VOID BoekComponenten(BUFFER pbArtikel FOR artikel, INPUT pdAftrek AS DECIMAL):
        DEFINE BUFFER bLijn FOR artlijn.
        DEFINE BUFFER bSubLijn FOR artlijn.
        DEFINE BUFFER bComponent FOR artikel.
        DEFINE BUFFER bSubComponent FOR artikel.

        FOR EACH bLijn OF pbArtikel NO-LOCK BY bLijn.l-artnr:
            FIND FIRST bComponent WHERE bComponent.artnr EQ bLijn.l-artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bComponent THEN
                UNDO, THROW NEW AppError("Component is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bComponent OR NOT bComponent.stock THEN NEXT.
            bComponent.pbesteld-kl = bComponent.pbesteld-kl - pdAftrek * bLijn.aantal.
            IF bComponent.soort THEN
                FOR EACH bSubLijn OF bComponent NO-LOCK BY bSubLijn.l-artnr:
                    FIND FIRST bSubComponent WHERE bSubComponent.artnr EQ bSubLijn.l-artnr
                        EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED bSubComponent THEN
                        UNDO, THROW NEW AppError("Subcomponent is in gebruik. Probeer opnieuw.":u, 409).
                    IF AVAILABLE bSubComponent AND bSubComponent.stock THEN
                        bSubComponent.pbesteld-kl = bSubComponent.pbesteld-kl - pdAftrek * bLijn.aantal * bSubLijn.aantal.
                    RELEASE bSubComponent.
                END.
            RELEASE bComponent.
        END.
    END METHOD.

    METHOD PRIVATE VOID SluitStructuur(INPUT piBonnr AS INTEGER, INPUT pcWerkbon AS CHARACTER):
        DEFINE BUFFER bKandidaat FOR bonlijn.
        DEFINE BUFFER bLijn FOR bonlijn.
        DEFINE BUFFER bTitel FOR bonlijn.
        DEFINE BUFFER bRest FOR bonlijn.
        DEFINE VARIABLE iBegin AS INTEGER NO-UNDO.
        DEFINE VARIABLE iEinde AS INTEGER NO-UNDO.
        DEFINE VARIABLE lOpen AS LOGICAL NO-UNDO.

        FOR EACH bKandidaat NO-LOCK WHERE bKandidaat.bonnr EQ piBonnr AND bKandidaat.stempel NE "D":u
            AND (bKandidaat.kolomtitel OR (bKandidaat.infolijn AND NOT bKandidaat.swLed
                AND (pcWerkbon EQ "":u OR bKandidaat.artnr NE pcWerkbon))) BY bKandidaat.lijnnr:
            FIND FIRST bLijn WHERE bLijn.bonnr EQ piBonnr AND bLijn.lijnnr EQ bKandidaat.lijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bLijn THEN
                UNDO, THROW NEW AppError("Ordertekst is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bLijn THEN NEXT.

            IF bLijn.subgroepnr NE 0 THEN
                lOpen = CAN-FIND(FIRST bRest WHERE bRest.bonnr EQ piBonnr AND bRest.groepnr EQ bLijn.groepnr
                    AND bRest.subgroepnr EQ bLijn.subgroepnr AND bRest.artnr NE "":u
                    AND NOT bRest.kolomtitel AND NOT bRest.infolijn AND bRest.te-leveren NE 0).
            ELSE IF bLijn.groepnr NE 0 THEN
                lOpen = CAN-FIND(FIRST bRest WHERE bRest.bonnr EQ piBonnr AND bRest.groepnr EQ bLijn.groepnr
                    AND bRest.artnr NE "":u AND NOT bRest.kolomtitel AND NOT bRest.infolijn AND bRest.te-leveren NE 0).
            ELSE DO:
                iBegin = bLijn.lijnnr.
                IF NOT bLijn.kolomtitel THEN
                    FOR EACH bTitel NO-LOCK WHERE bTitel.bonnr EQ piBonnr AND bTitel.kolomtitel
                        AND bTitel.lijnnr LT bLijn.lijnnr BY bTitel.lijnnr DESCENDING:
                        iBegin = bTitel.lijnnr.
                        LEAVE.
                    END.
                iEinde = ?.
                FOR EACH bTitel NO-LOCK WHERE bTitel.bonnr EQ piBonnr AND bTitel.kolomtitel
                    AND bTitel.lijnnr GT iBegin BY bTitel.lijnnr:
                    iEinde = bTitel.lijnnr.
                    LEAVE.
                END.
                lOpen = CAN-FIND(FIRST bRest WHERE bRest.bonnr EQ piBonnr AND bRest.lijnnr GT iBegin
                    AND (iEinde EQ ? OR bRest.lijnnr LT iEinde) AND bRest.artnr NE "":u
                    AND NOT bRest.kolomtitel AND NOT bRest.infolijn AND bRest.te-leveren NE 0).
            END.

            IF NOT lOpen THEN
                ASSIGN bLijn.te-leveren = 0 bLijn.gereserv = 0 bLijn.stempel = "D":u.
            RELEASE bLijn.
        END.
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL IsFinalisatieEnabled():
        RETURN Luna.BusinessLogic.HandelsdocumentFinalisatieGate:Toegestaan(
            "verzendnota":u, "PAKBON_DEFINITIEF_WRITES_ENABLED":u, ?).
    END METHOD.

    METHOD PRIVATE VOID BerekenDocument(BUFFER bPak FOR pakbon):
        DEFINE BUFFER bLijn FOR paklijn.
        DEFINE BUFFER bSub FOR paklijn.
        DEFINE BUFFER bReg FOR btw-regime.
        DEFINE BUFFER bBtw FOR btw-kode.
        DEFINE BUFFER bVs FOR voorschot.
        DEFINE VARIABLE dRecupel AS DECIMAL EXTENT 2 NO-UNDO.
        DEFINE VARIABLE dNetto AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKorting AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dGroep AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iSlot AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iTaal AS INTEGER NO-UNDO.
        DEFINE VARIABLE lOpen AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lDicht AS LOGICAL NO-UNDO.

        FIND bReg WHERE bReg.kode EQ bPak.btw-reg NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bReg THEN
            UNDO, THROW NEW AppError("Onbekend BTW-regime op de pakbon.":u, 409).
        IF bPak.korting EQ ? OR bPak.kort-kont EQ ? THEN
            UNDO, THROW NEW AppError("Onbekende korting op de pakbon.":u, 409).
        ASSIGN bPak.btwkode = "" bPak.btwtekst = "" bPak.btwbasis = 0 bPak.btwbedrag = 0
            bPak.recupel-bedrag = 0 bPak.tot-btw = 0 bPak.voorschot = 0
            iTaal = LOOKUP(bPak.taal, "N,F,E,D":u).

        FOR EACH bLijn NO-LOCK WHERE bLijn.paknr EQ bPak.paknr BY bLijn.lijnnr:
            FIND CURRENT bLijn SHARE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bLijn OR NOT AVAILABLE bLijn THEN
                UNDO, THROW NEW AppError("Een pakbonregel is gewijzigd of in gebruik.":u, 409).
            IF bLijn.bedrag EQ ? OR bLijn.totaal-recupel EQ ? OR bLijn.stempel EQ ? THEN
                UNDO, THROW NEW AppError("Een pakbonregel heeft een onbekend bedrag of stempel.":u, 409).
            IF bLijn.stempel EQ "D":u THEN lDicht = TRUE.
            ELSE lOpen = TRUE.
            ASSIGN dNetto = dNetto + bLijn.bedrag
                bPak.recupel-bedrag = bPak.recupel-bedrag + bLijn.totaal-recupel.
            IF bReg.sw1 NE TRUE OR bLijn.bedrag + bLijn.totaal-recupel EQ 0 THEN NEXT.
            IF bLijn.btw-kode EQ "" OR bLijn.btw-kode EQ ? THEN
                UNDO, THROW NEW AppError("BTW-code ontbreekt op een pakbonregel.":u, 409).
            iSlot = 0.
            DO i = 1 TO EXTENT(bPak.btwkode):
                IF bPak.btwkode[i] EQ "" OR bPak.btwkode[i] EQ bLijn.btw-kode THEN DO:
                    iSlot = i.
                    LEAVE.
                END.
            END.
            IF iSlot EQ 0 THEN
                UNDO, THROW NEW AppError("Een pakbon mag hoogstens twee BTW-codes bevatten.":u, 409).
            ASSIGN bPak.btwkode[iSlot] = bLijn.btw-kode
                bPak.btwbasis[iSlot] = bPak.btwbasis[iSlot] + bLijn.bedrag
                dRecupel[iSlot] = dRecupel[iSlot] + bLijn.totaal-recupel.
        END.
        IF NOT lOpen AND NOT lDicht THEN
            UNDO, THROW NEW AppError("De pakbon bevat geen regels.":u, 409).

        DO i = 1 TO EXTENT(bPak.btwkode):
            IF bPak.btwkode[i] EQ "" THEN NEXT.
            FIND bBtw WHERE bBtw.kode EQ bPak.btwkode[i] NO-LOCK NO-ERROR.
            IF NOT AVAILABLE bBtw OR bBtw.btw EQ ? THEN
                UNDO, THROW NEW AppError("Onbekende BTW-code op een pakbonregel.":u, 409).
            ASSIGN bPak.btwtekst[i] = IF iTaal GT 0 THEN bBtw.vomschr[iTaal] ELSE ""
                bPak.btwbasis[i] = bPak.btwbasis[i] * (1 - bPak.korting / 100) + dRecupel[i]
                bPak.btwbedrag[i] = ROUND(bPak.btwbasis[i] * bBtw.btw / 100, 2)
                bPak.tot-btw = bPak.tot-btw + bPak.btwbedrag[i].
        END.
        dKorting = dNetto * bPak.korting / 100.
        ASSIGN bPak.n-bedrag = dNetto - dKorting
            bPak.kort-bedrag = 0 - dKorting
            bPak.b-bedrag = bPak.n-bedrag + bPak.recupel-bedrag + bPak.tot-btw
            bPak.kvk-bedrag = ROUND(dNetto * bPak.kort-kont / 100, 2)
            bPak.stempel = IF NOT lOpen THEN "D":u ELSE IF lDicht THEN "B":u ELSE "V":u.

        FOR EACH bLijn NO-LOCK WHERE bLijn.paknr EQ bPak.paknr AND bLijn.groepnr NE 0
            AND NOT bLijn.subtotaal BREAK BY bLijn.groepnr:
            dGroep = dGroep + bLijn.aantal * bLijn.vprijs.
            IF NOT LAST-OF(bLijn.groepnr) THEN NEXT.
            IF dGroep EQ ? THEN UNDO, THROW NEW AppError("Onbekend pakbonsubtotaal.":u, 409).
            FIND FIRST bSub WHERE bSub.paknr EQ bPak.paknr AND bSub.groepnr EQ bLijn.groepnr
                AND bSub.subtotaal EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bSub THEN
                UNDO, THROW NEW AppError("Een pakbonsubtotaal is in gebruik.":u, 409).
            IF AVAILABLE bSub THEN bSub.brutoprijs = dGroep.
            RELEASE bSub.
            dGroep = 0.
        END.
        FOR EACH bVs NO-LOCK WHERE bVs.klnr EQ bPak.klnr AND bVs.paknr EQ bPak.paknr BY bVs.lijnnr:
            FIND CURRENT bVs SHARE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bVs OR NOT AVAILABLE bVs THEN
                UNDO, THROW NEW AppError("Een pakbonvoorschot is gewijzigd of in gebruik.":u, 409).
            IF bVs.bedrag EQ ? THEN UNDO, THROW NEW AppError("Onbekend pakbonvoorschot.":u, 409).
            bPak.voorschot = bPak.voorschot + bVs.bedrag.
        END.
    END METHOD.

    METHOD PUBLIC JsonObject Finaliseer(INPUT piPaknr AS INTEGER, INPUT pcKode AS CHARACTER):
        IF piPaknr EQ ? OR NOT Luna.BusinessLogic.HandelsdocumentFinalisatieGate:Toegestaan(
            "verzendnota":u, "PAKBON_DEFINITIEF_WRITES_ENABLED":u, piPaknr) THEN
            UNDO, THROW NEW AppError("Pakbon definitief maken is uitgeschakeld.":u, 403).
        RETURN Verwerk(piPaknr, pcKode, TRUE).
    END METHOD.

    METHOD PUBLIC JsonObject Valideer(INPUT piPaknr AS INTEGER, INPUT pcKode AS CHARACTER):
        OntvangstPickBE:RequireWritesEnabled().
        RETURN Verwerk(piPaknr, pcKode, FALSE).
    END METHOD.

    METHOD PRIVATE JsonObject Verwerk(INPUT piPaknr AS INTEGER, INPUT pcKode AS CHARACTER,
        INPUT plFinaliseer AS LOGICAL):
        DEFINE BUFFER bPakbon FOR pakbon.
        DEFINE BUFFER bScanLijn FOR paklijn.
        DEFINE BUFFER bPakLijn FOR paklijn.
        DEFINE BUFFER bBonLijn FOR bonlijn.
        DEFINE BUFFER bBonRest FOR bonlijn.
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bMunt FOR munt.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE BUFFER bReservatie FOR reservatie.
        DEFINE VARIABLE dAftrek AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dExtra AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dReserv AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKoers AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE lEffectief AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lBijlage AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lCompleet AS LOGICAL NO-UNDO INITIAL TRUE.
        DEFINE VARIABLE lGeleverd AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lValideren AS LOGICAL NO-UNDO.
        DEFINE VARIABLE cWerkbon AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        EMPTY TEMP-TABLE ttBon.
        FIND FIRST bSys NO-LOCK NO-ERROR.
        IF AVAILABLE bSys THEN
            ASSIGN lEffectief = bSys.swReservEffectief EQ TRUE
                lBijlage = bSys.swBijlage EQ TRUE
                cWerkbon = bSys.artnr-WBmontage.

        DO TRANSACTION:
            FIND FIRST bPakbon WHERE bPakbon.paknr EQ piPaknr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bPakbon THEN
                UNDO, THROW NEW AppError("Pakbon is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bPakbon THEN
                UNDO, THROW NEW AppError("Pakbon niet gevonden.":u, 404).
            IF NOT plFinaliseer AND bPakbon.validatie THEN
                UNDO, THROW NEW AppError("Deze pakbon is al gevalideerd.":u, 409).
            IF plFinaliseer AND bPakbon.stempel NE "O":u THEN
                UNDO, THROW NEW AppError("De pakbon is niet meer open. Lees de pakbon opnieuw.":u, 409).
            IF plFinaliseer AND bPakbon.validatie EQ ? THEN
                UNDO, THROW NEW AppError("De validatiestatus van de pakbon is onbekend.":u, 409).
            IF bPakbon.facnr GT 0 THEN
                UNDO, THROW NEW AppError("Een gefactureerde pakbon kan niet worden gevalideerd.":u, 409).
            cDoc = ArtlogDocnr:Format("PAK":u, piPaknr).
            lValideren = NOT plFinaliseer OR bPakbon.validatie EQ FALSE.
            IF plFinaliseer THEN BerekenDocument(BUFFER bPakbon).

            IF lValideren THEN DO:
            FOR EACH bScanLijn NO-LOCK WHERE bScanLijn.paknr EQ piPaknr
                BY bScanLijn.bonnr BY bScanLijn.blijnnr BY bScanLijn.lijnnr:
                FIND FIRST bPakLijn WHERE bPakLijn.paknr EQ piPaknr AND bPakLijn.lijnnr EQ bScanLijn.lijnnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bPakLijn THEN
                    UNDO, THROW NEW AppError("Pakbonregel is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bPakLijn THEN
                    UNDO, THROW NEW AppError("Pakbonregels zijn gewijzigd. Vernieuw de pakbon.":u, 409).
                IF bPakLijn.kolomtitel OR bPakLijn.infolijn OR bPakLijn.subtotaal OR bPakLijn.te-leveren EQ 0 THEN NEXT.
                IF plFinaliseer AND bPakLijn.bonnr EQ 0 AND bPakLijn.blijnnr EQ 0
                    AND bPakLijn.te-leveren NE ? THEN DO:
                    FIND bArtikel WHERE bArtikel.artnr EQ bPakLijn.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED bArtikel OR NOT AVAILABLE bArtikel THEN
                        UNDO, THROW NEW AppError("Artikel van de pakbonregel ontbreekt of is in gebruik.":u, 409).
                    IF bArtikel.stock THEN DO:
                        FIND bMunt WHERE bMunt.kode EQ bArtikel.munt NO-LOCK NO-ERROR.
                        ASSIGN bArtikel.aantal = bArtikel.aantal - bPakLijn.te-leveren
                            dKoers = IF AVAILABLE bMunt THEN bMunt.koers ELSE 1.
                        OntvangstPickBE:LogArtikel(BUFFER bArtikel, cDoc, bPakbon.klnr, bPakbon.naam,
                            "V":u, 0 - bPakLijn.te-leveren, bArtikel.aprijs, bArtikel.munt, dKoers,
                            "":u, (IF bArtikel.soort THEN "GEMEND":u ELSE "":u), pcKode, 0, bPakLijn.omschr).
                        IF bArtikel.uitverkoop AND bArtikel.winkel LE 0 THEN bArtikel.uitverkoop = FALSE.
                    END.
                    lGeleverd = TRUE.
                    RELEASE bArtikel.
                    RELEASE bPakLijn.
                    NEXT.
                END.
                IF bPakLijn.te-leveren EQ ? OR bPakLijn.bonnr LE 0 OR bPakLijn.blijnnr LE 0 THEN
                    UNDO, THROW NEW AppError("Pakbon bevat een regel zonder geldig aantal of gekoppelde orderregel.":u, 409).

                FIND FIRST bBonLijn WHERE bBonLijn.bonnr EQ bPakLijn.bonnr AND bBonLijn.lijnnr EQ bPakLijn.blijnnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bBonLijn THEN
                    UNDO, THROW NEW AppError("Orderregel is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bBonLijn OR bBonLijn.artnr NE bPakLijn.artnr THEN
                    UNDO, THROW NEW AppError("Gekoppelde orderregel ontbreekt of is gewijzigd.":u, 409).
                FIND FIRST bBon WHERE bBon.bonnr EQ bBonLijn.bonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bBon THEN
                    UNDO, THROW NEW AppError("Order is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bBon OR bBon.klnr NE bPakbon.klnr THEN
                    UNDO, THROW NEW AppError("Gekoppelde order ontbreekt of hoort bij een andere klant.":u, 409).
                IF NOT CAN-FIND(FIRST ttBon WHERE ttBon.bonnr EQ bBon.bonnr) THEN DO:
                    CREATE ttBon.
                    ttBon.bonnr = bBon.bonnr.
                END.

                ASSIGN
                    dAftrek = MINIMUM(bPakLijn.te-leveren, bBonLijn.te-leveren)
                    dExtra = MAXIMUM(0, bPakLijn.te-leveren - bBonLijn.te-leveren)
                    dReserv = MINIMUM(bPakLijn.te-leveren, bBonLijn.gereserv)
                    bBonLijn.te-leveren = MAXIMUM(0, bBonLijn.te-leveren - dAftrek)
                    bBonLijn.stempel = IF bBonLijn.te-leveren EQ 0 THEN "D":u ELSE "B":u
                    bBonLijn.gereserv = bBonLijn.gereserv - dReserv
                    bBonLijn.effectief-gereserv = bBonLijn.effectief-gereserv - dReserv
                    bBonLijn.afgehaald = IF plFinaliseer THEN MAXIMUM(0, bBonLijn.afgehaald - bPakLijn.afgehaald) ELSE 0
                    dTotaal = dTotaal + OntvangstPickBE:NaarEuro(dAftrek * bBonLijn.vprijs *
                        (1 - bBonLijn.korting / 100), bBon.munt)
                    lGeleverd = TRUE.
                IF bPakLijn.te-leveren LT 0 THEN DO:
                    dExtra = IF lEffectief THEN 0 ELSE bPakLijn.te-leveren.
                    IF lEffectief THEN dReserv = 0.
                END.

                IF plFinaliseer THEN DO:
                    FIND FIRST bReservatie WHERE bReservatie.bonnr EQ bPakLijn.bonnr
                        AND bReservatie.lijnnr EQ bPakLijn.blijnnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED bReservatie THEN
                        UNDO, THROW NEW AppError("Een reservatie is in gebruik.":u, 409).
                    IF AVAILABLE bReservatie THEN DELETE bReservatie.
                END.
                FIND FIRST bArtikel WHERE bArtikel.artnr EQ bBonLijn.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bArtikel THEN
                    UNDO, THROW NEW AppError("Artikel is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bArtikel THEN
                    UNDO, THROW NEW AppError("Artikel van de pakbonregel ontbreekt.":u, 409).
                IF bArtikel.stock THEN DO:
                    ASSIGN bArtikel.besteld-kl = bArtikel.besteld-kl - dAftrek
                        bArtikel.gereserveerd = bArtikel.gereserveerd - MAXIMUM(0, dReserv)
                        bArtikel.aantal = bArtikel.aantal - dExtra.
                    IF bArtikel.soort THEN BoekComponenten(BUFFER bArtikel, dAftrek).
                    IF dReserv GT 0 OR (NOT lEffectief AND dReserv LT 0) THEN DO:
                        FIND FIRST bMunt NO-LOCK WHERE bMunt.kode EQ bArtikel.munt NO-ERROR.
                        dKoers = IF AVAILABLE bMunt THEN bMunt.koers ELSE 1.
                        OntvangstPickBE:LogArtikel(BUFFER bArtikel, cDoc, bPakbon.klnr, bPakbon.naam,
                            "V":u, 0 - bPakLijn.te-leveren, bArtikel.aprijs, bArtikel.munt, dKoers,
                            "":u, (IF bArtikel.soort THEN "GEMEND":u ELSE "":u), pcKode, 0,
                            IF plFinaliseer THEN bPakLijn.omschr ELSE bArtikel.omschr-n).
                    END.
                    IF plFinaliseer AND bArtikel.uitverkoop AND bArtikel.winkel LE 0 THEN bArtikel.uitverkoop = FALSE.
                END.
                RELEASE bArtikel.
                RELEASE bBon.
                RELEASE bBonLijn.
                RELEASE bPakLijn.
            END.
            IF NOT lGeleverd THEN
                UNDO, THROW NEW AppError("De pakbon bevat geen te leveren artikelregels.":u, 409).

            FOR EACH ttBon BY ttBon.bonnr:
                FIND FIRST bBon WHERE bBon.bonnr EQ ttBon.bonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bBon THEN
                    UNDO, THROW NEW AppError("Order is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bBon THEN
                    UNDO, THROW NEW AppError("Gekoppelde order ontbreekt.":u, 409).
                SluitStructuur(bBon.bonnr, cWerkbon).
                ASSIGN
                    bBon.stempel = IF CAN-FIND(FIRST bBonRest WHERE bBonRest.bonnr EQ bBon.bonnr
                        AND NOT bBonRest.kolomtitel AND NOT bBonRest.infolijn AND bBonRest.stempel NE "D":u)
                        THEN "B":u ELSE "D":u
                    bBon.verzonden = TRUE
                    lCompleet = lCompleet AND bBon.stempel EQ "D":u.
                RELEASE bBon.
            END.

            IF dTotaal NE 0 THEN DO:
                FIND FIRST bKlant WHERE bKlant.klnr EQ bPakbon.klnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bKlant THEN
                    UNDO, THROW NEW AppError("Klant is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bKlant THEN
                    UNDO, THROW NEW AppError("Klant van de pakbon ontbreekt.":u, 409).
                bKlant.besteld = bKlant.besteld - dTotaal.
                RELEASE bKlant.
            END.
            ASSIGN bPakbon.validatie = TRUE bPakbon.afgedrukt = TRUE bPakbon.compleet = lCompleet.
            END.
            IF plFinaliseer THEN DO:
                IF NOT lValideren THEN
                    ASSIGN bPakbon.afgedrukt = TRUE
                        bPakbon.compleet = NOT CAN-FIND(FIRST bScanLijn WHERE bScanLijn.paknr EQ piPaknr
                            AND CAN-FIND(FIRST bBon WHERE bBon.bonnr EQ bScanLijn.bonnr
                                AND (bBon.stempel EQ "B":u OR bBon.stempel EQ "V":u))).
                lCompleet = bPakbon.compleet.
            END.
            oResult = NEW JsonObject().
            IF plFinaliseer THEN oResult:Add("stempel":u, bPakbon.stempel).
            RELEASE bPakbon.
        END.

        oResult:Add("paknr":u, piPaknr).
        oResult:Add("validatie":u, TRUE).
        oResult:Add("afgedrukt":u, TRUE).
        oResult:Add("compleet":u, lCompleet).
        oResult:Add("printBijlage":u, lCompleet AND lBijlage).
        RETURN oResult.
    END METHOD.

END CLASS.
