/* Read-only preview for LunaNew TEST. The connection is supplied by the caller.
   No locks, writes, or PASOE feature-flag checks. Eligibility is a snapshot. */

DEFINE BUFFER bOrder FOR order.
DEFINE BUFFER bOrdLijn FOR ordlijn.
DEFINE BUFFER bVerzending FOR verzending.
DEFINE BUFFER bLever FOR lever.
DEFINE BUFFER bBon FOR bon.
DEFINE BUFFER bBonLijn FOR bonlijn.
DEFINE BUFFER bProd FOR bonlijn_productie.
DEFINE BUFFER bArt FOR artikel.
DEFINE BUFFER bBasis FOR artikel.
DEFINE BUFFER bAdres FOR lever-adr.
DEFINE BUFFER bSys FOR syspara.
DEFINE BUFFER bMunt FOR munt.
DEFINE BUFFER bPakbon FOR pakbon.
DEFINE BUFFER bPakLijn FOR paklijn.
DEFINE BUFFER bKlant FOR klant.

DEFINE VARIABLE iScanned AS INTEGER NO-UNDO.
DEFINE VARIABLE iCount AS INTEGER NO-UNDO.
DEFINE VARIABLE iBon AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonLijn AS INTEGER NO-UNDO.
DEFINE VARIABLE dRest AS DECIMAL NO-UNDO.
DEFINE VARIABLE dWacht AS DECIMAL NO-UNDO.
DEFINE VARIABLE dOntvangbaar AS DECIMAL NO-UNDO.
DEFINE VARIABLE dProef AS DECIMAL NO-UNDO.
DEFINE VARIABLE dReserv AS DECIMAL NO-UNDO.
DEFINE VARIABLE dAftrek AS DECIMAL NO-UNDO.
DEFINE VARIABLE dBedrag AS DECIMAL NO-UNDO.
DEFINE VARIABLE dTotaal AS DECIMAL NO-UNDO.
DEFINE VARIABLE cBasis AS CHARACTER NO-UNDO.
DEFINE VARIABLE cNaam AS CHARACTER NO-UNDO.
DEFINE VARIABLE cStock AS CHARACTER NO-UNDO.
DEFINE VARIABLE cRegels AS CHARACTER NO-UNDO.
DEFINE VARIABLE lExtern AS LOGICAL NO-UNDO.
DEFINE VARIABLE lStock AS LOGICAL NO-UNDO.
DEFINE VARIABLE lGeleverd AS LOGICAL NO-UNDO.

FUNCTION NaarEuro RETURNS DECIMAL (INPUT pdBedrag AS DECIMAL, INPUT pcMunt AS CHARACTER):
    /* OntvangstPickBE:NaarEuro */
    FIND FIRST bMunt NO-LOCK WHERE bMunt.kode EQ pcMunt NO-ERROR.
    IF NOT AVAILABLE bMunt THEN RETURN pdBedrag.
    RETURN ROUND(pdBedrag * bMunt.koers, bMunt.afrond).
END FUNCTION.

FIND FIRST bSys NO-LOCK NO-ERROR.
IF AVAILABLE bSys THEN lExtern = bSys.swExterneStock EQ TRUE.

PUT UNFORMATTED "Ontvangstkandidaten (max. 5 uit de 250 recentste bestelnummers)" SKIP.
/* BestelOntvangstBE:Ontvang, GetOntvangst, WachtOpVerzending.
   Use descending order key, then the exact child and relation keys. */
OrderScan:
FOR EACH bOrder NO-LOCK WHERE bOrder.ordnr GE 1 USE-INDEX order-x1 BY bOrder.ordnr DESCENDING:
    iScanned = iScanned + 1.
    IF iScanned GT 250 THEN LEAVE.
    IF bOrder.levnr LE 0 OR bOrder.geparkeerd OR LOOKUP(bOrder.stempel, "O,D":u) GT 0 THEN NEXT.

    FIND FIRST bLever NO-LOCK WHERE bLever.levnr EQ bOrder.levnr NO-ERROR.
    cNaam = IF AVAILABLE bLever THEN bLever.naam ELSE bOrder.naam.
    FOR EACH bOrdLijn NO-LOCK WHERE bOrdLijn.ordnr EQ bOrder.ordnr USE-INDEX ordlijn-x1:
        IF bOrdLijn.stempel EQ "D":u OR bOrdLijn.artnr EQ "":u
            OR bOrdLijn.te-leveren EQ ? OR bOrdLijn.te-leveren LE 0 THEN NEXT.
        FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bOrdLijn.artnr NO-ERROR.
        IF NOT AVAILABLE bArt THEN NEXT.

        ASSIGN lStock = TRUE dReserv = 0 dWacht = 0.
        IF bOrdLijn.bonnr GT 0 AND bOrdLijn.bonnr NE ? THEN DO:
            FIND FIRST bBonLijn NO-LOCK WHERE bBonLijn.bonnr EQ bOrdLijn.bonnr
                AND bBonLijn.lijnnr EQ bOrdLijn.blijnnr NO-ERROR.
            IF AVAILABLE bBonLijn THEN
                lStock = bBonLijn.te-leveren EQ 0 OR bBonLijn.te-leveren EQ bBonLijn.gereserv.
        END.
        IF NOT lStock THEN DO:
            IF NOT CAN-FIND(FIRST bBon WHERE bBon.bonnr EQ bOrdLijn.bonnr NO-LOCK) THEN NEXT.
            IF bOrdLijn.volgnr GT 0 AND bOrdLijn.volgnr NE ? THEN DO:
                FIND FIRST bProd NO-LOCK WHERE bProd.bonnr EQ bOrdLijn.bonnr
                    AND bProd.blijnnr EQ bOrdLijn.blijnnr AND bProd.lijnnr EQ bOrdLijn.volgnr NO-ERROR.
                IF NOT AVAILABLE bProd THEN NEXT.
                dReserv = bProd.aantal - bProd.gereserv.
            END.
            ELSE dReserv = bBonLijn.te-leveren - bBonLijn.gereserv.
        END.

        FOR EACH bVerzending NO-LOCK WHERE bVerzending.ordnr EQ bOrdLijn.ordnr
            AND bVerzending.olijnnr EQ bOrdLijn.lijnnr:
            dWacht = dWacht + bVerzending.aantal.
        END.
        IF dWacht EQ ? THEN NEXT.
        ASSIGN dOntvangbaar = MAXIMUM(0, bOrdLijn.te-leveren - dWacht)
            dProef = MINIMUM(1, bOrdLijn.te-leveren, dOntvangbaar)
            dReserv = MAXIMUM(0, MINIMUM(dReserv, dProef))
            cStock = "geen voorraadboeking".
        IF dProef LE 0 THEN NEXT.

        IF bArt.stock THEN DO:
            cBasis = IF bOrdLijn.led-alu NE "":u AND bOrdLijn.led-alu NE ?
                THEN bOrdLijn.led-alu ELSE bArt.led-alu.
            IF lExtern AND cBasis NE "":u AND cBasis NE ?
                AND NOT CAN-FIND(FIRST bBasis WHERE bBasis.artnr EQ cBasis NO-LOCK) THEN NEXT.
            dBedrag = NaarEuro(dProef * bOrdLijn.vprijs * (1 - bOrdLijn.korting / 100), bOrder.munt).
            IF dBedrag NE 0 AND NOT AVAILABLE bLever THEN NEXT.
            cStock = "voorraad".
            IF bOrder.levadres-lijnnr NE 0 THEN DO:
                FIND FIRST bAdres NO-LOCK WHERE bAdres.levnr EQ bOrder.levnr
                    AND bAdres.lijnnr EQ bOrder.levadres-lijnnr NO-ERROR.
                IF AVAILABLE bAdres AND bAdres.extern THEN cStock = "externe voorraad".
            END.
        END.
        PUT UNFORMATTED "ordnr=" bOrdLijn.ordnr " lijnnr=" bOrdLijn.lijnnr
            " artnr=" bOrdLijn.artnr " open=" bOrdLijn.te-leveren " wachtOpVerzending=" dWacht
            " ontvangbaar=" dOntvangbaar " levnr=" bOrder.levnr " leverancier=" cNaam
            " bonnr=" bOrdLijn.bonnr " blijnnr=" bOrdLijn.blijnnr " volgnr=" bOrdLijn.volgnr
            " proefAantal=" dProef " reserveert=" dReserv " restBestemming=" cStock
            " vrijAantal=" (IF bArt.stock THEN dProef - dReserv ELSE 0) SKIP.
        iCount = iCount + 1.
        IF iCount EQ 5 THEN LEAVE OrderScan.
    END.
END.
IF iCount EQ 0 THEN PUT UNFORMATTED "Geen kandidaten in dit bereik." SKIP.

ASSIGN iScanned = 0 iCount = 0.
PUT UNFORMATTED SKIP "Pickkandidaten (max. 5 uit de 250 recentste pakbonnummers)" SKIP.
/* PakbonPickBE:Valideer. Keep its item order when calculating dTotaal:
   repeated references to a bonlijn see its simulated remaining balance. */
PakScan:
FOR EACH bPakbon NO-LOCK WHERE bPakbon.paknr GE 1 USE-INDEX pakbon-x1 BY bPakbon.paknr DESCENDING:
    iScanned = iScanned + 1.
    IF iScanned GT 250 THEN LEAVE.
    IF bPakbon.validatie OR bPakbon.facnr GT 0 THEN NEXT.
    ASSIGN lGeleverd = FALSE dTotaal = 0 iBon = ? iBonLijn = ? cRegels = "":u.

    FOR EACH bPakLijn NO-LOCK WHERE bPakLijn.paknr EQ bPakbon.paknr USE-INDEX paklijn-x1
        BY bPakLijn.bonnr BY bPakLijn.blijnnr BY bPakLijn.lijnnr:
        IF bPakLijn.kolomtitel OR bPakLijn.infolijn OR bPakLijn.subtotaal OR bPakLijn.te-leveren EQ 0 THEN DO:
            IF LENGTH(cRegels) LT 30000 THEN
            cRegels = cRegels + SUBSTITUTE("  lijnnr=&1 bonnr=&2 blijnnr=&3 artnr=&4 te-leveren=&5 (overgeslagen)",
                bPakLijn.lijnnr, bPakLijn.bonnr, bPakLijn.blijnnr, bPakLijn.artnr, bPakLijn.te-leveren) + CHR(10).
            NEXT.
        END.
        IF bPakLijn.te-leveren EQ ? OR bPakLijn.bonnr LE 0 OR bPakLijn.blijnnr LE 0 THEN NEXT PakScan.
        FIND FIRST bBonLijn NO-LOCK WHERE bBonLijn.bonnr EQ bPakLijn.bonnr
            AND bBonLijn.lijnnr EQ bPakLijn.blijnnr NO-ERROR.
        IF NOT AVAILABLE bBonLijn OR bBonLijn.artnr NE bPakLijn.artnr THEN NEXT PakScan.
        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ bBonLijn.bonnr NO-ERROR.
        IF NOT AVAILABLE bBon OR bBon.klnr NE bPakbon.klnr THEN NEXT PakScan.
        FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bBonLijn.artnr NO-ERROR.
        IF NOT AVAILABLE bArt THEN NEXT PakScan.

        IF iBon NE bBonLijn.bonnr OR iBonLijn NE bBonLijn.lijnnr THEN
            ASSIGN iBon = bBonLijn.bonnr iBonLijn = bBonLijn.lijnnr dRest = bBonLijn.te-leveren.
        ASSIGN dAftrek = MINIMUM(bPakLijn.te-leveren, dRest)
            dRest = MAXIMUM(0, dRest - dAftrek)
            dTotaal = dTotaal + NaarEuro(dAftrek * bBonLijn.vprijs * (1 - bBonLijn.korting / 100), bBon.munt)
            lGeleverd = TRUE.
        IF LENGTH(cRegels) LT 30000 THEN
            cRegels = cRegels + SUBSTITUTE("  lijnnr=&1 bonnr=&2 blijnnr=&3 artnr=&4 te-leveren=&5 bonOpen=&6 bonGereserv=&7",
                bPakLijn.lijnnr, bPakLijn.bonnr, bPakLijn.blijnnr, bPakLijn.artnr, bPakLijn.te-leveren,
                bBonLijn.te-leveren, bBonLijn.gereserv) + CHR(10).
    END.
    IF NOT lGeleverd THEN NEXT.
    IF dTotaal NE 0 AND NOT CAN-FIND(FIRST bKlant WHERE bKlant.klnr EQ bPakbon.klnr NO-LOCK) THEN NEXT.
    PUT UNFORMATTED "paknr=" bPakbon.paknr " klnr=" bPakbon.klnr SKIP.
    PUT UNFORMATTED cRegels.
    iCount = iCount + 1.
    IF iCount EQ 5 THEN LEAVE.
END.
IF iCount EQ 0 THEN PUT UNFORMATTED "Geen kandidaten in dit bereik." SKIP.
