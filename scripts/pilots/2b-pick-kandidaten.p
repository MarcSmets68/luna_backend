/* Read-only preview for LunaNew TEST. The connection is supplied by the caller.
   No locks, writes, or PASOE feature-flag checks. Eligibility is a snapshot. */

DEFINE BUFFER bOrder FOR order.
DEFINE BUFFER bOrdLijn FOR ordlijn.
DEFINE BUFFER bVerzending FOR verzending.
DEFINE BUFFER bLever FOR lever.
DEFINE BUFFER bBon FOR bon.
DEFINE BUFFER bBonLijn FOR bonlijn.
DEFINE BUFFER bTekstLijn FOR bonlijn.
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

DEFINE VARIABLE iMax AS INTEGER NO-UNDO.
DEFINE VARIABLE iGevalideerd AS INTEGER NO-UNDO.
DEFINE VARIABLE iKoppeling AS INTEGER NO-UNDO.
DEFINE VARIABLE iGeenLijnen AS INTEGER NO-UNDO.
DEFINE VARIABLE iKlant AS INTEGER NO-UNDO.
DEFINE VARIABLE lReserved AS LOGICAL NO-UNDO.
DEFINE VARIABLE iBookable AS INTEGER NO-UNDO.
DEFINE VARIABLE iNotReserved AS INTEGER NO-UNDO.
DEFINE VARIABLE iOpenText AS INTEGER NO-UNDO.
lReserved = NUM-ENTRIES(SESSION:PARAMETER) EQ 2 AND ENTRY(1, SESSION:PARAMETER) EQ "reservatie".
iMax = INTEGER(ENTRY(IF lReserved THEN 2 ELSE 1, SESSION:PARAMETER)) NO-ERROR.
IF iMax EQ ? OR iMax LE 0 THEN iMax = 5000.
ASSIGN iScanned = 0 iCount = 0.
PUT UNFORMATTED "Pickkandidaten (max. 5 uit de " iMax " recentste pakbonnummers)" SKIP.
IF lReserved THEN PUT UNFORMATTED "Alleen een enkele volledig gereserveerde regel van 1 stuk." SKIP.
/* PakbonPickBE:Valideer. Keep its item order when calculating dTotaal:
   repeated references to a bonlijn see its simulated remaining balance. */
PakScan:
FOR EACH bPakbon NO-LOCK WHERE bPakbon.paknr GE 1 USE-INDEX pakbon-x1 BY bPakbon.paknr DESCENDING:
    iScanned = iScanned + 1.
    IF iScanned GT iMax THEN LEAVE.
    IF bPakbon.validatie OR bPakbon.facnr GT 0
        OR (lReserved AND (bPakbon.validatie NE FALSE OR bPakbon.facnr NE 0)) THEN DO:
        iGevalideerd = iGevalideerd + 1.
        NEXT.
    END.
    ASSIGN lGeleverd = FALSE dTotaal = 0 iBon = ? iBonLijn = ? cRegels = "":u iBookable = 0.

    FOR EACH bPakLijn NO-LOCK WHERE bPakLijn.paknr EQ bPakbon.paknr USE-INDEX paklijn-x1
        BY bPakLijn.bonnr BY bPakLijn.blijnnr BY bPakLijn.lijnnr:
        IF bPakLijn.kolomtitel OR bPakLijn.infolijn OR bPakLijn.subtotaal OR bPakLijn.te-leveren EQ 0 THEN DO:
            IF LENGTH(cRegels) LT 30000 THEN
            cRegels = cRegels + SUBSTITUTE("  lijnnr=&1 bonnr=&2 blijnnr=&3 artnr=&4 te-leveren=&5 (overgeslagen)",
                bPakLijn.lijnnr, bPakLijn.bonnr, bPakLijn.blijnnr, bPakLijn.artnr, bPakLijn.te-leveren) + CHR(10).
            NEXT.
        END.
        IF bPakLijn.te-leveren EQ ? OR bPakLijn.bonnr LE 0 OR bPakLijn.blijnnr LE 0 THEN DO: iKoppeling = iKoppeling + 1. NEXT PakScan. END.
        FIND FIRST bBonLijn NO-LOCK WHERE bBonLijn.bonnr EQ bPakLijn.bonnr
            AND bBonLijn.lijnnr EQ bPakLijn.blijnnr NO-ERROR.
        IF NOT AVAILABLE bBonLijn OR bBonLijn.artnr NE bPakLijn.artnr THEN DO: iKoppeling = iKoppeling + 1. NEXT PakScan. END.
        FIND FIRST bBon NO-LOCK WHERE bBon.bonnr EQ bBonLijn.bonnr NO-ERROR.
        IF NOT AVAILABLE bBon OR bBon.klnr NE bPakbon.klnr THEN DO: iKoppeling = iKoppeling + 1. NEXT PakScan. END.
        FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bBonLijn.artnr NO-ERROR.
        IF NOT AVAILABLE bArt THEN DO: iKoppeling = iKoppeling + 1. NEXT PakScan. END.
        iBookable = iBookable + 1.
        IF lReserved AND (iBookable NE 1 OR bPakLijn.te-leveren NE 1 OR bBonLijn.te-leveren NE 1
            OR bBonLijn.gereserv NE 1 OR bBonLijn.effectief-gereserv NE 1 OR bBonLijn.swEffectief NE TRUE
            OR bArt.stock NE TRUE OR bArt.soort NE FALSE OR bArt.gereserveerd EQ ? OR bArt.gereserveerd LT 1
            OR (bArt.led-alu NE "" AND bArt.led-alu NE ?)) THEN DO:
            iNotReserved = iNotReserved + 1.
            NEXT PakScan.
        END.
        IF lReserved AND CAN-FIND(FIRST bTekstLijn WHERE bTekstLijn.bonnr EQ bBonLijn.bonnr
            AND bTekstLijn.lijnnr NE bBonLijn.lijnnr AND bTekstLijn.stempel NE "D"
            AND (bTekstLijn.kolomtitel OR bTekstLijn.infolijn) NO-LOCK) THEN DO:
            iOpenText = iOpenText + 1.
            NEXT PakScan.
        END.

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
    IF NOT lGeleverd THEN DO: iGeenLijnen = iGeenLijnen + 1. NEXT. END.
    IF dTotaal NE 0 AND NOT CAN-FIND(FIRST bKlant WHERE bKlant.klnr EQ bPakbon.klnr NO-LOCK) THEN DO: iKlant = iKlant + 1. NEXT. END.
    PUT UNFORMATTED "paknr=" bPakbon.paknr " klnr=" bPakbon.klnr SKIP.
    PUT UNFORMATTED cRegels.
    iCount = iCount + 1.
    IF iCount EQ 5 THEN LEAVE.
END.
IF iCount EQ 0 THEN PUT UNFORMATTED "Geen kandidaten in dit bereik." SKIP.
PUT UNFORMATTED SKIP "Gescand=" MINIMUM(iScanned, iMax) " gevalideerdOfGefactureerd=" iGevalideerd
    " ongeldigeKoppeling=" iKoppeling " geenBoekbareLijnen=" iGeenLijnen " klantOntbreekt=" iKlant SKIP.
IF lReserved THEN PUT UNFORMATTED "geenEnkeleGewoneReservatie=" iNotReserved " openTekstregels=" iOpenText SKIP.
