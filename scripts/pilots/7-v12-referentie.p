BLOCK-LEVEL ON ERROR UNDO, THROW.

{"O:/LunaV12/Include/LinkVar.i" NEW}

DEFINE BUFFER bArtikel FOR artikel.
DEFINE BUFFER bOrderlijn FOR ordlijn.
DEFINE BUFFER bBon FOR bon.
DEFINE BUFFER bBonlijn FOR bonlijn.
DEFINE BUFFER bTitel FOR bonlijn.
DEFINE BUFFER bSys FOR syspara.
DEFINE VARIABLE cMode AS CHARACTER NO-UNDO.
DEFINE VARIABLE cPrinter AS CHARACTER NO-UNDO.
DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
DEFINE VARIABLE cSubref AS CHARACTER NO-UNDO.
DEFINE VARIABLE lPreview AS LOGICAL NO-UNDO.
DEFINE VARIABLE iGroep AS INTEGER NO-UNDO.
DEFINE VARIABLE hPrijs AS HANDLE NO-UNDO.
DEFINE VARIABLE hFrame AS HANDLE NO-UNDO.
DEFINE VARIABLE hPrint AS HANDLE NO-UNDO.

FUNCTION FrameWidget RETURNS HANDLE (INPUT phFrame AS HANDLE, INPUT pcName AS CHARACTER):
    DEFINE VARIABLE hGroup AS HANDLE NO-UNDO.
    DEFINE VARIABLE hWidget AS HANDLE NO-UNDO.

    hGroup = phFrame:FIRST-CHILD.
    DO WHILE VALID-HANDLE(hGroup):
        IF hGroup:TYPE EQ "FIELD-GROUP" THEN DO:
            hWidget = hGroup:FIRST-CHILD.
            DO WHILE VALID-HANDLE(hWidget):
                IF hWidget:NAME EQ pcName THEN RETURN hWidget.
                hWidget = hWidget:NEXT-SIBLING.
            END.
        END.
        hGroup = hGroup:NEXT-SIBLING.
    END.
    RETURN ?.
END FUNCTION.

PROCEDURE SetPriceField:
    DEFINE INPUT PARAMETER phFrame AS HANDLE NO-UNDO.
    DEFINE INPUT PARAMETER pcName AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcValue AS CHARACTER NO-UNDO.
    DEFINE VARIABLE hWidget AS HANDLE NO-UNDO.

    hWidget = FrameWidget(phFrame, pcName).
    IF NOT VALID-HANDLE(hWidget) THEN
        UNDO, THROW NEW Progress.Lang.AppError("Missing V12 price field: " + pcName).
    hWidget:SCREEN-VALUE = pcValue.
    IF hWidget:SCREEN-VALUE NE pcValue THEN
        UNDO, THROW NEW Progress.Lang.AppError("V12 did not accept the value for: " + pcName).
END PROCEDURE.

PROCEDURE ICON:
END PROCEDURE.

IF SESSION:BATCH-MODE AND SESSION:PARAMETER EQ "v12-load-check" THEN RETURN "V12_DRIVER_OK".

IF OS-GETENV("COMPUTERNAME") NE "LH-BART" OR OS-GETENV("COMPUTERNAME") EQ ?
    OR SESSION:DISPLAY-TYPE NE "GUI" OR SESSION:BATCH-MODE
    OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew"
    OR DBPARAM(1) EQ ? OR LOOKUP("-S 3500", DBPARAM(1)) GT 0
    OR LOOKUP("-S 4500", DBPARAM(1)) EQ 0 OR LOOKUP("-H lhdc01", DBPARAM(1)) EQ 0 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Use prowin on LH-BART with only LunaNew test port 4500.").

IF NUM-ENTRIES(SESSION:PARAMETER, ";") NE 2 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Use -param mode;printer.").
ASSIGN
    cMode = ENTRY(1, SESSION:PARAMETER, ";")
    cPrinter = ENTRY(2, SESSION:PARAMETER, ";")
    lPreview = cPrinter EQ "DYMO LabelWriter 450".
IF LOOKUP(cMode, "artikel-met,artikel-zonder,prijs-met,prijs-zonder,doos") EQ 0
    OR (NOT lPreview AND LOOKUP(cPrinter, "Bullzip PDF Printer,Microsoft Print to PDF") EQ 0)
    OR LOOKUP(cPrinter, SESSION:GET-PRINTERS()) EQ 0 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Unknown reference mode or unavailable printer.").

IF SEARCH("VsPrint8.wrx") EQ ? THEN
    UNDO, THROW NEW Progress.Lang.AppError("VsPrint8.wrx not found; use the working V12 client's print-control path.").

FIND FIRST bSys NO-LOCK NO-ERROR.
IF NOT AVAILABLE bSys THEN
    UNDO, THROW NEW Progress.Lang.AppError("Missing V12 printer and paper configuration (syspara).").

IF cMode EQ "doos" THEN DO:
    FIND FIRST bOrderlijn WHERE bOrderlijn.ordnr EQ 2169063 AND bOrderlijn.lijnnr EQ 2000 NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bOrderlijn OR bOrderlijn.bonnr NE 2177618 OR bOrderlijn.artnr NE "LOD.15942 3527"
        OR bOrderlijn.aantal LE 0 OR bOrderlijn.aantal EQ ? THEN
        UNDO, THROW NEW Progress.Lang.AppError("The reference purchase order line no longer matches.").
    FIND FIRST bArtikel WHERE bArtikel.artnr EQ bOrderlijn.artnr NO-LOCK NO-ERROR.
    FIND FIRST bBon WHERE bBon.bonnr EQ bOrderlijn.bonnr NO-LOCK NO-ERROR.
    FIND FIRST bBonlijn WHERE bBonlijn.bonnr EQ bOrderlijn.bonnr AND bBonlijn.lijnnr EQ bOrderlijn.blijnnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bArtikel OR bArtikel.doos NE 1 OR NOT AVAILABLE bBon
        OR NOT AVAILABLE bBonlijn OR bBonlijn.swLed NE FALSE THEN
        UNDO, THROW NEW Progress.Lang.AppError("Expected an existing non-LED, single-box fixture.").

    IF bSys.klant EQ "Lichthuis" THEN DO:
        iGroep = IF bBonlijn.groepnr NE 0 THEN bBonlijn.groepnr ELSE bBonlijn.subgroepnr.
        IF iGroep NE 0 AND iGroep NE ? THEN DO:
            FIND FIRST bTitel WHERE bTitel.bonnr EQ bBonlijn.bonnr AND bTitel.groepnr EQ iGroep
                AND bTitel.kolomtitel NO-LOCK NO-ERROR.
            IF AVAILABLE bTitel AND bTitel.omschr BEGINS "*" AND LENGTH(bTitel.omschr) GT 2 THEN
                cSubref = TRIM(SUBSTRING(bTitel.omschr, 2, LENGTH(bTitel.omschr) - 2)).
        END.
    END.
    RUN "Lijst/LstEtiket2.p"(INPUT bArtikel.artnr, INPUT bOrderlijn.aantal, INPUT bBon.magazijn,
        INPUT bBon.bonnr, INPUT iGroep, INPUT 1, INPUT bArtikel.doos, INPUT cSubref,
        INPUT cPrinter, INPUT "", INPUT lPreview).
END.
ELSE DO:
    cArtnr = IF cMode MATCHES "*-zonder" THEN "FORM.F9.116.06" ELSE "FORM.F6.107.81".
    FIND FIRST bArtikel WHERE bArtikel.artnr EQ cArtnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bArtikel THEN
        UNDO, THROW NEW Progress.Lang.AppError("Missing reference article.").

    IF cMode BEGINS "artikel-" THEN
        RUN "Lijst/LstEtiket.p"(INPUT bArtikel.artnr, INPUT 1, INPUT bArtikel.magazijn, INPUT 0,
            INPUT 0, INPUT 1, INPUT 1, INPUT cPrinter, INPUT lPreview).
    ELSE DO:
        IF bArtikel.winkel EQ ? OR bArtikel.winkel LE 0 THEN
            UNDO, THROW NEW Progress.Lang.AppError("V12 only prints price labels for article store stock.").
        RUN "Lijst/LstPrijsEtiket.w" PERSISTENT SET hPrijs(INPUT THIS-PROCEDURE).
        hFrame = CURRENT-WINDOW:FIRST-CHILD.
        DO WHILE VALID-HANDLE(hFrame):
            IF hFrame:TYPE EQ "FRAME" AND hFrame:NAME EQ "FRAME-A" THEN
                IF VALID-HANDLE(FrameWidget(hFrame, "pcVartnr")) THEN LEAVE.
            hFrame = hFrame:NEXT-SIBLING.
        END.
        IF NOT VALID-HANDLE(hFrame) THEN
            UNDO, THROW NEW Progress.Lang.AppError("V12 price frame not found.").
        RUN SetPriceField(hFrame, "pcVartnr", cArtnr).
        RUN SetPriceField(hFrame, "pcTartnr", cArtnr).
        RUN SetPriceField(hFrame, "cbList", "Prijsetiketten").
        RUN SetPriceField(hFrame, "cbMedia", IF lPreview THEN "Scherm" ELSE "Printer").
        RUN SetPriceField(hFrame, "cbPrinter", cPrinter).
        hPrint = FrameWidget(hFrame, "B-PRINT").
        IF NOT VALID-HANDLE(hPrint) THEN
            UNDO, THROW NEW Progress.Lang.AppError("V12 price print trigger not found.").
        APPLY "CHOOSE" TO hPrint.
        RUN disable_UI IN hPrijs.
    END.
END.
IF LOG-MANAGER:LOGFILE-NAME NE ? AND LOG-MANAGER:LOGFILE-NAME NE "" THEN
    LOG-MANAGER:WRITE-MESSAGE("Layout returned: " + cMode, "V12-REF").
QUIT.

CATCH e AS Progress.Lang.Error:
    IF LOG-MANAGER:LOGFILE-NAME NE ? AND LOG-MANAGER:LOGFILE-NAME NE "" THEN
        LOG-MANAGER:WRITE-MESSAGE(e:GetMessage(1), "V12-REF").
    ELSE MESSAGE e:GetMessage(1) VIEW-AS ALERT-BOX ERROR.
    QUIT.
END CATCH.
