USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE iAn1 AS INTEGER EXTENT 2 NO-UNDO.
DEFINE VARIABLE iAn2 AS INTEGER EXTENT 2 NO-UNDO.
DEFINE VARIABLE iRecent1 AS INTEGER EXTENT 2 NO-UNDO.
DEFINE VARIABLE iRecent2 AS INTEGER EXTENT 2 NO-UNDO.
DEFINE VARIABLE iKandidaat1 AS INTEGER EXTENT 2 NO-UNDO.
DEFINE VARIABLE iKandidaat2 AS INTEGER EXTENT 2 NO-UNDO.
DEFINE VARIABLE iSter AS INTEGER EXTENT 2 NO-UNDO.
DEFINE VARIABLE iHek AS INTEGER EXTENT 2 NO-UNDO.
DEFINE VARIABLE iKlantCode AS INTEGER EXTENT 2 NO-UNDO.
DEFINE VARIABLE iAfhaal AS INTEGER EXTENT 2 NO-UNDO.
DEFINE VARIABLE i AS INTEGER NO-UNDO.

IF NOT SESSION:BATCH-MODE OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew"
    OR LOOKUP("-H lhdc01", DBPARAM(1)) EQ 0 OR LOOKUP("-S 4500", DBPARAM(1)) EQ 0 THEN
    UNDO, THROW NEW AppError("LunaNew test lhdc01:4500 is vereist.").

FOR EACH bellijst NO-LOCK WHERE bellijst.swProforma EQ FALSE:
    i = IF bellijst.klnr EQ 11790 THEN 2 ELSE 1.
    IF bellijst.aanm-datum2 NE ? THEN DO:
        iAn1[i] = iAn1[i] + 1.
        IF bellijst.aanm-datum2 GE TODAY - 90 THEN iRecent1[i] = iRecent1[i] + 1.
    END.
    IF bellijst.aanm-datum3 NE ? THEN DO:
        iAn2[i] = iAn2[i] + 1.
        IF bellijst.aanm-datum3 GE TODAY - 90 THEN iRecent2[i] = iRecent2[i] + 1.
    END.
    IF bellijst.afgehandeld-datum NE ? OR bellijst.aanm-datum1 EQ ? THEN NEXT.
    IF NOT CAN-FIND(FIRST betaal WHERE betaal.facnr EQ bellijst.facnr AND betaal.klnr EQ bellijst.klnr
        AND betaal.swBetaald EQ FALSE NO-LOCK) THEN NEXT.
    IF bellijst.aanm-datum2 EQ ? AND bellijst.aanm-datum1 LE TODAY THEN iKandidaat1[i] = iKandidaat1[i] + 1.
    IF bellijst.aanm-datum2 NE ? AND bellijst.aanm-datum2 LE TODAY AND bellijst.aanm-datum3 EQ ?
        THEN iKandidaat2[i] = iKandidaat2[i] + 1.
END.
FOR EACH betaal NO-LOCK WHERE betaal.markering EQ "***" OR betaal.markering EQ "###":
    i = IF betaal.klnr EQ 11790 THEN 2 ELSE 1.
    IF betaal.markering EQ "***" THEN iSter[i] = iSter[i] + 1.
    ELSE iHek[i] = iHek[i] + 1.
END.
FOR EACH klant NO-LOCK WHERE klant.aanmaning NE ? AND TRIM(klant.aanmaning) NE "":
    i = IF klant.klnr EQ 11790 THEN 2 ELSE 1.
    iKlantCode[i] = iKlantCode[i] + 1.
END.
FOR EACH afhaallijst NO-LOCK WHERE afhaallijst.afgehandeld-datum EQ ?:
    i = IF afhaallijst.klnr EQ 11790 THEN 2 ELSE 1.
    iAfhaal[i] = iAfhaal[i] + 1.
END.
DO i = 1 TO 2:
    PUT UNFORMATTED (IF i EQ 1 THEN "4500 excluding 11790" ELSE "synthetic 11790") SKIP
        "an1Date=" iAn1[i] " an2Date=" iAn2[i] " recentAn1=" iRecent1[i] " recentAn2=" iRecent2[i] SKIP
        "eligibleAn1=" iKandidaat1[i] " eligibleAn2=" iKandidaat2[i]
        " markedStars=" iSter[i] " markedHashes=" iHek[i] " customerCode=" iKlantCode[i]
        " openPickupRows=" iAfhaal[i] SKIP.
END.
