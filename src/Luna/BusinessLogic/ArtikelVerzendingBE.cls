USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Luna.BusinessLogic.OntvangstPickBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.ArtikelVerzendingBE:

    METHOD PUBLIC JsonObject GetVerzendingen(INPUT piLevnr AS INTEGER):
        DEFINE BUFFER bVerzending FOR verzending.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItem AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItems AS JsonArray NO-UNDO.

        IF piLevnr EQ ? OR piLevnr LE 0 THEN
            UNDO, THROW NEW AppError("Geef een geldig leveranciersnummer op.":u, 400).

        oItems = NEW JsonArray().
        FOR EACH bVerzending NO-LOCK WHERE bVerzending.levnr EQ piLevnr
            BY bVerzending.datum BY bVerzending.artnr BY bVerzending.lijnnr:
            oItem = NEW JsonObject().
            oItem:Add("artnr":u, bVerzending.artnr).
            oItem:Add("datum":u, bVerzending.datum).
            oItem:Add("lijnnr":u, bVerzending.lijnnr).
            oItem:Add("aantal":u, bVerzending.aantal).
            oItem:Add("ordnr":u, bVerzending.ordnr).
            oItem:Add("olijnnr":u, bVerzending.olijnnr).
            oItem:Add("bonnr":u, bVerzending.bonnr).
            oItem:Add("blijnnr":u, bVerzending.blijnnr).
            oItems:Add(oItem).
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, oItems).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID LockArtikel(INPUT pcArtnr AS CHARACTER, BUFFER pbArtikel FOR artikel):
        FIND FIRST pbArtikel WHERE pbArtikel.artnr EQ pcArtnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED pbArtikel THEN
            UNDO, THROW NEW AppError("Artikel is in gebruik. Probeer opnieuw.":u, 409).
        IF NOT AVAILABLE pbArtikel THEN
            UNDO, THROW NEW AppError("Artikel van de verzending ontbreekt.":u, 409).
    END METHOD.

    METHOD PUBLIC JsonObject VerwerkVerzending(INPUT poBody AS JsonObject):
        DEFINE BUFFER bOrder FOR order.
        DEFINE BUFFER bOrdlijn FOR ordlijn.
        DEFINE BUFFER bVerzending FOR verzending.
        DEFINE BUFFER bBron FOR artikel.
        DEFINE BUFFER bDoel FOR artikel.
        DEFINE VARIABLE cArtnr AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dtDatum AS DATE NO-UNDO.
        DEFINE VARIABLE iLijnnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iLevnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iOrdnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iOlijnnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        OntvangstPickBE:RequireWritesEnabled().

        ASSIGN
            cArtnr = poBody:GetCharacter("artnr":u)
            dtDatum = poBody:GetDate("datum":u)
            iLijnnr = poBody:GetInteger("lijnnr":u)
            iLevnr = poBody:GetInteger("levnr":u)
            NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR cArtnr EQ ? OR cArtnr EQ "":u
            OR dtDatum EQ ? OR iLijnnr EQ ? OR iLijnnr LE 0 OR iLevnr EQ ? OR iLevnr LE 0 THEN
            UNDO, THROW NEW AppError("Geef leverancier, artikel, datum en lijnnummer op.":u, 400).

        FIND FIRST bVerzending NO-LOCK
            WHERE bVerzending.artnr EQ cArtnr AND bVerzending.datum EQ dtDatum
                AND bVerzending.lijnnr EQ iLijnnr USE-INDEX verzending-x1 NO-ERROR.
        IF NOT AVAILABLE bVerzending OR bVerzending.levnr NE iLevnr THEN
            UNDO, THROW NEW AppError("Verzending bestaat niet meer of hoort bij een andere leverancier.":u, 409).
        ASSIGN iOrdnr = bVerzending.ordnr iOlijnnr = bVerzending.olijnnr.
        RELEASE bVerzending.

        DO TRANSACTION:
            FIND FIRST bOrder WHERE bOrder.ordnr EQ iOrdnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bOrder THEN
                UNDO, THROW NEW AppError("Bestelling is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bOrder THEN
                UNDO, THROW NEW AppError("Bestelling van de verzending ontbreekt.":u, 409).

            FIND FIRST bOrdlijn WHERE bOrdlijn.ordnr EQ iOrdnr AND bOrdlijn.lijnnr EQ iOlijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bOrdlijn THEN
                UNDO, THROW NEW AppError("Bestelregel is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bOrdlijn THEN
                UNDO, THROW NEW AppError("Bestelregel van de verzending ontbreekt.":u, 409).

            FIND FIRST bVerzending EXCLUSIVE-LOCK
                WHERE bVerzending.artnr EQ cArtnr AND bVerzending.datum EQ dtDatum
                    AND bVerzending.lijnnr EQ iLijnnr USE-INDEX verzending-x1 NO-WAIT NO-ERROR.
            IF LOCKED bVerzending THEN
                UNDO, THROW NEW AppError("Verzending is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bVerzending OR bVerzending.levnr NE iLevnr
                OR bVerzending.ordnr NE iOrdnr OR bVerzending.olijnnr NE iOlijnnr THEN
                UNDO, THROW NEW AppError("Verzending is al verwerkt of gewijzigd.":u, 409).

            IF cArtnr LE bOrdlijn.artnr THEN DO:
                LockArtikel(cArtnr, BUFFER bBron).
                IF cArtnr NE bOrdlijn.artnr THEN LockArtikel(bOrdlijn.artnr, BUFFER bDoel).
            END.
            ELSE DO:
                LockArtikel(bOrdlijn.artnr, BUFFER bDoel).
                LockArtikel(cArtnr, BUFFER bBron).
            END.

            dAantal = bVerzending.aantal.
            IF dAantal EQ ? OR dAantal LE 0 OR bBron.x-aantal EQ ? OR bBron.x-aantal LT dAantal THEN
                UNDO, THROW NEW AppError("Onvoldoende externe voorraad voor deze verzending.":u, 409).
            bBron.x-aantal = bBron.x-aantal - dAantal.
            IF AVAILABLE bDoel THEN
                bDoel.x-gereserveerd = bDoel.x-gereserveerd + dAantal.
            ELSE
                bBron.x-gereserveerd = bBron.x-gereserveerd + dAantal.
            DELETE bVerzending.

            RELEASE bBron.
            RELEASE bDoel.
            RELEASE bOrdlijn.
            RELEASE bOrder.
        END.

        oResult = NEW JsonObject().
        oResult:Add("aantal":u, dAantal).
        oResult:Add("printVerzending":u, TRUE).
        RETURN oResult.
    END METHOD.

END CLASS.
