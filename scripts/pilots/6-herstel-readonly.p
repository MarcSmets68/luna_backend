DEFINE BUFFER bBon FOR bon.
DEFINE BUFFER bHerstel FOR bon_herstel.
DEFINE BUFFER bAfkeur FOR afkeur.
DEFINE TEMP-TABLE ttGroup NO-UNDO
    FIELD traject AS CHARACTER
    FIELD stempel AS CHARACTER
    FIELD locatie AS CHARACTER
    FIELD aantal AS INTEGER
    INDEX ix IS PRIMARY UNIQUE traject stempel locatie.

DEFINE VARIABLE dToday AS DATE NO-UNDO.
DEFINE VARIABLE iReports AS INTEGER NO-UNDO.
DEFINE VARIABLE iReportMax AS INTEGER NO-UNDO.
DEFINE VARIABLE iRapnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iRapClosed AS INTEGER NO-UNDO.
DEFINE VARIABLE iRapLog AS INTEGER NO-UNDO.
DEFINE VARIABLE cSku AS CHARACTER NO-UNDO.
DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.
DEFINE VARIABLE iV AS INTEGER NO-UNDO.
DEFINE VARIABLE iA AS INTEGER NO-UNDO.
DEFINE VARIABLE iLogUnknown AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonnen AS INTEGER NO-UNDO.
DEFINE VARIABLE iOrphan AS INTEGER NO-UNDO.
DEFINE VARIABLE iWrongType AS INTEGER NO-UNDO.
DEFINE VARIABLE iMissing AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonMax AS INTEGER NO-UNDO.
DEFINE VARIABLE iRecentBon AS INTEGER NO-UNDO.
DEFINE VARIABLE iRecentIntake AS INTEGER NO-UNDO.
DEFINE VARIABLE iBadAfkeur AS INTEGER NO-UNDO.
DEFINE VARIABLE iAfkeur AS INTEGER NO-UNDO.
DEFINE VARIABLE iLinked AS INTEGER NO-UNDO.
DEFINE VARIABLE iUnlinked AS INTEGER NO-UNDO.
DEFINE VARIABLE iRecentAfkeur AS INTEGER NO-UNDO.
DEFINE VARIABLE iStatussen AS INTEGER NO-UNDO.

DEFINE VARIABLE iRapIntake90 AS INTEGER NO-UNDO.
DEFINE VARIABLE iRapIntake365 AS INTEGER NO-UNDO.
DEFINE VARIABLE iRapIntakeUnknown AS INTEGER NO-UNDO.
DEFINE VARIABLE dRapIntakeLatest AS DATE NO-UNDO.
DEFINE VARIABLE iRapClosed90 AS INTEGER NO-UNDO.
DEFINE VARIABLE iRapClosed365 AS INTEGER NO-UNDO.
DEFINE VARIABLE iRapClosedUnknown AS INTEGER NO-UNDO.
DEFINE VARIABLE dRapClosedLatest AS DATE NO-UNDO.
DEFINE VARIABLE iBonIntake90 AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonIntake365 AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonIntakeUnknown AS INTEGER NO-UNDO.
DEFINE VARIABLE dBonIntakeLatest AS DATE NO-UNDO.
DEFINE VARIABLE iBonStatus90 AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonStatus365 AS INTEGER NO-UNDO.
DEFINE VARIABLE iBonStatusUnknown AS INTEGER NO-UNDO.
DEFINE VARIABLE dBonStatusLatest AS DATE NO-UNDO.
DEFINE VARIABLE iAfkeur90 AS INTEGER NO-UNDO.
DEFINE VARIABLE iAfkeur365 AS INTEGER NO-UNDO.
DEFINE VARIABLE iAfkeurUnknown AS INTEGER NO-UNDO.
DEFINE VARIABLE dAfkeurLatest AS DATE NO-UNDO.

FUNCTION Iso RETURNS CHARACTER (INPUT pdDate AS DATE):
    IF pdDate EQ ? THEN RETURN "onbekend".
    RETURN STRING(YEAR(pdDate), "9999") + "-" + STRING(MONTH(pdDate), "99") + "-" + STRING(DAY(pdDate), "99").
END FUNCTION.

PROCEDURE CountGroup:
    DEFINE INPUT PARAMETER pcTraject AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcStatus AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcLocation AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cStatus AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cLocation AS CHARACTER NO-UNDO.
    ASSIGN cStatus = IF pcStatus EQ ? OR pcStatus EQ "" THEN "onbekend" ELSE pcStatus
           cLocation = IF pcLocation EQ ? OR pcLocation EQ "" THEN "onbekend" ELSE pcLocation.
    FIND ttGroup WHERE ttGroup.traject EQ pcTraject AND ttGroup.stempel EQ cStatus
        AND ttGroup.locatie EQ cLocation NO-ERROR.
    IF NOT AVAILABLE ttGroup THEN DO:
        CREATE ttGroup.
        ASSIGN ttGroup.traject = pcTraject ttGroup.stempel = cStatus ttGroup.locatie = cLocation.
    END.
    ttGroup.aantal = ttGroup.aantal + 1.
END PROCEDURE.

ASSIGN dToday = TODAY.

FOR EACH herstel NO-LOCK:
    RUN CountGroup("F02.status", herstel.stempel, "-").
    ASSIGN iReports = iReports + 1 iReportMax = MAX(iReportMax, herstel.rapnr).
    IF herstel.datum EQ ? THEN iRapIntakeUnknown = iRapIntakeUnknown + 1.
    ELSE DO:
        IF herstel.datum GE dToday - 365 AND herstel.datum LE dToday THEN iRapIntake365 = iRapIntake365 + 1.
        IF herstel.datum GE dToday - 90 AND herstel.datum LE dToday THEN iRapIntake90 = iRapIntake90 + 1.
        IF dRapIntakeLatest EQ ? OR herstel.datum GT dRapIntakeLatest
            OR (herstel.datum EQ dRapIntakeLatest AND herstel.rapnr GT iRapnr) THEN
            ASSIGN dRapIntakeLatest = herstel.datum iRapnr = herstel.rapnr.
    END.
    IF herstel.datum-afsluiting EQ ? THEN iRapClosedUnknown = iRapClosedUnknown + 1.
    ELSE DO:
        IF herstel.datum-afsluiting GE dToday - 365 AND herstel.datum-afsluiting LE dToday THEN iRapClosed365 = iRapClosed365 + 1.
        IF herstel.datum-afsluiting GE dToday - 90 AND herstel.datum-afsluiting LE dToday THEN iRapClosed90 = iRapClosed90 + 1.
        IF dRapClosedLatest EQ ? OR herstel.datum-afsluiting GT dRapClosedLatest
            OR (herstel.datum-afsluiting EQ dRapClosedLatest AND herstel.rapnr GT iRapClosed) THEN
            ASSIGN dRapClosedLatest = herstel.datum-afsluiting iRapClosed = herstel.rapnr.
    END.
END.
/* Find one recent stock-report SKU with a concrete HER journal link. */
FOR EACH herstel NO-LOCK WHERE herstel.datum NE ? AND herstel.datum GE dToday - 365
    AND herstel.datum LE dToday AND herstel.stock AND herstel.artnr NE ? AND herstel.artnr NE ""
    BY herstel.datum DESCENDING BY herstel.rapnr DESCENDING:
    cDoc = "HER" + REPLACE(STRING(herstel.rapnr, "999,9999"), SESSION:NUMERIC-SEPARATOR, ".").
    IF NOT CAN-FIND(FIRST artlog WHERE REPLACE(artlog.docnr, ",", ".") EQ cDoc
        AND artlog.artnr EQ herstel.artnr AND (artlog.beweging EQ "V" OR artlog.beweging EQ "A") NO-LOCK) THEN NEXT.
    ASSIGN iRapLog = herstel.rapnr cSku = herstel.artnr.
    LEAVE.
END.
IF iRapLog GT 0 THEN DO:
    FOR EACH artlog NO-LOCK WHERE REPLACE(artlog.docnr, ",", ".") EQ cDoc AND artlog.artnr EQ cSku
        AND (artlog.beweging EQ "V" OR artlog.beweging EQ "A"):
        IF artlog.datum EQ ? THEN iLogUnknown = iLogUnknown + 1.
        ELSE IF artlog.datum GE dToday - 365 AND artlog.datum LE dToday THEN DO:
            IF artlog.beweging EQ "V" THEN iV = iV + 1.
            ELSE iA = iA + 1.
        END.
    END.
END.

FOR EACH bHerstel NO-LOCK:
    FIND bBon WHERE bBon.bonnr EQ bHerstel.bonnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bBon THEN DO:
        iOrphan = iOrphan + 1.
        NEXT.
    END.
    IF bBon.type NE "HERSTELLING" THEN DO:
        iWrongType = iWrongType + 1.
        NEXT.
    END.
    ASSIGN iBonnen = iBonnen + 1 iBonMax = MAX(iBonMax, bBon.bonnr).
    RUN CountGroup("F03.status", bHerstel.stempel, "-").
    RUN CountGroup("F03.locatie", "-", bHerstel.locatie).
    IF bBon.datum EQ ? THEN iBonIntakeUnknown = iBonIntakeUnknown + 1.
    ELSE DO:
        IF bBon.datum GE dToday - 365 AND bBon.datum LE dToday THEN iBonIntake365 = iBonIntake365 + 1.
        IF bBon.datum GE dToday - 90 AND bBon.datum LE dToday THEN iBonIntake90 = iBonIntake90 + 1.
        IF dBonIntakeLatest EQ ? OR bBon.datum GT dBonIntakeLatest
            OR (bBon.datum EQ dBonIntakeLatest AND bBon.bonnr GT iRecentIntake) THEN
            ASSIGN dBonIntakeLatest = bBon.datum iRecentIntake = bBon.bonnr.
    END.
    IF bHerstel.datum EQ ? THEN iBonStatusUnknown = iBonStatusUnknown + 1.
    ELSE DO:
        IF bHerstel.datum GE dToday - 365 AND bHerstel.datum LE dToday THEN iBonStatus365 = iBonStatus365 + 1.
        IF bHerstel.datum GE dToday - 90 AND bHerstel.datum LE dToday THEN iBonStatus90 = iBonStatus90 + 1.
        IF dBonStatusLatest EQ ? OR bHerstel.datum GT dBonStatusLatest
            OR (bHerstel.datum EQ dBonStatusLatest AND bBon.bonnr GT iRecentBon) THEN
            ASSIGN dBonStatusLatest = bHerstel.datum iRecentBon = bBon.bonnr.
    END.
    IF bHerstel.rapnr NE ? AND bHerstel.rapnr GT 0 THEN DO:
        FIND bAfkeur WHERE bAfkeur.rapnr EQ bHerstel.rapnr AND bAfkeur.bonnr EQ bBon.bonnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bAfkeur THEN iBadAfkeur = iBadAfkeur + 1.
        ELSE DO:
            iLinked = iLinked + 1.
            IF bAfkeur.datum EQ ? THEN iAfkeurUnknown = iAfkeurUnknown + 1.
            ELSE DO:
                IF bAfkeur.datum GE dToday - 365 AND bAfkeur.datum LE dToday THEN iAfkeur365 = iAfkeur365 + 1.
                IF bAfkeur.datum GE dToday - 90 AND bAfkeur.datum LE dToday THEN iAfkeur90 = iAfkeur90 + 1.
                IF dAfkeurLatest EQ ? OR bAfkeur.datum GT dAfkeurLatest
                    OR (bAfkeur.datum EQ dAfkeurLatest AND bBon.bonnr GT iRecentAfkeur) THEN
                    ASSIGN dAfkeurLatest = bAfkeur.datum iRecentAfkeur = bBon.bonnr.
            END.
        END.
    END.
END.
FOR EACH bBon NO-LOCK WHERE bBon.type EQ "HERSTELLING":
    IF NOT CAN-FIND(FIRST bHerstel WHERE bHerstel.bonnr EQ bBon.bonnr NO-LOCK) THEN iMissing = iMissing + 1.
END.
FOR EACH bAfkeur NO-LOCK:
    iAfkeur = iAfkeur + 1.
    IF bAfkeur.bonnr GT 0 AND bAfkeur.bonnr NE ? AND NOT CAN-FIND(FIRST bHerstel
        WHERE bHerstel.bonnr EQ bAfkeur.bonnr AND bHerstel.rapnr EQ bAfkeur.rapnr NO-LOCK) THEN
        iUnlinked = iUnlinked + 1.
END.
FOR EACH herstelstatus NO-LOCK BY herstelstatus.volgnr:
    iStatussen = iStatussen + 1.
END.

PUT UNFORMATTED
    "peildatum=" Iso(dToday) SKIP
    "F02.totaal=" iReports SKIP "F02.hoogsteRapnr=" iReportMax SKIP "F02.Rapnr=" iRapnr SKIP
    "F02.laatsteGeslotenRapnr=" iRapClosed SKIP
    "F02.HER.rapnr=" iRapLog SKIP "F02.HER.V365=" iV SKIP "F02.HER.A365=" iA SKIP
    "F02.HER.datumOnbekend=" iLogUnknown SKIP
    "F03.totaalGeldig=" iBonnen SKIP "F03.hoogsteGeldigeBonnr=" iBonMax SKIP
    "F03.Bonnr=" iRecentBon SKIP "F03.laatsteIntakeBonnr=" iRecentIntake SKIP
    "F03.zonderBon=" iOrphan SKIP "F03.verkeerdType=" iWrongType SKIP "F03.zonderBonHerstel=" iMissing SKIP
    "F03.afkeurTotaal=" iAfkeur SKIP "F03.afkeurGekoppeld=" iLinked SKIP
    "F03.ongeldigeAfkeurLink=" iBadAfkeur SKIP "F03.afkeurZonderTeruglink=" iUnlinked SKIP
    "F03.AfkeurBonnr=" iRecentAfkeur SKIP "F03.stamstatussen=" iStatussen SKIP.
PUT UNFORMATTED "F02.intake.dagen90=" iRapIntake90 SKIP "F02.intake.dagen365=" iRapIntake365 SKIP
    "F02.intake.onbekend=" iRapIntakeUnknown SKIP "F02.intake.laatste=" Iso(dRapIntakeLatest) SKIP.
PUT UNFORMATTED "F02.afsluiting.dagen90=" iRapClosed90 SKIP "F02.afsluiting.dagen365=" iRapClosed365 SKIP
    "F02.afsluiting.onbekend=" iRapClosedUnknown SKIP "F02.afsluiting.laatste=" Iso(dRapClosedLatest) SKIP.
PUT UNFORMATTED "F03.intake.dagen90=" iBonIntake90 SKIP "F03.intake.dagen365=" iBonIntake365 SKIP
    "F03.intake.onbekend=" iBonIntakeUnknown SKIP "F03.intake.laatste=" Iso(dBonIntakeLatest) SKIP.
PUT UNFORMATTED "F03.statusdatum.dagen90=" iBonStatus90 SKIP "F03.statusdatum.dagen365=" iBonStatus365 SKIP
    "F03.statusdatum.onbekend=" iBonStatusUnknown SKIP "F03.statusdatum.laatste=" Iso(dBonStatusLatest) SKIP.
PUT UNFORMATTED "F03.afkeur.dagen90=" iAfkeur90 SKIP "F03.afkeur.dagen365=" iAfkeur365 SKIP
    "F03.afkeur.onbekend=" iAfkeurUnknown SKIP "F03.afkeur.laatste=" Iso(dAfkeurLatest) SKIP.
FOR EACH ttGroup BY ttGroup.traject BY ttGroup.stempel BY ttGroup.locatie:
    PUT UNFORMATTED ttGroup.traject " [" ttGroup.stempel "/" ttGroup.locatie "]=" ttGroup.aantal SKIP.
END.
PUT UNFORMATTED "HERSTEL_READONLY_OK" SKIP.
