BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE iComparison AS INTEGER NO-UNDO.
DEFINE VARIABLE cDbParams AS CHARACTER NO-UNDO.

IF NOT SESSION:BATCH-MODE OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew":u THEN
    UNDO, THROW NEW Progress.Lang.AppError("Expected a LunaNew test batch session.":u).

cDbParams = DBPARAM(1).
IF cDbParams EQ ? OR LOOKUP("-H lhdc01":u, cDbParams) EQ 0 OR LOOKUP("-S 4500":u, cDbParams) EQ 0 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Expected LunaNew on lhdc01:4500.":u).

FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ 5001024 NO-ERROR.
IF NOT AVAILABLE bon THEN
    UNDO, THROW NEW Progress.Lang.AppError("Bon 5001024 was not found.":u).
RUN DumpBon(INPUT BUFFER bon:HANDLE, INPUT bon.bonnr).

FOR EACH bon NO-LOCK WHERE bon.stempel EQ "O":u AND bon.bonnr GT 0 AND bon.bonnr NE 5001024
        AND bon.type NE "HERSTELLING":u
        AND NOT (TRIM(bon.naam) BEGINS "ZTEST":u OR TRIM(bon.naam1) BEGINS "ZTEST":u)
        BY bon.bonnr DESCENDING:
    IF NOT CAN-FIND(FIRST klant WHERE klant.klnr EQ bon.klnr
            AND NOT (TRIM(klant.naam) BEGINS "ZTEST":u OR TRIM(klant.naam1) BEGINS "ZTEST":u)
            NO-LOCK) THEN NEXT.
    IF NOT CAN-FIND(FIRST bonlijn WHERE bonlijn.bonnr EQ bon.bonnr
            AND NOT bonlijn.kolomtitel AND NOT bonlijn.infolijn AND NOT bonlijn.subtotaal
            AND bonlijn.aantal GT 0 AND bonlijn.vprijs GT 0 AND bonlijn.artnr NE ""
            NO-LOCK) THEN NEXT.
    RUN DumpBon(INPUT BUFFER bon:HANDLE, INPUT bon.bonnr).
    iComparison = iComparison + 1.
    IF iComparison EQ 3 THEN LEAVE.
END.
IF iComparison LT 2 THEN
    UNDO, THROW NEW Progress.Lang.AppError("Found fewer than two comparison orders.":u).
PUT UNFORMATTED "BON_PRIJSSNAPSHOT_OK":u SKIP.

PROCEDURE DumpBon:
    DEFINE INPUT PARAMETER phBon AS HANDLE NO-UNDO.
    DEFINE INPUT PARAMETER piBonnr AS INTEGER NO-UNDO.
    DEFINE BUFFER bLijn FOR bonlijn.

    PUT UNFORMATTED "bon ":u piBonnr SKIP.
    RUN DumpFields(INPUT phBon, INPUT "stempel,type,datum,munt,swNomaled,swOldPrice,":u
        + "a-bedrag,b-bedrag,n-bedrag,kvk-bedrag,kort-bedrag,recupel-bedrag,commissie-bedrag,":u
        + "n-bedrag2,b-bedrag2,kvk-bedrag2,recupel-bedrag2,voorschot,plaatsing-prijs,":u
        + "korting,kort-kont,commissie,commissie-percentage,btw-reg,btw-nr,tot-btw,btwkode,btwtekst,btwbasis,btwbedrag":u).
    FOR EACH bLijn NO-LOCK WHERE bLijn.bonnr EQ piBonnr BY bLijn.lijnnr:
        PUT UNFORMATTED "bonlijn ":u bLijn.lijnnr SKIP.
        RUN DumpFields(INPUT BUFFER bLijn:HANDLE, INPUT "artnr,stempel,kolomtitel,infolijn,subtotaal,hold,uitverkoop,":u
            + "aantal,off_aantal,aantal-commissie,te-leveren,besteld,prebesteld,gereserv,":u
            + "effectief-gereserv,gereserv-bevestigd,afgehaald,saldo,stock,":u
            + "aprijs,vprijs,brutoprijs,swStdPrijs,swPrijsControle,korting,meer_min,commissie,":u
            + "bedrag,bedrag-recupel,recupel,totaal-recupel,btw-kode":u).
    END.
END PROCEDURE.

PROCEDURE DumpFields:
    DEFINE INPUT PARAMETER phBuffer AS HANDLE NO-UNDO.
    DEFINE INPUT PARAMETER pcFields AS CHARACTER NO-UNDO.
    DEFINE VARIABLE hField AS HANDLE NO-UNDO.
    DEFINE VARIABLE cField AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cKey AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
    DEFINE VARIABLE iField AS INTEGER NO-UNDO.
    DEFINE VARIABLE iItem AS INTEGER NO-UNDO.

    DO iField = 1 TO NUM-ENTRIES(pcFields):
        cField = ENTRY(iField, pcFields).
        hField = phBuffer:BUFFER-FIELD(cField).
        DO iItem = 1 TO MAXIMUM(1, hField:EXTENT):
            cKey = IF hField:EXTENT EQ 0 THEN cField ELSE SUBSTITUTE("&1[&2]":u, cField, iItem).
            cValue = IF hField:EXTENT EQ 0 THEN STRING(hField:BUFFER-VALUE)
                ELSE STRING(hField:BUFFER-VALUE(iItem)).
            EXPORT DELIMITER ";" cKey cValue.
        END.
    END.
END PROCEDURE.
