/*------------------------------------------------------------------------
    File        : OfflijnBE.cls
    Purpose     : Business Entity for the "offlijn" (quote line) table -
                  owns full CRUD access for a curated core subset of fields
                  (identification, article, quantities, pricing, status).
                  `offlijn` is a child of `offerte` (linked via offnr+versie)
                  - every method here always operates within the scope of a
                  single offnr+versie. The `offlijn` table has ~60 fields in
                  total; only the subset below is exposed via the API for
                  now.
    Field map (JSON key -> offlijn column):
                  offnr                -> offnr           (PK, immutable, from parent offerte)
                  versie               -> versie           (PK, immutable, from parent offerte)
                  lijnnr               -> lijnnr            (PK, required on create, immutable)
                  groepnr              -> groepnr
                  subgroepnr           -> subgroepnr
                  artnr                -> artnr
                  omschrijving         -> omschr
                  omschrijvingOfferte  -> omschr-off
                  aantal               -> aantal
                  teLeveren            -> te-leveren
                  verkoopprijs         -> vprijs
                  brutoVerkoopprijs    -> bprijs
                  korting              -> korting
                  btwKode              -> btw-kode
                  bedrag               -> bedrag
                  bruto                -> bruto
                  aankoopprijs         -> aprijs
                  opm                  -> opm
                  bestellen            -> bestellen
                  blokkeren            -> blokkeren
                  subtotaal            -> subtotaal
                  kolomtitel           -> kolomtitel
                  infolijn             -> infolijn
    Syntax      : Called from Luna.Web.OfferteHandler (GET/POST/PUT/DELETE
                  /web/offerte/{offnr}/{versie}/lijn and
                  /web/offerte/{offnr}/{versie}/lijn/{lijnnr})
    Description : Owns all DB access for this feature - no direct DB access
                  is allowed from the WebHandler layer. NO-LOCK for reads,
                  EXCLUSIVE-LOCK within a transaction for writes. Callers are
                  expected to have already validated that the parent offerte
                  (offnr+versie) exists - see EnsureOfferteExists.
    Author(s)   : Devin
    Created     : 2026-08-12
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING Progress.Json.JsonError.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.FormPricingBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.OfflijnBE:

    /* Result shape returned to the WebHandler. SERIALIZE-NAME controls the
       JSON array key so list responses read as {"items": [...]}. For
       single-record results (get/create/update) the WebHandler unwraps the
       first (and only) entry of "items" into a plain JSON object. */
    DEFINE TEMP-TABLE ttOfflijn NO-UNDO SERIALIZE-NAME "items":u
        FIELD offnr               AS INTEGER   SERIALIZE-NAME "offnr":u
        FIELD versie              AS INTEGER   SERIALIZE-NAME "versie":u
        FIELD lijnnr              AS INTEGER   SERIALIZE-NAME "lijnnr":u
        FIELD groepnr             AS INTEGER   SERIALIZE-NAME "groepnr":u
        FIELD subgroepnr          AS INTEGER   SERIALIZE-NAME "subgroepnr":u
        FIELD artnr               AS CHARACTER SERIALIZE-NAME "artnr":u
        FIELD omschrijving        AS CHARACTER SERIALIZE-NAME "omschrijving":u
        FIELD omschrijvingOfferte AS CHARACTER SERIALIZE-NAME "omschrijvingOfferte":u
        FIELD aantal              AS DECIMAL   SERIALIZE-NAME "aantal":u
        FIELD teLeveren           AS DECIMAL   SERIALIZE-NAME "teLeveren":u
        FIELD verkoopprijs        AS DECIMAL   SERIALIZE-NAME "verkoopprijs":u
        FIELD brutoVerkoopprijs   AS DECIMAL   SERIALIZE-NAME "brutoVerkoopprijs":u
        FIELD korting             AS DECIMAL   SERIALIZE-NAME "korting":u
        FIELD btwKode             AS CHARACTER SERIALIZE-NAME "btwKode":u
        FIELD bedrag              AS DECIMAL   SERIALIZE-NAME "bedrag":u
        FIELD recupel AS DECIMAL SERIALIZE-NAME "recupel":u
        FIELD totaalRecupel AS DECIMAL SERIALIZE-NAME "totaalRecupel":u
        FIELD meerMin AS DECIMAL SERIALIZE-NAME "meerMin":u
        FIELD variante AS LOGICAL SERIALIZE-NAME "variante":u
        FIELD bruto               AS DECIMAL   SERIALIZE-NAME "bruto":u
        FIELD aankoopprijs        AS DECIMAL   SERIALIZE-NAME "aankoopprijs":u
        FIELD opm                 AS CHARACTER SERIALIZE-NAME "opm":u
        FIELD bestellen           AS LOGICAL   SERIALIZE-NAME "bestellen":u
        FIELD blokkeren           AS LOGICAL   SERIALIZE-NAME "blokkeren":u
        FIELD subtotaal           AS LOGICAL   SERIALIZE-NAME "subtotaal":u
        FIELD kolomtitel          AS LOGICAL   SERIALIZE-NAME "kolomtitel":u
        FIELD infolijn            AS LOGICAL   SERIALIZE-NAME "infolijn":u
        INDEX idx-lijnnr IS PRIMARY offnr versie lijnnr.

    /*------------------------------------------------------------------------------
        Purpose: Throws AppError 404 if the parent offerte (offnr+versie)
                 doesn't exist. Called at the start of every method here so
                 offlijn CRUD never silently operates on/under a
                 non-existent quote.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID EnsureOfferteExists( INPUT piOffnr AS INTEGER, INPUT piVersie AS INTEGER ):

        FIND FIRST offerte NO-LOCK
            WHERE offerte.offnr EQ piOffnr
              AND offerte.versie EQ piVersie NO-ERROR.

        IF NOT AVAILABLE offerte THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Offerte &1/&2 not found":u, piOffnr, piVersie), 404).

    END METHOD.

    METHOD PRIVATE VOID LockPricingOfferte(INPUT piOffnr AS INTEGER, INPUT piVersie AS INTEGER, BUFFER pbOfferte FOR offerte):
        FIND FIRST pbOfferte EXCLUSIVE-LOCK WHERE pbOfferte.offnr EQ piOffnr AND pbOfferte.versie EQ piVersie NO-WAIT NO-ERROR.
        IF LOCKED pbOfferte THEN UNDO, THROW NEW AppError("offerte is in gebruik. Probeer opnieuw.":u, 409).
        IF NOT AVAILABLE pbOfferte THEN UNDO, THROW NEW AppError("Offerte niet gevonden.":u, 404).
    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Sums the member lines of a group. The group's price is stored
                 on its subtotaal line; the member lines keep bedrag 0.
        Notes  : Same line selection as the K4 group total in FormPricingBE.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID GroepSom(
        INPUT  piOffnr   AS INTEGER,
        INPUT  piVersie  AS INTEGER,
        INPUT  piGroepnr AS INTEGER,
        OUTPUT pdVerkoop AS DECIMAL,
        OUTPUT pdAankoop AS DECIMAL ):

        DEFINE BUFFER bLid FOR offlijn.
        DEFINE BUFFER bOfferte FOR offerte.
        DEFINE VARIABLE lK4 AS LOGICAL NO-UNDO.

        /* K4 discounts the subtotaal line, not the members. */
        lK4 = CAN-FIND(FIRST bOfferte WHERE bOfferte.offnr EQ piOffnr
                                        AND bOfferte.versie EQ piVersie
                                        AND bOfferte.type-korting EQ "K4":u).

        FOR EACH bLid NO-LOCK
            WHERE bLid.offnr EQ piOffnr
              AND bLid.versie EQ piVersie
              AND bLid.groepnr EQ piGroepnr:
            IF bLid.subtotaal OR bLid.swStdPrijs OR bLid.variante OR bLid.infolijn
                OR bLid.kolomtitel OR TRIM(bLid.artnr) EQ "K00":u THEN NEXT.
            ASSIGN
                pdVerkoop = pdVerkoop + bLid.aantal * bLid.vprijs
                          * (IF lK4 THEN 1 ELSE 1 - bLid.korting / 100)
                pdAankoop = pdAankoop + bLid.aantal * bLid.aprijs
                .
        END.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Positions and locks the subtotaal line of a group, before a
                 member line changes. Returns TRUE only if its price currently
                 equals the sum of its members.
        Notes  : A subtotaal with a different price was set by hand and must
                 keep that price. A group without exactly one subtotaal line
                 is left alone.
        Errors : AppError code 409 - the subtotaal line is locked.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE LOGICAL SubtotaalVolgtGroep(
        INPUT  piOffnr      AS INTEGER,
        INPUT  piVersie     AS INTEGER,
        INPUT  piGroepnr    AS INTEGER,
        BUFFER pbSubtotaal  FOR offlijn,
        OUTPUT plAankoop    AS LOGICAL ):

        DEFINE VARIABLE dVerkoop AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAankoop AS DECIMAL NO-UNDO.

        IF piGroepnr EQ 0 OR piGroepnr EQ ? THEN RETURN FALSE.

        FIND pbSubtotaal EXCLUSIVE-LOCK
            WHERE pbSubtotaal.offnr EQ piOffnr
              AND pbSubtotaal.versie EQ piVersie
              AND pbSubtotaal.groepnr EQ piGroepnr
              AND pbSubtotaal.subtotaal NO-WAIT NO-ERROR.
        IF LOCKED pbSubtotaal THEN
            UNDO, THROW NEW Progress.Lang.AppError("offlijn is in gebruik. Probeer opnieuw.":u, 409).
        IF NOT AVAILABLE pbSubtotaal THEN RETURN FALSE.

        GroepSom(piOffnr, piVersie, piGroepnr, OUTPUT dVerkoop, OUTPUT dAankoop).
        plAankoop = ROUND(pbSubtotaal.aprijs, 2) EQ ROUND(dAankoop, 2).

        RETURN ROUND(pbSubtotaal.vprijs, 2) EQ ROUND(dVerkoop, 2)
           AND pbSubtotaal.bedrag EQ FormPricingBE:LineAmount(pbSubtotaal.aantal, pbSubtotaal.vprijs,
                   pbSubtotaal.meer_min, pbSubtotaal.korting).

    END METHOD.

    METHOD PRIVATE VOID HerberekenSubtotaal( BUFFER pbSubtotaal FOR offlijn, INPUT plAankoop AS LOGICAL ):

        DEFINE VARIABLE dVerkoop AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAankoop AS DECIMAL NO-UNDO.

        GroepSom(pbSubtotaal.offnr, pbSubtotaal.versie, pbSubtotaal.groepnr,
            OUTPUT dVerkoop, OUTPUT dAankoop).
        pbSubtotaal.vprijs = dVerkoop.
        IF plAankoop THEN pbSubtotaal.aprijs = dAankoop.
        pbSubtotaal.bedrag = FormPricingBE:LineAmount(pbSubtotaal.aantal, pbSubtotaal.vprijs,
            pbSubtotaal.meer_min, pbSubtotaal.korting).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Copies the core subset of fields from an `offlijn` buffer
                 into a ttOfflijn row, for use by every read/write method
                 below.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID CopyToTt( BUFFER pbOfflijn FOR offlijn, BUFFER pbTt FOR ttOfflijn ):

        ASSIGN
            pbTt.offnr               = pbOfflijn.offnr
            pbTt.versie              = pbOfflijn.versie
            pbTt.lijnnr              = pbOfflijn.lijnnr
            pbTt.groepnr             = pbOfflijn.groepnr
            pbTt.subgroepnr          = pbOfflijn.subgroepnr
            pbTt.artnr               = pbOfflijn.artnr
            pbTt.omschrijving        = pbOfflijn.omschr
            pbTt.omschrijvingOfferte = pbOfflijn.omschr-off
            pbTt.aantal              = pbOfflijn.aantal
            pbTt.teLeveren           = pbOfflijn.te-leveren
            pbTt.verkoopprijs        = pbOfflijn.vprijs
            pbTt.brutoVerkoopprijs   = pbOfflijn.bprijs
            pbTt.korting             = pbOfflijn.korting
            pbTt.btwKode             = pbOfflijn.btw-kode
            pbTt.bedrag              = pbOfflijn.bedrag
            pbTt.recupel = pbOfflijn.recupel
            pbTt.totaalRecupel = pbOfflijn.totaal-recupel
            pbTt.meerMin = pbOfflijn.meer_min
            pbTt.variante = pbOfflijn.variante
            pbTt.bruto               = pbOfflijn.bruto
            pbTt.aankoopprijs        = pbOfflijn.aprijs
            pbTt.opm                 = pbOfflijn.opm
            pbTt.bestellen           = pbOfflijn.bestellen
            pbTt.blokkeren           = pbOfflijn.blokkeren
            pbTt.subtotaal           = pbOfflijn.subtotaal
            pbTt.kolomtitel          = pbOfflijn.kolomtitel
            pbTt.infolijn            = pbOfflijn.infolijn
            .

    END METHOD.

    METHOD PUBLIC STATIC CHARACTER ResolveBtwKode( INPUT pcArtnr AS CHARACTER, INPUT pcBtwKode AS CHARACTER ):

        DEFINE BUFFER bArtikel FOR artikel.
        DEFINE BUFFER bBtwKode FOR btw-kode.

        IF pcBtwKode NE ? AND TRIM(pcBtwKode) NE "":u THEN
            RETURN pcBtwKode.

        IF pcArtnr NE ? AND TRIM(pcArtnr) NE "":u THEN
        DO:
            FIND FIRST bArtikel NO-LOCK WHERE bArtikel.artnr EQ pcArtnr NO-ERROR.
            IF AVAILABLE bArtikel AND bArtikel.btw-kode NE ? AND TRIM(bArtikel.btw-kode) NE "":u THEN
                RETURN bArtikel.btw-kode.
        END.

        FIND FIRST bBtwKode NO-LOCK WHERE bBtwKode.standaard NO-ERROR.
        IF AVAILABLE bBtwKode THEN
            RETURN bBtwKode.kode.

        RETURN pcBtwKode.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Applies every field present in the JSON request body onto
                 the given `offlijn` buffer. Fields absent from the body are
                 left untouched except for the delivery quantity on new
                 ordinary lines and the resolved btw-kode.
                 `offnr`/`versie`/`lijnnr` are never touched here - they are
                 set once on create and are immutable.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID ApplyFields( INPUT poBody AS JsonObject, BUFFER pbOfflijn FOR offlijn,
        INPUT plCreate AS LOGICAL ):

        DEFINE VARIABLE cOldArtnr AS CHARACTER NO-UNDO.

        cOldArtnr = pbOfflijn.artnr.

        IF poBody:Has("groepnr":u)             THEN pbOfflijn.groepnr    = poBody:GetInteger("groepnr":u).
        IF poBody:Has("subgroepnr":u)          THEN pbOfflijn.subgroepnr = poBody:GetInteger("subgroepnr":u).
        IF poBody:Has("artnr":u)               THEN pbOfflijn.artnr      = poBody:GetCharacter("artnr":u).
        IF poBody:Has("omschrijving":u)        THEN pbOfflijn.omschr     = poBody:GetCharacter("omschrijving":u).
        IF poBody:Has("omschrijvingOfferte":u) THEN pbOfflijn.omschr-off = poBody:GetCharacter("omschrijvingOfferte":u).
        IF poBody:Has("aantal":u)              THEN pbOfflijn.aantal     = poBody:GetDecimal("aantal":u).
        IF poBody:Has("verkoopprijs":u)         THEN pbOfflijn.vprijs     = poBody:GetDecimal("verkoopprijs":u).
        IF poBody:Has("brutoVerkoopprijs":u)    THEN pbOfflijn.bprijs     = poBody:GetDecimal("brutoVerkoopprijs":u).
        IF poBody:Has("korting":u)              THEN pbOfflijn.korting    = poBody:GetDecimal("korting":u).
        IF poBody:Has("btwKode":u)              THEN pbOfflijn.btw-kode   = poBody:GetCharacter("btwKode":u).
        ELSE IF pbOfflijn.artnr NE cOldArtnr    THEN pbOfflijn.btw-kode   = "":u.
        IF poBody:Has("bedrag":u)               THEN pbOfflijn.bedrag     = poBody:GetDecimal("bedrag":u).
        IF poBody:Has("recupel":u)              THEN pbOfflijn.recupel    = poBody:GetDecimal("recupel":u).
        IF poBody:Has("totaalRecupel":u)        THEN pbOfflijn.totaal-recupel = poBody:GetDecimal("totaalRecupel":u).
        IF poBody:Has("meerMin":u)              THEN pbOfflijn.meer_min   = poBody:GetDecimal("meerMin":u).
        IF poBody:Has("bruto":u)                THEN pbOfflijn.bruto      = poBody:GetDecimal("bruto":u).
        IF poBody:Has("aankoopprijs":u)         THEN pbOfflijn.aprijs     = poBody:GetDecimal("aankoopprijs":u).
        IF poBody:Has("opm":u)                  THEN pbOfflijn.opm        = poBody:GetCharacter("opm":u).
        IF poBody:Has("bestellen":u)            THEN pbOfflijn.bestellen  = poBody:GetLogical("bestellen":u).
        IF poBody:Has("blokkeren":u)             THEN pbOfflijn.blokkeren  = poBody:GetLogical("blokkeren":u).
        IF poBody:Has("subtotaal":u)             THEN pbOfflijn.subtotaal  = poBody:GetLogical("subtotaal":u).
        IF poBody:Has("kolomtitel":u)            THEN pbOfflijn.kolomtitel = poBody:GetLogical("kolomtitel":u).
        IF poBody:Has("infolijn":u)              THEN pbOfflijn.infolijn   = poBody:GetLogical("infolijn":u).

        IF plCreate AND (NOT poBody:Has("teLeveren":u) OR poBody:IsNull("teLeveren":u)) THEN
        DO:
            IF NOT (pbOfflijn.subtotaal OR pbOfflijn.kolomtitel OR pbOfflijn.infolijn) THEN
                pbOfflijn.te-leveren = pbOfflijn.aantal.
        END.
        ELSE IF poBody:Has("teLeveren":u) THEN pbOfflijn.te-leveren = poBody:GetDecimal("teLeveren":u).

        pbOfflijn.btw-kode = ResolveBtwKode(pbOfflijn.artnr, pbOfflijn.btw-kode).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Returns every offlijn row for the given offnr+versie,
                 ordered by lijnnr.
        Notes  : NO-LOCK read-only. Uses the offlijn-x1 (unique) index.
        Errors : AppError code 404 - the parent offnr/versie doesn't exist.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE GetOfflijnen( INPUT piOffnr AS INTEGER, INPUT piVersie AS INTEGER ):

        EnsureOfferteExists( piOffnr, piVersie ).

        EMPTY TEMP-TABLE ttOfflijn.

        FOR EACH offlijn NO-LOCK
            WHERE offlijn.offnr EQ piOffnr
              AND offlijn.versie EQ piVersie
            BY offlijn.lijnnr:

            CREATE ttOfflijn.
            CopyToTt( BUFFER offlijn, BUFFER ttOfflijn ).
        END.

        RETURN TEMP-TABLE ttOfflijn:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Returns a single offlijn by offnr+versie+lijnnr, or an
                 empty ttOfflijn if it doesn't exist (the WebHandler turns
                 that into a 404).
        Errors : AppError code 404 - the parent offnr/versie doesn't exist.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE GetOfflijn( INPUT piOffnr AS INTEGER, INPUT piVersie AS INTEGER, INPUT piLijnnr AS INTEGER ):

        EnsureOfferteExists( piOffnr, piVersie ).

        EMPTY TEMP-TABLE ttOfflijn.

        FIND FIRST offlijn NO-LOCK
            WHERE offlijn.offnr EQ piOffnr
              AND offlijn.versie EQ piVersie
              AND offlijn.lijnnr EQ piLijnnr NO-ERROR.

        IF AVAILABLE offlijn THEN
        DO:
            CREATE ttOfflijn.
            CopyToTt( BUFFER offlijn, BUFFER ttOfflijn ).
        END.

        RETURN TEMP-TABLE ttOfflijn:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Returns TRUE if more than one of subtotaal/kolomtitel/
                 infolijn is TRUE - these three flags are mutually exclusive,
                 a line can be at most one of them.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE LOGICAL HasConflictingFlags(
        INPUT plSubtotaal  AS LOGICAL,
        INPUT plKolomtitel AS LOGICAL,
        INPUT plInfolijn   AS LOGICAL ):

        DEFINE VARIABLE iCount AS INTEGER NO-UNDO.

        IF plSubtotaal  THEN iCount = iCount + 1.
        IF plKolomtitel THEN iCount = iCount + 1.
        IF plInfolijn   THEN iCount = iCount + 1.

        RETURN iCount GT 1.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Creates a new offlijn under the given offnr+versie.
                 - If `lijnnr` is omitted from the body: auto-allocated as
                   MAX(lijnnr for this offnr+versie, default 0) + 10.
                 - If `lijnnr` is provided: today's explicit path - must be a
                   positive integer and must not already exist for that
                   offnr+versie.
                 Also enforces (regardless of lijnnr mode):
                 - at most one of subtotaal/kolomtitel/infolijn may be TRUE.
                 - a subtotaal line requires at least one existing plain line
                   (subtotaal=FALSE AND kolomtitel=FALSE AND infolijn=FALSE)
                   with a smaller lijnnr for this offerte.
        Errors : AppError code 404 - the parent offnr/versie doesn't exist.
                 AppError code 400 - lijnnr invalid (explicit mode); more than
                 one of subtotaal/kolomtitel/infolijn TRUE; or a subtotaal
                 line requested with no preceding plain line to sum.
                 AppError code 409 - (explicit mode) lijnnr already exists
                 for this offerte.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE CreateOfflijn( INPUT piOffnr AS INTEGER, INPUT piVersie AS INTEGER, INPUT poBody AS JsonObject ):

        DEFINE VARIABLE iLijnnr      AS INTEGER NO-UNDO.
        DEFINE VARIABLE lHasLijnnr   AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lSubtotaal   AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lKolomtitel  AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lInfolijn    AS LOGICAL NO-UNDO.
        DEFINE BUFFER bPricingOfferte FOR offerte.
        DEFINE BUFFER bSubtotaal FOR offlijn.
        DEFINE VARIABLE lVolgtGroep AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lAankoop AS LOGICAL NO-UNDO.

        EnsureOfferteExists( piOffnr, piVersie ).

        EMPTY TEMP-TABLE ttOfflijn.

        lHasLijnnr = poBody:Has("lijnnr":u).

        IF lHasLijnnr THEN
        DO:
            iLijnnr = poBody:GetInteger("lijnnr":u) NO-ERROR.
            IF iLijnnr EQ ? OR iLijnnr LE 0 THEN
                UNDO, THROW NEW Progress.Lang.AppError("lijnnr must be a positive integer":u, 400).
        END.

        IF poBody:Has("subtotaal":u)  THEN lSubtotaal  = poBody:GetLogical("subtotaal":u).
        IF poBody:Has("kolomtitel":u) THEN lKolomtitel = poBody:GetLogical("kolomtitel":u).
        IF poBody:Has("infolijn":u)   THEN lInfolijn   = poBody:GetLogical("infolijn":u).

        IF HasConflictingFlags(lSubtotaal, lKolomtitel, lInfolijn) THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                "A line can be at most one of subtotaal/kolomtitel/infolijn":u, 400).

        DO TRANSACTION:
            LockPricingOfferte(piOffnr, piVersie, BUFFER bPricingOfferte).
            IF lHasLijnnr THEN
            DO:
                FIND FIRST offlijn EXCLUSIVE-LOCK
                    WHERE offlijn.offnr EQ piOffnr
                      AND offlijn.versie EQ piVersie
                      AND offlijn.lijnnr EQ iLijnnr NO-WAIT NO-ERROR.
                IF LOCKED offlijn THEN
                    UNDO, THROW NEW Progress.Lang.AppError("offlijn is in gebruik. Probeer opnieuw.":u, 409).
                IF AVAILABLE offlijn THEN
                    UNDO, THROW NEW Progress.Lang.AppError(
                        SUBSTITUTE("Offlijn &1/&2/&3 already exists":u, piOffnr, piVersie, iLijnnr), 409).
            END.
            ELSE
            DO:
                FIND LAST offlijn USE-INDEX offlijn-x1 EXCLUSIVE-LOCK
                    WHERE offlijn.offnr EQ piOffnr
                      AND offlijn.versie EQ piVersie NO-WAIT NO-ERROR.
                IF LOCKED offlijn THEN
                    UNDO, THROW NEW Progress.Lang.AppError("offlijn is in gebruik. Probeer opnieuw.":u, 409).

                iLijnnr = (IF AVAILABLE offlijn THEN offlijn.lijnnr ELSE 0) + 10.
            END.

            IF lSubtotaal THEN
            DO:
                IF NOT CAN-FIND(FIRST offlijn
                    WHERE offlijn.offnr EQ piOffnr
                      AND offlijn.versie EQ piVersie
                      AND offlijn.lijnnr LT iLijnnr
                      AND offlijn.subtotaal EQ FALSE
                      AND offlijn.kolomtitel EQ FALSE
                      AND offlijn.infolijn EQ FALSE) THEN
                    UNDO, THROW NEW Progress.Lang.AppError(
                        "Cannot create a subtotaal line with no preceding lines to sum":u, 400).
            END.

            IF poBody:Has("groepnr":u) AND NOT lSubtotaal THEN
                lVolgtGroep = SubtotaalVolgtGroep(piOffnr, piVersie, poBody:GetInteger("groepnr":u),
                    BUFFER bSubtotaal, OUTPUT lAankoop).

            CREATE offlijn.
            ASSIGN
                offlijn.offnr  = piOffnr
                offlijn.versie = piVersie
                offlijn.lijnnr = iLijnnr
                .

            ApplyFields( INPUT poBody, BUFFER offlijn, INPUT TRUE ).
            IF lVolgtGroep THEN HerberekenSubtotaal(BUFFER bSubtotaal, lAankoop).
            FormPricingBE:RefreshOfferte(BUFFER bPricingOfferte).

            CREATE ttOfflijn.
            CopyToTt( BUFFER offlijn, BUFFER ttOfflijn ).
        END.

        RETURN TEMP-TABLE ttOfflijn:HANDLE.

        CATCH oError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige waarden in het JSON-object.":u, 400).
        END CATCH.
    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Updates an existing offlijn. Only fields present in the JSON
                 body are changed (partial update); `offnr`/`versie`/`lijnnr`
                 are immutable.
        Notes  : Enforces the same subtotaal/kolomtitel/infolijn mutual-
                 exclusivity guard as CreateOfflijn, but computed against the
                 MERGED pre-update-row + body state, since this is a partial
                 update (e.g. an existing row with kolomtitel=TRUE where the
                 body sets subtotaal=TRUE without explicitly clearing
                 kolomtitel is a conflict).
        Errors : AppError code 404 - the parent offnr/versie doesn't exist,
                 or the lijnnr doesn't exist under it.
                 AppError code 400 - the merged state would leave more than
                 one of subtotaal/kolomtitel/infolijn TRUE.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE UpdateOfflijn(
        INPUT piOffnr  AS INTEGER,
        INPUT piVersie AS INTEGER,
        INPUT piLijnnr AS INTEGER,
        INPUT poBody   AS JsonObject ):

        DEFINE BUFFER bPricingOfferte FOR offerte.
        DEFINE BUFFER bSubtotaal FOR offlijn.
        DEFINE VARIABLE lVolgtGroep AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lAankoop AS LOGICAL NO-UNDO.
        DEFINE BUFFER bNieuwSubtotaal FOR offlijn.
        DEFINE VARIABLE lVolgtNieuweGroep AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lNieuweAankoop AS LOGICAL NO-UNDO.
        DEFINE VARIABLE iOudGroepnr AS INTEGER NO-UNDO.
        EnsureOfferteExists( piOffnr, piVersie ).

        EMPTY TEMP-TABLE ttOfflijn.

        DO TRANSACTION:
            LockPricingOfferte(piOffnr, piVersie, BUFFER bPricingOfferte).
            FIND FIRST offlijn EXCLUSIVE-LOCK
                WHERE offlijn.offnr EQ piOffnr
                  AND offlijn.versie EQ piVersie
                  AND offlijn.lijnnr EQ piLijnnr NO-WAIT NO-ERROR.
            IF LOCKED offlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError("offlijn is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE offlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Offlijn &1/&2/&3 not found":u, piOffnr, piVersie, piLijnnr), 404).

            IF NOT offlijn.subtotaal THEN
                lVolgtGroep = SubtotaalVolgtGroep(piOffnr, piVersie, offlijn.groepnr,
                    BUFFER bSubtotaal, OUTPUT lAankoop).

            IF NOT (IF poBody:Has("subtotaal":u) THEN poBody:GetLogical("subtotaal":u) ELSE offlijn.subtotaal)
                AND poBody:Has("groepnr":u)
                AND poBody:GetInteger("groepnr":u) NE offlijn.groepnr THEN
                lVolgtNieuweGroep = SubtotaalVolgtGroep(piOffnr, piVersie, poBody:GetInteger("groepnr":u),
                    BUFFER bNieuwSubtotaal, OUTPUT lNieuweAankoop).

            iOudGroepnr = offlijn.groepnr.
            ApplyFields( INPUT poBody, BUFFER offlijn, INPUT FALSE ).

            IF HasConflictingFlags(offlijn.subtotaal, offlijn.kolomtitel, offlijn.infolijn) THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    "A line can be at most one of subtotaal/kolomtitel/infolijn":u, 400).

            IF poBody:Has("aantal":u) AND NOT offlijn.kolomtitel AND NOT offlijn.infolijn THEN DO:
                IF NOT poBody:Has("bedrag":u) AND (offlijn.groepnr EQ 0 OR offlijn.subtotaal) THEN
                    offlijn.bedrag = FormPricingBE:LineAmount(offlijn.aantal, offlijn.vprijs,
                        offlijn.meer_min, offlijn.korting).
                IF NOT poBody:Has("totaalRecupel":u) THEN
                    offlijn.totaal-recupel = ROUND(offlijn.aantal * offlijn.recupel, 2).
            END.

            /* The amount moves to a subtotaal that follows its group, and back when the line leaves it. */
            IF offlijn.groepnr NE iOudGroepnr AND NOT poBody:Has("bedrag":u)
                AND NOT offlijn.subtotaal AND NOT offlijn.kolomtitel AND NOT offlijn.infolijn THEN
            DO:
                IF lVolgtNieuweGroep THEN offlijn.bedrag = 0.
                ELSE IF lVolgtGroep THEN
                    offlijn.bedrag = FormPricingBE:LineAmount(offlijn.aantal, offlijn.vprijs,
                        offlijn.meer_min, offlijn.korting).
            END.

            IF lVolgtGroep THEN HerberekenSubtotaal(BUFFER bSubtotaal, lAankoop).
            IF lVolgtNieuweGroep THEN HerberekenSubtotaal(BUFFER bNieuwSubtotaal, lNieuweAankoop).
            FormPricingBE:RefreshOfferte(BUFFER bPricingOfferte).
            CREATE ttOfflijn.
            CopyToTt( BUFFER offlijn, BUFFER ttOfflijn ).
        END.

        RETURN TEMP-TABLE ttOfflijn:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Moves the offlijn at {lijnnr} one position "up" or "down" in
                 lijnnr order among the lines of this offnr+versie, by
                 swapping its lijnnr with its immediate neighbor's ("up" =
                 next-smaller lijnnr, "down" = next-larger lijnnr). Nothing
                 else on either row changes. Uses a temporary negative
                 placeholder lijnnr for one of the two rows mid-swap, within
                 one transaction, to avoid a transient unique-index collision
                 on (offnr, versie, lijnnr).
        Notes  : Guard - whichever of the two lines involved in the swap
                 currently has subtotaal = TRUE, if the swap would DECREASE
                 that line's lijnnr, the move is rejected. This single
                 symmetric check covers both "moving the subtotal line
                 itself up" and "moving a normal line down past/above a
                 subtotal line" (both cases decrease the subtotal's lijnnr).
                 Moving a subtotal line DOWN (increasing its lijnnr) is
                 allowed.
        Errors : AppError code 404 - the parent offnr/versie doesn't exist;
                 the target lijnnr doesn't exist; or there is no neighbor in
                 the requested direction.
                 AppError code 400 - pcDirection is neither "up" nor "down";
                 or the swap would move a subtotaal line's lijnnr down
                 (numerically decrease it).
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE ReorderOfflijn(
        INPUT piOffnr     AS INTEGER,
        INPUT piVersie    AS INTEGER,
        INPUT piLijnnr    AS INTEGER,
        INPUT pcDirection AS CHARACTER ):

        DEFINE BUFFER bTarget   FOR offlijn.
        DEFINE BUFFER bNeighbor FOR offlijn.

        DEFINE VARIABLE iTargetLijnnr   AS INTEGER NO-UNDO.
        DEFINE VARIABLE iNeighborLijnnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE lTargetSubtotaal   AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lNeighborSubtotaal AS LOGICAL NO-UNDO.

        EnsureOfferteExists( piOffnr, piVersie ).

        pcDirection = LC(TRIM(pcDirection)).

        IF pcDirection NE "up":u AND pcDirection NE "down":u THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                'direction must be "up" or "down"':u, 400).

        DO TRANSACTION:
            FIND FIRST bTarget EXCLUSIVE-LOCK
                WHERE bTarget.offnr EQ piOffnr
                  AND bTarget.versie EQ piVersie
                  AND bTarget.lijnnr EQ piLijnnr NO-WAIT NO-ERROR.
            IF LOCKED bTarget THEN
                UNDO, THROW NEW Progress.Lang.AppError("offlijn is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bTarget THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Offlijn &1 not found":u, piLijnnr), 404).

            IF pcDirection EQ "up":u THEN
            DO:
                FIND LAST bNeighbor EXCLUSIVE-LOCK
                    WHERE bNeighbor.offnr EQ piOffnr
                      AND bNeighbor.versie EQ piVersie
                      AND bNeighbor.lijnnr LT piLijnnr NO-WAIT NO-ERROR.
                IF LOCKED bNeighbor THEN
                    UNDO, THROW NEW Progress.Lang.AppError("offlijn is in gebruik. Probeer opnieuw.":u, 409).
            END.
            ELSE
            DO:
                FIND FIRST bNeighbor EXCLUSIVE-LOCK
                    WHERE bNeighbor.offnr EQ piOffnr
                      AND bNeighbor.versie EQ piVersie
                      AND bNeighbor.lijnnr GT piLijnnr NO-WAIT NO-ERROR.
                IF LOCKED bNeighbor THEN
                    UNDO, THROW NEW Progress.Lang.AppError("offlijn is in gebruik. Probeer opnieuw.":u, 409).
            END.

            IF NOT AVAILABLE bNeighbor THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    "No line to swap with in that direction":u, 404).

            ASSIGN
                iTargetLijnnr      = bTarget.lijnnr
                iNeighborLijnnr    = bNeighbor.lijnnr
                lTargetSubtotaal   = bTarget.subtotaal
                lNeighborSubtotaal = bNeighbor.subtotaal
                .

            /* Whichever of the two currently has subtotaal = TRUE, its
               lijnnr must not decrease as a result of the swap. */
            IF (lTargetSubtotaal   AND iNeighborLijnnr LT iTargetLijnnr) OR
               (lNeighborSubtotaal AND iTargetLijnnr   LT iNeighborLijnnr) THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    "Cannot move a subtotaal line upward above the lines it sums":u, 400).

            /* Swap via a temporary negative placeholder to avoid a
               transient collision on the (offnr, versie, lijnnr) unique
               index. */
            bTarget.lijnnr   = -1 * iTargetLijnnr.
            bNeighbor.lijnnr = iTargetLijnnr.
            bTarget.lijnnr   = iNeighborLijnnr.
        END.

        RETURN GetOfflijnen( piOffnr, piVersie ).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Deletes an offlijn by offnr+versie+lijnnr.
        Errors : AppError code 404 - the parent offnr/versie doesn't exist,
                 or the lijnnr doesn't exist under it.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC VOID DeleteOfflijn( INPUT piOffnr AS INTEGER, INPUT piVersie AS INTEGER, INPUT piLijnnr AS INTEGER ):

        DEFINE BUFFER bPricingOfferte FOR offerte.
        DEFINE BUFFER bSubtotaal FOR offlijn.
        DEFINE VARIABLE lVolgtGroep AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lAankoop AS LOGICAL NO-UNDO.
        EnsureOfferteExists( piOffnr, piVersie ).

        DO TRANSACTION:
            LockPricingOfferte(piOffnr, piVersie, BUFFER bPricingOfferte).
            FIND FIRST offlijn EXCLUSIVE-LOCK
                WHERE offlijn.offnr EQ piOffnr
                  AND offlijn.versie EQ piVersie
                  AND offlijn.lijnnr EQ piLijnnr NO-WAIT NO-ERROR.
            IF LOCKED offlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError("offlijn is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE offlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Offlijn &1/&2/&3 not found":u, piOffnr, piVersie, piLijnnr), 404).

            IF NOT offlijn.subtotaal THEN
                lVolgtGroep = SubtotaalVolgtGroep(piOffnr, piVersie, offlijn.groepnr,
                    BUFFER bSubtotaal, OUTPUT lAankoop).

            DELETE offlijn.
            IF lVolgtGroep THEN HerberekenSubtotaal(BUFFER bSubtotaal, lAankoop).
            FormPricingBE:RefreshOfferte(BUFFER bPricingOfferte).
        END.

    END METHOD.

END CLASS.
