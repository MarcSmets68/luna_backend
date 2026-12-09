USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.OntvangstPickBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.BestelOntvangstBE:

    METHOD PRIVATE DECIMAL WachtOpVerzending(INPUT piOrdnr AS INTEGER, INPUT piLijnnr AS INTEGER):
        DEFINE BUFFER bVerzending FOR verzending.
        DEFINE VARIABLE dWacht AS DECIMAL NO-UNDO.

        FOR EACH bVerzending NO-LOCK
            WHERE bVerzending.ordnr EQ piOrdnr AND bVerzending.olijnnr EQ piLijnnr:
            dWacht = dWacht + bVerzending.aantal.
        END.
        RETURN dWacht.
    END METHOD.

    METHOD PUBLIC JsonObject GetOntvangst(INPUT piOrdnr AS INTEGER, INPUT piLijnnr AS INTEGER):
        DEFINE BUFFER bOrder FOR order.
        DEFINE BUFFER bLijn FOR ordlijn.
        DEFINE VARIABLE dWacht AS DECIMAL NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        FIND FIRST bOrder NO-LOCK WHERE bOrder.ordnr EQ piOrdnr NO-ERROR.
        FIND FIRST bLijn NO-LOCK WHERE bLijn.ordnr EQ piOrdnr AND bLijn.lijnnr EQ piLijnnr NO-ERROR.
        IF NOT AVAILABLE bOrder OR NOT AVAILABLE bLijn THEN
            UNDO, THROW NEW AppError("Bestelregel niet gevonden.":u, 404).

        dWacht = WachtOpVerzending(piOrdnr, piLijnnr).
        oResult = NEW JsonObject().
        oResult:Add("teLeveren":u, bLijn.te-leveren).
        oResult:Add("ontvangbaar":u, MAXIMUM(0, bLijn.te-leveren - dWacht)).
        oResult:Add("wachtOpVerzending":u, dWacht).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject Ontvang(INPUT piOrdnr AS INTEGER, INPUT piLijnnr AS INTEGER,
        INPUT poBody AS JsonObject, INPUT pcKode AS CHARACTER):
        DEFINE BUFFER bOrder FOR order.
        DEFINE BUFFER bLijn FOR ordlijn.
        DEFINE BUFFER bOpen FOR ordlijn.
        DEFINE BUFFER bBonLijn FOR bonlijn.
        DEFINE BUFFER bBonRest FOR bonlijn.
        DEFINE BUFFER bProd FOR bonlijn_productie.
        DEFINE BUFFER bBon FOR bon.
        DEFINE BUFFER bHerstel FOR bon_herstel.
        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE BUFFER bAlu FOR artikel.
        DEFINE BUFFER bComponent FOR artikel.
        DEFINE BUFFER bArtLijn FOR artlijn.
        DEFINE BUFFER bLever FOR lever.
        DEFINE BUFFER bAdres FOR lever-adr.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE BUFFER bMunt FOR munt.
        DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dVerwacht AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dVoor AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAftrek AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dGeres AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dWacht AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dFactor AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKoers AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAfboeken AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dOmzet AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iDoos AS INTEGER NO-UNDO INITIAL ?.
        DEFINE VARIABLE cMagazijn AS CHARACTER NO-UNDO INITIAL ?.
        DEFINE VARIABLE cRef AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOpm AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cAlu AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSuffix AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lStock AS LOGICAL NO-UNDO INITIAL TRUE.
        DEFINE VARIABLE lExtern AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lAuto AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lAdresExtern AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lMail AS LOGICAL NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        OntvangstPickBE:RequireWritesEnabled().
        ASSIGN
            dAantal = poBody:GetDecimal("aantal":u)
            dVerwacht = poBody:GetDecimal("verwachtTeLeveren":u)
            cRef = (IF poBody:Has("refLev":u) THEN poBody:GetCharacter("refLev":u) ELSE "":u)
            cOpm = (IF poBody:Has("opmerking":u) THEN poBody:GetCharacter("opmerking":u) ELSE "":u)
            cMagazijn = (IF poBody:Has("magazijn":u) THEN poBody:GetCharacter("magazijn":u) ELSE ?)
            iDoos = (IF poBody:Has("doos":u) THEN poBody:GetInteger("doos":u) ELSE ?)
            NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR dAantal EQ ? OR dAantal LE 0
            OR dVerwacht EQ ? OR dVerwacht LE 0 OR iDoos LT 0 THEN
            UNDO, THROW NEW AppError("Geef een positief aantal en het actuele open saldo op.":u, 400).
        IF cRef EQ ? THEN cRef = "":u.
        IF cOpm EQ ? THEN cOpm = "":u.
        IF cMagazijn NE ? THEN cMagazijn = SUBSTRING(cMagazijn, 1, 10).

        FIND FIRST bSys NO-LOCK NO-ERROR.
        IF AVAILABLE bSys THEN
            ASSIGN lExtern = bSys.swExterneStock EQ TRUE lAuto = bSys.swAutoProductie EQ TRUE.

        DO TRANSACTION:
            FIND FIRST bOrder WHERE bOrder.ordnr EQ piOrdnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bOrder THEN
                UNDO, THROW NEW AppError("Bestelling is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bOrder THEN
                UNDO, THROW NEW AppError("Bestelling niet gevonden.":u, 404).
            IF bOrder.levnr LE 0 OR bOrder.geparkeerd OR LOOKUP(bOrder.stempel, "O,D":u) GT 0 THEN
                UNDO, THROW NEW AppError("Bestelling staat niet open voor ontvangst.":u, 409).

            FIND FIRST bLijn WHERE bLijn.ordnr EQ piOrdnr AND bLijn.lijnnr EQ piLijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bLijn THEN
                UNDO, THROW NEW AppError("Bestelregel is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bLijn THEN
                UNDO, THROW NEW AppError("Bestelregel niet gevonden.":u, 404).
            IF bLijn.stempel EQ "D":u OR bLijn.artnr EQ "":u OR bLijn.te-leveren NE dVerwacht THEN
                UNDO, THROW NEW AppError("Bestelregel is afgesloten of het saldo is gewijzigd. Vernieuw de regel.":u, 409).

            dWacht = WachtOpVerzending(piOrdnr, piLijnnr).
            IF dWacht EQ ? OR (dWacht GT 0 AND dAantal GT bLijn.te-leveren - dWacht) THEN
                UNDO, THROW NEW AppError("Een deel van deze regel wacht nog op artikelverzending.":u, 409).
            IF dAantal GT bLijn.te-leveren THEN
                UNDO, THROW NEW AppError("Geleverd aantal is te groot!":u, 400).

            ASSIGN dVoor = bLijn.te-leveren
                dAftrek = MINIMUM(dAantal, dVoor)
                bLijn.te-leveren = MAXIMUM(0, dVoor - dAantal)
                bLijn.lev-dat = TODAY
                bLijn.stempel = IF bLijn.te-leveren EQ 0 THEN "D":u ELSE "B":u.

            IF bLijn.bonnr GT 0 AND bLijn.bonnr NE ? THEN DO:
                FIND FIRST bBonLijn WHERE bBonLijn.bonnr EQ bLijn.bonnr AND bBonLijn.lijnnr EQ bLijn.blijnnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bBonLijn THEN
                    UNDO, THROW NEW AppError("Klantorderregel is in gebruik. Probeer opnieuw.":u, 409).
                lStock = NOT AVAILABLE bBonLijn.
                IF AVAILABLE bBonLijn THEN
                    lStock = bBonLijn.te-leveren EQ 0 OR bBonLijn.te-leveren EQ bBonLijn.gereserv.
            END.

            IF NOT lStock THEN DO:
                IF bLijn.volgnr GT 0 AND bLijn.volgnr NE ? THEN DO:
                    FIND FIRST bProd WHERE bProd.bonnr EQ bLijn.bonnr AND bProd.blijnnr EQ bLijn.blijnnr
                        AND bProd.lijnnr EQ bLijn.volgnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED bProd THEN
                        UNDO, THROW NEW AppError("Productieregel is in gebruik. Probeer opnieuw.":u, 409).
                    IF NOT AVAILABLE bProd THEN
                        UNDO, THROW NEW AppError("Gekoppelde productieregel ontbreekt.":u, 409).
                    ASSIGN dGeres = MAXIMUM(0, MINIMUM(bProd.aantal - bProd.gereserv, dAantal))
                        bProd.besteld = MAXIMUM(0, bProd.besteld - dAantal)
                        bProd.gereserv = bProd.gereserv + dGeres.
                END.
                ELSE DO:
                    ASSIGN dGeres = MAXIMUM(0, MINIMUM(bBonLijn.te-leveren - bBonLijn.gereserv, dAantal))
                        bBonLijn.besteld = MAXIMUM(0, bBonLijn.besteld - dAantal)
                        bBonLijn.gereserv = bBonLijn.gereserv + dGeres
                        bBonLijn.effectief-gereserv = bBonLijn.effectief-gereserv + dGeres
                        bBonLijn.sweffectief = TRUE
                        bBonLijn.ref-lev = cRef
                        bBonLijn.lev-dat = TODAY
                        lMail = bBonLijn.controle.
                    IF cOpm NE "":u THEN
                        bBonLijn.opm = bBonLijn.opm + (IF bBonLijn.opm NE "":u THEN CHR(13) ELSE "":u) + cOpm.
                END.
                FIND FIRST bBon WHERE bBon.bonnr EQ bLijn.bonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bBon THEN
                    UNDO, THROW NEW AppError("Klantorder is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bBon THEN
                    UNDO, THROW NEW AppError("Gekoppelde klantorder ontbreekt.":u, 409).
                IF cMagazijn NE ? THEN bBon.magazijn = cMagazijn.
                IF (bLijn.volgnr EQ 0 OR bLijn.volgnr EQ ?) AND bBon.type EQ "HERSTELLING":u
                    AND CAN-FIND(FIRST bBonRest WHERE bBonRest.bonnr EQ bBon.bonnr
                        AND bBonRest.artnr NE "":u AND bBonRest.te-leveren GT 0)
                    AND NOT CAN-FIND(FIRST bBonRest WHERE bBonRest.bonnr EQ bBon.bonnr
                        AND NOT bBonRest.subtotaal AND NOT bBonRest.kolomtitel AND NOT bBonRest.infolijn
                        AND bBonRest.gereserv NE bBonRest.te-leveren) THEN DO:
                    FIND FIRST bHerstel WHERE bHerstel.bonnr EQ bBon.bonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED bHerstel THEN
                        UNDO, THROW NEW AppError("Herstelling is in gebruik. Probeer opnieuw.":u, 409).
                    IF AVAILABLE bHerstel THEN
                        ASSIGN bHerstel.stempel = "IN HERSTELLING":u bHerstel.datum = TODAY.
                END.
            END.

            FIND FIRST bArtikel WHERE bArtikel.artnr EQ bLijn.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bArtikel THEN
                UNDO, THROW NEW AppError("Artikel is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bArtikel THEN
                UNDO, THROW NEW AppError("Artikel van de bestelregel ontbreekt.":u, 409).
            IF iDoos NE ? THEN bArtikel.doos = iDoos.
            IF lStock AND cMagazijn NE ? THEN bArtikel.magazijn = cMagazijn.

            IF bArtikel.stock THEN DO:
                IF bOrder.levadres-lijnnr NE 0 THEN DO:
                    FIND FIRST bAdres NO-LOCK WHERE bAdres.levnr EQ bOrder.levnr
                        AND bAdres.lijnnr EQ bOrder.levadres-lijnnr NO-ERROR.
                    IF AVAILABLE bAdres THEN lAdresExtern = bAdres.extern.
                END.
                ASSIGN
                    bArtikel.gereserveerd = bArtikel.gereserveerd + dGeres
                    bArtikel.besteld-lv = bArtikel.besteld-lv - dAftrek
                    cDoc = "ORD":u + STRING(piOrdnr, "999,9999":u)
                    dOmzet = OntvangstPickBE:NaarEuro(dAftrek * bLijn.vprijs * (1 - bLijn.korting / 100), bOrder.munt).
                IF lAdresExtern THEN
                    bArtikel.x-aantal = bArtikel.x-aantal + dAantal - dGeres.
                ELSE
                    bArtikel.aantal = bArtikel.aantal + dAantal - dGeres.

                FIND FIRST bMunt NO-LOCK WHERE bMunt.kode EQ bOrder.munt NO-ERROR.
                dKoers = IF AVAILABLE bMunt THEN bMunt.koers ELSE 1.
                cAlu = IF bLijn.led-alu NE "":u AND bLijn.led-alu NE ? THEN bLijn.led-alu ELSE bArtikel.led-alu.
                IF lExtern AND cAlu NE "":u AND cAlu NE ? THEN DO:
                    FIND FIRST bAlu WHERE bAlu.artnr EQ cAlu EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED bAlu THEN
                        UNDO, THROW NEW AppError("Basisartikel is in gebruik. Probeer opnieuw.":u, 409).
                    IF NOT AVAILABLE bAlu THEN
                        UNDO, THROW NEW AppError("Basisartikel van de lakregel ontbreekt.":u, 409).
                    dFactor = IF bArtikel.NomacurveLengte NE 0 AND bArtikel.NomacurveLengte NE ?
                        THEN bArtikel.NomacurveLengte ELSE 1.
                    bArtikel.x-gereserveerd = bArtikel.x-gereserveerd - dAantal * dFactor.
                END.

                IF bArtikel.soort THEN
                    FOR EACH bArtLijn OF bArtikel NO-LOCK BY bArtLijn.l-artnr:
                        FIND FIRST bComponent WHERE bComponent.artnr EQ bArtLijn.l-artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                        IF LOCKED bComponent THEN
                            UNDO, THROW NEW AppError("Component is in gebruik. Probeer opnieuw.":u, 409).
                        IF NOT AVAILABLE bComponent OR NOT bComponent.stock THEN NEXT.
                        dAfboeken = IF NOT lAuto AND bArtLijn.swVast THEN bArtLijn.aantal ELSE dAantal * bArtLijn.aantal.
                        IF lAuto AND bArtikel.swExProductie THEN
                            ASSIGN bComponent.x-gereserveerd = bComponent.x-gereserveerd - dAftrek * bArtLijn.aantal
                                bComponent.x-aantal = bComponent.x-aantal - (dAantal - dAftrek) * bArtLijn.aantal.
                        ELSE bComponent.aantal = bComponent.aantal - dAfboeken.
                        bComponent.pbesteld-kl = bComponent.pbesteld-kl -
                            (IF NOT lAuto AND bArtLijn.swVast THEN bArtLijn.aantal ELSE dAftrek * bArtLijn.aantal).
                        OntvangstPickBE:LogArtikel(BUFFER bComponent, "":u, bOrder.levnr, bOrder.naam,
                            "V":u, 0 - dAfboeken, bComponent.aprijs, bOrder.munt, dKoers, "":u,
                            "PRODUCTIE SAMENGESTELD - ":u + bArtikel.artnr, pcKode, 0).
                        RELEASE bComponent.
                    END.

                IF AVAILABLE bAlu THEN
                    OntvangstPickBE:LogArtikel(BUFFER bAlu, cDoc, bOrder.levnr, bOrder.naam,
                        "P":u, 0 - dAantal * dFactor, bAlu.vprijs, bOrder.munt, dKoers,
                        "":u, "PRODUCTIE":u, pcKode, dVoor - dAantal).
                IF lExtern AND (bArtikel.led-coating NE "":u OR bArtikel.swExProductie) THEN cSuffix = " (PRODUCTIE)":u.
                OntvangstPickBE:LogArtikel(BUFFER bArtikel, cDoc, bOrder.levnr, bOrder.naam,
                    "L":u, dAftrek, bLijn.vprijs, bOrder.munt, dKoers, cRef, cOpm + cSuffix,
                    pcKode, dAftrek - dAantal).
                IF dAantal GT dAftrek THEN
                    OntvangstPickBE:LogArtikel(BUFFER bArtikel, cDoc, bOrder.levnr, bOrder.naam,
                        "L":u, dAantal - dAftrek, bLijn.vprijs, bOrder.munt, dKoers, cRef,
                        cOpm + (IF cSuffix EQ "":u THEN " (MEER LEVERING)":u ELSE " (PRODUCTIE - MEER LEVERING)":u),
                        pcKode, 0).
            END.

            bOrder.stempel = IF CAN-FIND(FIRST bOpen WHERE bOpen.ordnr EQ piOrdnr
                AND bOpen.stempel NE "D":u AND bOpen.aantal NE 0) THEN "B":u ELSE "D":u.
            IF dOmzet NE 0 THEN DO:
                FIND FIRST bLever WHERE bLever.levnr EQ bOrder.levnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bLever THEN
                    UNDO, THROW NEW AppError("Leverancier is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bLever THEN
                    UNDO, THROW NEW AppError("Leverancier ontbreekt.":u, 409).
                ASSIGN bLever.besteld = bLever.besteld - dOmzet bLever.omzhuibj = bLever.omzhuibj + dOmzet.
            END.

            oResult = NEW JsonObject().
            oResult:Add("aantal":u, dAantal).
            oResult:Add("teLeveren":u, bLijn.te-leveren).
            oResult:Add("levDatum":u, bLijn.lev-dat).
            oResult:Add("lijnStempel":u, bLijn.stempel).
            oResult:Add("orderStempel":u, bOrder.stempel).
            oResult:Add("gereserveerd":u, dGeres).
            oResult:Add("voorraad":u, dAantal - dGeres).
            oResult:Add("mailControle":u, lMail).
            oResult:Add("printEtiket":u, TRUE).
            RELEASE bLever.
            RELEASE bAlu.
            RELEASE bArtikel.
            RELEASE bHerstel.
            RELEASE bBon.
            RELEASE bProd.
            RELEASE bBonLijn.
            RELEASE bLijn.
            RELEASE bOrder.
        END.
        RETURN oResult.
    END METHOD.

END CLASS.
