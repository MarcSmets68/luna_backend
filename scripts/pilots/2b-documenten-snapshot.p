BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE TEMP-TABLE ttMetrics NO-UNDO
    FIELD cTable AS CHARACTER
    FIELD iRows AS INTEGER
    FIELD cSum AS CHARACTER
    INDEX ix IS PRIMARY UNIQUE cTable.
DEFINE TEMP-TABLE ttArticle NO-UNDO
    FIELD cArt AS CHARACTER
    FIELD iDepth AS INTEGER
    INDEX ix IS PRIMARY UNIQUE cArt.
DEFINE TEMP-TABLE ttKlant NO-UNDO FIELD iNr AS INTEGER INDEX ix IS PRIMARY UNIQUE iNr.
DEFINE TEMP-TABLE ttBon NO-UNDO FIELD iNr AS INTEGER INDEX ix IS PRIMARY UNIQUE iNr.
DEFINE TEMP-TABLE ttPak NO-UNDO FIELD iNr AS INTEGER INDEX ix IS PRIMARY UNIQUE iNr.
DEFINE TEMP-TABLE ttFac NO-UNDO FIELD iNr AS INTEGER INDEX ix IS PRIMARY UNIQUE iNr.
DEFINE TEMP-TABLE ttProf NO-UNDO FIELD iNr AS INTEGER INDEX ix IS PRIMARY UNIQUE iNr.

DEFINE VARIABLE iOff AS INTEGER NO-UNDO.
DEFINE VARIABLE iVersie AS INTEGER NO-UNDO.
DEFINE VARIABLE iBon AS INTEGER NO-UNDO.
DEFINE VARIABLE iPak AS INTEGER NO-UNDO.
DEFINE VARIABLE iProf AS INTEGER NO-UNDO.
DEFINE VARIABLE iFac AS INTEGER NO-UNDO.
DEFINE VARIABLE iExtraFac AS INTEGER NO-UNDO.
DEFINE VARIABLE iOrd AS INTEGER NO-UNDO.
DEFINE VARIABLE iLev AS INTEGER NO-UNDO.
DEFINE VARIABLE iAanm AS INTEGER NO-UNDO.
DEFINE VARIABLE iAfkeur AS INTEGER NO-UNDO.
DEFINE VARIABLE i AS INTEGER NO-UNDO.
DEFINE VARIABLE iDepth AS INTEGER NO-UNDO.
DEFINE VARIABLE cRap AS CHARACTER NO-UNDO.
DEFINE VARIABLE cFac AS CHARACTER NO-UNDO.
DEFINE VARIABLE cExtraFac AS CHARACTER NO-UNDO.

/* Negative proforma and aflevernota keys request an absence check. */
FUNCTION NumberParam RETURNS INTEGER (INPUT piPos AS INTEGER):
    DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
    DEFINE VARIABLE iValue AS INTEGER NO-UNDO.
    DEFINE VARIABLE lProbe AS LOGICAL NO-UNDO.
    cValue = ENTRY(piPos, SESSION:PARAMETER).
    lProbe = (piPos EQ 5 OR piPos EQ 8) AND cValue BEGINS "-".
    IF lProbe THEN cValue = SUBSTRING(cValue, 2).
    iValue = INTEGER(cValue) NO-ERROR.
    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iValue EQ ? OR cValue EQ ""
        OR TRIM(cValue, "0123456789") NE "" OR (piPos NE 2 AND iValue EQ 0) THEN
        UNDO, THROW NEW Progress.Lang.AppError("Invalid fixture key.", 0).
    RETURN IF lProbe THEN 0 - iValue ELSE iValue.
END FUNCTION.

IF NOT CONNECTED("LunaNew") OR NUM-DBS NE 1
    OR LOOKUP(STRING(NUM-ENTRIES(SESSION:PARAMETER)), "10,11") EQ 0 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Expected LunaNew and ten or eleven fixture parameters.", 0).

ASSIGN iOff = NumberParam(1) iVersie = NumberParam(2) iBon = NumberParam(3)
    iPak = NumberParam(4) iProf = NumberParam(5) iFac = NumberParam(6) iOrd = NumberParam(7)
    iLev = NumberParam(8) iAanm = NumberParam(9) iAfkeur = NumberParam(10).

FIND FIRST offerte NO-LOCK WHERE offerte.offnr EQ iOff AND offerte.versie EQ iVersie.
FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ iBon.
FIND FIRST pakbon NO-LOCK WHERE pakbon.paknr EQ iPak.
IF iProf LT 0 THEN DO:
    iProf = 0 - iProf.
    IF CAN-FIND(FIRST proforma WHERE proforma.facnr EQ iProf NO-LOCK) THEN
        UNDO, THROW NEW Progress.Lang.AppError("Proforma absence probe key exists.", 0).
END.
ELSE FIND FIRST proforma NO-LOCK WHERE proforma.facnr EQ iProf.
FIND FIRST factuur NO-LOCK WHERE factuur.facnr EQ iFac.
FIND FIRST order NO-LOCK WHERE order.ordnr EQ iOrd.
IF iLev LT 0 THEN DO:
    iLev = 0 - iLev.
    IF CAN-FIND(FIRST levering WHERE levering.bonnr EQ iLev NO-LOCK) THEN
        UNDO, THROW NEW Progress.Lang.AppError("Aflevernota absence probe key exists.", 0).
END.
ELSE FIND FIRST levering NO-LOCK WHERE levering.bonnr EQ iLev.
FIND FIRST klant NO-LOCK WHERE klant.klnr EQ iAanm.
FIND FIRST afkeur NO-LOCK WHERE afkeur.rapnr EQ iAfkeur.

RUN Digest(INPUT (BUFFER offerte:HANDLE)).
RUN Digest(INPUT (BUFFER order:HANDLE)).
IF AVAILABLE levering THEN DO:
    RUN Digest(INPUT (BUFFER levering:HANDLE)).
    RUN AddKey(INPUT (BUFFER ttKlant:HANDLE), levering.klnr).
END.
RUN Digest(INPUT (BUFFER afkeur:HANDLE)).
RUN AddKey(INPUT (BUFFER ttKlant:HANDLE), iAanm).
RUN AddKey(INPUT (BUFFER ttKlant:HANDLE), offerte.klnr).
RUN AddKey(INPUT (BUFFER ttKlant:HANDLE), afkeur.klnr).
RUN AddKey(INPUT (BUFFER ttBon:HANDLE), iBon).
RUN AddKey(INPUT (BUFFER ttBon:HANDLE), afkeur.bonnr).
RUN AddKey(INPUT (BUFFER ttPak:HANDLE), iPak).
RUN AddKey(INPUT (BUFFER ttFac:HANDLE), iFac).
IF NUM-ENTRIES(SESSION:PARAMETER) EQ 11 THEN DO:
    iExtraFac = NumberParam(11).
    RUN AddKey(INPUT (BUFFER ttFac:HANDLE), iExtraFac).
END.
RUN AddKey(INPUT (BUFFER ttProf:HANDLE), iProf).
RUN AddArt(afkeur.artnr, 0).

FOR EACH off_doc NO-LOCK WHERE off_doc.offnr EQ iOff AND off_doc.versie EQ iVersie BY off_doc.lijnnr:
    RUN Digest(INPUT (BUFFER off_doc:HANDLE)).
END.
FOR EACH offlijn NO-LOCK WHERE offlijn.offnr EQ iOff AND offlijn.versie EQ iVersie BY offlijn.lijnnr:
    RUN Digest(INPUT (BUFFER offlijn:HANDLE)).
    RUN AddArt(offlijn.artnr, 0).
END.
FOR EACH ordlijn NO-LOCK WHERE ordlijn.ordnr EQ iOrd BY ordlijn.lijnnr:
    RUN Digest(INPUT (BUFFER ordlijn:HANDLE)).
    RUN AddKey(INPUT (BUFFER ttBon:HANDLE), ordlijn.bonnr).
    RUN AddArt(ordlijn.artnr, 0).
END.
FOR EACH lever NO-LOCK WHERE lever.levnr EQ order.levnr OR lever.levnr EQ afkeur.levnr BY lever.levnr:
    RUN Digest(INPUT (BUFFER lever:HANDLE)).
END.
FOR EACH leverlijn NO-LOCK WHERE leverlijn.bonnr EQ iLev BY leverlijn.lijnnr:
    RUN Digest(INPUT (BUFFER leverlijn:HANDLE)).
    IF leverlijn.swProforma THEN RUN AddKey(INPUT (BUFFER ttProf:HANDLE), leverlijn.facnr).
    ELSE IF leverlijn.paknr GT 0 THEN RUN AddKey(INPUT (BUFFER ttPak:HANDLE), leverlijn.paknr).
    ELSE RUN AddKey(INPUT (BUFFER ttFac:HANDLE), leverlijn.facnr).
END.

FOR EACH betaal NO-LOCK WHERE betaal.klnr EQ iAanm BY betaal.facnr:
    RUN AddKey(INPUT (BUFFER ttFac:HANDLE), betaal.facnr).
END.
FOR EACH ttFac BY ttFac.iNr:
    FIND FIRST factuur NO-LOCK WHERE factuur.facnr EQ ttFac.iNr NO-ERROR.
    IF AVAILABLE factuur THEN DO:
        RUN Digest(INPUT (BUFFER factuur:HANDLE)).
        RUN AddKey(INPUT (BUFFER ttKlant:HANDLE), factuur.klnr).
    END.
    FOR EACH faclijn NO-LOCK WHERE faclijn.facnr EQ ttFac.iNr BY faclijn.lijnnr:
        RUN Digest(INPUT (BUFFER faclijn:HANDLE)).
        RUN AddArt(faclijn.artnr, 0).
        RUN AddKey(INPUT (BUFFER ttBon:HANDLE), faclijn.bonnr).
    END.
    FOR EACH betaal NO-LOCK WHERE betaal.facnr EQ ttFac.iNr:
        RUN Digest(INPUT (BUFFER betaal:HANDLE)).
    END.
    FOR EACH betlijn NO-LOCK WHERE betlijn.facnr EQ ttFac.iNr BY betlijn.lijnnr:
        RUN Digest(INPUT (BUFFER betlijn:HANDLE)).
    END.
    FOR EACH bon NO-LOCK WHERE bon.facnr EQ ttFac.iNr AND bon.swProforma EQ FALSE:
        RUN AddKey(INPUT (BUFFER ttBon:HANDLE), bon.bonnr).
    END.
    FOR EACH bellijst NO-LOCK WHERE bellijst.swProforma EQ FALSE AND bellijst.facnr EQ ttFac.iNr:
        RUN Digest(INPUT (BUFFER bellijst:HANDLE)).
    END.
END.
FOR EACH ttProf BY ttProf.iNr:
    FIND FIRST proforma NO-LOCK WHERE proforma.facnr EQ ttProf.iNr NO-ERROR.
    IF AVAILABLE proforma THEN DO:
        RUN Digest(INPUT (BUFFER proforma:HANDLE)).
        RUN AddKey(INPUT (BUFFER ttKlant:HANDLE), proforma.klnr).
    END.
    FOR EACH proflijn NO-LOCK WHERE proflijn.facnr EQ ttProf.iNr BY proflijn.lijnnr:
        RUN Digest(INPUT (BUFFER proflijn:HANDLE)).
        RUN AddKey(INPUT (BUFFER ttBon:HANDLE), proflijn.bonnr).
        RUN AddArt(proflijn.artnr, 0).
    END.
    FOR EACH bon NO-LOCK WHERE bon.facnr EQ ttProf.iNr AND bon.swProforma EQ TRUE:
        RUN AddKey(INPUT (BUFFER ttBon:HANDLE), bon.bonnr).
    END.
    FOR EACH bellijst NO-LOCK WHERE bellijst.swProforma EQ TRUE AND bellijst.facnr EQ ttProf.iNr:
        RUN Digest(INPUT (BUFFER bellijst:HANDLE)).
    END.
END.
FOR EACH ttPak BY ttPak.iNr:
    FIND FIRST pakbon NO-LOCK WHERE pakbon.paknr EQ ttPak.iNr NO-ERROR.
    IF AVAILABLE pakbon THEN DO:
        RUN Digest(INPUT (BUFFER pakbon:HANDLE)).
        RUN AddKey(INPUT (BUFFER ttKlant:HANDLE), pakbon.klnr).
    END.
    FOR EACH paklijn NO-LOCK WHERE paklijn.paknr EQ ttPak.iNr BY paklijn.lijnnr:
        RUN Digest(INPUT (BUFFER paklijn:HANDLE)).
        RUN AddKey(INPUT (BUFFER ttBon:HANDLE), paklijn.bonnr).
        RUN AddArt(paklijn.artnr, 0).
    END.
END.
FOR EACH ttBon BY ttBon.iNr:
    FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ ttBon.iNr NO-ERROR.
    IF AVAILABLE bon THEN DO:
        RUN Digest(INPUT (BUFFER bon:HANDLE)).
        RUN AddKey(INPUT (BUFFER ttKlant:HANDLE), bon.klnr).
    END.
    FOR EACH bonlijn NO-LOCK WHERE bonlijn.bonnr EQ ttBon.iNr BY bonlijn.lijnnr:
        RUN Digest(INPUT (BUFFER bonlijn:HANDLE)).
        RUN AddArt(bonlijn.artnr, 0).
    END.
END.
FOR EACH ttKlant BY ttKlant.iNr:
    FIND FIRST klant NO-LOCK WHERE klant.klnr EQ ttKlant.iNr NO-ERROR.
    IF AVAILABLE klant THEN RUN Digest(INPUT (BUFFER klant:HANDLE)).
    FOR EACH voorschot NO-LOCK WHERE voorschot.klnr EQ ttKlant.iNr BY voorschot.lijnnr:
        RUN Digest(INPUT (BUFFER voorschot:HANDLE)).
    END.
END.
DO iDepth = 0 TO 1:
    FOR EACH ttArticle WHERE ttArticle.iDepth EQ iDepth BY ttArticle.cArt:
        FOR EACH artlijn NO-LOCK WHERE artlijn.artnr EQ ttArticle.cArt BY artlijn.lijnnr:
            RUN Digest(INPUT (BUFFER artlijn:HANDLE)).
            RUN AddArt(artlijn.l-artnr, iDepth + 1).
        END.
    END.
END.
FOR EACH ttArticle BY ttArticle.cArt:
    FIND FIRST artikel NO-LOCK WHERE artikel.artnr EQ ttArticle.cArt NO-ERROR.
    IF AVAILABLE artikel THEN RUN Digest(INPUT (BUFFER artikel:HANDLE)).
END.
ASSIGN
    cRap = REPLACE(STRING(iAfkeur, "999,9999"), SESSION:NUMERIC-SEPARATOR, ".")
    cFac = REPLACE(STRING(iFac, "999,9999"), SESSION:NUMERIC-SEPARATOR, ".")
    cExtraFac = REPLACE(STRING(iExtraFac, "999,9999"), SESSION:NUMERIC-SEPARATOR, ".").
FOR EACH artlog NO-LOCK WHERE REPLACE(artlog.docnr, ",", ".") EQ "RAP" + cRap
    OR REPLACE(artlog.docnr, ",", ".") EQ "FAC" + cFac OR REPLACE(artlog.docnr, ",", ".") EQ "CRE" + cFac
    OR (iExtraFac GT 0 AND (REPLACE(artlog.docnr, ",", ".") EQ "FAC" + cExtraFac
        OR REPLACE(artlog.docnr, ",", ".") EQ "CRE" + cExtraFac))
    BY artlog.artnr BY artlog.lijnnr:
    RUN Digest(INPUT (BUFFER artlog:HANDLE)).
END.

DO i = 1 TO NUM-ENTRIES("offerte,off_doc,offlijn,bon,bonlijn,pakbon,paklijn,proforma,proflijn,factuur,faclijn,order,ordlijn,lever,levering,leverlijn,afkeur,klant,betaal,betlijn,bellijst,voorschot,artikel,artlijn,artlog"):
    RUN Metric(ENTRY(i, "offerte,off_doc,offlijn,bon,bonlijn,pakbon,paklijn,proforma,proflijn,factuur,faclijn,order,ordlijn,lever,levering,leverlijn,afkeur,klant,betaal,betlijn,bellijst,voorschot,artikel,artlijn,artlog")).
END.
FOR EACH ttMetrics BY ttMetrics.cTable:
    PUT UNFORMATTED ttMetrics.cTable "=" ttMetrics.iRows "|" ttMetrics.cSum SKIP.
END.
PUT UNFORMATTED "DOCUMENTEN_SNAPSHOT_OK" SKIP.

PROCEDURE Metric:
    DEFINE INPUT PARAMETER pcTable AS CHARACTER NO-UNDO.
    FIND ttMetrics WHERE ttMetrics.cTable EQ pcTable NO-ERROR.
    IF NOT AVAILABLE ttMetrics THEN DO:
        CREATE ttMetrics.
        ttMetrics.cTable = pcTable.
    END.
END PROCEDURE.

PROCEDURE Digest:
    DEFINE INPUT PARAMETER phBuffer AS HANDLE NO-UNDO.
    DEFINE VARIABLE hField AS HANDLE NO-UNDO.
    DEFINE VARIABLE iField AS INTEGER NO-UNDO.
    DEFINE VARIABLE iItem AS INTEGER NO-UNDO.
    DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cRow AS CHARACTER NO-UNDO.
    RUN Metric(phBuffer:NAME).
    DO iField = 1 TO phBuffer:NUM-FIELDS:
        hField = phBuffer:BUFFER-FIELD(iField).
        DO iItem = 1 TO MAXIMUM(1, hField:EXTENT):
            cValue = IF hField:EXTENT EQ 0 THEN STRING(hField:BUFFER-VALUE)
                ELSE STRING(hField:BUFFER-VALUE(iItem)).
            cRow = cRow + BASE64-ENCODE(MD5-DIGEST(IF cValue EQ ? THEN "?" ELSE "=" + cValue)).
        END.
    END.
    ASSIGN ttMetrics.iRows = ttMetrics.iRows + 1
        ttMetrics.cSum = BASE64-ENCODE(MD5-DIGEST(ttMetrics.cSum + cRow)).
END PROCEDURE.

PROCEDURE AddKey:
    DEFINE INPUT PARAMETER phBuffer AS HANDLE NO-UNDO.
    DEFINE INPUT PARAMETER piKey AS INTEGER NO-UNDO.
    IF piKey EQ ? OR piKey LE 0 THEN RETURN.
    phBuffer:FIND-FIRST("WHERE iNr = " + STRING(piKey)) NO-ERROR.
    IF NOT phBuffer:AVAILABLE THEN DO:
        phBuffer:BUFFER-CREATE().
        phBuffer:BUFFER-FIELD("iNr"):BUFFER-VALUE = piKey.
    END.
END PROCEDURE.

PROCEDURE AddArt:
    DEFINE INPUT PARAMETER pcArt AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER piDepth AS INTEGER NO-UNDO.
    DEFINE BUFFER bArt FOR ttArticle.
    IF pcArt EQ ? OR pcArt EQ "" THEN RETURN.
    FIND bArt WHERE bArt.cArt EQ pcArt NO-ERROR.
    IF NOT AVAILABLE bArt THEN DO:
        CREATE bArt.
        ASSIGN bArt.cArt = pcArt bArt.iDepth = piDepth.
    END.
END PROCEDURE.
