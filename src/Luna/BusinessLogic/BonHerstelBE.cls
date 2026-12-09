/*------------------------------------------------------------------------
    File        : BonHerstelBE.cls
    Purpose     : Business Entity for the "bon_herstel" table -
                  herstelworkflow (repair workflow) 1-on-1 record per
                  bonnr, only for bon.type EQ "HERSTELLING". CRUD +
                  status transitions ONTVANGST -> DIAGNOSE ->
                  OND.BESTELD -> (auto) IN HERSTELLING -> HERSTELD.
    Field map (JSON key -> bon_herstel column), all 22 non-PK fields:
                  bonnr                -> bonnr    (PK, from path, immutable)
                  artnr                -> artnr
                  omschr               -> omschr
                  probleem             -> probleem
                  facnr                -> facnr
                  facDatum             -> fac-datum
                  ordnr                -> ordnr
                  levDatum             -> lev-dat
                  bestek               -> bestek
                  bestekKosten         -> bestek-kosten
                  stempel              -> stempel   (not writable via PUT - only via the transition endpoints)
                  herstelling          -> herstelling
                  datum                -> datum    (set by status changes)
                  refLev               -> ref-lev
                  rapnr                -> rapnr    (set by afkeur creation)
                  levnr                -> levnr
                  locatie              -> locatie
                  herstelDatum         -> herstel-datum
                  herstelLocatieDatum  -> herstel-locatie-datum
                  technieker           -> technieker
                  maxKosten            -> max-kosten
                  garantie             -> garantie
                  prior                -> prior
                  opmTechn             -> opm-techn
    Syntax      : Called from Luna.Web.BonHandler
                  (/web/bon/{bonnr}/herstel[/diagnose|/bestellen|/hersteld|/planning|/afkeur])
    Description : Owns all bon_herstel DB access. Every endpoint (except
                  where the check is about stempel itself) 409s if
                  bon.type NE "HERSTELLING". CheckAutoTransitionToInHerstelling
                  is PUBLIC so Luna.BusinessLogic.BonLijnReserveringBE can
                  call it within the same transaction as a reservation
                  change.
    Author(s)   : Devin
    Created     : 2026-09-15
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING Progress.Json.JsonError.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.HerstelBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.BonHerstelBE:

    DEFINE TEMP-TABLE ttBonHerstel NO-UNDO SERIALIZE-NAME "items":u
        FIELD bonnr               AS INTEGER   SERIALIZE-NAME "bonnr":u
        FIELD artnr                AS CHARACTER SERIALIZE-NAME "artnr":u
        FIELD omschr                AS CHARACTER SERIALIZE-NAME "omschr":u
        FIELD probleem              AS CHARACTER SERIALIZE-NAME "probleem":u
        FIELD facnr                 AS INTEGER   SERIALIZE-NAME "facnr":u
        FIELD facDatum              AS DATE      SERIALIZE-NAME "facDatum":u
        FIELD ordnr                 AS INTEGER   SERIALIZE-NAME "ordnr":u
        FIELD levDatum              AS DATE      SERIALIZE-NAME "levDatum":u
        FIELD bestek                AS LOGICAL   SERIALIZE-NAME "bestek":u
        FIELD bestekKosten          AS DECIMAL   SERIALIZE-NAME "bestekKosten":u
        FIELD stempel               AS CHARACTER SERIALIZE-NAME "stempel":u
        FIELD herstelling           AS CHARACTER SERIALIZE-NAME "herstelling":u
        FIELD datum                 AS DATE      SERIALIZE-NAME "datum":u
        FIELD refLev                AS CHARACTER SERIALIZE-NAME "refLev":u
        FIELD rapnr                 AS INTEGER   SERIALIZE-NAME "rapnr":u
        FIELD levnr                 AS INTEGER   SERIALIZE-NAME "levnr":u
        FIELD locatie                AS CHARACTER SERIALIZE-NAME "locatie":u
        FIELD herstelDatum           AS DATE      SERIALIZE-NAME "herstelDatum":u
        FIELD herstelLocatieDatum    AS DATE      SERIALIZE-NAME "herstelLocatieDatum":u
        FIELD technieker             AS CHARACTER SERIALIZE-NAME "technieker":u
        FIELD maxKosten              AS DECIMAL   SERIALIZE-NAME "maxKosten":u
        FIELD garantie               AS LOGICAL   SERIALIZE-NAME "garantie":u
        FIELD prior                  AS LOGICAL   SERIALIZE-NAME "prior":u
        FIELD opmTechn                AS CHARACTER SERIALIZE-NAME "opmTechn":u
        INDEX idx-bonnr IS PRIMARY bonnr.

    /*------------------------------------------------------------------------------
        Purpose: 404 if bon not found; 409 if bon.type NE "HERSTELLING".
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID EnsureBonIsHerstelling( INPUT piBonnr AS INTEGER ):

        FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bon THEN
            UNDO, THROW NEW Progress.Lang.AppError(SUBSTITUTE("Bon &1 not found":u, piBonnr), 404).

        IF bon.type NE "HERSTELLING":u THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Bon &1 has type '&2', bon_herstel is only available for type HERSTELLING":u,
                    piBonnr, bon.type), 409).

    END METHOD.

    METHOD PRIVATE VOID CopyToTt( BUFFER pbHerstel FOR bon_herstel, BUFFER pbTt FOR ttBonHerstel ):

        ASSIGN
            pbTt.bonnr               = pbHerstel.bonnr
            pbTt.artnr               = pbHerstel.artnr
            pbTt.omschr              = pbHerstel.omschr
            pbTt.probleem            = pbHerstel.probleem
            pbTt.facnr               = pbHerstel.facnr
            pbTt.facDatum            = pbHerstel.fac-datum
            pbTt.ordnr               = pbHerstel.ordnr
            pbTt.levDatum            = pbHerstel.lev-dat
            pbTt.bestek              = pbHerstel.bestek
            pbTt.bestekKosten        = pbHerstel.bestek-kosten
            pbTt.stempel             = pbHerstel.stempel
            pbTt.herstelling         = pbHerstel.herstelling
            pbTt.datum               = pbHerstel.datum
            pbTt.refLev              = pbHerstel.ref-lev
            pbTt.rapnr               = pbHerstel.rapnr
            pbTt.levnr               = pbHerstel.levnr
            pbTt.locatie             = pbHerstel.locatie
            pbTt.herstelDatum        = pbHerstel.herstel-datum
            pbTt.herstelLocatieDatum = pbHerstel.herstel-locatie-datum
            pbTt.technieker          = pbHerstel.technieker
            pbTt.maxKosten           = pbHerstel.max-kosten
            pbTt.garantie            = pbHerstel.garantie
            pbTt.prior               = pbHerstel.prior
            pbTt.opmTechn            = pbHerstel.opm-techn
            .

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Applies the editable dossier fields present in the body.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID ApplyFields( INPUT poBody AS JsonObject, BUFFER pbHerstel FOR bon_herstel ):

        IF poBody:Has("artnr":u)               THEN pbHerstel.artnr                   = poBody:GetCharacter("artnr":u).
        IF poBody:Has("omschr":u)              THEN pbHerstel.omschr                  = poBody:GetCharacter("omschr":u).
        IF poBody:Has("probleem":u)            THEN pbHerstel.probleem                = poBody:GetCharacter("probleem":u).
        IF poBody:Has("facnr":u)                THEN pbHerstel.facnr                   = poBody:GetInteger("facnr":u).
        IF poBody:Has("facDatum":u)             THEN pbHerstel.fac-datum               = poBody:GetDate("facDatum":u).
        IF poBody:Has("ordnr":u)                THEN pbHerstel.ordnr                   = poBody:GetInteger("ordnr":u).
        IF poBody:Has("levDatum":u)             THEN pbHerstel.lev-dat                 = poBody:GetDate("levDatum":u).
        IF poBody:Has("bestek":u)               THEN pbHerstel.bestek                  = poBody:GetLogical("bestek":u).
        IF poBody:Has("bestekKosten":u)         THEN pbHerstel.bestek-kosten           = poBody:GetDecimal("bestekKosten":u).
        IF poBody:Has("herstelling":u)          THEN pbHerstel.herstelling             = poBody:GetCharacter("herstelling":u).
        IF poBody:Has("refLev":u)               THEN pbHerstel.ref-lev                 = poBody:GetCharacter("refLev":u).
        IF poBody:Has("levnr":u)                THEN pbHerstel.levnr                   = poBody:GetInteger("levnr":u).
        IF poBody:Has("locatie":u)              THEN pbHerstel.locatie                 = poBody:GetCharacter("locatie":u).
        ApplyPlanning(poBody, BUFFER pbHerstel).
        IF poBody:Has("technieker":u)           THEN pbHerstel.technieker              = poBody:GetCharacter("technieker":u).
        IF poBody:Has("maxKosten":u)            THEN pbHerstel.max-kosten              = poBody:GetDecimal("maxKosten":u).
        IF poBody:Has("garantie":u)             THEN pbHerstel.garantie                = poBody:GetLogical("garantie":u).
        IF poBody:Has("prior":u)                THEN pbHerstel.prior                   = poBody:GetLogical("prior":u).
        IF poBody:Has("opmTechn":u)             THEN pbHerstel.opm-techn               = poBody:GetCharacter("opmTechn":u).

    END METHOD.

    METHOD PUBLIC HANDLE GetBonHerstel( INPUT piBonnr AS INTEGER ):

        EnsureBonIsHerstelling( piBonnr ).

        EMPTY TEMP-TABLE ttBonHerstel.

        FIND FIRST bon_herstel NO-LOCK WHERE bon_herstel.bonnr EQ piBonnr NO-ERROR.

        IF AVAILABLE bon_herstel THEN
        DO:
            CREATE ttBonHerstel.
            CopyToTt( BUFFER bon_herstel, BUFFER ttBonHerstel ).
        END.

        RETURN TEMP-TABLE ttBonHerstel:HANDLE.

    END METHOD.

    METHOD PUBLIC HANDLE CreateBonHerstel( INPUT piBonnr AS INTEGER, INPUT poBody AS JsonObject ):

        HerstelBE:RequireWrite().

        EMPTY TEMP-TABLE ttBonHerstel.

        DO TRANSACTION:
            LockBon(piBonnr, BUFFER bon).
            IF CAN-FIND(FIRST bon_herstel WHERE bon_herstel.bonnr EQ piBonnr) THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bon &1 already has a bon_herstel record":u, piBonnr), 409).

            CREATE bon_herstel.
            ASSIGN bon_herstel.bonnr = piBonnr.

            ApplyFields( INPUT poBody, BUFFER bon_herstel ).

            CREATE ttBonHerstel.
            CopyToTt( BUFFER bon_herstel, BUFFER ttBonHerstel ).
            RELEASE bon_herstel.
            RELEASE bon.
        END.

        RETURN TEMP-TABLE ttBonHerstel:HANDLE.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige waarden in het JSON-object.":u, 400).
        END CATCH.
        CATCH oSysError AS SysError:
            HerstelBE:TranslateDuplicate(oSysError).
        END CATCH.
    END METHOD.

    METHOD PUBLIC HANDLE UpdateBonHerstel( INPUT piBonnr AS INTEGER, INPUT poBody AS JsonObject ):
        RETURN SaveBonHerstel(piBonnr, poBody, FALSE).
    END METHOD.

    METHOD PUBLIC HANDLE UpdatePlanning(INPUT piBonnr AS INTEGER, INPUT poBody AS JsonObject):
        RETURN SaveBonHerstel(piBonnr, poBody, TRUE).
    END METHOD.

    METHOD PRIVATE HANDLE SaveBonHerstel(INPUT piBonnr AS INTEGER, INPUT poBody AS JsonObject, INPUT plPlanning AS LOGICAL):
        HerstelBE:RequireWrite().
        EMPTY TEMP-TABLE ttBonHerstel.

        DO TRANSACTION:
            LockBon(piBonnr, BUFFER bon).
            LockHerstel(piBonnr, BUFFER bon_herstel).
            IF plPlanning THEN ApplyPlanning(poBody, BUFFER bon_herstel).
            ELSE ApplyFields(poBody, BUFFER bon_herstel).

            CREATE ttBonHerstel.
            CopyToTt( BUFFER bon_herstel, BUFFER ttBonHerstel ).
            RELEASE bon_herstel.
            RELEASE bon.
        END.

        RETURN TEMP-TABLE ttBonHerstel:HANDLE.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige waarden in het JSON-object.":u, 400).
        END CATCH.
    END METHOD.

    METHOD PRIVATE VOID ApplyPlanning(INPUT poBody AS JsonObject, BUFFER bHerstel FOR bon_herstel):
        IF poBody:Has("herstelDatum":u) THEN bHerstel.herstel-datum = poBody:GetDate("herstelDatum":u).
        IF poBody:Has("herstelLocatieDatum":u) THEN bHerstel.herstel-locatie-datum = poBody:GetDate("herstelLocatieDatum":u).
    END METHOD.

    METHOD PRIVATE VOID LockBon(INPUT piBonnr AS INTEGER, BUFFER bBon FOR bon):
        FIND bBon WHERE bBon.bonnr EQ piBonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bBon THEN UNDO, THROW NEW AppError("Bon is in gebruik.":u, 409).
        IF NOT AVAILABLE bBon THEN UNDO, THROW NEW AppError("Bon niet gevonden.":u, 404).
        IF bBon.type NE "HERSTELLING":u THEN UNDO, THROW NEW AppError("Bon is geen herstellingsbon.":u, 409).
    END METHOD.

    METHOD PRIVATE VOID LockHerstel(INPUT piBonnr AS INTEGER, BUFFER bHerstel FOR bon_herstel):
        FIND bHerstel WHERE bHerstel.bonnr EQ piBonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bHerstel THEN UNDO, THROW NEW AppError("Bonherstel is in gebruik.":u, 409).
        IF NOT AVAILABLE bHerstel THEN UNDO, THROW NEW AppError("Bonherstel niet gevonden.":u, 404).
    END METHOD.

    METHOD PRIVATE JsonObject AfkeurJson(BUFFER bAfkeur FOR afkeur):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        oResult = NEW JsonObject().
        oResult:Add("rapnr":u, bAfkeur.rapnr).
        oResult:Add("bonnr":u, bAfkeur.bonnr).
        oResult:Add("datum":u, bAfkeur.datum).
        oResult:Add("stempel":u, bAfkeur.stempel).
        oResult:Add("levnr":u, bAfkeur.levnr).
        oResult:Add("naam":u, bAfkeur.naam).
        oResult:Add("netTel":u, bAfkeur.net-tel).
        oResult:Add("tel":u, bAfkeur.tel).
        oResult:Add("land":u, bAfkeur.land).
        oResult:Add("artnr":u, bAfkeur.artnr).
        oResult:Add("omschr":u, bAfkeur.omschr).
        oResult:Add("probleem":u, bAfkeur.probleem).
        oResult:Add("actieOpm":u, bAfkeur.actie-opm).
        oResult:Add("levDatum":u, bAfkeur.lev-datum).
        oResult:Add("verzendnota":u, bAfkeur.verzendnota).
        oResult:Add("klnr":u, bAfkeur.klnr).
        oResult:Add("opgesteld":u, bAfkeur.opgesteld).
        oResult:Add("aantal":u, bAfkeur.aantal).
        oResult:Add("ordnr":u, bAfkeur.ordnr).
        oResult:Add("lijnnr":u, bAfkeur.lijnnr).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject GetAfkeur(INPUT piBonnr AS INTEGER):
        EnsureBonIsHerstelling(piBonnr).
        FIND bon_herstel WHERE bon_herstel.bonnr EQ piBonnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bon_herstel OR bon_herstel.rapnr EQ 0 OR bon_herstel.rapnr EQ ? THEN
            UNDO, THROW NEW AppError("Geen gekoppeld afkeurrapport gevonden.":u, 404).
        FIND afkeur WHERE afkeur.rapnr EQ bon_herstel.rapnr AND afkeur.bonnr EQ piBonnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE afkeur THEN UNDO, THROW NEW AppError("Geen gekoppeld afkeurrapport gevonden.":u, 404).
        RETURN AfkeurJson(BUFFER afkeur).
    END METHOD.

    METHOD PUBLIC JsonObject CreateAfkeur(INPUT piBonnr AS INTEGER, INPUT poBody AS JsonObject, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bLast FOR afkeur.
        DEFINE BUFFER bLever FOR lever.
        DEFINE VARIABLE iNext AS INTEGER NO-UNDO.
        DEFINE VARIABLE dAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        HerstelBE:RequireWrite().
        dAantal = IF poBody:Has("aantal":u) THEN poBody:GetDecimal("aantal":u) ELSE 1.
        IF dAantal EQ ? OR dAantal LE 0 THEN UNDO, THROW NEW AppError("Een positief aantal is verplicht.":u, 400).
        DO TRANSACTION:
            LockBon(piBonnr, BUFFER bon).
            LockHerstel(piBonnr, BUFFER bon_herstel).
            IF bon_herstel.rapnr NE ? AND bon_herstel.rapnr NE 0 THEN
                UNDO, THROW NEW AppError("Er is al een afkeurrapport gekoppeld.":u, 409).
            IF bon_herstel.levnr EQ ? OR bon_herstel.levnr LE 0 THEN
                UNDO, THROW NEW AppError("Selecteer eerst een leverancier op het herstelbon.":u, 400).
            FIND bLever WHERE bLever.levnr EQ bon_herstel.levnr NO-LOCK NO-ERROR.
            IF NOT AVAILABLE bLever THEN
                UNDO, THROW NEW AppError("De gekozen leverancier bestaat niet.":u, 404).
            FIND LAST bLast NO-LOCK USE-INDEX afkeur-x1 NO-ERROR.
            iNext = IF AVAILABLE bLast THEN bLast.rapnr + 1 ELSE 1.
            CREATE afkeur.
            ASSIGN afkeur.rapnr = iNext afkeur.bonnr = piBonnr afkeur.datum = TODAY afkeur.stempel = "O":u
                   afkeur.levnr = bon_herstel.levnr afkeur.artnr = bon_herstel.artnr afkeur.omschr = bon_herstel.omschr
                   afkeur.probleem = bon_herstel.probleem afkeur.verzendnota = bon_herstel.ref-lev
                   afkeur.lev-datum = (IF bon_herstel.lev-dat EQ ? THEN "":u ELSE STRING(bon_herstel.lev-dat, "99/99/9999":u))
                   afkeur.klnr = bon.klnr afkeur.opgesteld = pcUser afkeur.aantal = dAantal
                   afkeur.ordnr = bon_herstel.ordnr.
            ASSIGN afkeur.naam = bLever.naam afkeur.net-tel = bLever.net-tel
                   afkeur.tel = bLever.tel afkeur.land = bLever.land.
            IF poBody:Has("probleem":u) THEN afkeur.probleem = poBody:GetCharacter("probleem":u).
            IF poBody:Has("actieOpm":u) THEN afkeur.actie-opm = poBody:GetCharacter("actieOpm":u).
            IF poBody:Has("lijnnr":u) THEN afkeur.lijnnr = poBody:GetInteger("lijnnr":u).
            bon_herstel.rapnr = iNext.
            oResult = AfkeurJson(BUFFER afkeur).
            RELEASE afkeur.
            RELEASE bon_herstel.
            RELEASE bon.
        END.
        RETURN oResult.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige waarden in het JSON-object.":u, 400).
        END CATCH.
        CATCH oSysError AS SysError:
            HerstelBE:TranslateDuplicate(oSysError).
        END CATCH.
    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Generic status transition helper - 404 if no
                 bon_herstel record, 409 if the current stempel isn't
                 pcFromStempel.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE HANDLE Transition(
        INPUT piBonnr       AS INTEGER,
        INPUT pcFromStempel AS CHARACTER,
        INPUT pcToStempel   AS CHARACTER ):

        HerstelBE:RequireWrite().

        EMPTY TEMP-TABLE ttBonHerstel.

        DO TRANSACTION:
            LockBon(piBonnr, BUFFER bon).
            LockHerstel(piBonnr, BUFFER bon_herstel).

            IF bon_herstel.stempel NE pcFromStempel THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bon &1 bon_herstel has stempel '&2' and cannot transition to '&3' (must be '&4')":u,
                        piBonnr, bon_herstel.stempel, pcToStempel, pcFromStempel), 409).

            ASSIGN bon_herstel.stempel = pcToStempel bon_herstel.datum = TODAY.

            CREATE ttBonHerstel.
            CopyToTt( BUFFER bon_herstel, BUFFER ttBonHerstel ).
            RELEASE bon_herstel.
            RELEASE bon.
        END.

        RETURN TEMP-TABLE ttBonHerstel:HANDLE.

    END METHOD.

    METHOD PUBLIC HANDLE TransitionToDiagnose( INPUT piBonnr AS INTEGER ):
        RETURN Transition( piBonnr, "ONTVANGST":u, "DIAGNOSE":u ).
    END METHOD.

    METHOD PUBLIC HANDLE TransitionToBesteld( INPUT piBonnr AS INTEGER ):
        RETURN Transition( piBonnr, "DIAGNOSE":u, "OND.BESTELD":u ).
    END METHOD.

    METHOD PUBLIC HANDLE TransitionToHersteld( INPUT piBonnr AS INTEGER ):
        RETURN Transition( piBonnr, "IN HERSTELLING":u, "HERSTELD":u ).
    END METHOD.

    METHOD PUBLIC VOID CheckAutoTransitionToInHerstelling( INPUT piBonnr AS INTEGER ):

        DEFINE BUFFER bfBon      FOR bon.
        DEFINE BUFFER bHerstel   FOR bon_herstel.

        IF NOT HerstelBE:IsWritesEnabled() THEN RETURN.
        FIND FIRST bfBon NO-LOCK WHERE bfBon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bfBon OR bfBon.type NE "HERSTELLING":u THEN RETURN.

        DO TRANSACTION:
            FIND bHerstel WHERE bHerstel.bonnr EQ piBonnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bHerstel THEN UNDO, THROW NEW AppError("Bonherstel is in gebruik. Probeer opnieuw.":u, 409).
            IF AVAILABLE bHerstel AND bHerstel.stempel EQ "OND.BESTELD":u AND FullyReserved(piBonnr) THEN
                ASSIGN bHerstel.stempel = "IN HERSTELLING":u bHerstel.datum = TODAY.
            RELEASE bHerstel.
        END.
    END METHOD.

    METHOD PUBLIC STATIC LOGICAL FullyReserved(INPUT piBonnr AS INTEGER):
        DEFINE BUFFER bLijn FOR bonlijn.
        DEFINE VARIABLE lMaterial AS LOGICAL NO-UNDO.
        FOR EACH bLijn NO-LOCK WHERE bLijn.bonnr EQ piBonnr
            AND NOT bLijn.kolomtitel AND NOT bLijn.infolijn AND NOT bLijn.subtotaal
            AND bLijn.artnr NE ? AND TRIM(bLijn.artnr) NE "":u
            AND bLijn.te-leveren NE ? AND bLijn.te-leveren GT 0:
            IF bLijn.gereserv EQ ? OR bLijn.gereserv LT bLijn.te-leveren THEN RETURN FALSE.
            lMaterial = TRUE.
        END.
        RETURN lMaterial.
    END METHOD.

END CLASS.
