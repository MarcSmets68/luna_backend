/*------------------------------------------------------------------------
    File        : OrdlijnBE.cls
    Purpose     : Business Entity for the "ordlijn" (purchase order line)
                  table. Supports read-only listing/get plus 2A inkoopbeheer
                  writes (create, update, delete, WijzOrd leverdatum)
                  gated behind BESTELORDER_WRITES_ENABLED (default OFF).
    Field map (JSON key -> ordlijn column):
                  ordnr        -> ordnr
                  lijnnr       -> lijnnr
                  artnr        -> artnr
                  omschrijving -> omschr
                  aantal       -> aantal
                  teLeveren    -> te-leveren
                  vprijs       -> vprijs
                  korting      -> korting
                  btwKode      -> btw-kode
                  bedrag       -> bedrag
                  stempel      -> stempel      (raw code, no label mapping)
                  levnr        -> levnr
                  levDatum     -> lev-dat
                  gewijzigd    -> gewijzigd    (TRUE after WijzOrd date change)
                  speciaal     -> speciaal
                  hold         -> hold
                  bonnr        -> bonnr        (link to customer order, if any)
                  blijnnr      -> blijnnr
                  volgnr       -> volgnr       (active link to bonlijn_productie)
                  prodVolgnr   -> prod_volgnr  (historical link after VerwerkProductie)
                  opm          -> opm
    Notes       : Coexistence rules (docs/coexistentie.md & 2A contract):
                  - All writes are gated by BestelorderBE:RequireWritesEnabled()
                    (BESTELORDER_WRITES_ENABLED, default OFF -> HTTP 403).
                  - All writes use short explicit DO TRANSACTION blocks
                    with EXCLUSIVE-LOCK NO-WAIT + IF LOCKED -> HTTP 409.
                  - Line updates happen IN PLACE (no delete+recreate rebuild,
                    no renumbering, preserves prod_volgnr).
                  - Never order above the open balance of linked bonlijn
                    or bonlijn_productie; no automatic rounding.
                  - Line cancellation on orders with volgnr > 0 records
                    order-annulatie(ordnr, TODAY) + order-annulijn WITHOUT
                    rebuilding the legacy verwerk-delete bugs (no double
                    besteld deduction, no tmp-delete.lijnnr vs volgnr bug).
                  - UpdateLeverdatum (Zoek/WijzOrd.w:346-382) updates only
                    ordlijn.lev-dat, sets ordlijn.gewijzigd = TRUE on diff,
                    leaves order.lev-dat / bonlijn.lev-dat / stock / stempel
                    untouched, and does NOT call broken 4-arg StuurMail.p.
    Syntax      : Called from Luna.Web.BestelorderHandler
                  (/web/bestelorder/{ordnr}/lijn[/{lijnnr}[/leverdatum]])
    Author(s)   : Devin
    Created     : 2026-08-18
    Updated     : 2026-12-08 - 2A inkoopbeheer line CRUD + WijzOrd
                  leverdatum behind BESTELORDER_WRITES_ENABLED (default OFF).
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.BestelorderBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.OrdlijnBE:

    DEFINE BUFFER bBestelorder FOR order.
    DEFINE BUFFER bOrdlijn     FOR ordlijn.
    DEFINE BUFFER bLastLijn    FOR ordlijn.
    DEFINE BUFFER bSumLijn     FOR ordlijn.
    DEFINE BUFFER bAnnulatie   FOR order-annulatie.
    DEFINE BUFFER bAnnulijn    FOR order-annulijn.

    /* Result shape returned to the WebHandler. SERIALIZE-NAME controls the
       JSON array key so list responses read as {"items": [...]}. */
    DEFINE TEMP-TABLE ttOrdlijn NO-UNDO SERIALIZE-NAME "items":u
        FIELD ordnr        AS INTEGER   SERIALIZE-NAME "ordnr":u
        FIELD lijnnr       AS INTEGER   SERIALIZE-NAME "lijnnr":u
        FIELD artnr        AS CHARACTER SERIALIZE-NAME "artnr":u
        FIELD omschrijving AS CHARACTER SERIALIZE-NAME "omschrijving":u
        FIELD aantal       AS DECIMAL   SERIALIZE-NAME "aantal":u
        FIELD teLeveren    AS DECIMAL   SERIALIZE-NAME "teLeveren":u
        FIELD vprijs       AS DECIMAL   SERIALIZE-NAME "vprijs":u
        FIELD korting      AS DECIMAL   SERIALIZE-NAME "korting":u
        FIELD btwKode      AS CHARACTER SERIALIZE-NAME "btwKode":u
        FIELD bedrag       AS DECIMAL   SERIALIZE-NAME "bedrag":u
        FIELD stempel      AS CHARACTER SERIALIZE-NAME "stempel":u
        FIELD levnr        AS INTEGER   SERIALIZE-NAME "levnr":u
        FIELD levDatum     AS DATE      SERIALIZE-NAME "levDatum":u
        FIELD gewijzigd    AS LOGICAL   SERIALIZE-NAME "gewijzigd":u
        FIELD speciaal     AS LOGICAL   SERIALIZE-NAME "speciaal":u
        FIELD hold         AS LOGICAL   SERIALIZE-NAME "hold":u
        FIELD bonnr        AS INTEGER   SERIALIZE-NAME "bonnr":u
        FIELD blijnnr      AS INTEGER   SERIALIZE-NAME "blijnnr":u
        FIELD volgnr       AS INTEGER   SERIALIZE-NAME "volgnr":u
        FIELD prodVolgnr   AS INTEGER   SERIALIZE-NAME "prodVolgnr":u
        FIELD opm          AS CHARACTER SERIALIZE-NAME "opm":u
        INDEX idx-lijnnr IS PRIMARY ordnr lijnnr.

    /*------------------------------------------------------------------------------
        Purpose: Copies the curated field subset from an `ordlijn` buffer
                 into a ttOrdlijn row.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID CopyToTt( BUFFER pbOrdlijn FOR ordlijn, BUFFER pbTt FOR ttOrdlijn ):

        ASSIGN
            pbTt.ordnr        = pbOrdlijn.ordnr
            pbTt.lijnnr       = pbOrdlijn.lijnnr
            pbTt.artnr        = pbOrdlijn.artnr
            pbTt.omschrijving = pbOrdlijn.omschr
            pbTt.aantal       = pbOrdlijn.aantal
            pbTt.teLeveren    = pbOrdlijn.te-leveren
            pbTt.vprijs       = pbOrdlijn.vprijs
            pbTt.korting      = pbOrdlijn.korting
            pbTt.btwKode      = pbOrdlijn.btw-kode
            pbTt.bedrag       = pbOrdlijn.bedrag
            pbTt.stempel      = pbOrdlijn.stempel
            pbTt.levnr        = pbOrdlijn.levnr
            pbTt.levDatum     = pbOrdlijn.lev-dat
            pbTt.gewijzigd    = pbOrdlijn.gewijzigd
            pbTt.speciaal     = pbOrdlijn.speciaal
            pbTt.hold         = pbOrdlijn.hold
            pbTt.bonnr        = pbOrdlijn.bonnr
            pbTt.blijnnr      = pbOrdlijn.blijnnr
            pbTt.volgnr       = pbOrdlijn.volgnr
            pbTt.prodVolgnr   = pbOrdlijn.prod_volgnr
            pbTt.opm          = pbOrdlijn.opm
            .

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Validates that a linked bonlijn or bonlijn_productie has
                 enough open balance for the requested positive delta.
                 Standing rule: never order above the open balance; no
                 automatic rounding.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID ValidateOpenBalance(
        INPUT piBonnr   AS INTEGER,
        INPUT piBlijnnr AS INTEGER,
        INPUT piVolgnr  AS INTEGER,
        INPUT pcArtnr   AS CHARACTER,
        INPUT pdDelta   AS DECIMAL ):

        DEFINE VARIABLE dOpen AS DECIMAL NO-UNDO.

        IF piBonnr EQ ? OR piBonnr EQ 0 OR pdDelta LE 0 THEN
            RETURN.

        IF piBlijnnr EQ ? OR piBlijnnr LE 0 THEN
            UNDO, THROW NEW Progress.Lang.AppError("blijnnr is verplicht wanneer bonnr opgegeven is":u, 400).

        IF piVolgnr NE ? AND piVolgnr NE 0 THEN
        DO:
            FIND FIRST bonlijn_productie NO-LOCK
                WHERE bonlijn_productie.bonnr   EQ piBonnr
                  AND bonlijn_productie.blijnnr EQ piBlijnnr
                  AND bonlijn_productie.lijnnr  EQ piVolgnr NO-ERROR.
            IF NOT AVAILABLE bonlijn_productie THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Productielijn &1/&2/&3 niet gevonden":u, piBonnr, piBlijnnr, piVolgnr), 404).

            IF bonlijn_productie.artnr NE pcArtnr THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Artikel &1 komt niet overeen met productielijn &2/&3/&4 (&5)":u,
                        pcArtnr, piBonnr, piBlijnnr, piVolgnr, bonlijn_productie.artnr), 400).

            dOpen = bonlijn_productie.aantal - bonlijn_productie.gereserv - bonlijn_productie.besteld.
            IF pdDelta GT dOpen THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelhoeveelheid (&1) overschrijdt het open saldo (&2) van productielijn &3/&4/&5":u,
                        pdDelta, dOpen, piBonnr, piBlijnnr, piVolgnr), 400).
            RETURN.
        END.

        FIND FIRST bonlijn NO-LOCK
            WHERE bonlijn.bonnr  EQ piBonnr
              AND bonlijn.lijnnr EQ piBlijnnr NO-ERROR.
        IF NOT AVAILABLE bonlijn THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Klantorderlijn &1/&2 niet gevonden":u, piBonnr, piBlijnnr), 404).

        IF bonlijn.artnr NE pcArtnr THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Artikel &1 komt niet overeen met klantorderlijn &2/&3 (&4)":u,
                    pcArtnr, piBonnr, piBlijnnr, bonlijn.artnr), 400).

        dOpen = bonlijn.te-leveren - bonlijn.gereserv - bonlijn.besteld.
        IF pdDelta GT dOpen THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Bestelhoeveelheid (&1) overschrijdt het open saldo (&2) van klantorderlijn &3/&4":u,
                    pdDelta, dOpen, piBonnr, piBlijnnr), 400).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Adjusts `besteld` on linked bonlijn or bonlijn_productie
                 with EXCLUSIVE-LOCK NO-WAIT (409 on lock). Clamped at 0.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID AdjustLinkedBesteld(
        INPUT piBonnr   AS INTEGER,
        INPUT piBlijnnr AS INTEGER,
        INPUT piVolgnr  AS INTEGER,
        INPUT pcArtnr   AS CHARACTER,
        INPUT pdDelta   AS DECIMAL ):

        IF piBonnr EQ ? OR piBonnr EQ 0 OR pdDelta EQ 0 THEN
            RETURN.

        IF piVolgnr NE ? AND piVolgnr NE 0 THEN
        DO:
            FIND FIRST bonlijn_productie
                WHERE bonlijn_productie.bonnr   EQ piBonnr
                  AND bonlijn_productie.blijnnr EQ piBlijnnr
                  AND bonlijn_productie.lijnnr  EQ piVolgnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bonlijn_productie THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Productielijn &1/&2/&3 is in gebruik door een andere gebruiker":u,
                        piBonnr, piBlijnnr, piVolgnr), 409).
            IF AVAILABLE bonlijn_productie AND (pdDelta LT 0 OR bonlijn_productie.artnr EQ pcArtnr) THEN
                bonlijn_productie.besteld = MAXIMUM(0, bonlijn_productie.besteld + pdDelta).
            RETURN.
        END.

        FIND FIRST bonlijn
            WHERE bonlijn.bonnr  EQ piBonnr
              AND bonlijn.lijnnr EQ piBlijnnr
            EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bonlijn THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Klantorderlijn &1/&2 is in gebruik door een andere gebruiker":u,
                    piBonnr, piBlijnnr), 409).
        IF AVAILABLE bonlijn AND bonlijn.artnr EQ pcArtnr THEN
            bonlijn.besteld = MAXIMUM(0, bonlijn.besteld + pdDelta).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Upserts daily cancellation log (order-annulatie +
                 order-annulijn) for reduced/deleted lines on an already
                 processed/reopened order (order.volgnr > 0). Deliberately
                 does NOT re-subtract bonlijn/bonlijn_productie.besteld
                 (fixing the legacy verwerk-delete double-deduction bug).
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID RecordLineAnnulatie(
        INPUT piOrdnr   AS INTEGER,
        INPUT piLijnnr  AS INTEGER,
        INPUT pcArtnr   AS CHARACTER,
        INPUT pcOmschr  AS CHARACTER,
        INPUT piBonnr   AS INTEGER,
        INPUT piBlijnnr AS INTEGER,
        INPUT piVolgnr  AS INTEGER,
        INPUT pdAantal  AS DECIMAL ):

        IF pdAantal LE 0 THEN
            RETURN.

        FIND FIRST bAnnulatie
            WHERE bAnnulatie.ordnr EQ piOrdnr
              AND bAnnulatie.datum EQ TODAY
            EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bAnnulatie THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Annulatieregistratie voor bestelorder &1 is in gebruik door een andere gebruiker":u, piOrdnr), 409).
        IF NOT AVAILABLE bAnnulatie THEN
        DO:
            CREATE bAnnulatie.
            ASSIGN
                bAnnulatie.ordnr = piOrdnr
                bAnnulatie.datum = TODAY
                .
        END.

        FIND FIRST bAnnulijn
            WHERE bAnnulijn.ordnr  EQ piOrdnr
              AND bAnnulijn.datum  EQ TODAY
              AND bAnnulijn.lijnnr EQ piLijnnr
            EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bAnnulijn THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Annulatielijn &1/&2 is in gebruik door een andere gebruiker":u, piOrdnr, piLijnnr), 409).
        IF NOT AVAILABLE bAnnulijn THEN
        DO:
            CREATE bAnnulijn.
            ASSIGN
                bAnnulijn.ordnr   = piOrdnr
                bAnnulijn.datum   = TODAY
                bAnnulijn.lijnnr  = piLijnnr
                bAnnulijn.artnr   = pcArtnr
                bAnnulijn.omschr  = pcOmschr
                bAnnulijn.bonnr   = piBonnr
                bAnnulijn.blijnnr = piBlijnnr
                bAnnulijn.volgnr  = piVolgnr
                .
        END.
        bAnnulijn.aantal = bAnnulijn.aantal + pdAantal.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Recomputes order.b-bedrag from the sum of ordlijn.bedrag.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID RecalcHeaderBedrag( BUFFER pbBestelorder FOR order ):

        DEFINE VARIABLE dTotal AS DECIMAL NO-UNDO.

        dTotal = 0.
        FOR EACH bSumLijn NO-LOCK WHERE bSumLijn.ordnr EQ pbBestelorder.ordnr:
            dTotal = dTotal + bSumLijn.bedrag.
        END.

        ASSIGN
            pbBestelorder.b-bedrag = dTotal
            pbBestelorder.n-bedrag = dTotal * (1 - (pbBestelorder.korting / 100))
            .

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Returns every ordlijn row for the given ordnr, ordered by
                 lijnnr.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE GetOrdlijnen( INPUT piOrdnr AS INTEGER ):

        EMPTY TEMP-TABLE ttOrdlijn.

        FOR EACH bOrdlijn NO-LOCK
            WHERE bOrdlijn.ordnr EQ piOrdnr
            BY bOrdlijn.lijnnr:

            CREATE ttOrdlijn.
            CopyToTt( BUFFER bOrdlijn, BUFFER ttOrdlijn ).
        END.

        RETURN TEMP-TABLE ttOrdlijn:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Returns a single ordlijn row by (ordnr, lijnnr), or empty
                 ttOrdlijn if not found.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE GetOrdlijn( INPUT piOrdnr AS INTEGER, INPUT piLijnnr AS INTEGER ):

        EMPTY TEMP-TABLE ttOrdlijn.

        FIND FIRST bOrdlijn NO-LOCK
            WHERE bOrdlijn.ordnr  EQ piOrdnr
              AND bOrdlijn.lijnnr EQ piLijnnr NO-ERROR.

        IF AVAILABLE bOrdlijn THEN
        DO:
            CREATE ttOrdlijn.
            CopyToTt( BUFFER bOrdlijn, BUFFER ttOrdlijn ).
        END.

        RETURN TEMP-TABLE ttOrdlijn:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Adds a new ordlijn to an open (stempel = "O") bestelorder.
                 Allocates lijnnr as (last lijnnr + 1000) without renumbering
                 existing lines.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE CreateOrdlijn( INPUT piOrdnr AS INTEGER, INPUT poBody AS JsonObject ):

        DEFINE VARIABLE cArtnr      AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOmschr     AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dAantal     AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dVprijs     AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dKorting    AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE cBtwKode    AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dLevDatum   AS DATE      NO-UNDO.
        DEFINE VARIABLE lHasLevDat  AS LOGICAL   NO-UNDO.
        DEFINE VARIABLE iBonnr      AS INTEGER   NO-UNDO.
        DEFINE VARIABLE iBlijnnr    AS INTEGER   NO-UNDO.
        DEFINE VARIABLE iVolgnr     AS INTEGER   NO-UNDO.
        DEFINE VARIABLE cOpm        AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lHold       AS LOGICAL   NO-UNDO.
        DEFINE VARIABLE iMaxLijnnr  AS INTEGER   NO-UNDO.
        DEFINE VARIABLE iNewLijnnr  AS INTEGER   NO-UNDO.

        BestelorderBE:RequireWritesEnabled().

        IF NOT poBody:Has("artnr":u) OR poBody:IsNull("artnr":u) OR TRIM(poBody:GetCharacter("artnr":u)) EQ "":u THEN
            UNDO, THROW NEW Progress.Lang.AppError("artnr is verplicht":u, 400).

        cArtnr = TRIM(poBody:GetCharacter("artnr":u)).
        FIND FIRST artikel NO-LOCK WHERE artikel.artnr EQ cArtnr NO-ERROR.
        IF NOT AVAILABLE artikel THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Artikel &1 niet gevonden":u, cArtnr), 404).

        IF NOT poBody:Has("aantal":u) OR poBody:IsNull("aantal":u) OR poBody:GetDecimal("aantal":u) LE 0 THEN
            UNDO, THROW NEW Progress.Lang.AppError("aantal moet groter zijn dan 0":u, 400).
        dAantal = poBody:GetDecimal("aantal":u).

        dVprijs = (IF poBody:Has("vprijs":u) AND NOT poBody:IsNull("vprijs":u) THEN poBody:GetDecimal("vprijs":u) ELSE 0).
        IF dVprijs LT 0 THEN
            UNDO, THROW NEW Progress.Lang.AppError("vprijs mag niet negatief zijn":u, 400).

        dKorting = (IF poBody:Has("korting":u) AND NOT poBody:IsNull("korting":u) THEN poBody:GetDecimal("korting":u) ELSE 0).
        IF dKorting LT 0 OR dKorting GT 100 THEN
            UNDO, THROW NEW Progress.Lang.AppError("korting moet tussen 0 en 100 liggen":u, 400).

        cOmschr = (IF poBody:Has("omschrijving":u) AND NOT poBody:IsNull("omschrijving":u) AND poBody:GetCharacter("omschrijving":u) NE "":u
                   THEN poBody:GetCharacter("omschrijving":u)
                   ELSE artikel.omschr-n).
        cBtwKode   = (IF poBody:Has("btwKode":u) AND NOT poBody:IsNull("btwKode":u) THEN poBody:GetCharacter("btwKode":u) ELSE "":u).
        lHasLevDat = poBody:Has("levDatum":u).
        dLevDatum  = (IF lHasLevDat AND NOT poBody:IsNull("levDatum":u) THEN poBody:GetDate("levDatum":u) ELSE ?).
        iBonnr     = (IF poBody:Has("bonnr":u) AND NOT poBody:IsNull("bonnr":u) THEN poBody:GetInteger("bonnr":u) ELSE 0).
        iBlijnnr   = (IF poBody:Has("blijnnr":u) AND NOT poBody:IsNull("blijnnr":u) THEN poBody:GetInteger("blijnnr":u) ELSE 0).
        iVolgnr    = (IF poBody:Has("volgnr":u) AND NOT poBody:IsNull("volgnr":u) THEN poBody:GetInteger("volgnr":u) ELSE 0).
        cOpm       = (IF poBody:Has("opm":u) AND NOT poBody:IsNull("opm":u) THEN poBody:GetCharacter("opm":u) ELSE "":u).
        lHold      = (IF poBody:Has("hold":u) AND NOT poBody:IsNull("hold":u) THEN poBody:GetLogical("hold":u) ELSE FALSE).

        EMPTY TEMP-TABLE ttOrdlijn.

        DO TRANSACTION:
            FIND FIRST bBestelorder WHERE bBestelorder.ordnr EQ piOrdnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 is in gebruik door een andere gebruiker":u, piOrdnr), 409).
            IF NOT AVAILABLE bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 niet gevonden":u, piOrdnr), 404).

            IF bBestelorder.stempel NE "O":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Lijnen toevoegen is alleen mogelijk op een open bestelorder (stempel O, huidig: &1)":u,
                        bBestelorder.stempel), 409).

            ValidateOpenBalance(iBonnr, iBlijnnr, iVolgnr, cArtnr, dAantal).

            FIND LAST bLastLijn
                WHERE bLastLijn.ordnr EQ piOrdnr
                USE-INDEX ordlijn-x1 NO-LOCK NO-ERROR.
            iMaxLijnnr = (IF AVAILABLE bLastLijn THEN bLastLijn.lijnnr ELSE 0).
            FOR EACH bAnnulijn NO-LOCK WHERE bAnnulijn.ordnr EQ piOrdnr:
                IF bAnnulijn.lijnnr GT iMaxLijnnr THEN
                    iMaxLijnnr = bAnnulijn.lijnnr.
            END.
            iNewLijnnr = iMaxLijnnr + 1000.

            IF NOT lHasLevDat THEN
                dLevDatum = bBestelorder.lev-dat.

            CREATE bOrdlijn.
            ASSIGN
                bOrdlijn.ordnr      = piOrdnr
                bOrdlijn.lijnnr     = iNewLijnnr
                bOrdlijn.stempel    = "O":u
                bOrdlijn.artnr      = cArtnr
                bOrdlijn.omschr     = cOmschr
                bOrdlijn.aantal     = dAantal
                bOrdlijn.te-leveren = dAantal
                bOrdlijn.vprijs     = dVprijs
                bOrdlijn.korting    = dKorting
                bOrdlijn.btw-kode   = cBtwKode
                bOrdlijn.bedrag     = dAantal * dVprijs * (1 - (dKorting / 100))
                bOrdlijn.levnr      = bBestelorder.levnr
                bOrdlijn.lev-dat    = dLevDatum
                bOrdlijn.bonnr      = iBonnr
                bOrdlijn.blijnnr    = iBlijnnr
                bOrdlijn.volgnr     = iVolgnr
                bOrdlijn.opm        = cOpm
                bOrdlijn.hold       = lHold
                .

            AdjustLinkedBesteld(iBonnr, iBlijnnr, iVolgnr, cArtnr, dAantal).
            RecalcHeaderBedrag( BUFFER bBestelorder ).

            CREATE ttOrdlijn.
            CopyToTt( BUFFER bOrdlijn, BUFFER ttOrdlijn ).
        END.

        RETURN TEMP-TABLE ttOrdlijn:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Updates an existing ordlijn IN PLACE on an open (stempel = "O")
                 bestelorder. Refuses lines with stempel = "D". Adjusts
                 te-leveren and linked bonlijn/bonlijn_productie.besteld by
                 the quantity delta; records order-annulatie/order-annulijn
                 when reducing quantity on an order with volgnr > 0.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE UpdateOrdlijn(
        INPUT piOrdnr  AS INTEGER,
        INPUT piLijnnr AS INTEGER,
        INPUT poBody   AS JsonObject ):

        DEFINE VARIABLE dNewAantal    AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dDelta        AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dNewTeLeveren AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dVprijs       AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dKorting      AS DECIMAL NO-UNDO.

        BestelorderBE:RequireWritesEnabled().

        IF poBody:Has("aantal":u) THEN
        DO:
            IF poBody:IsNull("aantal":u) OR poBody:GetDecimal("aantal":u) LE 0 THEN
                UNDO, THROW NEW Progress.Lang.AppError("aantal moet groter zijn dan 0":u, 400).
        END.

        IF poBody:Has("vprijs":u) AND NOT poBody:IsNull("vprijs":u) AND poBody:GetDecimal("vprijs":u) LT 0 THEN
            UNDO, THROW NEW Progress.Lang.AppError("vprijs mag niet negatief zijn":u, 400).

        IF poBody:Has("korting":u) AND NOT poBody:IsNull("korting":u) THEN
        DO:
            dKorting = poBody:GetDecimal("korting":u).
            IF dKorting LT 0 OR dKorting GT 100 THEN
                UNDO, THROW NEW Progress.Lang.AppError("korting moet tussen 0 en 100 liggen":u, 400).
        END.

        EMPTY TEMP-TABLE ttOrdlijn.

        DO TRANSACTION:
            FIND FIRST bBestelorder WHERE bBestelorder.ordnr EQ piOrdnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 is in gebruik door een andere gebruiker":u, piOrdnr), 409).
            IF NOT AVAILABLE bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 niet gevonden":u, piOrdnr), 404).

            IF bBestelorder.stempel NE "O":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Lijnen wijzigen is alleen mogelijk op een open bestelorder (stempel O, huidig: &1); gebruik /leverdatum voor leverdatumbeheer":u,
                        bBestelorder.stempel), 409).

            FIND FIRST bOrdlijn
                WHERE bOrdlijn.ordnr  EQ piOrdnr
                  AND bOrdlijn.lijnnr EQ piLijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bOrdlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Orderlijn &1/&2 is in gebruik door een andere gebruiker":u, piOrdnr, piLijnnr), 409).
            IF NOT AVAILABLE bOrdlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Orderlijn &1/&2 niet gevonden":u, piOrdnr, piLijnnr), 404).

            IF bOrdlijn.stempel EQ "D":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Afgehandelde orderlijn &1/&2 (stempel D) kan niet gewijzigd worden":u,
                        piOrdnr, piLijnnr), 409).

            IF poBody:Has("aantal":u) THEN
            DO:
                dNewAantal    = poBody:GetDecimal("aantal":u).
                dDelta        = dNewAantal - bOrdlijn.aantal.
                dNewTeLeveren = bOrdlijn.te-leveren + dDelta.

                IF dNewTeLeveren LT 0 THEN
                    UNDO, THROW NEW Progress.Lang.AppError(
                        "Nieuw aantal kan niet lager zijn dan de reeds ontvangen hoeveelheid":u, 400).

                IF dDelta GT 0 THEN
                    ValidateOpenBalance(bOrdlijn.bonnr, bOrdlijn.blijnnr, bOrdlijn.volgnr, bOrdlijn.artnr, dDelta).

                IF dDelta NE 0 THEN
                DO:
                    AdjustLinkedBesteld(bOrdlijn.bonnr, bOrdlijn.blijnnr, bOrdlijn.volgnr, bOrdlijn.artnr, dDelta).

                    IF dDelta LT 0 AND bBestelorder.volgnr GT 0 THEN
                        RecordLineAnnulatie(
                            piOrdnr, piLijnnr, bOrdlijn.artnr, bOrdlijn.omschr,
                            bOrdlijn.bonnr, bOrdlijn.blijnnr, bOrdlijn.volgnr, - dDelta).

                    ASSIGN
                        bOrdlijn.aantal     = dNewAantal
                        bOrdlijn.te-leveren = dNewTeLeveren
                        .
                END.
            END.

            IF poBody:Has("omschrijving":u) THEN
                bOrdlijn.omschr = (IF poBody:IsNull("omschrijving":u) THEN "":u ELSE poBody:GetCharacter("omschrijving":u)).
            IF poBody:Has("vprijs":u) AND NOT poBody:IsNull("vprijs":u) THEN
            DO:
                dVprijs = poBody:GetDecimal("vprijs":u).
                bOrdlijn.vprijs = dVprijs.
            END.
            IF poBody:Has("korting":u) AND NOT poBody:IsNull("korting":u) THEN
                bOrdlijn.korting = dKorting.
            IF poBody:Has("btwKode":u) THEN
                bOrdlijn.btw-kode = (IF poBody:IsNull("btwKode":u) THEN "":u ELSE poBody:GetCharacter("btwKode":u)).
            IF poBody:Has("levDatum":u) THEN
                bOrdlijn.lev-dat = (IF poBody:IsNull("levDatum":u) THEN ? ELSE poBody:GetDate("levDatum":u)).
            IF poBody:Has("opm":u) THEN
                bOrdlijn.opm = (IF poBody:IsNull("opm":u) THEN "":u ELSE poBody:GetCharacter("opm":u)).
            IF poBody:Has("hold":u) AND NOT poBody:IsNull("hold":u) THEN
                bOrdlijn.hold = poBody:GetLogical("hold":u).

            bOrdlijn.bedrag = bOrdlijn.aantal * bOrdlijn.vprijs * (1 - (bOrdlijn.korting / 100)).
            RecalcHeaderBedrag( BUFFER bBestelorder ).

            CREATE ttOrdlijn.
            CopyToTt( BUFFER bOrdlijn, BUFFER ttOrdlijn ).
        END.

        RETURN TEMP-TABLE ttOrdlijn:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Deletes a single ordlijn from an open (stempel = "O")
                 bestelorder. Decrements linked bonlijn/bonlijn_productie.besteld
                 by te-leveren, records order-annulatie/order-annulijn if
                 order.volgnr > 0, and recomputes header b-bedrag.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC VOID DeleteOrdlijn( INPUT piOrdnr AS INTEGER, INPUT piLijnnr AS INTEGER ):

        BestelorderBE:RequireWritesEnabled().

        DO TRANSACTION:
            FIND FIRST bBestelorder WHERE bBestelorder.ordnr EQ piOrdnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 is in gebruik door een andere gebruiker":u, piOrdnr), 409).
            IF NOT AVAILABLE bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 niet gevonden":u, piOrdnr), 404).

            IF bBestelorder.stempel NE "O":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Lijnen verwijderen is alleen mogelijk op een open bestelorder (stempel O, huidig: &1)":u,
                        bBestelorder.stempel), 409).

            FIND FIRST bOrdlijn
                WHERE bOrdlijn.ordnr  EQ piOrdnr
                  AND bOrdlijn.lijnnr EQ piLijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bOrdlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Orderlijn &1/&2 is in gebruik door een andere gebruiker":u, piOrdnr, piLijnnr), 409).
            IF NOT AVAILABLE bOrdlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Orderlijn &1/&2 niet gevonden":u, piOrdnr, piLijnnr), 404).

            IF bOrdlijn.stempel EQ "D":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Afgehandelde orderlijn &1/&2 (stempel D) kan niet verwijderd worden":u,
                        piOrdnr, piLijnnr), 409).

            AdjustLinkedBesteld(bOrdlijn.bonnr, bOrdlijn.blijnnr, bOrdlijn.volgnr, bOrdlijn.artnr, - bOrdlijn.te-leveren).

            IF bBestelorder.volgnr GT 0 AND bOrdlijn.te-leveren GT 0 THEN
                RecordLineAnnulatie(
                    piOrdnr, piLijnnr, bOrdlijn.artnr, bOrdlijn.omschr,
                    bOrdlijn.bonnr, bOrdlijn.blijnnr, bOrdlijn.volgnr, bOrdlijn.te-leveren).

            DELETE bOrdlijn.
            RecalcHeaderBedrag( BUFFER bBestelorder ).
        END.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Updates delivery date on a non-D ordlijn (WijzOrd contract,
                 Zoek/WijzOrd.w:346-382). Works on O, V and B orders alike.
                 - Sets ordlijn.gewijzigd = TRUE when lev-dat changes.
                 - Does NOT modify order.lev-dat, bonlijn.lev-dat, stock or
                   stempel.
                 - Does NOT invoke broken 4-arg StuurMail.p; instead reports
                   plLateForCustomerOrder = TRUE if linked open bonlijn has
                   project-dat < new levDatum so the UI can warn the user.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE UpdateLeverdatum(
        INPUT  piOrdnr                AS INTEGER,
        INPUT  piLijnnr               AS INTEGER,
        INPUT  poBody                 AS JsonObject,
        OUTPUT plLateForCustomerOrder AS LOGICAL ):

        DEFINE VARIABLE dNewDate AS DATE NO-UNDO.

        BestelorderBE:RequireWritesEnabled().

        IF NOT poBody:Has("levDatum":u) THEN
            UNDO, THROW NEW Progress.Lang.AppError("levDatum is verplicht":u, 400).

        dNewDate = (IF poBody:IsNull("levDatum":u) THEN ? ELSE poBody:GetDate("levDatum":u)).
        plLateForCustomerOrder = FALSE.

        EMPTY TEMP-TABLE ttOrdlijn.

        DO TRANSACTION:
            FIND FIRST bOrdlijn
                WHERE bOrdlijn.ordnr  EQ piOrdnr
                  AND bOrdlijn.lijnnr EQ piLijnnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bOrdlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Orderlijn &1/&2 is in gebruik door een andere gebruiker":u, piOrdnr, piLijnnr), 409).
            IF NOT AVAILABLE bOrdlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Orderlijn &1/&2 niet gevonden":u, piOrdnr, piLijnnr), 404).

            IF bOrdlijn.stempel EQ "D":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Leverdatum van afgehandelde orderlijn &1/&2 (stempel D) kan niet gewijzigd worden":u,
                        piOrdnr, piLijnnr), 409).

            IF dNewDate NE bOrdlijn.lev-dat THEN
            DO:
                ASSIGN
                    bOrdlijn.lev-dat   = dNewDate
                    bOrdlijn.gewijzigd = TRUE
                    .
            END.

            IF poBody:Has("opm":u) THEN
                bOrdlijn.opm = (IF poBody:IsNull("opm":u) THEN "":u ELSE poBody:GetCharacter("opm":u)).

            IF bOrdlijn.bonnr NE 0 AND dNewDate NE ? THEN
            DO:
                FIND FIRST bonlijn NO-LOCK
                    WHERE bonlijn.bonnr       EQ bOrdlijn.bonnr
                      AND bonlijn.lijnnr      EQ bOrdlijn.blijnnr
                      AND bonlijn.te-leveren  GT 0
                      AND bonlijn.project-dat NE ?
                      AND bonlijn.project-dat LT dNewDate NO-ERROR.
                IF AVAILABLE bonlijn THEN
                    plLateForCustomerOrder = TRUE.
            END.

            CREATE ttOrdlijn.
            CopyToTt( BUFFER bOrdlijn, BUFFER ttOrdlijn ).
        END.

        RETURN TEMP-TABLE ttOrdlijn:HANDLE.

    END METHOD.

END CLASS.
