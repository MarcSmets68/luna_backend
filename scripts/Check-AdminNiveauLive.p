USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.Object.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE oInventaris AS Object NO-UNDO.
DEFINE VARIABLE oPrijslijst AS Object NO-UNDO.
DEFINE VARIABLE oInventarisConfig AS JsonObject NO-UNDO.
DEFINE VARIABLE oPrijslijstConfig AS JsonObject NO-UNDO.
DEFINE VARIABLE iNiveau AS INTEGER NO-UNDO.
DEFINE VARIABLE iActive AS INTEGER NO-UNDO.
DEFINE VARIABLE iActiveAdmins AS INTEGER NO-UNDO.
DEFINE VARIABLE iPassive AS INTEGER NO-UNDO.
DEFINE VARIABLE iPassiveAdmins AS INTEGER NO-UNDO.
DEFINE VARIABLE iPassiveRejected AS INTEGER NO-UNDO.
DEFINE VARIABLE iGroupCount AS INTEGER NO-UNDO.
DEFINE VARIABLE lOldAdmin AS LOGICAL NO-UNDO.
DEFINE VARIABLE lSessionAllowed AS LOGICAL NO-UNDO.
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

PUT UNFORMATTED "kode,niveau,passief,oldAdmin,sessionAllowed,canHertellen,canVerwerken,canCorrigeren,canCommit" SKIP.
FOR EACH gebruiker FIELDS (kode niveau passief) NO-LOCK BY gebruiker.kode:
    ASSIGN
        iNiveau = gebruiker.niveau
        lOldAdmin = iNiveau NE ? AND iNiveau GE 9
        lSessionAllowed = DYNAMIC-INVOKE("Luna.BusinessLogic.AuthBE":u, "CanValidateSessionForUser":u, gebruiker.passief)
        lHertellen = FALSE
        lVerwerken = FALSE
        lCorrigeren = FALSE
        lCommit = FALSE.

    IF lSessionAllowed THEN DO:
        ASSIGN
            oInventarisConfig = CAST(DYNAMIC-INVOKE(oInventaris, "Config":u, iNiveau), JsonObject)
            oPrijslijstConfig = CAST(DYNAMIC-INVOKE(oPrijslijst, "Config":u, iNiveau), JsonObject)
            lHertellen = oInventarisConfig:GetLogical("canHertellen":u)
            lVerwerken = oInventarisConfig:GetLogical("canVerwerken":u)
            lCorrigeren = oInventarisConfig:GetLogical("canCorrigeren":u)
            lCommit = oPrijslijstConfig:GetLogical("canCommit":u).
    END.
    EXPORT DELIMITER "," gebruiker.kode iNiveau gebruiker.passief lOldAdmin lSessionAllowed
        lHertellen lVerwerken lCorrigeren lCommit.

    IF lSessionAllowed EQ ? OR lSessionAllowed NE (gebruiker.passief NE TRUE) THEN
        RETURN ERROR "Unexpected session eligibility for a LunaNew TEST user.":u.
    IF lHertellen EQ ? OR lHertellen NE lVerwerken OR lHertellen NE lCorrigeren OR lHertellen NE lCommit THEN
        RETURN ERROR "Inventory and supplier price-list admin capabilities disagree.":u.
    IF lCommit NE (lSessionAllowed AND (iNiveau EQ 1 OR iNiveau EQ 2)) THEN
        RETURN ERROR "Unexpected V12 admin capability for a LunaNew TEST user.":u.
    IF gebruiker.passief EQ TRUE THEN DO:
        iPassive = iPassive + 1.
        IF NOT lSessionAllowed THEN iPassiveRejected = iPassiveRejected + 1.
        IF lCommit THEN iPassiveAdmins = iPassiveAdmins + 1.
    END.
    ELSE DO:
        iActive = iActive + 1.
        IF lCommit THEN iActiveAdmins = iActiveAdmins + 1.
    END.
END.

PUT UNFORMATTED "niveau,passief,count" SKIP.
FOR EACH gebruiker FIELDS (niveau passief) NO-LOCK BREAK BY gebruiker.niveau BY gebruiker.passief:
    IF FIRST-OF(gebruiker.passief) THEN iGroupCount = 0.
    iGroupCount = iGroupCount + 1.
    IF LAST-OF(gebruiker.passief) THEN
        EXPORT DELIMITER "," gebruiker.niveau gebruiker.passief iGroupCount.
END.

PUT UNFORMATTED SUBSTITUTE(
    "ADMIN_NIVEAU_LIVE_PASS active=&1 activeAdmins=&2 passive=&3 passiveRejected=&4 passiveAdmins=&5":u,
    iActive, iActiveAdmins, iPassive, iPassiveRejected, iPassiveAdmins) SKIP.
