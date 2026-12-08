/*------------------------------------------------------------------------
    File        : BestelorderBE.cls
    Purpose     : Business Entity for the "order" table (purchase orders
                  to suppliers/leveranciers). Supports read-only list/get
                  plus 2A inkoopbeheer writes (create, update, cancel)
                  gated behind BESTELORDER_WRITES_ENABLED (default OFF).
    Field map (JSON key -> order column):
                  ordnr       -> ordnr
                  stempel     -> stempel    (raw code, no label mapping)
                  datum       -> datum
                  levnr       -> levnr
                  naam        -> naam
                  stad        -> stad
                  munt        -> munt
                  bedrag      -> b-bedrag   (bruto/gross total)
                  nettoBedrag -> n-bedrag   (netto total)
                  korting     -> korting
                  levDatum    -> lev-dat
                  geparkeerd  -> geparkeerd
                  uRef        -> u-ref
                  opm         -> opm
                  tekst       -> tekst      (internal note, Order.w B-INTERN)
                  volgnr      -> volgnr
    Notes       : Named "Bestelorder" rather than "Order" throughout this
                  feature (class name, buffer alias, endpoint path) to
                  avoid the ABL/SQL-reserved word `ORDER` and to avoid
                  confusion with the existing `bon`-based "Orders &
                  Productie" feature (Luna.BusinessLogic.BonBE).
                  All DB access goes through explicit buffer aliases
                  (bBestelorder, bAnnulatie) rather than a bare `order`
                  buffer.
                  Coexistence rules (docs/coexistentie.md & 2A contract):
                  - All writes are gated by BESTELORDER_WRITES_ENABLED
                    (OS-GETENV, default OFF -> HTTP 403).
                  - All writes use short explicit DO TRANSACTION blocks
                    with EXCLUSIVE-LOCK NO-WAIT + IF LOCKED -> HTTP 409.
                  - Never order above the open balance of linked bonlijn
                    or bonlijn_productie; no automatic rounding.
                  - Real order confirmation (O -> V) stays off until
                    duplicate-order protection (DB-03) is approved.
                  - Legacy V12 bugs (double besteld deduction, wrong
                    volgnr lookup in verwerk-delete, line renumbering,
                    broken 4-arg StuurMail.p) are deliberately NOT rebuilt.
    Syntax      : Called from Luna.Web.BestelorderHandler (/web/bestelorder)
    Author(s)   : Devin
    Created     : 2026-08-12
    Updated     : 2026-12-08 - 2A inkoopbeheer writes (create/update/cancel)
                  behind BESTELORDER_WRITES_ENABLED (default OFF).
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.BestelorderBE:

    /* Explicit buffer aliases for `order` and `order-annulatie` - never
       reference a bare `order` buffer in this class. */
    DEFINE BUFFER bBestelorder FOR order.
    DEFINE BUFFER bAnnulatie   FOR order-annulatie.
    DEFINE BUFFER bAnnulijn    FOR order-annulijn.

    /* Result shape returned to the WebHandler. SERIALIZE-NAME controls the
       JSON array key so list responses read as {"items": [...]}. */
    DEFINE TEMP-TABLE ttBestelorder NO-UNDO SERIALIZE-NAME "items":u
        FIELD ordnr       AS INTEGER   SERIALIZE-NAME "ordnr":u
        FIELD stempel     AS CHARACTER SERIALIZE-NAME "stempel":u
        FIELD datum       AS DATE      SERIALIZE-NAME "datum":u
        FIELD levnr       AS INTEGER   SERIALIZE-NAME "levnr":u
        FIELD naam        AS CHARACTER SERIALIZE-NAME "naam":u
        FIELD stad        AS CHARACTER SERIALIZE-NAME "stad":u
        FIELD munt        AS CHARACTER SERIALIZE-NAME "munt":u
        FIELD bedrag      AS DECIMAL   SERIALIZE-NAME "bedrag":u
        FIELD nettoBedrag AS DECIMAL   SERIALIZE-NAME "nettoBedrag":u
        FIELD korting     AS DECIMAL   SERIALIZE-NAME "korting":u
        FIELD levDatum    AS DATE      SERIALIZE-NAME "levDatum":u
        FIELD geparkeerd  AS LOGICAL   SERIALIZE-NAME "geparkeerd":u
        FIELD uRef        AS CHARACTER SERIALIZE-NAME "uRef":u
        FIELD opm         AS CHARACTER SERIALIZE-NAME "opm":u
        FIELD tekst       AS CHARACTER SERIALIZE-NAME "tekst":u
        FIELD volgnr      AS INTEGER   SERIALIZE-NAME "volgnr":u
        INDEX idx-ordnr IS PRIMARY ordnr DESCENDING.

    /* Unsorted staging area for GetBestelorders(). */
    DEFINE TEMP-TABLE ttBestelorderAll NO-UNDO
        FIELD ordnr       AS INTEGER
        FIELD stempel     AS CHARACTER
        FIELD datum       AS DATE
        FIELD levnr       AS INTEGER
        FIELD naam        AS CHARACTER
        FIELD stad        AS CHARACTER
        FIELD munt        AS CHARACTER
        FIELD bedrag      AS DECIMAL
        FIELD nettoBedrag AS DECIMAL
        FIELD korting     AS DECIMAL
        FIELD levDatum    AS DATE
        FIELD geparkeerd  AS LOGICAL
        FIELD uRef        AS CHARACTER
        FIELD opm         AS CHARACTER
        FIELD tekst       AS CHARACTER
        FIELD volgnr      AS INTEGER.

    /* Created line result shape returned alongside header on CreateBestelorder. */
    DEFINE TEMP-TABLE ttCreatedLijn NO-UNDO SERIALIZE-NAME "lines":u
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

    /* Local key staging for NO-WAIT line iteration during cancel/date-shift. */
    DEFINE TEMP-TABLE ttLijnKey NO-UNDO
        FIELD lijnnr AS INTEGER
        INDEX idx-lijnnr IS PRIMARY lijnnr.

    /*------------------------------------------------------------------------------
        Purpose: Write gate for 2A inkoopbeheer. Writes are OFF by default
                 and only active when BESTELORDER_WRITES_ENABLED is "true"
                 (case-insensitive) in the PASOE environment. Read fresh on
                 every call (same pattern as DevUsersBE:IsEnabled).
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled():

        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.

        cFlag = OS-GETENV("BESTELORDER_WRITES_ENABLED":u).

        IF cFlag EQ ? THEN
            RETURN FALSE.

        RETURN UPPER(TRIM(cFlag)) EQ "TRUE":u.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Throws AppError 403 when bestelorder writes are disabled.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC STATIC VOID RequireWritesEnabled():

        IF NOT IsWritesEnabled() THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                "Inkoopbeheer schrijfacties zijn uitgeschakeld (BESTELORDER_WRITES_ENABLED is niet actief)":u,
                403).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Copies the curated field subset from a bBestelorder buffer
                 into a ttBestelorder row.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID CopyToTt( BUFFER pbBestelorder FOR order, BUFFER pbTt FOR ttBestelorder ):

        ASSIGN
            pbTt.ordnr       = pbBestelorder.ordnr
            pbTt.stempel     = pbBestelorder.stempel
            pbTt.datum       = pbBestelorder.datum
            pbTt.levnr       = pbBestelorder.levnr
            pbTt.naam        = pbBestelorder.naam
            pbTt.stad        = pbBestelorder.stad
            pbTt.munt        = pbBestelorder.munt
            pbTt.bedrag      = pbBestelorder.b-bedrag
            pbTt.nettoBedrag = pbBestelorder.n-bedrag
            pbTt.korting     = pbBestelorder.korting
            pbTt.levDatum    = pbBestelorder.lev-dat
            pbTt.geparkeerd  = pbBestelorder.geparkeerd
            pbTt.uRef        = pbBestelorder.u-ref
            pbTt.opm         = pbBestelorder.opm
            pbTt.tekst       = pbBestelorder.tekst
            pbTt.volgnr      = pbBestelorder.volgnr
            .

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Copies a ttBestelorderAll row into ttBestelorder.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID CopyAllToTt( BUFFER pbAll FOR ttBestelorderAll, BUFFER pbTt FOR ttBestelorder ):

        BUFFER-COPY pbAll TO pbTt.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Applies skip/take pagination to a single already-sorted
                 ttBestelorderAll row.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID EmitRow(
        BUFFER pbAll FOR ttBestelorderAll,
        INPUT  piSkip     AS INTEGER,
        INPUT  piPageSize AS INTEGER,
        INPUT-OUTPUT piSeen AS INTEGER,
        INPUT-OUTPUT piTaken AS INTEGER,
        OUTPUT plStop     AS LOGICAL,
        INPUT-OUTPUT plHasMore AS LOGICAL ):

        DEFINE BUFFER bOut FOR ttBestelorder.

        plStop = FALSE.
        piSeen = piSeen + 1.

        IF piSeen LE piSkip THEN RETURN.

        IF piTaken GE piPageSize THEN
        DO:
            plHasMore = TRUE.
            plStop    = TRUE.
            RETURN.
        END.

        CREATE bOut.
        CopyAllToTt( BUFFER pbAll, BUFFER bOut ).
        piTaken = piTaken + 1.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Converts a net amount in the order's currency (pcMunt) using
                 the `munt` table's koers/afrond, mirroring legacy bPrijs.p
                 (same helper as BonBE:ConvertToOrderCurrency).
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE DECIMAL ConvertToOrderCurrency( INPUT pdBedrag AS DECIMAL, INPUT pcMunt AS CHARACTER ):

        FIND FIRST munt NO-LOCK WHERE munt.kode EQ pcMunt NO-ERROR.
        IF NOT AVAILABLE munt THEN
            RETURN pdBedrag.

        RETURN ROUND(pdBedrag * munt.koers, munt.afrond).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Validates that a linked bonlijn or bonlijn_productie has
                 enough open balance for the requested order quantity.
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

        IF piBonnr EQ ? OR piBonnr EQ 0 THEN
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
        Purpose: Adjusts `besteld` on the linked bonlijn or bonlijn_productie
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
        Purpose: Returns a page of order rows, optionally filtered/sorted.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE GetBestelorders(
        INPUT  piLevnr     AS INTEGER,
        INPUT  pcOrdnr     AS CHARACTER,
        INPUT  pcNaam      AS CHARACTER,
        INPUT  pcSortField AS CHARACTER,
        INPUT  pcSortDir   AS CHARACTER,
        INPUT  piPage      AS INTEGER,
        INPUT  piPageSize  AS INTEGER,
        OUTPUT plHasMore   AS LOGICAL ):

        DEFINE VARIABLE iSkip   AS INTEGER NO-UNDO.
        DEFINE VARIABLE iSeen   AS INTEGER NO-UNDO.
        DEFINE VARIABLE iTaken  AS INTEGER NO-UNDO.
        DEFINE VARIABLE lDesc   AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lStop   AS LOGICAL NO-UNDO.

        DEFINE BUFFER bAll FOR ttBestelorderAll.

        EMPTY TEMP-TABLE ttBestelorder.
        EMPTY TEMP-TABLE ttBestelorderAll.

        ASSIGN
            pcOrdnr   = TRIM(pcOrdnr)
            pcNaam    = UPPER(TRIM(pcNaam))
            lDesc     = pcSortDir NE "asc":u
            iSkip     = (piPage - 1) * piPageSize
            iSeen     = 0
            iTaken    = 0
            plHasMore = FALSE
            .

        FOR EACH bBestelorder NO-LOCK
            WHERE (piLevnr LE 0 OR bBestelorder.levnr EQ piLevnr)
              AND (pcOrdnr EQ "":u OR STRING(bBestelorder.ordnr) BEGINS pcOrdnr)
              AND (pcNaam  EQ "":u OR INDEX(UPPER(bBestelorder.naam), pcNaam) GT 0):

            CREATE bAll.
            ASSIGN
                bAll.ordnr       = bBestelorder.ordnr
                bAll.stempel     = bBestelorder.stempel
                bAll.datum       = bBestelorder.datum
                bAll.levnr       = bBestelorder.levnr
                bAll.naam        = bBestelorder.naam
                bAll.stad        = bBestelorder.stad
                bAll.munt        = bBestelorder.munt
                bAll.bedrag      = bBestelorder.b-bedrag
                bAll.nettoBedrag = bBestelorder.n-bedrag
                bAll.korting     = bBestelorder.korting
                bAll.levDatum    = bBestelorder.lev-dat
                bAll.geparkeerd  = bBestelorder.geparkeerd
                bAll.uRef        = bBestelorder.u-ref
                bAll.opm         = bBestelorder.opm
                bAll.tekst       = "":u
                bAll.volgnr      = bBestelorder.volgnr
                .
        END.

        CASE pcSortField:
            WHEN "datum":u THEN
            DO:
                IF lDesc THEN
                    FOR EACH bAll NO-LOCK BY bAll.datum DESCENDING BY bAll.ordnr DESCENDING:
                        EmitRow( BUFFER bAll, iSkip, piPageSize, INPUT-OUTPUT iSeen, INPUT-OUTPUT iTaken, OUTPUT lStop, INPUT-OUTPUT plHasMore ).
                        IF lStop THEN LEAVE.
                    END.
                ELSE
                    FOR EACH bAll NO-LOCK BY bAll.datum BY bAll.ordnr:
                        EmitRow( BUFFER bAll, iSkip, piPageSize, INPUT-OUTPUT iSeen, INPUT-OUTPUT iTaken, OUTPUT lStop, INPUT-OUTPUT plHasMore ).
                        IF lStop THEN LEAVE.
                    END.
            END.
            WHEN "naam":u THEN
            DO:
                IF lDesc THEN
                    FOR EACH bAll NO-LOCK BY bAll.naam DESCENDING BY bAll.ordnr DESCENDING:
                        EmitRow( BUFFER bAll, iSkip, piPageSize, INPUT-OUTPUT iSeen, INPUT-OUTPUT iTaken, OUTPUT lStop, INPUT-OUTPUT plHasMore ).
                        IF lStop THEN LEAVE.
                    END.
                ELSE
                    FOR EACH bAll NO-LOCK BY bAll.naam BY bAll.ordnr:
                        EmitRow( BUFFER bAll, iSkip, piPageSize, INPUT-OUTPUT iSeen, INPUT-OUTPUT iTaken, OUTPUT lStop, INPUT-OUTPUT plHasMore ).
                        IF lStop THEN LEAVE.
                    END.
            END.
            WHEN "stempel":u THEN
            DO:
                IF lDesc THEN
                    FOR EACH bAll NO-LOCK BY bAll.stempel DESCENDING BY bAll.ordnr DESCENDING:
                        EmitRow( BUFFER bAll, iSkip, piPageSize, INPUT-OUTPUT iSeen, INPUT-OUTPUT iTaken, OUTPUT lStop, INPUT-OUTPUT plHasMore ).
                        IF lStop THEN LEAVE.
                    END.
                ELSE
                    FOR EACH bAll NO-LOCK BY bAll.stempel BY bAll.ordnr:
                        EmitRow( BUFFER bAll, iSkip, piPageSize, INPUT-OUTPUT iSeen, INPUT-OUTPUT iTaken, OUTPUT lStop, INPUT-OUTPUT plHasMore ).
                        IF lStop THEN LEAVE.
                    END.
            END.
            OTHERWISE
            DO:
                IF lDesc THEN
                    FOR EACH bAll NO-LOCK BY bAll.ordnr DESCENDING:
                        EmitRow( BUFFER bAll, iSkip, piPageSize, INPUT-OUTPUT iSeen, INPUT-OUTPUT iTaken, OUTPUT lStop, INPUT-OUTPUT plHasMore ).
                        IF lStop THEN LEAVE.
                    END.
                ELSE
                    FOR EACH bAll NO-LOCK BY bAll.ordnr:
                        EmitRow( BUFFER bAll, iSkip, piPageSize, INPUT-OUTPUT iSeen, INPUT-OUTPUT iTaken, OUTPUT lStop, INPUT-OUTPUT plHasMore ).
                        IF lStop THEN LEAVE.
                    END.
            END.
        END CASE.

        RETURN TEMP-TABLE ttBestelorder:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Returns a single order by ordnr, or an empty ttBestelorder
                 if it doesn't exist (the WebHandler turns that into a 404).
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE GetBestelorder( INPUT piOrdnr AS INTEGER ):

        EMPTY TEMP-TABLE ttBestelorder.

        FIND FIRST bBestelorder NO-LOCK WHERE bBestelorder.ordnr EQ piOrdnr NO-ERROR.

        IF AVAILABLE bBestelorder THEN
        DO:
            CREATE ttBestelorder.
            CopyToTt( BUFFER bBestelorder, BUFFER ttBestelorder ).
        END.

        RETURN TEMP-TABLE ttBestelorder:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Creates a new open (stempel = "O") supplier purchase order
                 with optional initial lines. Gated by BESTELORDER_WRITES_ENABLED.
                 Allocates ordnr via FIND LAST order USE-INDEX order-x1
                 EXCLUSIVE-LOCK NO-WAIT (+ 1). Does NOT confirm/process the
                 order (O -> V stays off until DB-03 is resolved).
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE CreateBestelorder( INPUT poBody AS JsonObject, OUTPUT phLines AS HANDLE ):

        DEFINE VARIABLE iLevnr      AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iNewOrdnr   AS INTEGER    NO-UNDO.
        DEFINE VARIABLE dDatum      AS DATE       NO-UNDO.
        DEFINE VARIABLE dLevDatum   AS DATE       NO-UNDO.
        DEFINE VARIABLE dKorting    AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE oLines      AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oLine       AS JsonObject NO-UNDO.
        DEFINE VARIABLE iIdx        AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iLijnnr     AS INTEGER    NO-UNDO.
        DEFINE VARIABLE cArtnr      AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE cOmschr     AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE dAantal     AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dVprijs     AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dLineKort   AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE dLineBedrag AS DECIMAL    NO-UNDO.
        DEFINE VARIABLE cBtwKode    AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE dLineLevDat AS DATE       NO-UNDO.
        DEFINE VARIABLE iBonnr      AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iBlijnnr    AS INTEGER    NO-UNDO.
        DEFINE VARIABLE iVolgnr     AS INTEGER    NO-UNDO.
        DEFINE VARIABLE cLineOpm    AS CHARACTER  NO-UNDO.
        DEFINE VARIABLE lLineHold   AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE dBrutoTotal AS DECIMAL    NO-UNDO.

        RequireWritesEnabled().

        IF NOT poBody:Has("levnr":u) OR poBody:IsNull("levnr":u) THEN
            UNDO, THROW NEW Progress.Lang.AppError("levnr is verplicht":u, 400).

        iLevnr = poBody:GetInteger("levnr":u).
        IF iLevnr LE 0 THEN
            UNDO, THROW NEW Progress.Lang.AppError("levnr moet groter zijn dan 0":u, 400).

        FIND FIRST lever NO-LOCK WHERE lever.levnr EQ iLevnr NO-ERROR.
        IF NOT AVAILABLE lever THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Leverancier &1 niet gevonden":u, iLevnr), 404).

        dKorting = 0.
        IF poBody:Has("korting":u) AND NOT poBody:IsNull("korting":u) THEN
        DO:
            dKorting = poBody:GetDecimal("korting":u).
            IF dKorting LT 0 OR dKorting GT 100 THEN
                UNDO, THROW NEW Progress.Lang.AppError("korting moet tussen 0 en 100 liggen":u, 400).
        END.

        IF poBody:Has("lines":u) AND NOT poBody:IsNull("lines":u) THEN
        DO:
            oLines = poBody:GetJsonArray("lines":u).
            DO iIdx = 1 TO oLines:Length:
                oLine = oLines:GetJsonObject(iIdx).
                IF NOT oLine:Has("artnr":u) OR oLine:IsNull("artnr":u) OR TRIM(oLine:GetCharacter("artnr":u)) EQ "":u THEN
                    UNDO, THROW NEW Progress.Lang.AppError(
                        SUBSTITUTE("Lijn &1: artnr is verplicht":u, iIdx), 400).

                cArtnr = TRIM(oLine:GetCharacter("artnr":u)).
                FIND FIRST artikel NO-LOCK WHERE artikel.artnr EQ cArtnr NO-ERROR.
                IF NOT AVAILABLE artikel THEN
                    UNDO, THROW NEW Progress.Lang.AppError(
                        SUBSTITUTE("Lijn &1: artikel &2 niet gevonden":u, iIdx, cArtnr), 404).

                IF NOT oLine:Has("aantal":u) OR oLine:IsNull("aantal":u) OR oLine:GetDecimal("aantal":u) LE 0 THEN
                    UNDO, THROW NEW Progress.Lang.AppError(
                        SUBSTITUTE("Lijn &1: aantal moet groter zijn dan 0":u, iIdx), 400).

                IF oLine:Has("vprijs":u) AND NOT oLine:IsNull("vprijs":u) AND oLine:GetDecimal("vprijs":u) LT 0 THEN
                    UNDO, THROW NEW Progress.Lang.AppError(
                        SUBSTITUTE("Lijn &1: vprijs mag niet negatief zijn":u, iIdx), 400).

                IF oLine:Has("korting":u) AND NOT oLine:IsNull("korting":u) THEN
                DO:
                    dLineKort = oLine:GetDecimal("korting":u).
                    IF dLineKort LT 0 OR dLineKort GT 100 THEN
                        UNDO, THROW NEW Progress.Lang.AppError(
                            SUBSTITUTE("Lijn &1: korting moet tussen 0 en 100 liggen":u, iIdx), 400).
                END.
            END.
        END.

        dDatum = TODAY.
        IF poBody:Has("datum":u) AND NOT poBody:IsNull("datum":u) THEN
            dDatum = poBody:GetDate("datum":u).

        dLevDatum = ?.
        IF poBody:Has("levDatum":u) AND NOT poBody:IsNull("levDatum":u) THEN
            dLevDatum = poBody:GetDate("levDatum":u).

        EMPTY TEMP-TABLE ttBestelorder.
        EMPTY TEMP-TABLE ttCreatedLijn.

        DO TRANSACTION:
            FIND FIRST lever NO-LOCK WHERE lever.levnr EQ iLevnr NO-ERROR.
            IF NOT AVAILABLE lever THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Leverancier &1 niet gevonden":u, iLevnr), 404).

            FIND LAST bBestelorder USE-INDEX order-x1 EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    "Bestelorder-nummering is in gebruik door een andere gebruiker":u, 409).

            iNewOrdnr = (IF AVAILABLE bBestelorder THEN bBestelorder.ordnr ELSE 0) + 1.

            CREATE bBestelorder.
            ASSIGN
                bBestelorder.ordnr      = iNewOrdnr
                bBestelorder.stempel    = "O":u
                bBestelorder.volgnr     = 0
                bBestelorder.datum      = dDatum
                bBestelorder.lev-dat    = dLevDatum
                bBestelorder.levnr      = iLevnr
                bBestelorder.naam       = lever.naam
                bBestelorder.naam1      = lever.naam1
                bBestelorder.adres      = lever.adres
                bBestelorder.postnr     = lever.postnr
                bBestelorder.stad       = lever.stad
                bBestelorder.taal       = lever.taal
                bBestelorder.land       = lever.land
                bBestelorder.munt       = lever.munt
                bBestelorder.btw-reg    = lever.btw-reg
                bBestelorder.btw-nr     = lever.btw-nr
                bBestelorder.transport  = lever.transport
                bBestelorder.condities  = lever.condities
                bBestelorder.korting    = dKorting
                bBestelorder.geparkeerd = (IF poBody:Has("geparkeerd":u) AND NOT poBody:IsNull("geparkeerd":u) THEN poBody:GetLogical("geparkeerd":u) ELSE FALSE)
                bBestelorder.u-ref      = (IF poBody:Has("uRef":u) AND NOT poBody:IsNull("uRef":u) THEN poBody:GetCharacter("uRef":u) ELSE "":u)
                bBestelorder.opm        = (IF poBody:Has("opm":u) AND NOT poBody:IsNull("opm":u) THEN poBody:GetCharacter("opm":u) ELSE "":u)
                bBestelorder.tekst      = (IF poBody:Has("tekst":u) AND NOT poBody:IsNull("tekst":u) THEN poBody:GetCharacter("tekst":u) ELSE "":u)
                bBestelorder.b-bedrag   = 0
                bBestelorder.n-bedrag   = 0
                .

            dBrutoTotal = 0.
            IF VALID-OBJECT(oLines) THEN
            DO:
                iLijnnr = 0.
                DO iIdx = 1 TO oLines:Length:
                    oLine   = oLines:GetJsonObject(iIdx).
                    iLijnnr = iLijnnr + 1000.

                    cArtnr      = TRIM(oLine:GetCharacter("artnr":u)).
                    dAantal     = oLine:GetDecimal("aantal":u).
                    dVprijs     = (IF oLine:Has("vprijs":u) AND NOT oLine:IsNull("vprijs":u) THEN oLine:GetDecimal("vprijs":u) ELSE 0).
                    dLineKort   = (IF oLine:Has("korting":u) AND NOT oLine:IsNull("korting":u) THEN oLine:GetDecimal("korting":u) ELSE 0).
                    dLineBedrag = dAantal * dVprijs * (1 - (dLineKort / 100)).
                    cBtwKode    = (IF oLine:Has("btwKode":u) AND NOT oLine:IsNull("btwKode":u) THEN oLine:GetCharacter("btwKode":u) ELSE "":u).
                    dLineLevDat = (IF oLine:Has("levDatum":u) AND NOT oLine:IsNull("levDatum":u) THEN oLine:GetDate("levDatum":u) ELSE dLevDatum).
                    iBonnr      = (IF oLine:Has("bonnr":u) AND NOT oLine:IsNull("bonnr":u) THEN oLine:GetInteger("bonnr":u) ELSE 0).
                    iBlijnnr    = (IF oLine:Has("blijnnr":u) AND NOT oLine:IsNull("blijnnr":u) THEN oLine:GetInteger("blijnnr":u) ELSE 0).
                    iVolgnr     = (IF oLine:Has("volgnr":u) AND NOT oLine:IsNull("volgnr":u) THEN oLine:GetInteger("volgnr":u) ELSE 0).
                    cLineOpm    = (IF oLine:Has("opm":u) AND NOT oLine:IsNull("opm":u) THEN oLine:GetCharacter("opm":u) ELSE "":u).
                    lLineHold   = (IF oLine:Has("hold":u) AND NOT oLine:IsNull("hold":u) THEN oLine:GetLogical("hold":u) ELSE FALSE).

                    IF oLine:Has("omschrijving":u) AND NOT oLine:IsNull("omschrijving":u) AND oLine:GetCharacter("omschrijving":u) NE "":u THEN
                        cOmschr = oLine:GetCharacter("omschrijving":u).
                    ELSE
                    DO:
                        FIND FIRST artikel NO-LOCK WHERE artikel.artnr EQ cArtnr NO-ERROR.
                        cOmschr = (IF AVAILABLE artikel THEN artikel.omschr-n ELSE "":u).
                    END.

                    ValidateOpenBalance(iBonnr, iBlijnnr, iVolgnr, cArtnr, dAantal).

                    CREATE ordlijn.
                    ASSIGN
                        ordlijn.ordnr      = iNewOrdnr
                        ordlijn.lijnnr     = iLijnnr
                        ordlijn.stempel    = "O":u
                        ordlijn.artnr      = cArtnr
                        ordlijn.omschr     = cOmschr
                        ordlijn.aantal     = dAantal
                        ordlijn.te-leveren = dAantal
                        ordlijn.vprijs     = dVprijs
                        ordlijn.korting    = dLineKort
                        ordlijn.btw-kode   = cBtwKode
                        ordlijn.bedrag     = dLineBedrag
                        ordlijn.levnr      = iLevnr
                        ordlijn.lev-dat    = dLineLevDat
                        ordlijn.bonnr      = iBonnr
                        ordlijn.blijnnr    = iBlijnnr
                        ordlijn.volgnr     = iVolgnr
                        ordlijn.opm        = cLineOpm
                        ordlijn.hold       = lLineHold
                        .

                    AdjustLinkedBesteld(iBonnr, iBlijnnr, iVolgnr, cArtnr, dAantal).
                    dBrutoTotal = dBrutoTotal + dLineBedrag.

                    CREATE ttCreatedLijn.
                    ASSIGN
                        ttCreatedLijn.ordnr        = ordlijn.ordnr
                        ttCreatedLijn.lijnnr       = ordlijn.lijnnr
                        ttCreatedLijn.artnr        = ordlijn.artnr
                        ttCreatedLijn.omschrijving = ordlijn.omschr
                        ttCreatedLijn.aantal       = ordlijn.aantal
                        ttCreatedLijn.teLeveren    = ordlijn.te-leveren
                        ttCreatedLijn.vprijs       = ordlijn.vprijs
                        ttCreatedLijn.korting      = ordlijn.korting
                        ttCreatedLijn.btwKode      = ordlijn.btw-kode
                        ttCreatedLijn.bedrag       = ordlijn.bedrag
                        ttCreatedLijn.stempel      = ordlijn.stempel
                        ttCreatedLijn.levnr        = ordlijn.levnr
                        ttCreatedLijn.levDatum     = ordlijn.lev-dat
                        ttCreatedLijn.gewijzigd    = ordlijn.gewijzigd
                        ttCreatedLijn.speciaal     = ordlijn.speciaal
                        ttCreatedLijn.hold         = ordlijn.hold
                        ttCreatedLijn.bonnr        = ordlijn.bonnr
                        ttCreatedLijn.blijnnr      = ordlijn.blijnnr
                        ttCreatedLijn.volgnr       = ordlijn.volgnr
                        ttCreatedLijn.prodVolgnr   = ordlijn.prod_volgnr
                        ttCreatedLijn.opm          = ordlijn.opm
                        .
                END.

                ASSIGN
                    bBestelorder.b-bedrag = dBrutoTotal
                    bBestelorder.n-bedrag = dBrutoTotal * (1 - (bBestelorder.korting / 100))
                    .
            END.

            CREATE ttBestelorder.
            CopyToTt( BUFFER bBestelorder, BUFFER ttBestelorder ).
        END.

        phLines = TEMP-TABLE ttCreatedLijn:HANDLE.
        RETURN TEMP-TABLE ttBestelorder:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Updates an existing purchase order header.
                 - On stempel "D": rejected (409).
                 - On stempel "V" or "B": only direct metadata (`uRef`,
                   `opm`, `tekst`) may be changed (per Order.w B-REF /
                   B-INTERN). Changing `datum`, `levDatum`, `geparkeerd` or
                   `korting` requires stempel "O" (409 otherwise).
                 - On stempel "O": when `levDatum` changes, non-D lines
                   whose `lev-dat` is unknown (?) or equals the old header
                   `lev-dat` are shifted to the new header `levDatum`
                   (per Order.w:3401-3534).
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE UpdateBestelorder( INPUT piOrdnr AS INTEGER, INPUT poBody AS JsonObject ):

        DEFINE VARIABLE lHasOpenOnlyFields AS LOGICAL NO-UNDO.
        DEFINE VARIABLE dOldLevDatum       AS DATE    NO-UNDO.
        DEFINE VARIABLE dNewLevDatum       AS DATE    NO-UNDO.
        DEFINE VARIABLE lLevDatumChanged   AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lPropagate         AS LOGICAL NO-UNDO.
        DEFINE VARIABLE dKorting           AS DECIMAL NO-UNDO.

        RequireWritesEnabled().

        IF poBody:Has("stempel":u) THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                "stempel kan niet rechtstreeks gewijzigd worden; gebruik /annuleer voor annulatie":u, 400).

        IF poBody:Has("korting":u) AND NOT poBody:IsNull("korting":u) THEN
        DO:
            dKorting = poBody:GetDecimal("korting":u).
            IF dKorting LT 0 OR dKorting GT 100 THEN
                UNDO, THROW NEW Progress.Lang.AppError("korting moet tussen 0 en 100 liggen":u, 400).
        END.

        lHasOpenOnlyFields = poBody:Has("datum":u)
                          OR poBody:Has("levDatum":u)
                          OR poBody:Has("geparkeerd":u)
                          OR poBody:Has("korting":u).

        lPropagate = poBody:Has("propagateLevDatum":u)
                 AND NOT poBody:IsNull("propagateLevDatum":u)
                 AND poBody:GetLogical("propagateLevDatum":u).

        EMPTY TEMP-TABLE ttBestelorder.
        EMPTY TEMP-TABLE ttLijnKey.

        DO TRANSACTION:
            FIND FIRST bBestelorder WHERE bBestelorder.ordnr EQ piOrdnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 is in gebruik door een andere gebruiker":u, piOrdnr), 409).
            IF NOT AVAILABLE bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 niet gevonden":u, piOrdnr), 404).

            IF bBestelorder.stempel EQ "D":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 is gesloten (stempel D) en kan niet gewijzigd worden":u, piOrdnr), 409).

            IF lHasOpenOnlyFields AND bBestelorder.stempel NE "O":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 heeft stempel &2; enkel referentie, opmerking en interne tekst zijn aanpasbaar":u,
                        piOrdnr, bBestelorder.stempel), 409).

            IF poBody:Has("uRef":u) THEN
                bBestelorder.u-ref = (IF poBody:IsNull("uRef":u) THEN "":u ELSE poBody:GetCharacter("uRef":u)).
            IF poBody:Has("opm":u) THEN
                bBestelorder.opm = (IF poBody:IsNull("opm":u) THEN "":u ELSE poBody:GetCharacter("opm":u)).
            IF poBody:Has("tekst":u) THEN
                bBestelorder.tekst = (IF poBody:IsNull("tekst":u) THEN "":u ELSE poBody:GetCharacter("tekst":u)).

            IF bBestelorder.stempel EQ "O":u THEN
            DO:
                IF poBody:Has("datum":u) AND NOT poBody:IsNull("datum":u) THEN
                    bBestelorder.datum = poBody:GetDate("datum":u).
                IF poBody:Has("geparkeerd":u) AND NOT poBody:IsNull("geparkeerd":u) THEN
                    bBestelorder.geparkeerd = poBody:GetLogical("geparkeerd":u).
                IF poBody:Has("korting":u) AND NOT poBody:IsNull("korting":u) THEN
                    ASSIGN
                        bBestelorder.korting  = dKorting
                        bBestelorder.n-bedrag = bBestelorder.b-bedrag * (1 - (dKorting / 100))
                        .

                IF poBody:Has("levDatum":u) THEN
                DO:
                    dOldLevDatum     = bBestelorder.lev-dat.
                    dNewLevDatum     = (IF poBody:IsNull("levDatum":u) THEN ? ELSE poBody:GetDate("levDatum":u)).
                    lLevDatumChanged = (dOldLevDatum NE dNewLevDatum).
                    bBestelorder.lev-dat = dNewLevDatum.

                    IF lLevDatumChanged AND lPropagate THEN
                    DO:
                        FOR EACH ordlijn NO-LOCK
                            WHERE ordlijn.ordnr   EQ piOrdnr
                              AND ordlijn.stempel NE "D":u
                              AND ordlijn.lev-dat EQ dOldLevDatum:
                            CREATE ttLijnKey.
                            ttLijnKey.lijnnr = ordlijn.lijnnr.
                        END.

                        FOR EACH ttLijnKey NO-LOCK:
                            FIND FIRST ordlijn
                                WHERE ordlijn.ordnr  EQ piOrdnr
                                  AND ordlijn.lijnnr EQ ttLijnKey.lijnnr
                                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                            IF LOCKED ordlijn THEN
                                UNDO, THROW NEW Progress.Lang.AppError(
                                    SUBSTITUTE("Orderlijn &1/&2 is in gebruik door een andere gebruiker":u,
                                        piOrdnr, ttLijnKey.lijnnr), 409).
                            IF AVAILABLE ordlijn AND ordlijn.stempel NE "D":u THEN
                                ordlijn.lev-dat = dNewLevDatum.
                        END.
                    END.
                END.
            END.

            CREATE ttBestelorder.
            CopyToTt( BUFFER bBestelorder, BUFFER ttBestelorder ).
        END.

        RETURN TEMP-TABLE ttBestelorder:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Cancels a purchase order (open "O" or active/backorder
                 "V"/"B" — BO action from Order.w:4240-4559).
                 - Sets header stempel = "D" and all non-D lines to
                   stempel = "D", te-leveren = 0.
                 - Decrements linked bonlijn/bonlijn_productie.besteld
                   by each line's remaining te-leveren (clamped >= 0).
                 - For V/B orders: also decrements artikel.besteld-lv
                   (for non-composite stock articles) and lever.besteld
                   (converted via munt). Refuses V/B orders with swExtern
                   lines (409) because external loss vs. return requires
                   an explicit business decision (contract Open Vraag #4).
                 - Optionally records remark in order-annulatie(ordnr, TODAY).
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE AnnuleerBestelorder( INPUT piOrdnr AS INTEGER, INPUT poBody AS JsonObject ):

        DEFINE VARIABLE cOldStempel AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dNetTotal   AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dLineRest   AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dLeverDelta AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE cOpm        AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lRecordHist AS LOGICAL   NO-UNDO.

        RequireWritesEnabled().

        cOpm = "":u.
        IF VALID-OBJECT(poBody) THEN
        DO:
            IF poBody:Has("reden":u) AND NOT poBody:IsNull("reden":u) THEN
                cOpm = TRIM(poBody:GetCharacter("reden":u)).
            ELSE IF poBody:Has("opm":u) AND NOT poBody:IsNull("opm":u) THEN
                cOpm = TRIM(poBody:GetCharacter("opm":u)).
        END.

        EMPTY TEMP-TABLE ttBestelorder.
        EMPTY TEMP-TABLE ttLijnKey.

        DO TRANSACTION:
            FIND FIRST bBestelorder WHERE bBestelorder.ordnr EQ piOrdnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 is in gebruik door een andere gebruiker":u, piOrdnr), 409).
            IF NOT AVAILABLE bBestelorder THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 niet gevonden":u, piOrdnr), 404).

            IF bBestelorder.stempel EQ "D":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bestelorder &1 is al gesloten (stempel D)":u, piOrdnr), 409).

            cOldStempel = bBestelorder.stempel.

            IF cOldStempel NE "O":u AND CAN-FIND(FIRST ordlijn NO-LOCK
                WHERE ordlijn.ordnr    EQ piOrdnr
                  AND ordlijn.stempel  NE "D":u
                  AND ordlijn.swExtern EQ TRUE) THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    "Backorder met externe bewerking/transit kan niet automatisch geannuleerd worden (verlies vs. terugboeking vereist expliciete keuze)":u,
                    409).

            FOR EACH ordlijn NO-LOCK
                WHERE ordlijn.ordnr   EQ piOrdnr
                  AND ordlijn.stempel NE "D":u:
                CREATE ttLijnKey.
                ttLijnKey.lijnnr = ordlijn.lijnnr.
            END.

            bBestelorder.stempel = "D":u.
            dNetTotal   = 0.
            lRecordHist = (cOldStempel NE "O":u OR bBestelorder.volgnr GT 0).

            IF lRecordHist OR cOpm NE "":u THEN
            DO:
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
                IF cOpm NE "":u THEN
                    bAnnulatie.opm = cOpm.
            END.

            FOR EACH ttLijnKey NO-LOCK:
                FIND FIRST ordlijn
                    WHERE ordlijn.ordnr  EQ piOrdnr
                      AND ordlijn.lijnnr EQ ttLijnKey.lijnnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED ordlijn THEN
                    UNDO, THROW NEW Progress.Lang.AppError(
                        SUBSTITUTE("Orderlijn &1/&2 is in gebruik door een andere gebruiker":u,
                            piOrdnr, ttLijnKey.lijnnr), 409).
                IF NOT AVAILABLE ordlijn OR ordlijn.stempel EQ "D":u THEN
                    NEXT.

                dLineRest = ordlijn.te-leveren.

                IF cOldStempel NE "O":u THEN
                DO:
                    dNetTotal = dNetTotal + (dLineRest * (ordlijn.vprijs * (1 - (ordlijn.korting / 100)))).

                    FIND FIRST artikel WHERE artikel.artnr EQ ordlijn.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED artikel THEN
                        UNDO, THROW NEW Progress.Lang.AppError(
                            SUBSTITUTE("Artikel &1 is in gebruik door een andere gebruiker":u, ordlijn.artnr), 409).
                    IF AVAILABLE artikel AND artikel.stock AND NOT artikel.soort THEN
                        artikel.besteld-lv = MAXIMUM(0, artikel.besteld-lv - dLineRest).
                END.

                AdjustLinkedBesteld(ordlijn.bonnr, ordlijn.blijnnr, ordlijn.volgnr, ordlijn.artnr, - dLineRest).

                IF lRecordHist AND dLineRest GT 0 THEN
                DO:
                    FIND FIRST bAnnulijn
                        WHERE bAnnulijn.ordnr  EQ piOrdnr
                          AND bAnnulijn.datum  EQ TODAY
                          AND bAnnulijn.lijnnr EQ ordlijn.lijnnr
                        EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED bAnnulijn THEN
                        UNDO, THROW NEW Progress.Lang.AppError(
                            SUBSTITUTE("Annulatielijn &1/&2 is in gebruik door een andere gebruiker":u,
                                piOrdnr, ordlijn.lijnnr), 409).
                    IF NOT AVAILABLE bAnnulijn THEN
                    DO:
                        CREATE bAnnulijn.
                        ASSIGN
                            bAnnulijn.ordnr   = piOrdnr
                            bAnnulijn.datum   = TODAY
                            bAnnulijn.lijnnr  = ordlijn.lijnnr
                            bAnnulijn.artnr   = ordlijn.artnr
                            bAnnulijn.omschr  = ordlijn.omschr
                            bAnnulijn.bonnr   = ordlijn.bonnr
                            bAnnulijn.blijnnr = ordlijn.blijnnr
                            bAnnulijn.volgnr  = ordlijn.volgnr
                            .
                    END.
                    bAnnulijn.aantal = bAnnulijn.aantal + dLineRest.
                END.

                ASSIGN
                    ordlijn.te-leveren = 0
                    ordlijn.stempel    = "D":u
                    .
            END.

            IF cOldStempel NE "O":u AND dNetTotal NE 0 THEN
            DO:
                FIND FIRST lever WHERE lever.levnr EQ bBestelorder.levnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED lever THEN
                    UNDO, THROW NEW Progress.Lang.AppError(
                        SUBSTITUTE("Leverancier &1 is in gebruik door een andere gebruiker":u, bBestelorder.levnr), 409).
                IF AVAILABLE lever THEN
                DO:
                    dLeverDelta   = ConvertToOrderCurrency(dNetTotal, bBestelorder.munt).
                    lever.besteld = lever.besteld - dLeverDelta.
                END.
            END.

            CREATE ttBestelorder.
            CopyToTt( BUFFER bBestelorder, BUFFER ttBestelorder ).
        END.

        RETURN TEMP-TABLE ttBestelorder:HANDLE.

    END METHOD.

END CLASS.
