DEFINE BUFFER bpakbon FOR pakbon.
DEFINE BUFFER bpaklijn FOR paklijn.
DEFINE BUFFER bbon FOR bon.
DEFINE BUFFER bbonlijn FOR bonlijn.
DEFINE BUFFER breservatie FOR reservatie.
DEFINE BUFFER bartikel FOR artikel.
DEFINE BUFFER bklant FOR klant.
DEFINE BUFFER bartlog FOR artlog.
DEFINE BUFFER bfactuur FOR factuur.
DEFINE BUFFER bfaclijn FOR faclijn.
DEFINE BUFFER bbetaal FOR betaal.
DEFINE BUFFER bbetlijn FOR betlijn.
DEFINE BUFFER bvoorschot FOR voorschot.
DEFINE BUFFER bbellijst FOR bellijst.
DEFINE VARIABLE cMode AS CHARACTER NO-UNDO.
DEFINE VARIABLE iPak AS INTEGER NO-UNDO.
DEFINE VARIABLE iFac AS INTEGER NO-UNDO.
DEFINE VARIABLE iCount AS INTEGER NO-UNDO.
DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.

FUNCTION Ordinary RETURNS LOGICAL (INPUT pcArt AS CHARACTER):
    RETURN CAN-FIND(FIRST bartikel WHERE bartikel.artnr EQ pcArt AND bartikel.stock
        AND NOT bartikel.soort AND NOT bartikel.toonzaal).
END FUNCTION.

FUNCTION PakGate RETURNS LOGICAL (INPUT piPak AS INTEGER):
    DEFINE BUFFER h FOR pakbon.
    DEFINE BUFFER l FOR paklijn.
    DEFINE BUFFER o FOR bon.
    DEFINE BUFFER ol FOR bonlijn.
    DEFINE BUFFER r FOR reservatie.
    FIND h WHERE h.paknr EQ piPak NO-LOCK NO-ERROR.
    IF NOT AVAILABLE h THEN RETURN FALSE.
    IF (h.stempel EQ "O" AND h.validatie EQ FALSE AND h.afgedrukt EQ FALSE AND h.facnr EQ 0
        AND NOT h.swProforma AND h.projectnr EQ 0 AND h.plaatsing-wijze NE "Te plaatsen"
        AND h.munt EQ "EUR" AND h.korting EQ 0 AND h.kort-kont EQ 0
        AND NOT CAN-FIND(FIRST voorschot WHERE voorschot.klnr EQ h.klnr AND voorschot.paknr EQ piPak)) NE TRUE THEN RETURN FALSE.
    FIND FIRST l WHERE l.paknr EQ piPak NO-LOCK NO-ERROR.
    IF NOT AVAILABLE l THEN RETURN FALSE.
    IF (l.te-leveren EQ 1 AND l.aantal EQ 1 AND l.bedrag GT 0 AND l.totaal-recupel EQ 0
        AND l.stempel NE "D" AND NOT l.swLed AND NOT l.swSikta AND l.groepnr EQ 0
        AND NOT l.kolomtitel AND NOT l.infolijn AND NOT l.subtotaal AND Ordinary(l.artnr)
        AND l.bonnr GT 0 AND l.blijnnr GT 0
        AND NOT CAN-FIND(FIRST paklijn WHERE paklijn.paknr EQ piPak AND paklijn.lijnnr NE l.lijnnr)) NE TRUE THEN RETURN FALSE.
    FIND o WHERE o.bonnr EQ l.bonnr NO-LOCK NO-ERROR.
    FIND ol WHERE ol.bonnr EQ l.bonnr AND ol.lijnnr EQ l.blijnnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE o OR NOT AVAILABLE ol THEN RETURN FALSE.
    IF (o.klnr EQ h.klnr AND o.planr EQ 0 AND o.commissie EQ 0 AND o.munt EQ "EUR"
        AND ol.artnr EQ l.artnr AND ol.te-leveren EQ 1 AND ol.gereserv EQ 1
        AND ol.effectief-gereserv EQ 1 AND ol.afgehaald EQ l.afgehaald
        AND NOT CAN-FIND(FIRST bonlijn WHERE bonlijn.bonnr EQ l.bonnr AND bonlijn.lijnnr NE l.blijnnr)
        AND CAN-FIND(FIRST r WHERE r.bonnr EQ l.bonnr AND r.lijnnr EQ l.blijnnr AND r.artnr EQ l.artnr)
        AND NOT CAN-FIND(FIRST r WHERE r.bonnr EQ l.bonnr AND r.lijnnr EQ l.blijnnr AND r.artnr NE l.artnr)
        AND NOT CAN-FIND(FIRST artlog WHERE artlog.artnr EQ l.artnr
            AND artlog.docnr EQ ("PAK" + STRING(piPak, "999,9999")))) NE TRUE THEN RETURN FALSE.
    RETURN TRUE.
END FUNCTION.

FUNCTION FacGate RETURNS LOGICAL (INPUT piFac AS INTEGER):
    DEFINE BUFFER h FOR factuur.
    DEFINE BUFFER l FOR faclijn.
    DEFINE BUFFER a FOR artikel.
    FIND h WHERE h.facnr EQ piFac NO-LOCK NO-ERROR.
    IF NOT AVAILABLE h THEN RETURN FALSE.
    IF (h.stempel EQ "O" AND h.type AND h.datum NE ? AND h.munt EQ "EUR"
        AND h.korting EQ 0 AND h.kort-kont EQ 0 AND h.voorschot EQ 0
        AND NOT CAN-FIND(FIRST betaal WHERE betaal.facnr EQ piFac)
        AND NOT CAN-FIND(FIRST betlijn WHERE betlijn.facnr EQ piFac)
        AND NOT CAN-FIND(FIRST voorschot WHERE voorschot.klnr EQ h.klnr AND voorschot.facnr EQ piFac)) NE TRUE THEN RETURN FALSE.
    FIND FIRST l WHERE l.facnr EQ piFac NO-LOCK NO-ERROR.
    IF NOT AVAILABLE l THEN RETURN FALSE.
    IF (l.paknr EQ 0 AND l.bonnr EQ 0 AND l.blijnnr EQ 0 AND l.aantal EQ 1
        AND l.bedrag GT 0 AND l.totaal-recupel EQ 0 AND l.groepnr EQ 0
        AND NOT l.kolomtitel AND NOT l.infolijn AND NOT l.subtotaal AND Ordinary(l.artnr)
        AND NOT CAN-FIND(FIRST faclijn WHERE faclijn.facnr EQ piFac AND faclijn.lijnnr NE l.lijnnr)
        AND NOT CAN-FIND(FIRST artlog WHERE artlog.artnr EQ l.artnr
            AND artlog.docnr EQ ("FAC" + STRING(piFac, "999,9999")))) NE TRUE THEN RETURN FALSE.
    RETURN CAN-FIND(FIRST a WHERE a.artnr EQ l.artnr AND a.aantal GE 1).
END FUNCTION.

PROCEDURE RowValues:
    DEFINE INPUT PARAMETER phBuffer AS HANDLE NO-UNDO.
    DEFINE INPUT PARAMETER pcFields AS CHARACTER NO-UNDO.
    DEFINE VARIABLE hField AS HANDLE NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.
    DEFINE VARIABLE j AS INTEGER NO-UNDO.

    PUT UNFORMATTED "[" phBuffer:TABLE "]" SKIP.
    DO i = 1 TO NUM-ENTRIES(pcFields, " "):
        hField = phBuffer:BUFFER-FIELD(ENTRY(i, pcFields, " ")).
        IF hField:EXTENT EQ 0 THEN
            EXPORT DELIMITER "|" hField:NAME hField:BUFFER-VALUE.
        ELSE DO j = 1 TO hField:EXTENT:
            EXPORT DELIMITER "|" hField:NAME j hField:BUFFER-VALUE(j).
        END.
    END.
    PUT SKIP.
END PROCEDURE.

PROCEDURE ArticleRows:
    DEFINE INPUT PARAMETER pcArt AS CHARACTER NO-UNDO.
    FIND bartikel WHERE bartikel.artnr EQ pcArt NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bartikel THEN RETURN ERROR "Article missing".
    RUN RowValues(INPUT (BUFFER bartikel:HANDLE), "artnr aantal gereserveerd besteld-kl winkel x-aantal uitverkoop").
    FOR EACH bartlog NO-LOCK WHERE bartlog.artnr EQ pcArt AND bartlog.docnr EQ cDoc BY bartlog.lijnnr:
        RUN RowValues(INPUT (BUFFER bartlog:HANDLE), "artnr lijnnr docnr datum uur omschr kllev naam beweging aantal aprijs munt koers ref-lev opm id stock").
    END.
END PROCEDURE.

SESSION:NUMERIC-FORMAT = "AMERICAN".
cMode = ENTRY(1, SESSION:PARAMETER, "|").
IF cMode EQ "find" THEN DO:
    iCount = 0.
    FOR EACH bpakbon NO-LOCK WHERE bpakbon.stempel EQ "O" BY bpakbon.paknr DESCENDING:
        IF NOT PakGate(bpakbon.paknr) THEN NEXT.
        PUT UNFORMATTED "CANDIDATE_PAK=" bpakbon.paknr SKIP.
        iCount = iCount + 1.
        IF iCount EQ 5 THEN LEAVE.
    END.
    iCount = 0.
    FOR EACH bfactuur NO-LOCK WHERE bfactuur.stempel EQ "O" BY bfactuur.facnr DESCENDING:
        IF NOT FacGate(bfactuur.facnr) THEN NEXT.
        PUT UNFORMATTED "CANDIDATE_FAC=" bfactuur.facnr SKIP.
        iCount = iCount + 1.
        IF iCount EQ 5 THEN LEAVE.
    END.
    PUT UNFORMATTED "SNAPSHOT_OK" SKIP.
    RETURN.
END.
IF LOOKUP(cMode, "baseline,snapshot") EQ 0 OR NUM-ENTRIES(SESSION:PARAMETER, "|") NE 3 THEN RETURN.
ASSIGN iPak = INTEGER(ENTRY(2, SESSION:PARAMETER, "|"))
    iFac = INTEGER(ENTRY(3, SESSION:PARAMETER, "|")).
IF iPak EQ ? OR iPak LE 0 OR iFac EQ ? OR iFac LE 0 THEN RETURN.
IF cMode EQ "baseline" AND (NOT PakGate(iPak) OR NOT FacGate(iFac)) THEN RETURN ERROR "Selected rows no longer match pilot gates".

FIND bpakbon WHERE bpakbon.paknr EQ iPak NO-LOCK.
RUN RowValues(INPUT (BUFFER bpakbon:HANDLE), "paknr klnr stempel validatie afgedrukt compleet facnr n-bedrag recupel-bedrag kort-bedrag b-bedrag kvk-bedrag voorschot tot-btw btwkode btwtekst btwbasis btwbedrag").
FIND bklant WHERE bklant.klnr EQ bpakbon.klnr NO-LOCK.
RUN RowValues(INPUT (BUFFER bklant:HANDLE), "klnr besteld to-boekhouding").
cDoc = "PAK" + STRING(iPak, "999,9999").
FOR EACH bpaklijn NO-LOCK WHERE bpaklijn.paknr EQ iPak BY bpaklijn.lijnnr:
    RUN RowValues(INPUT (BUFFER bpaklijn:HANDLE), "paknr lijnnr bonnr blijnnr artnr stempel aantal te-leveren afgehaald bedrag brutoprijs").
    FIND bbon WHERE bbon.bonnr EQ bpaklijn.bonnr NO-LOCK.
    RUN RowValues(INPUT (BUFFER bbon:HANDLE), "bonnr klnr stempel verzonden").
    FIND bbonlijn WHERE bbonlijn.bonnr EQ bpaklijn.bonnr AND bbonlijn.lijnnr EQ bpaklijn.blijnnr NO-LOCK.
    RUN RowValues(INPUT (BUFFER bbonlijn:HANDLE), "bonnr lijnnr artnr stempel te-leveren gereserv effectief-gereserv afgehaald").
    FOR EACH breservatie NO-LOCK WHERE breservatie.bonnr EQ bpaklijn.bonnr
        AND breservatie.lijnnr EQ bpaklijn.blijnnr BY breservatie.artnr:
        RUN RowValues(INPUT (BUFFER breservatie:HANDLE), "bonnr lijnnr artnr").
    END.
    RUN ArticleRows(bpaklijn.artnr).
END.
FOR EACH bvoorschot NO-LOCK WHERE bvoorschot.klnr EQ bpakbon.klnr AND bvoorschot.paknr EQ iPak BY bvoorschot.lijnnr:
    RUN RowValues(INPUT (BUFFER bvoorschot:HANDLE), "klnr lijnnr paknr facnr bedrag swProforma swFactuur swLichtstudie").
END.

FIND bfactuur WHERE bfactuur.facnr EQ iFac NO-LOCK.
RUN RowValues(INPUT (BUFFER bfactuur:HANDLE), "facnr klnr stempel type vervaldat bdatum swBetaald boekhouding swNoReferte swNomaled n-bedrag recupel-bedrag kort-bedrag b-bedrag kvk-bedrag voorschot totaal tot-btw btwkode btwtekst btwbasis btwbedrag").
FIND bklant WHERE bklant.klnr EQ bfactuur.klnr NO-LOCK.
RUN RowValues(INPUT (BUFFER bklant:HANDLE), "klnr besteld to-boekhouding").
cDoc = "FAC" + STRING(iFac, "999,9999").
FOR EACH bfaclijn NO-LOCK WHERE bfaclijn.facnr EQ iFac BY bfaclijn.lijnnr:
    RUN RowValues(INPUT (BUFFER bfaclijn:HANDLE), "facnr lijnnr paknr bonnr blijnnr artnr aantal bedrag brutoprijs").
    RUN ArticleRows(bfaclijn.artnr).
END.
FOR EACH bbetaal NO-LOCK WHERE bbetaal.facnr EQ iFac:
    RUN RowValues(INPUT (BUFFER bbetaal:HANDLE), "facnr klnr datum bedrag saldo vervaldat type munt aanm swBetaald").
END.
FOR EACH bbetlijn NO-LOCK WHERE bbetlijn.facnr EQ iFac BY bbetlijn.lijnnr:
    RUN RowValues(INPUT (BUFFER bbetlijn:HANDLE), "facnr lijnnr bdatum bet-bedrag bwijze").
END.
FOR EACH bvoorschot NO-LOCK WHERE bvoorschot.klnr EQ bfactuur.klnr AND bvoorschot.facnr EQ iFac BY bvoorschot.lijnnr:
    RUN RowValues(INPUT (BUFFER bvoorschot:HANDLE), "klnr lijnnr paknr facnr bedrag swProforma swFactuur swLichtstudie").
END.
FOR EACH bbellijst NO-LOCK WHERE bbellijst.facnr EQ iFac BY bbellijst.klnr BY bbellijst.swProforma:
    RUN RowValues(INPUT (BUFFER bbellijst:HANDLE), "facnr klnr swProforma aanm-datum1").
END.
PUT UNFORMATTED "SNAPSHOT_OK" SKIP.
