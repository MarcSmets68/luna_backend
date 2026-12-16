USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonObject.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.OntvangstPickBE:

    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.

        cFlag = OS-GETENV("ONTVANGST_PICK_WRITES_ENABLED":u).
        RETURN cFlag NE ? AND UPPER(TRIM(cFlag)) EQ "TRUE":u.
    END METHOD.

    METHOD PUBLIC STATIC VOID RequireWritesEnabled():
        IF NOT IsWritesEnabled() THEN
            UNDO, THROW NEW AppError(
                "Ontvangst, pick en artikelverzending zijn uitgeschakeld (ONTVANGST_PICK_WRITES_ENABLED is niet actief).":u, 403).
    END METHOD.

    METHOD PUBLIC STATIC JsonObject GetConfig():
        DEFINE VARIABLE oConfig AS JsonObject NO-UNDO.
        oConfig = NEW JsonObject().
        oConfig:Add("writesEnabled":u, IsWritesEnabled()).
        RETURN oConfig.
    END METHOD.

    METHOD PUBLIC STATIC DECIMAL NaarEuro(INPUT pdBedrag AS DECIMAL, INPUT pcMunt AS CHARACTER):
        DEFINE BUFFER bMunt FOR munt.
        FIND FIRST bMunt NO-LOCK WHERE bMunt.kode EQ pcMunt NO-ERROR.
        IF NOT AVAILABLE bMunt THEN RETURN pdBedrag.
        RETURN ROUND(pdBedrag * bMunt.koers, bMunt.afrond).
    END METHOD.

    METHOD PUBLIC STATIC VOID LogArtikel(
        BUFFER pbArtikel FOR artikel,
        INPUT pcDoc AS CHARACTER, INPUT piKlLev AS INTEGER, INPUT pcNaam AS CHARACTER,
        INPUT pcBeweging AS CHARACTER, INPUT pdAantal AS DECIMAL,
        INPUT pdPrijs AS DECIMAL, INPUT pcMunt AS CHARACTER, INPUT pdKoers AS DECIMAL,
        INPUT pcRef AS CHARACTER, INPUT pcOpm AS CHARACTER, INPUT pcId AS CHARACTER,
        INPUT pdStockCorrectie AS DECIMAL):
        LogArtikel(BUFFER pbArtikel, pcDoc, piKlLev, pcNaam, pcBeweging, pdAantal, pdPrijs,
            pcMunt, pdKoers, pcRef, pcOpm, pcId, pdStockCorrectie, pbArtikel.omschr-n).
    END METHOD.

    METHOD PUBLIC STATIC VOID LogArtikel(
        BUFFER pbArtikel FOR artikel,
        INPUT pcDoc AS CHARACTER, INPUT piKlLev AS INTEGER, INPUT pcNaam AS CHARACTER,
        INPUT pcBeweging AS CHARACTER, INPUT pdAantal AS DECIMAL,
        INPUT pdPrijs AS DECIMAL, INPUT pcMunt AS CHARACTER, INPUT pdKoers AS DECIMAL,
        INPUT pcRef AS CHARACTER, INPUT pcOpm AS CHARACTER, INPUT pcId AS CHARACTER,
        INPUT pdStockCorrectie AS DECIMAL, INPUT pcOmschrijving AS CHARACTER):
        DEFINE BUFFER bArtlog FOR artlog.
        DEFINE VARIABLE iLijnnr AS INTEGER NO-UNDO.

        FIND LAST bArtlog EXCLUSIVE-LOCK WHERE bArtlog.artnr EQ pbArtikel.artnr
            USE-INDEX artlog-x1 NO-WAIT NO-ERROR.
        IF LOCKED bArtlog THEN
            UNDO, THROW NEW AppError("Voorraadhistoriek is in gebruik. Probeer opnieuw.":u, 409).

        iLijnnr = (IF AVAILABLE bArtlog THEN bArtlog.lijnnr ELSE 0) + 1.
        CREATE bArtlog.
        ASSIGN
            bArtlog.artnr = pbArtikel.artnr
            bArtlog.lijnnr = iLijnnr
            bArtlog.datum = TODAY
            bArtlog.uur = STRING(TIME, "HH:MM:SS":u)
            bArtlog.omschr = pcOmschrijving
            bArtlog.docnr = pcDoc
            bArtlog.kllev = piKlLev
            bArtlog.naam = pcNaam
            bArtlog.beweging = pcBeweging
            bArtlog.aantal = pdAantal
            bArtlog.aprijs = pdPrijs
            bArtlog.munt = pcMunt
            bArtlog.koers = pdKoers
            bArtlog.ref-lev = pcRef
            bArtlog.opm = SUBSTRING(pcOpm, 1, 30)
            bArtlog.id = pcId
            bArtlog.stock = pbArtikel.aantal + pbArtikel.gereserveerd + pbArtikel.winkel
                + pbArtikel.x-aantal + pdStockCorrectie.
        RELEASE bArtlog.
    END METHOD.

END CLASS.
