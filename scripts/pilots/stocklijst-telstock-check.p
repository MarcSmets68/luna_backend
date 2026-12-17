USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE BUFFER bfBonlijn FOR bonlijn.
DEFINE VARIABLE dEffGereserv AS DECIMAL NO-UNDO.
DEFINE VARIABLE dGemonteerd AS DECIMAL NO-UNDO.
DEFINE VARIABLE dTelstock AS DECIMAL NO-UNDO.
DEFINE VARIABLE iOpen AS INTEGER NO-UNDO.
DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
DEFINE VARIABLE cOutput AS CHARACTER NO-UNDO.

IF NOT SESSION:BATCH-MODE OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew":u OR DBPARAM(1) EQ ?
    OR LOOKUP("-H lhdc01":u, DBPARAM(1)) EQ 0 OR LOOKUP("-S 4500":u, DBPARAM(1)) EQ 0 THEN
    UNDO, THROW NEW AppError("LunaNew test lhdc01:4500 is vereist.":u).
cOutput = SESSION:PARAMETER.
IF cOutput EQ ? OR cOutput EQ "":u THEN
    UNDO, THROW NEW AppError("Geef het JSON-uitvoerpad via -param.":u).

oRows = NEW JsonArray().
FOR EACH artikel FIELDS (artnr aantal gereserveerd winkel x-aantal)
    WHERE (artikel.aantal + artikel.gereserveerd + artikel.winkel + artikel.x-aantal) GT 0
    USE-INDEX artikel-x01 NO-LOCK:
    ASSIGN dEffGereserv = 0
           dGemonteerd = 0
           iOpen = 0.
    FOR EACH bonlijn WHERE bonlijn.artnr = artikel.artnr AND bonlijn.te-lev <> 0 NO-LOCK:
        iOpen = iOpen + 1.
        IF bonlijn.groepnr <> 0 AND bonlijn.swLed THEN DO:
            FIND FIRST bfBonlijn WHERE bfBonlijn.bonnr = bonlijn.bonnr AND bfBonlijn.groepnr = bonlijn.groepnr
                AND bfBonlijn.montage NO-LOCK NO-ERROR.
            IF AVAILABLE bfBonlijn THEN DO:
                IF bfBonlijn.gereserv <> 0 OR (bfBonlijn.besteld <> 0 AND bfBonlijn.ledmontage) THEN
                    dGemonteerd = dGemonteerd + bonlijn.gereserv.
                ELSE IF bfBonlijn.swEffectief THEN dEffGereserv = dEffGereserv + bonlijn.gereserv.
            END.
            ELSE IF bonlijn.swEffectief THEN dEffGereserv = dEffGereserv + bonlijn.gereserv.
        END.
        ELSE IF bonlijn.swEffectief THEN dEffGereserv = dEffGereserv + bonlijn.gereserv.
    END.
    IF iOpen EQ 0 THEN NEXT.
    dTelstock = artikel.aantal + (artikel.gereserveerd - dGemonteerd - dEffGereserv).
    oRow = NEW JsonObject().
    oRow:Add("artnr":u, artikel.artnr).
    oRow:Add("openLines":u, iOpen).
    oRow:Add("gemonteerd":u, dGemonteerd).
    oRow:Add("effectiefGereserveerd":u, dEffGereserv).
    oRow:Add("telstock":u, dTelstock).
    oRows:Add(oRow).
    IF oRows:Length EQ 20 THEN LEAVE.
END.

IF oRows:Length EQ 0 OR NOT oRows:WriteFile(cOutput, TRUE) THEN
    UNDO, THROW NEW AppError("Geen Telstock-vergelijkingsbestand opgeslagen.":u).
