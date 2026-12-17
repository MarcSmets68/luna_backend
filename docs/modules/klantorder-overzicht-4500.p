/* Independent V12 reference for the MarcTest live slot. Export fields:
   list, group, bonnr, paknr, lijnnr, amount, delivery date, ordnr.
   SESSION:PARAMETER = output file | klnr (0=all) | from | through
                       | placement method | article prefix | validated only.
   Start the session with -d ymd; use ? for an unbounded date. */
DEFINE STREAM sResult.
DEFINE VARIABLE cParams AS CHARACTER NO-UNDO.
DEFINE VARIABLE iKlant AS INTEGER NO-UNDO.
DEFINE VARIABLE dVan AS DATE NO-UNDO.
DEFINE VARIABLE dTot AS DATE NO-UNDO.
DEFINE VARIABLE cWijze AS CHARACTER NO-UNDO.
DEFINE VARIABLE cPrefix AS CHARACTER NO-UNDO.
DEFINE VARIABLE lValidatie AS LOGICAL NO-UNDO.
DEFINE VARIABLE dAmount AS DECIMAL NO-UNDO.
DEFINE VARIABLE cGroep AS CHARACTER NO-UNDO.
DEFINE VARIABLE iOrdnr AS INTEGER NO-UNDO.
DEFINE BUFFER bPrefix FOR bonlijn.
DEFINE QUERY qLever FOR bonlijn, bon, artikel, ordlijn.

IF NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew" THEN
    RETURN ERROR "Connect only to LunaNew TEST on 4500".

cParams = SESSION:PARAMETER.
IF NUM-ENTRIES(cParams, "|") NE 7 THEN RETURN ERROR "Expected seven parameters".
ASSIGN
    iKlant = INTEGER(ENTRY(2, cParams, "|"))
    dVan = IF ENTRY(3, cParams, "|") EQ "?" THEN ? ELSE DATE(ENTRY(3, cParams, "|"))
    dTot = IF ENTRY(4, cParams, "|") EQ "?" THEN ? ELSE DATE(ENTRY(4, cParams, "|"))
    cWijze = ENTRY(5, cParams, "|")
    cPrefix = ENTRY(6, cParams, "|")
    lValidatie = ENTRY(7, cParams, "|") EQ "true".
OUTPUT STREAM sResult TO VALUE(ENTRY(1, cParams, "|")).

/* LstBon3.w, rapport-bon */
FOR EACH bon NO-LOCK WHERE (bon.stempel = "V" OR bon.stempel = "B")
    AND (iKlant = 0 OR bon.klnr = iKlant)
    AND (cWijze = "" OR bon.plaatsing-wijze = cWijze) BY bon.bonnr:
    IF cPrefix <> "" THEN DO:
        IF NOT CAN-FIND(FIRST bPrefix OF bon WHERE bPrefix.artnr BEGINS cPrefix) THEN NEXT.
    END.
    FOR EACH bonlijn OF bon WHERE bonlijn.te-leveren <> 0 AND bonlijn.stemp <> "D"
        AND bonlijn.artnr <> "" AND NOT bonlijn.kolomtitel AND NOT bonlijn.infolijn
        AND NOT bonlijn.subtotaal NO-LOCK USE-INDEX bonlijn-x1:
        dAmount = bonlijn.te-leveren * (bonlijn.vprijs * (1 - bonlijn.korting / 100)).
        EXPORT STREAM sResult DELIMITER "~t" "open" STRING(bon.bonnr) bon.bonnr 0 bonlijn.lijnnr dAmount.
    END.
END.

/* LstBon4.w, rapport */
OPEN QUERY qLever FOR EACH bonlijn WHERE bonlijn.besteld <> 0
      AND (dTot = ? OR bonlijn.lev-dat <= dTot) NO-LOCK,
    FIRST bon OF bonlijn WHERE (iKlant = 0 OR bon.klnr = iKlant)
      AND (cWijze = "" OR bon.plaatsing-wijze = cWijze) NO-LOCK,
    FIRST artikel WHERE artikel.artnr = bonlijn.artnr OUTER-JOIN NO-LOCK,
    FIRST ordlijn WHERE ordlijn.bonnr = bonlijn.bonnr AND ordlijn.blijnnr = bonlijn.lijnnr OUTER-JOIN NO-LOCK
    BY artikel.levnr BY ordlijn.ordnr.
REPEAT:
    GET NEXT qLever.
    IF QUERY-OFF-END("qLever") THEN LEAVE.
    cGroep = IF AVAILABLE artikel THEN STRING(artikel.levnr) ELSE "".
    iOrdnr = IF AVAILABLE ordlijn THEN ordlijn.ordnr ELSE 0.
    EXPORT STREAM sResult DELIMITER "~t" "levertijden" cGroep bon.bonnr 0 bonlijn.lijnnr "?"
        ISO-DATE(bonlijn.lev-dat) iOrdnr.
END.
CLOSE QUERY qLever.

/* LstAfhalen.w, rapport */
FOR EACH pakbon WHERE (iKlant = 0 OR pakbon.klnr = iKlant)
    AND (dVan = ? OR pakbon.datum >= dVan) AND (dTot = ? OR pakbon.datum <= dTot)
    AND pakbon.afgehaald = FALSE AND pakbon.stempel <> "D" NO-LOCK
    BY pakbon.klnr BY pakbon.paknr:
    EXPORT STREAM sResult DELIMITER "~t" "nog-af-te-halen" STRING(pakbon.klnr) 0 pakbon.paknr 0 pakbon.b-bedrag.
END.

/* LstTeFact.w, rapport; validatie is the schema name of the optional filter. */
FOR EACH pakbon WHERE (iKlant = 0 OR pakbon.klnr = iKlant)
    AND (dVan = ? OR pakbon.datum >= dVan) AND (dTot = ? OR pakbon.datum <= dTot)
    AND (NOT lValidatie OR pakbon.validatie)
    AND (pakbon.stempel = "V" OR pakbon.stempel = "B") NO-LOCK
    BREAK BY pakbon.naam BY pakbon.paknr:
    IF FIRST-OF(pakbon.naam) THEN DO:
        cGroep = IF pakbon.naam = ? THEN "" ELSE pakbon.naam.
        EXPORT STREAM sResult DELIMITER "~t" "factureergroep" cGroep 0 0 0 0.
    END.
    FOR EACH paklijn OF pakbon WHERE paklijn.stemp <> "D" AND NOT paklijn.subtotaal NO-LOCK:
        dAmount = paklijn.te-leveren * (paklijn.vprijs * (1 - paklijn.korting / 100)).
        EXPORT STREAM sResult DELIMITER "~t" "te-factureren" cGroep
            (IF paklijn.bonnr > 0 THEN paklijn.bonnr ELSE 0) pakbon.paknr paklijn.lijnnr dAmount.
    END.
END.
OUTPUT STREAM sResult CLOSE.
