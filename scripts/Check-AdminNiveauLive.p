USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.Object.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE oInventaris AS Object NO-UNDO.
DEFINE VARIABLE oPrijslijst AS Object NO-UNDO.
DEFINE VARIABLE oInventarisConfig AS JsonObject NO-UNDO.
DEFINE VARIABLE oPrijslijstConfig AS JsonObject NO-UNDO.
DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
DEFINE VARIABLE iAdmin AS INTEGER NO-UNDO.
DEFINE VARIABLE iUsers AS INTEGER NO-UNDO.
DEFINE VARIABLE lOldAdmin AS LOGICAL NO-UNDO.
DEFINE VARIABLE lHertellen AS LOGICAL NO-UNDO.
DEFINE VARIABLE lVerwerken AS LOGICAL NO-UNDO.
DEFINE VARIABLE lCorrigeren AS LOGICAL NO-UNDO.
DEFINE VARIABLE lCommit AS LOGICAL NO-UNDO.

IF NOT SESSION:BATCH-MODE OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew":u OR DBPARAM(1) EQ ?
    OR LOOKUP("-H lhdc01":u, DBPARAM(1)) EQ 0 OR LOOKUP("-S 4500":u, DBPARAM(1)) EQ 0 THEN
    RETURN ERROR "LunaNew TEST lhdc01:4500 is required.":u.

PROPATH = SESSION:PARAMETER + ",":u + PROPATH.
oInventaris = DYNAMIC-NEW "Luna.BusinessLogic.InventarisBE":u ().
oPrijslijst = DYNAMIC-NEW "Luna.BusinessLogic.LeveranciersprijslijstBE":u ().

PUT UNFORMATTED "kode,niveau,oldAdmin,newCanHertellen,newCanVerwerken,newCanCorrigeren,newCanCommit" SKIP.
FOR EACH gebruiker FIELDS (kode niveau passief) WHERE gebruiker.passief EQ FALSE NO-LOCK BY gebruiker.kode:
    ASSIGN
        iNiveau = gebruiker.niveau
        lOldAdmin = iNiveau NE ? AND iNiveau GE 9
        oInventarisConfig = CAST(DYNAMIC-INVOKE(oInventaris, "Config":u, iNiveau), JsonObject)
        oPrijslijstConfig = CAST(DYNAMIC-INVOKE(oPrijslijst, "Config":u, iNiveau), JsonObject)
        lHertellen = oInventarisConfig:GetLogical("canHertellen":u)
        lVerwerken = oInventarisConfig:GetLogical("canVerwerken":u)
        lCorrigeren = oInventarisConfig:GetLogical("canCorrigeren":u)
        lCommit = oPrijslijstConfig:GetLogical("canCommit":u)
        iUsers = iUsers + 1.
    EXPORT DELIMITER "," gebruiker.kode iNiveau lOldAdmin lHertellen lVerwerken lCorrigeren lCommit.

    IF lHertellen EQ ? OR lHertellen NE lVerwerken OR lHertellen NE lCorrigeren OR lHertellen NE lCommit THEN
        RETURN ERROR "Inventory and supplier price-list admin capabilities disagree.":u.
    IF lCommit NE (iNiveau EQ 1 OR iNiveau EQ 2) THEN
        RETURN ERROR "Unexpected V12 admin capability for a LunaNew TEST user.":u.
    IF lCommit THEN iAdmin = iAdmin + 1.
END.

IF iAdmin EQ 0 OR iAdmin EQ iUsers THEN
    RETURN ERROR "Expected both admins and non-admins among active LunaNew TEST users.":u.

MESSAGE SUBSTITUTE("ADMIN_NIVEAU_LIVE_PASS users=&1 admins=&2":u, iUsers, iAdmin).
