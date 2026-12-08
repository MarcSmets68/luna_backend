USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonObject.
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

    METHOD PUBLIC JsonObject Valideer(INPUT piPaknr AS INTEGER, INPUT pcKode AS CHARACTER):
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
        DEFINE VARIABLE dAftrek AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dExtra AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dReserv AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKoers AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTotaal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE lEffectief AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lBijlage AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lCompleet AS LOGICAL NO-UNDO INITIAL TRUE.
        DEFINE VARIABLE lGeleverd AS LOGICAL NO-UNDO.
        DEFINE VARIABLE cWerkbon AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        OntvangstPickBE:RequireWritesEnabled().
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
            IF bPakbon.validatie THEN
                UNDO, THROW NEW AppError("Deze pakbon is al gevalideerd.":u, 409).
            IF bPakbon.facnr GT 0 THEN
                UNDO, THROW NEW AppError("Een gefactureerde pakbon kan niet worden gevalideerd.":u, 409).
            cDoc = "PAK":u + STRING(piPaknr, "999,9999":u).

            FOR EACH bScanLijn NO-LOCK WHERE bScanLijn.paknr EQ piPaknr
                BY bScanLijn.bonnr BY bScanLijn.blijnnr BY bScanLijn.lijnnr:
                FIND FIRST bPakLijn WHERE bPakLijn.paknr EQ piPaknr AND bPakLijn.lijnnr EQ bScanLijn.lijnnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bPakLijn THEN
                    UNDO, THROW NEW AppError("Pakbonregel is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bPakLijn THEN
                    UNDO, THROW NEW AppError("Pakbonregels zijn gewijzigd. Vernieuw de pakbon.":u, 409).
                IF bPakLijn.kolomtitel OR bPakLijn.infolijn OR bPakLijn.subtotaal OR bPakLijn.te-leveren EQ 0 THEN NEXT.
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
                    bBonLijn.afgehaald = 0
                    dTotaal = dTotaal + OntvangstPickBE:NaarEuro(dAftrek * bBonLijn.vprijs *
                        (1 - bBonLijn.korting / 100), bBon.munt)
                    lGeleverd = TRUE.
                IF bPakLijn.te-leveren LT 0 THEN DO:
                    dExtra = IF lEffectief THEN 0 ELSE bPakLijn.te-leveren.
                    IF lEffectief THEN dReserv = 0.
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
                            "":u, (IF bArtikel.soort THEN "GEMEND":u ELSE "":u), pcKode, 0).
                    END.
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
            RELEASE bPakbon.
        END.

        oResult = NEW JsonObject().
        oResult:Add("paknr":u, piPaknr).
        oResult:Add("validatie":u, TRUE).
        oResult:Add("afgedrukt":u, TRUE).
        oResult:Add("compleet":u, lCompleet).
        oResult:Add("printBijlage":u, lCompleet AND lBijlage).
        RETURN oResult.
    END METHOD.

END CLASS.
