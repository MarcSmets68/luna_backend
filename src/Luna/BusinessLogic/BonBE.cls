/*------------------------------------------------------------------------ 
    File        : BonBE.cls 
    Purpose     : Business Entity for the "bon" (customer order) table - 
                  full CRUD access for a curated core subset of fields 
                  (identification, customer, amounts, status). The bon 
                  table has ~70 fields in total; only the subset below is 
                  exposed via the API for now. 
    Field map (JSON key -> bon column): 
                  bonnr        -> bonnr        (PK, server-generated, not writable via API) 
                  type         -> type 
                  stempel      -> stempel      (raw code, no label mapping) 
                  datum        -> datum 
                  klnr         -> klnr 
                  naam         -> naam 
                  adres        -> adres 
                  postnr       -> postnr 
                  stad         -> stad 
                  munt         -> munt 
                  bedrag       -> b-bedrag     (bruto/gross total, not writable via API) 
                  btw          -> tot-btw      (not writable via API) 
                  uRef         -> u-ref 
                  besteldatum  -> bestel-datum 
                  levDatum     -> lev-dat 
                  geparkeerd   -> geparkeerd 
                  verzonden    -> verzonden 
                  opm          -> opm 
                  recupelBedrag -> recupel-bedrag (regular read/write field, like uRef/opm -
                                 not a computed total; distinct from bedrag/btw which stay
                                 read-only)
                  aBedrag      -> a-bedrag     (regular read/write field, same rationale)
                  klnr2        -> klnr2        (multi-klant, no validation against klant table)
                  klnr3        -> klnr3        (multi-klant, no validation against klant table)
                  lnaam        -> lnaam        (afleveradres)
                  lnaam1       -> lnaam1       (afleveradres)
                  ladres       -> ladres       (afleveradres)
                  lpostnr      -> lpostnr      (afleveradres)
                  lstad        -> lstad        (afleveradres)
    Notes       : Same pagination approach as Luna.BusinessLogic.OfferteBE: 
                  GetOffertes() / Luna.BusinessLogic.KlantBE:GetKlanten() - 
                  this deliberately does NOT compute an exact total count, 
                  instead it stops scanning as soon as it has one extra row 
                  beyond the requested page and reports that via 
                  plHasMore. klnr uses the existing bon-x3 index; a 
                  type-only filter (without klnr) scans every row in the 
                  table and should be combined with klnr where possible. 
                  `bonnr` is assigned server-side (last bonnr + 1, via the
                  bon-x1 index) inside the same transaction as the CREATE
                  to avoid a race between the FIND LAST and the CREATE.
                  `bonnr`, `bedrag` (b-bedrag) and `btw` (tot-btw) are never
                  read from the request body on create/update - bedrag/btw
                  are computed totals owned by the order-lines feature, not
                  settable directly via this API.
    Syntax      : Called from Luna.Web.BonHandler (GET/POST/PUT/DELETE
                  /web/bon and /web/bon/{bonnr}) 
    Description : Owns all DB access for this feature - no direct DB access 
                  is allowed from the WebHandler layer. NO-LOCK for reads,
                  EXCLUSIVE-LOCK within a transaction for writes. 
    Author(s)   : Devin 
    Created     : 2026-08-11 
  ----------------------------------------------------------------------*/ 
 
USING Luna.BusinessLogic.OrderbevestigingPrintTotals.
USING Progress.Lang.*.
USING Progress.Json.ObjectModel.JsonObject. 
 
BLOCK-LEVEL ON ERROR UNDO, THROW. 
 
CLASS Luna.BusinessLogic.BonBE: 
 
    /* Result shape returned to the WebHandler. SERIALIZE-NAME controls the 
       JSON array key so list responses read as {"items": [...]}. */ 
    DEFINE TEMP-TABLE ttBon NO-UNDO SERIALIZE-NAME "items":u 
        FIELD bonnr       AS INTEGER   SERIALIZE-NAME "bonnr":u 
        FIELD type        AS CHARACTER SERIALIZE-NAME "type":u 
        FIELD stempel     AS CHARACTER SERIALIZE-NAME "stempel":u 
        FIELD datum       AS DATE      SERIALIZE-NAME "datum":u 
        FIELD klnr        AS INTEGER   SERIALIZE-NAME "klnr":u 
        FIELD naam        AS CHARACTER SERIALIZE-NAME "naam":u 
        FIELD adres       AS CHARACTER SERIALIZE-NAME "adres":u 
        FIELD postnr      AS CHARACTER SERIALIZE-NAME "postnr":u 
        FIELD stad        AS CHARACTER SERIALIZE-NAME "stad":u 
        FIELD munt        AS CHARACTER SERIALIZE-NAME "munt":u 
        FIELD bedrag      AS DECIMAL   SERIALIZE-NAME "bedrag":u 
        FIELD btw         AS DECIMAL   SERIALIZE-NAME "btw":u 
        FIELD uRef        AS CHARACTER SERIALIZE-NAME "uRef":u 
        FIELD besteldatum AS DATE      SERIALIZE-NAME "besteldatum":u 
        FIELD levDatum    AS DATE      SERIALIZE-NAME "levDatum":u 
        FIELD geparkeerd  AS LOGICAL   SERIALIZE-NAME "geparkeerd":u 
        FIELD verzonden   AS LOGICAL   SERIALIZE-NAME "verzonden":u 
        FIELD opm         AS CHARACTER SERIALIZE-NAME "opm":u 
        FIELD recupelBedrag AS DECIMAL   SERIALIZE-NAME "recupelBedrag":u
        FIELD korting       AS DECIMAL   SERIALIZE-NAME "korting":u
        FIELD kortKont      AS DECIMAL   SERIALIZE-NAME "kortKont":u
        FIELD btwReg        AS INTEGER   SERIALIZE-NAME "btwReg":u
        FIELD aBedrag       AS DECIMAL   SERIALIZE-NAME "aBedrag":u
        FIELD klnr2         AS INTEGER   SERIALIZE-NAME "klnr2":u
        FIELD klnr3         AS INTEGER   SERIALIZE-NAME "klnr3":u
        FIELD lnaam         AS CHARACTER SERIALIZE-NAME "lnaam":u
        FIELD lnaam1        AS CHARACTER SERIALIZE-NAME "lnaam1":u
        FIELD ladres        AS CHARACTER SERIALIZE-NAME "ladres":u
        FIELD lpostnr       AS CHARACTER SERIALIZE-NAME "lpostnr":u
        FIELD lstad         AS CHARACTER SERIALIZE-NAME "lstad":u
        FIELD vrtgw         AS CHARACTER SERIALIZE-NAME "vrtgw":u
        FIELD project       AS CHARACTER SERIALIZE-NAME "project":u
        INDEX idx-bonnr IS PRIMARY bonnr DESCENDING. 
 
    /*------------------------------------------------------------------------------ 
        Purpose: Copies the core subset of fields from a bon buffer into a 
                 ttBon row, for use by every read method below. 
    ------------------------------------------------------------------------------*/ 
    METHOD PRIVATE VOID CopyToTt( BUFFER pbBon FOR bon, BUFFER pbTt FOR ttBon ): 
 
        ASSIGN 
            pbTt.bonnr       = pbBon.bonnr 
            pbTt.type        = pbBon.type 
            pbTt.stempel     = pbBon.stempel 
            pbTt.datum       = pbBon.datum 
            pbTt.klnr        = pbBon.klnr 
            pbTt.naam        = pbBon.naam 
            pbTt.adres       = pbBon.adres 
            pbTt.postnr      = pbBon.postnr 
            pbTt.stad        = pbBon.stad 
            pbTt.munt        = pbBon.munt 
            pbTt.bedrag      = pbBon.b-bedrag 
            pbTt.btw         = pbBon.tot-btw 
            pbTt.uRef        = pbBon.u-ref 
            pbTt.besteldatum = pbBon.bestel-datum 
            pbTt.levDatum    = pbBon.lev-dat 
            pbTt.geparkeerd  = pbBon.geparkeerd 
            pbTt.verzonden   = pbBon.verzonden 
            pbTt.opm         = pbBon.opm 
            pbTt.recupelBedrag = pbBon.recupel-bedrag
            pbTt.korting       = pbBon.korting
            pbTt.kortKont      = pbBon.kort-kont
            pbTt.btwReg        = pbBon.btw-reg
            pbTt.aBedrag       = pbBon.a-bedrag
            pbTt.klnr2         = pbBon.klnr2
            pbTt.klnr3         = pbBon.klnr3
            pbTt.lnaam         = pbBon.lnaam
            pbTt.lnaam1        = pbBon.lnaam1
            pbTt.ladres        = pbBon.ladres
            pbTt.lpostnr       = pbBon.lpostnr
            pbTt.lstad         = pbBon.lstad
            pbTt.vrtgw         = pbBon.vrtgw
            pbTt.project       = pbBon.project
            . 
 
    END METHOD. 
 
    /*------------------------------------------------------------------------------ 
        Purpose: Returns a page of bon rows (newest bonnr first), optionally 
                 filtered by klnr (exact), type (exact), bonnr (prefix match) 
                 and naam (substring match, case-insensitive). 
        Notes  : NO-LOCK read-only. piPage/piPageSize are expected to already be 
                 validated/clamped by the caller (page >= 1, 1 <= pageSize <= 200). 
                 Same approach as Luna.BusinessLogic.OfferteBE:GetOffertes() - 
                 this deliberately does NOT compute an exact total count, 
                 instead it stops scanning as soon as it has one extra row 
                 beyond the requested page and reports that via plHasMore. 
                 klnr uses the existing bon-x3 index; a type/bonnr/naam-only 
                 filter scans every candidate row and should be combined with 
                 klnr where possible. 
                 pcVerzonden (added 2026-09-01 for Luna.BusinessLogic.AiSearchBE -
                 the "orders in productie" AI-search example needs geparkeerd
                 EQ false AND verzonden EQ false, mirroring the existing
                 pcGeparkeerd tri-state filter): "":u/"true":u/"false":u, same
                 convention as pcGeparkeerd. Luna.Web.BonHandler passes "":u
                 (no ?verzonden= query param wired yet - AiSearchBE is the
                 only caller today).
    ------------------------------------------------------------------------------*/ 
    METHOD PUBLIC HANDLE GetBonnen( 
        INPUT  piKlnr       AS INTEGER, 
        INPUT  pcType       AS CHARACTER, 
        INPUT  pcBonnr      AS CHARACTER, 
        INPUT  pcNaam       AS CHARACTER, 
        INPUT  piPage       AS INTEGER, 
        INPUT  piPageSize   AS INTEGER, 
        INPUT  pcGeparkeerd AS CHARACTER, 
        INPUT  pcVerzonden  AS CHARACTER, 
        OUTPUT plHasMore    AS LOGICAL ): 
 
        DEFINE VARIABLE iSkip  AS INTEGER NO-UNDO. 
        DEFINE VARIABLE iSeen  AS INTEGER NO-UNDO. 
        DEFINE VARIABLE iTaken AS INTEGER NO-UNDO. 
 
        EMPTY TEMP-TABLE ttBon. 
 
        ASSIGN 
            pcType       = TRIM(pcType) 
            pcBonnr      = TRIM(pcBonnr) 
            pcNaam       = UPPER(TRIM(pcNaam)) 
            pcGeparkeerd = TRIM(pcGeparkeerd) 
            pcVerzonden  = TRIM(pcVerzonden) 
            iSkip        = (piPage - 1) * piPageSize 
            iSeen        = 0 
            iTaken       = 0 
            plHasMore    = FALSE 
            . 
 
        FOR EACH bon NO-LOCK 
            WHERE (piKlnr LE 0 OR bon.klnr EQ piKlnr) 
              AND (pcType  EQ "":u OR bon.type EQ pcType) 
              AND (pcBonnr EQ "":u OR STRING(bon.bonnr) BEGINS pcBonnr) 
              AND (pcNaam  EQ "":u OR INDEX(UPPER(bon.naam), pcNaam) GT 0) 
              AND (pcGeparkeerd EQ "":u
                   OR (pcGeparkeerd EQ "true":u AND bon.geparkeerd)
                   OR (pcGeparkeerd EQ "false":u AND NOT bon.geparkeerd)) 
              AND (pcVerzonden EQ "":u
                   OR (pcVerzonden EQ "true":u AND bon.verzonden)
                   OR (pcVerzonden EQ "false":u AND NOT bon.verzonden))
            BY bon.bonnr DESCENDING: 
 
            iSeen = iSeen + 1. 
 
            IF iSeen LE iSkip THEN NEXT. 
 
            IF iTaken GE piPageSize THEN 
            DO: 
                plHasMore = TRUE. 
                LEAVE. 
            END. 
 
            CREATE ttBon. 
            CopyToTt( BUFFER bon, BUFFER ttBon ). 
            iTaken = iTaken + 1. 
        END. 
 
        RETURN TEMP-TABLE ttBon:HANDLE. 
 
    END METHOD. 
 
    /*------------------------------------------------------------------------------
        Purpose: Applies every field present in the JSON request body onto the
                 given `bon` buffer. Fields absent from the body are left
                 untouched, so this also works for partial updates. `bonnr`,
                 `bedrag` (b-bedrag) and `btw` (tot-btw) are never touched here -
                 bonnr is set once on create by CreateBon and is immutable,
                 bedrag/btw are computed totals owned by the order-lines
                 feature and are not settable via this API.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID ApplyFields( INPUT poBody AS JsonObject, BUFFER pbBon FOR bon ):

        IF poBody:Has("type":u)        THEN pbBon.type         = poBody:GetCharacter("type":u).
        IF poBody:Has("stempel":u)     THEN pbBon.stempel      = poBody:GetCharacter("stempel":u).
        IF poBody:Has("datum":u)       THEN pbBon.datum        = poBody:GetDate("datum":u).
        IF poBody:Has("klnr":u)        THEN pbBon.klnr         = poBody:GetInteger("klnr":u).
        IF poBody:Has("naam":u)        THEN pbBon.naam         = poBody:GetCharacter("naam":u).
        IF poBody:Has("adres":u)       THEN pbBon.adres        = poBody:GetCharacter("adres":u).
        IF poBody:Has("postnr":u)      THEN pbBon.postnr       = poBody:GetCharacter("postnr":u).
        IF poBody:Has("stad":u)        THEN pbBon.stad         = poBody:GetCharacter("stad":u).
        IF poBody:Has("munt":u)        THEN pbBon.munt         = poBody:GetCharacter("munt":u).
        IF poBody:Has("uRef":u)        THEN pbBon.u-ref        = poBody:GetCharacter("uRef":u).
        IF poBody:Has("besteldatum":u) THEN pbBon.bestel-datum = poBody:GetDate("besteldatum":u).
        IF poBody:Has("levDatum":u)    THEN pbBon.lev-dat      = poBody:GetDate("levDatum":u).
        IF poBody:Has("geparkeerd":u)  THEN pbBon.geparkeerd   = poBody:GetLogical("geparkeerd":u).
        IF poBody:Has("verzonden":u)   THEN pbBon.verzonden    = poBody:GetLogical("verzonden":u).
        IF poBody:Has("opm":u)         THEN pbBon.opm          = poBody:GetCharacter("opm":u).
        IF poBody:Has("recupelBedrag":u) THEN pbBon.recupel-bedrag = poBody:GetDecimal("recupelBedrag":u).
        IF poBody:Has("korting":u) THEN pbBon.korting = poBody:GetDecimal("korting":u).
        IF poBody:Has("aBedrag":u)       THEN pbBon.a-bedrag       = poBody:GetDecimal("aBedrag":u).
        IF poBody:Has("klnr2":u)         THEN pbBon.klnr2          = poBody:GetInteger("klnr2":u).
        IF poBody:Has("klnr3":u)         THEN pbBon.klnr3          = poBody:GetInteger("klnr3":u).
        IF poBody:Has("lnaam":u)         THEN pbBon.lnaam          = poBody:GetCharacter("lnaam":u).
        IF poBody:Has("lnaam1":u)        THEN pbBon.lnaam1         = poBody:GetCharacter("lnaam1":u).
        IF poBody:Has("ladres":u)        THEN pbBon.ladres         = poBody:GetCharacter("ladres":u).
        IF poBody:Has("lpostnr":u)       THEN pbBon.lpostnr        = poBody:GetCharacter("lpostnr":u).
        IF poBody:Has("lstad":u)         THEN pbBon.lstad          = poBody:GetCharacter("lstad":u).
        IF poBody:Has("vrtgw":u)         THEN pbBon.vrtgw          = poBody:GetCharacter("vrtgw":u).
        IF poBody:Has("project":u)       THEN pbBon.project        = poBody:GetCharacter("project":u).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Returns a single bon by bonnr, or an empty ttBon if it doesn't
                 exist (the WebHandler turns that into a 404).
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE GetBon( INPUT piBonnr AS INTEGER ):

        EMPTY TEMP-TABLE ttBon.

        FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ piBonnr NO-ERROR.

        IF AVAILABLE bon THEN
        DO:
            CREATE ttBon.
            CopyToTt( BUFFER bon, BUFFER ttBon ).
        END.

        RETURN TEMP-TABLE ttBon:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Allocates the next bonnr as (last bonnr, via the bon-x1
                 index) + 1. Extracted from CreateBon (Iteratie D -
                 Offerte->Order conversie) so OfferteConversieBE can obtain a
                 new bonnr through the same allocation logic instead of
                 duplicating it. MUST be called from within a transaction
                 that holds the resulting CREATE bon under the same
                 EXCLUSIVE-LOCK scope, so there is no race between the FIND
                 LAST and the CREATE - same contract as before extraction.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC INTEGER AllocateBonnr():

        FIND LAST bon USE-INDEX bon-x1 EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bon THEN
            UNDO, THROW NEW Progress.Lang.AppError("bon is in gebruik. Probeer opnieuw.":u, 409).

        RETURN (IF AVAILABLE bon THEN bon.bonnr ELSE 0) + 1.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Creates a new bon. `bonnr` is computed server-side via
                 AllocateBonnr() (last bonnr, via the bon-x1 index, + 1),
                 held under the same EXCLUSIVE-LOCK/transaction as the
                 CREATE so there is no race between the FIND LAST and the
                 CREATE. `bonnr`, `bedrag` and `btw` in the request body (if
                 any) are ignored - see ApplyFields.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE CreateBon( INPUT poBody AS JsonObject ):

        DEFINE VARIABLE iNewBonnr AS INTEGER NO-UNDO.

        EMPTY TEMP-TABLE ttBon.

        DO TRANSACTION:
            iNewBonnr = AllocateBonnr().

            CREATE bon.
            ASSIGN bon.bonnr = iNewBonnr.

            ApplyFields( INPUT poBody, BUFFER bon ).

            IF bon.type EQ "ORDERBEVESTIGING":u THEN CopyCustomerVatRegime(BUFFER bon).

            CREATE ttBon.
            CopyToTt( BUFFER bon, BUFFER ttBon ).
        END.

        RETURN TEMP-TABLE ttBon:HANDLE.

    END METHOD.

    METHOD PRIVATE VOID CopyCustomerVatRegime(BUFFER pbBon FOR bon):
        DEFINE BUFFER bCustomer FOR klant.

        FIND FIRST bCustomer NO-LOCK WHERE bCustomer.klnr EQ pbBon.klnr NO-ERROR.
        pbBon.btw-reg = IF AVAILABLE bCustomer THEN bCustomer.btw-reg ELSE 0.
    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Updates an existing bon. Only fields present in the JSON body
                 are changed (partial update); `bonnr`/`bedrag`/`btw` are never
                 written here - see ApplyFields.
        Errors : AppError code 404 - bonnr not found.
                 AppError code 409 - customer changed on a non-open bon,
                 or an open bon is being moved to V, B or D.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE UpdateBon( INPUT piBonnr AS INTEGER, INPUT poBody AS JsonObject ):
        RETURN UpdateBon(piBonnr, poBody, TRUE, FALSE).
    END METHOD.

    METHOD PUBLIC HANDLE UpdateBon( INPUT piBonnr AS INTEGER, INPUT poBody AS JsonObject,
        INPUT plAdmin AS LOGICAL, INPUT plEnforceRights AS LOGICAL ):

        DEFINE VARIABLE cOldStempel AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iOldKlnr    AS INTEGER   NO-UNDO.
        DEFINE BUFFER bUnchangedLine FOR bonlijn.

        EMPTY TEMP-TABLE ttBon.

        DO TRANSACTION:
            FIND FIRST bon EXCLUSIVE-LOCK WHERE bon.bonnr EQ piBonnr NO-WAIT NO-ERROR.
            IF LOCKED bon THEN
                UNDO, THROW NEW Progress.Lang.AppError("bon is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bon THEN
                UNDO, THROW NEW Progress.Lang.AppError(SUBSTITUTE("Bon &1 not found":u, piBonnr), 404).

            IF plEnforceRights AND NOT Luna.BusinessLogic.AuthBE:CanEditAdminHeaderFields(plAdmin) THEN
            DO:
                IF (poBody:Has("vrtgw":u) AND TRIM(poBody:GetCharacter("vrtgw":u)) NE TRIM(IF bon.vrtgw EQ ? THEN "":u ELSE bon.vrtgw))
                    OR (poBody:Has("project":u) AND TRIM(poBody:GetCharacter("project":u)) NE TRIM(IF bon.project EQ ? THEN "":u ELSE bon.project)) THEN
                    UNDO, THROW NEW Progress.Lang.AppError("Alleen beheerders mogen vrtgw of project op een bon wijzigen.":u, 403).
            END.

            ASSIGN
                cOldStempel = bon.stempel
                iOldKlnr    = bon.klnr.
            ApplyFields( INPUT poBody, BUFFER bon ).

            IF cOldStempel NE "O":u AND bon.klnr NE iOldKlnr THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Customer cannot be changed on bon &1 unless its status is 'O'":u, piBonnr), 409).

            IF cOldStempel EQ "O":u AND LOOKUP(bon.stempel, "V,B,D":u) GT 0 THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Maak de orderbevestiging definitief via POST /web/documenten/orderbevestiging/&1/definitief.":u,
                        piBonnr), 409).

            IF cOldStempel EQ "O":u AND bon.type EQ "ORDERBEVESTIGING":u
                AND (bon.klnr NE iOldKlnr OR poBody:Has("korting":u)) THEN DO:
                IF bon.klnr NE iOldKlnr THEN CopyCustomerVatRegime(BUFFER bon).
                OrderbevestigingPrintTotals:RefreshStoredOpenBon(BUFFER bon, BUFFER bUnchangedLine, FALSE).
            END.

            CREATE ttBon.
            CopyToTt( BUFFER bon, BUFFER ttBon ).
        END.

        RETURN TEMP-TABLE ttBon:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Checks whether any child rows exist for the given bonnr across
                 all order-line/related tables, short-circuiting on the first
                 hit. Used by DeleteBon to block deletion of orders that still
                 have related records.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE LOGICAL HasChildRows( INPUT piBonnr AS INTEGER ):

        IF CAN-FIND(FIRST bonlijn           NO-LOCK WHERE bonlijn.bonnr           EQ piBonnr) THEN RETURN TRUE.
        IF CAN-FIND(FIRST bonlijn_productie NO-LOCK WHERE bonlijn_productie.bonnr EQ piBonnr) THEN RETURN TRUE.
        IF CAN-FIND(FIRST bonlijn_variabel  NO-LOCK WHERE bonlijn_variabel.bonnr  EQ piBonnr) THEN RETURN TRUE.
        IF CAN-FIND(FIRST bon_herstel       NO-LOCK WHERE bon_herstel.bonnr       EQ piBonnr) THEN RETURN TRUE.
        IF CAN-FIND(FIRST bon_led           NO-LOCK WHERE bon_led.bonnr           EQ piBonnr) THEN RETURN TRUE.
        IF CAN-FIND(FIRST bon_led_qc        NO-LOCK WHERE bon_led_qc.bonnr        EQ piBonnr) THEN RETURN TRUE.

        RETURN FALSE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Checks whether any bonlijn row for this bonnr still has an
                 outstanding order-with-supplier quantity (besteld <> 0).
                 Used by DeleteBon to block deletion in that case.
        Notes  : NOTE - in this iteration, HasChildRows() already blocks any
                 delete as long as bonlijn rows exist for this bonnr, so this
                 particular guard is currently unreachable in practice (a bon
                 with bonlijn.besteld <> 0 by definition has bonlijn rows).
                 It's added now per the approved design anyway, since
                 HasChildRows' bonlijn check could change independently in a
                 future iteration. Deliberately NOT calling
                 ReleaseReservationsForBon from DeleteBon in this iteration -
                 see AnnuleerBon for that logic; wiring it into delete is out
                 of scope for now.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE LOGICAL HasOutstandingBestelling( INPUT piBonnr AS INTEGER ):

        RETURN CAN-FIND(FIRST bonlijn NO-LOCK WHERE bonlijn.bonnr EQ piBonnr AND bonlijn.besteld NE 0).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Deletes a bon by bonnr.
        Errors : AppError code 404 - bonnr not found.
                 AppError code 409 - related order lines/records exist, or
                 order lines with an outstanding besteld quantity exist.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC VOID DeleteBon( INPUT piBonnr AS INTEGER ):

        FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bon THEN
            UNDO, THROW NEW Progress.Lang.AppError(SUBSTITUTE("Bon &1 not found":u, piBonnr), 404).

        IF HasChildRows(piBonnr) THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Bon &1 has related order lines/records and cannot be deleted":u, piBonnr), 409).

        IF HasOutstandingBestelling(piBonnr) THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Bon &1 has order lines with besteld <> 0 and cannot be deleted":u, piBonnr), 409).

        DO TRANSACTION:
            FIND FIRST bon EXCLUSIVE-LOCK WHERE bon.bonnr EQ piBonnr NO-WAIT NO-ERROR.
            IF LOCKED bon THEN
                UNDO, THROW NEW Progress.Lang.AppError("bon is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bon THEN
                UNDO, THROW NEW Progress.Lang.AppError(SUBSTITUTE("Bon &1 not found":u, piBonnr), 404).

            /* Symmetry addition (design doc §6) - releases any reservation
               still held by this bon's bonlijn rows before the delete.
               Provably unreachable today: HasChildRows() above already
               409s whenever any bonlijn row exists for this bonnr, so a
               bon can never reach this point WITH bonlijn rows attached.
               Added anyway, same convention as HasOutstandingBestelling
               above - future-proofing against that guard changing (e.g.
               if a cascading bon-delete is ever approved), not a
               currently-reachable code path. */
            FOR EACH bonlijn OF bon NO-LOCK:
                FIND CURRENT bonlijn EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bonlijn THEN
                    UNDO, THROW NEW Progress.Lang.AppError("bonlijn is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bonlijn THEN NEXT.
                ReleaseReservationForLijn( BUFFER bonlijn, BUFFER bon ).
            END.

            DELETE bon.
        END.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Converts an amount expressed in the order's own currency
                 (pcMunt) using the `munt` table's koers/afrond, mirroring
                 the legacy Bprijs.p routine. Returns 0 if the currency code
                 isn't found in `munt`.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC STATIC DECIMAL ConvertToOrderCurrency( INPUT pdBedrag AS DECIMAL, INPUT pcMunt AS CHARACTER ):

        RETURN Luna.BusinessLogic.FormPricingBE:ToBaseCurrency(pdBedrag, pcMunt).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Releases BOM (artlijn) sub-component reservations for a
                 single cancelled/deleted bonlijn, 1-on-1 port of the
                 legacy annul-bon BOM walk (Bon.w, verified against the
                 real legacy source), updated per the bon-auto-reservering
                 design doc §6.1 point 2. Only reached for bonlijn.artnr
                 rows whose `artikel.soort` is TRUE (a "gemengd"/BOM
                 article).
        Notes  : Uses `bonlijn.gereserv` (not `bonlijn.te-leveren`) as the
                 release amount - te-leveren can exceed what was actually
                 reserved on a create-time stock shortfall (Iteratie C),
                 so releasing te-leveren here could over-release. gereserv
                 EQ te-leveren for the common (no-shortfall) case, so this
                 is backward-compatible there; only shortfall lines get a
                 different (correct, smaller) release amount. Only the
                 *sign* of the delta matters for swVast sub-components
                 (see ApplyBomReservationDelta), so this only changes
                 proportional (non-swVast) sub-component releases.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID ReleaseBomReservations(
        BUFFER pbArtikel FOR artikel,
        BUFFER pbBonlijn FOR bonlijn,
        BUFFER pbBon     FOR bon ):

        ApplyBomReservationDelta( BUFFER pbArtikel, BUFFER pbBonlijn, BUFFER pbBon, (0 - pbBonlijn.gereserv) ).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Looks up the "off_aantal" multiplier for a bonlijn that is
                 part of a groepnr'd set (e.g. a set/kit line with a
                 subtotaal line carrying the group's off_aantal), falling
                 back to 1 if the line has no groepnr, no matching
                 subtotaal line is found, or off_aantal is 0. Extracted
                 (bon-auto-reservering design doc §3) from the identical
                 inline block that used to be duplicated between
                 ApplyBomReservationDelta (below) and
                 Luna.BusinessLogic.BonLijnAutoReserveringBE:
                 ReserveerBomComponenten - both now call this instead of
                 maintaining their own copy, removing the risk of a
                 groepnr/off_aantal bug fix landing in one copy and not
                 the other. PUBLIC so BonLijnAutoReserveringBE can call it.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC DECIMAL GetOffAantal( BUFFER pbBon FOR bon, BUFFER pbBonlijn FOR bonlijn ):

        DEFINE VARIABLE dOffAantal AS DECIMAL NO-UNDO.
        DEFINE BUFFER bfBonlijn FOR bonlijn.

        IF pbBonlijn.groepnr NE 0 THEN
        DO:
            FIND FIRST bfBonlijn OF pbBon
                WHERE bfBonlijn.groepnr EQ pbBonlijn.groepnr
                  AND bfBonlijn.subtotaal NO-LOCK NO-ERROR.
            dOffAantal = (IF AVAILABLE bfBonlijn THEN bfBonlijn.off_aantal ELSE 1).
        END.
        ELSE dOffAantal = 1.
        IF dOffAantal = 0 THEN dOffAantal = 1.

        RETURN dOffAantal.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Generalized BOM (artlijn) sub-component reservation walk,
                 shared by AnnuleerBon's ReleaseBomReservations (called
                 with pdQtyDelta = -bonlijn.te-leveren, i.e. "release the
                 whole line") and Luna.BusinessLogic.BonLijnReserveringBE
                 (called with pdQtyDelta = the requested reservation
                 delta, positive to reserve / negative to release). Only
                 reached for bonlijn.artnr rows whose `artikel.soort` is
                 TRUE (a "gemengd"/BOM article). PUBLIC so
                 BonLijnReserveringBE can reuse it without duplicating
                 this walk - see Bonlijn-reservering design (Fase 2/4),
                 "GEEN duplicatie van die BOM-walk-logica".
                 The "swVast" (fixed-quantity) branch keeps its original,
                 non-proportional fixed amount (artlijn.aantal *
                 dOffAantal), only its sign follows SIGN(pdQtyDelta) -
                 this mirrors the legacy annul-bon behavior exactly for
                 the pdQtyDelta = -te-leveren case (a full-line release);
                 for partial reservation deltas on a swVast sub-component
                 this is a literal, mechanical port per the approved
                 design rather than a newly-derived proportional formula.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC VOID ApplyBomReservationDelta(
        BUFFER pbArtikel  FOR artikel,
        BUFFER pbBonlijn  FOR bonlijn,
        BUFFER pbBon      FOR bon,
        INPUT  pdQtyDelta AS DECIMAL ):

        DEFINE VARIABLE dOffAantal AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dSign      AS DECIMAL NO-UNDO.
        DEFINE BUFFER bfArtikel  FOR artikel.
        DEFINE BUFFER bfArtlijn  FOR artlijn.
        DEFINE BUFFER bf2Artikel FOR artikel.

        dSign = (IF pdQtyDelta GE 0 THEN 1 ELSE -1).

        dOffAantal = GetOffAantal( BUFFER pbBon, BUFFER pbBonlijn ).

        FOR EACH artlijn OF pbArtikel NO-LOCK:
            FIND FIRST bfArtikel WHERE bfArtikel.artnr EQ artlijn.l-artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bfArtikel THEN
                UNDO, THROW NEW Progress.Lang.AppError("artikel is in gebruik. Probeer opnieuw.":u, 409).
            IF AVAILABLE bfArtikel AND bfArtikel.stock THEN
            DO:
                /* Clamped at 0 (MAX(0, ...)) rather than an unconditional
                   subtraction - added for Iteratie C (automatische
                   voorraadreservering, Luna.BusinessLogic.
                   BonLijnAutoReserveringBE). That feature can reserve LESS
                   than bonlijn.te-leveren when stock falls short at
                   create-time, so releasing the FULL te-leveren quantity
                   here (as the legacy annul-bon procedure always did,
                   since it assumed reservation always matched te-leveren)
                   can now push pbesteld-kl below 0 when cancelling a bon
                   that was originally created with a shortfall. This was
                   NOT a pre-existing clamp - do not assume it always
                   worked this way. */
                IF NOT bfArtikel.soort THEN
                    bfArtikel.pbesteld-kl = MAX(0, bfArtikel.pbesteld-kl +
                        (IF artlijn.swVast THEN dSign * (artlijn.aantal * dOffAantal)
                                           ELSE (pdQtyDelta * artlijn.aantal))).
                ELSE
                DO:
                    bfArtikel.pbesteld-kl = MAX(0, bfArtikel.pbesteld-kl + (pdQtyDelta * artlijn.aantal)).

                    FOR EACH bfArtlijn OF bfArtikel NO-LOCK:
                        FIND FIRST bf2Artikel WHERE bf2Artikel.artnr EQ bfArtlijn.l-artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                        IF LOCKED bf2Artikel THEN
                            UNDO, THROW NEW Progress.Lang.AppError("artikel is in gebruik. Probeer opnieuw.":u, 409).
                        IF AVAILABLE bf2Artikel AND bf2Artikel.stock THEN
                            bf2Artikel.pbesteld-kl = MAX(0, bf2Artikel.pbesteld-kl +
                                (IF bfArtlijn.swVast THEN dSign * (bfArtlijn.aantal * (artlijn.aantal * dOffAantal))
                                                     ELSE ((pdQtyDelta * bfArtlijn.aantal) * artlijn.aantal))).
                        RELEASE bf2Artikel.
                    END.
                END.
            END.
            RELEASE bfArtikel.
        END.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Releases the pending+confirmed reservation
                 (artikel.besteld-kl AND artikel.gereserveerd, plus - for a
                 BOM article - artlijn sub-component pbesteld-kl) held for
                 a single bonlijn, zeroes bonlijn.gereserv, and deletes any
                 bonlijn_productie rows created for it by the auto-reserve
                 step. Shared helper (bon-auto-reservering design doc §6/
                 §6.1) used by ReleaseReservationsForBon (annuleer), by
                 Luna.BusinessLogic.BonLijnBE:DeleteBonLijn, and by
                 DeleteBon below - one release implementation instead of
                 three copies.
        Notes  : No stored pending/confirmed split exists on bonlijn (Marc
                 rejected the `bonlijn.gereserv-bevestigd` field - see
                 design doc §2.1), so this cannot know exactly how much of
                 `bonlijn.gereserv` sits in besteld-kl vs. gereserveerd.
                 On a non-open bon it releases the FULL bonlijn.gereserv amount from BOTH
                 fields, each independently clamped at 0 - deliberately
                 permissive/safe-by-overcorrection (a never-confirmed line
                 releases 0 extra from gereserveerd; a fully-confirmed line
                 releases 0 extra from besteld-kl, already drained by the
                 confirm step). A partially-confirmed line that already
                 caused gereserveerd to be over-counted by a double-confirm
                 (§2.1) is NOT retroactively corrected here - this only
                 prevents this release from making the drift worse. On an
                 open bon only the confirmed bucket is released.
                 Caller must hold pbBonlijn under EXCLUSIVE-LOCK (this
                 writes bonlijn.gereserv = 0) inside an active transaction.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC VOID ReleaseReservationForLijn( BUFFER pbBonlijn FOR bonlijn, BUFFER pbBon FOR bon ):

        IF pbBonlijn.gereserv GT 0 AND pbBonlijn.artnr NE "":u THEN
        DO:
            FIND FIRST artikel EXCLUSIVE-LOCK
                WHERE artikel.artnr EQ pbBonlijn.artnr AND artikel.stock NO-WAIT NO-ERROR.
            IF LOCKED artikel THEN
                UNDO, THROW NEW Progress.Lang.AppError("artikel is in gebruik. Probeer opnieuw.":u, 409).
            IF AVAILABLE artikel THEN
            DO:
                artikel.gereserveerd = MAX(0, artikel.gereserveerd - pbBonlijn.gereserv).
                IF pbBon.stempel NE "O":u THEN DO:
                    artikel.besteld-kl = MAX(0, artikel.besteld-kl - pbBonlijn.gereserv).
                    IF artikel.soort THEN
                        ReleaseBomReservations( BUFFER artikel, BUFFER pbBonlijn, BUFFER pbBon ).
                END.
            END.
            RELEASE artikel.
        END.

        /* Requirement 7 (design doc §6/§6.1 point 4) - clean up the
           production sub-lines the auto-reserve step created, so a
           cancel/delete doesn't leave orphaned bonlijn_productie rows. */
        FOR EACH bonlijn_productie NO-LOCK
            WHERE bonlijn_productie.bonnr   EQ pbBonlijn.bonnr
              AND bonlijn_productie.blijnnr EQ pbBonlijn.lijnnr:
            FIND CURRENT bonlijn_productie EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bonlijn_productie THEN
                UNDO, THROW NEW Progress.Lang.AppError("bonlijn_productie is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bonlijn_productie THEN NEXT.
            DELETE bonlijn_productie.
        END.

        pbBonlijn.gereserv = 0.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Releases the reservation (both besteld-kl and
                 gereserveerd, per ReleaseReservationForLijn above) for
                 every non-deleted, non-hold bonlijn of the given bon and
                 accumulates the legacy net value of the undelivered quantity.
                 Port of the legacy annul-bon loop (Bon.w, lines 10455-10540),
                 updated per the bon-auto-reservering
                 design doc §6.1 to release from both fields (not just
                 besteld-kl) using bonlijn.gereserv (not bonlijn.te-leveren)
                 as the release amount.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID ReleaseReservationsForBon( BUFFER pbBon FOR bon, OUTPUT pdWsNet AS DECIMAL ):

        pdWsNet = 0.

        FOR EACH bonlijn OF pbBon
            WHERE bonlijn.stempel NE "D":u
              AND bonlijn.hold EQ FALSE NO-LOCK:
            FIND CURRENT bonlijn EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bonlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError("bonlijn is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bonlijn THEN NEXT.
            IF bonlijn.stempel EQ "D":u OR bonlijn.hold NE FALSE THEN NEXT.

            pdWsNet = pdWsNet + (bonlijn.te-leveren * (bonlijn.vprijs * (1 - (bonlijn.korting / 100)))).

            ReleaseReservationForLijn( BUFFER bonlijn, BUFFER pbBon ).
        END.

    END METHOD.

    METHOD PRIVATE VOID AdjustKlantBesteld( BUFFER pbBon FOR bon, INPUT pdNetto AS DECIMAL, INPUT piSign AS INTEGER ):

        DEFINE VARIABLE dWsBedrag AS DECIMAL NO-UNDO.

        dWsBedrag = ConvertToOrderCurrency(pdNetto, pbBon.munt).
        IF dWsBedrag EQ 0 THEN
            RETURN.

        FIND FIRST klant EXCLUSIVE-LOCK WHERE klant.klnr EQ pbBon.klnr NO-WAIT NO-ERROR.
        IF LOCKED klant THEN
            UNDO, THROW NEW Progress.Lang.AppError("klant is in gebruik. Probeer opnieuw.":u, 409).
        IF AVAILABLE klant THEN
            klant.besteld = klant.besteld + (piSign * dWsBedrag).
        RELEASE klant.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Zeroes out the bon amount fields that the legacy annul-bon
                 procedure clears on cancellation. `bon.tot-btw` is
                 deliberately NOT touched - legacy annul-bon doesn't clear
                 it either, so the cancelled bon keeps showing its last BTW
                 total (legacy-consistent, not a bug).
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID ClearBedragVelden( BUFFER pbBon FOR bon ):

        ASSIGN
            pbBon.n-bedrag       = 0
            pbBon.recupel-bedrag = 0
            pbBon.b-bedrag       = 0
            pbBon.a-bedrag       = 0
            .

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Cancels a bon: releases stock reservations (besteld-kl /
                 pbesteld-kl, incl. BOM sub-components), reduces
                 klant.besteld by the released order value, zeroes the bon
                 amount fields (except tot-btw) and sets stempel to "O".
                 Uses the legacy undelivered value for klant.besteld
                 (Bon.w:10554-10556).
        Errors : AppError code 404 - bonnr not found.
                 AppError code 409 - bon.stempel is neither "V" nor "B".
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE AnnuleerBon( INPUT piBonnr AS INTEGER ):

        DEFINE VARIABLE dWsNet AS DECIMAL NO-UNDO.

        EMPTY TEMP-TABLE ttBon.

        DO TRANSACTION:
            FIND FIRST bon EXCLUSIVE-LOCK WHERE bon.bonnr EQ piBonnr NO-WAIT NO-ERROR.
            IF LOCKED bon THEN
                UNDO, THROW NEW Progress.Lang.AppError("bon is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bon THEN
                UNDO, THROW NEW Progress.Lang.AppError(SUBSTITUTE("Bon &1 not found":u, piBonnr), 404).

            IF bon.stempel NE "V":u AND bon.stempel NE "B":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bon &1 has stempel '&2' and cannot be cancelled (must be 'V' or 'B')":u,
                        piBonnr, bon.stempel), 409).

            ClearBedragVelden( BUFFER bon ).
            ReleaseReservationsForBon( BUFFER bon, OUTPUT dWsNet ).
            AdjustKlantBesteld( BUFFER bon, INPUT dWsNet, INPUT -1 ).

            bon.stempel = "O":u.

            CREATE ttBon.
            CopyToTt( BUFFER bon, BUFFER ttBon ).
        END.

        RETURN TEMP-TABLE ttBon:HANDLE.

    END METHOD.

END CLASS. 
