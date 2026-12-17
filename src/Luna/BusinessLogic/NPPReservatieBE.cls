/*------------------------------------------------------------------------
    File        : NPPReservatieBE.cls
    Purpose     : Business Entity for the NPP "Reservaties" tile.
                  GetQueue  - list of bons (direct mode) or bon/LVB groups
                              (productie mode) that need reservation
                              follow-up, plus deleted reservations.
                  GetDetail - bonlijn rows of one bon (optionally one
                              LVB group) with an effective-reservation status.
                  ProcessScan - validates and explicitly confirms live picks.
                  Read-side reference:
                  \LHDC01\TESTLUNA$\LunaV12\NPP\NPPReservatie.w
                  (vul-bon-direct / vul-bon-productie / vul-bon-reservatie).
    Deviations  : see docs/modules/npp-reservaties.md.
    Errors      : AppError 404 "Bon &1 not found" from GetDetail.
    Author(s)   : Devin
    Created     : 2026-09-18
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Luna.BusinessLogic.ArtlogDocnr.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.NPPReservatieBE:

    DEFINE BUFFER bActionBon FOR bon.
    DEFINE BUFFER bActionLine FOR bonlijn.
    DEFINE BUFFER bActionArticle FOR artikel.
    DEFINE BUFFER bActionLog FOR artlog.

    DEFINE TEMP-TABLE ttQueue NO-UNDO
        FIELD bonnr          AS INTEGER
        FIELD groepnr        AS INTEGER
        FIELD datum          AS DATE
        FIELD levDatum       AS DATE
        FIELD naam           AS CHARACTER
        FIELD plaatsingWijze AS CHARACTER
        FIELD transport      AS CHARACTER
        FIELD stempel        AS CHARACTER
        FIELD lockId         AS CHARACTER
        FIELD dringend       AS LOGICAL INITIAL FALSE
        FIELD swReservatie   AS LOGICAL INITIAL FALSE
        FIELD swProductie    AS LOGICAL INITIAL FALSE
        FIELD swNomaled      AS LOGICAL INITIAL FALSE
        FIELD verwijderd     AS LOGICAL INITIAL FALSE
        FIELD deleteOpm      AS CHARACTER
        INDEX idxKey IS UNIQUE bonnr groepnr.

    DEFINE TEMP-TABLE ttDetail NO-UNDO
        FIELD lijnnr            AS INTEGER
        FIELD groepnr           AS INTEGER
        FIELD artnr             AS CHARACTER
        FIELD scanArtnr         AS CHARACTER
        FIELD omschrijving      AS CHARACTER
        FIELD teLeveren         AS DECIMAL
        FIELD gereserv          AS DECIMAL
        FIELD effectiefGereserv AS DECIMAL
        FIELD swEffectief       AS LOGICAL
        FIELD effectiefStatus   AS CHARACTER
        FIELD kolomtitel        AS LOGICAL
        FIELD infolijn          AS LOGICAL
        FIELD subtotaal         AS LOGICAL
        FIELD variant           AS CHARACTER
        INDEX idxLijn IS PRIMARY lijnnr.

    /* syspara thresholds ("dringend" day counts) - 0 when syspara missing */
    DEFINE PRIVATE VARIABLE iDringReservDirect AS INTEGER NO-UNDO.
    DEFINE PRIVATE VARIABLE iDringReservProd   AS INTEGER NO-UNDO.
    DEFINE PRIVATE VARIABLE iDringSamenDirect  AS INTEGER NO-UNDO.
    DEFINE PRIVATE VARIABLE iDringSamenProd    AS INTEGER NO-UNDO.

    METHOD PRIVATE VOID LoadSyspara():

        ASSIGN
            iDringReservDirect = 0
            iDringReservProd   = 0
            iDringSamenDirect  = 0
            iDringSamenProd    = 0.

        FIND FIRST syspara NO-LOCK NO-ERROR.
        IF AVAILABLE syspara THEN
            ASSIGN
                iDringReservDirect = syspara.dagen_DringendReservDirect
                iDringReservProd   = syspara.dagen_DringendReservProd
                iDringSamenDirect  = syspara.dagen_DringendSamenDirect
                iDringSamenProd    = syspara.dagen_DringendSamenProd.

    END METHOD.

    /* ProductieDatum.i: deadline -> production date (3 days before, minus weekend extra) */
    METHOD PRIVATE DATE ProdDatum( INPUT pdaDeadline AS DATE ):

        DEFINE VARIABLE iExtra AS INTEGER NO-UNDO.

        IF pdaDeadline EQ ? THEN RETURN ?.

        CASE WEEKDAY(pdaDeadline):
            WHEN 5 OR WHEN 6 THEN iExtra = 0.
            WHEN 7 THEN iExtra = 1.
            OTHERWISE iExtra = 2.
        END CASE.

        RETURN pdaDeadline - iExtra - 3.

    END METHOD.

    /* vul-bon-reservatie: creates the live queue row from the bon header */
    METHOD PRIVATE VOID CreateRow( INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER, INPUT pdaLev AS DATE ):

        FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bon THEN RETURN.

        CREATE ttQueue.
        ASSIGN
            ttQueue.bonnr          = piBonnr
            ttQueue.groepnr        = piGroepnr
            ttQueue.datum          = bon.datum
            ttQueue.levDatum       = pdaLev
            ttQueue.naam           = bon.naam
            ttQueue.plaatsingWijze = bon.plaatsing-wijze
            ttQueue.transport      = bon.transport
            ttQueue.stempel        = bon.stempel
            ttQueue.lockId         = bon.LockID
            ttQueue.swReservatie   = TRUE
            .

    END METHOD.

    /* Direct mode: one row per bon */
    METHOD PRIVATE VOID VulDirect( INPUT piFromBon AS INTEGER, INPUT piToBon AS INTEGER,
        INPUT piActionLine AS INTEGER, OUTPUT plEligible AS LOGICAL ):

        DEFINE VARIABLE dProd    AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAantal  AS DECIMAL NO-UNDO.

        plEligible = FALSE.

        /* --- Reservaties --- */
        FOR EACH bonlijn NO-LOCK
            WHERE bonlijn.bonnr GE piFromBon AND bonlijn.bonnr LE piToBon
              AND (bonlijn.stempel EQ "":u OR bonlijn.stempel EQ "O":u OR bonlijn.stempel EQ "B":u)
              AND ((bonlijn.gereserv NE 0 AND bonlijn.gereserv NE bonlijn.effectief-gereserv)
                OR (bonlijn.te-leveren LT 0 AND bonlijn.gereserv EQ 0))
              AND bonlijn.swSikta EQ FALSE,
            FIRST bon OF bonlijn NO-LOCK,
            FIRST artikel NO-LOCK WHERE artikel.artnr EQ bonlijn.artnr AND artikel.stock EQ TRUE
            BREAK BY bonlijn.bonnr BY bonlijn.swLed BY bonlijn.swProductie:

            IF (bonlijn.swProductie EQ FALSE AND bonlijn.swLed EQ FALSE)
                OR (bonlijn.swProductie AND bonlijn.gereserv GT 0) THEN
            DO:
                IF bonlijn.lijnnr EQ piActionLine THEN plEligible = TRUE.
                IF FIRST-OF(bonlijn.bonnr) THEN
                DO:
                    CreateRow(bonlijn.bonnr, 0, bon.lev-dat).
                    FIND FIRST ttQueue WHERE ttQueue.bonnr EQ bonlijn.bonnr AND ttQueue.groepnr EQ 0 NO-ERROR.
                    IF AVAILABLE ttQueue AND (bonlijn.bon-datum + iDringReservDirect) LT TODAY THEN
                        ttQueue.dringend = TRUE.
                END.
            END.

            IF bonlijn.swProductie EQ FALSE AND bonlijn.swLed EQ FALSE AND bonlijn.aantal LT 0 THEN
            DO:
                FIND FIRST ttQueue WHERE ttQueue.bonnr EQ bonlijn.bonnr AND ttQueue.groepnr EQ 0 NO-ERROR.
                IF AVAILABLE ttQueue THEN ttQueue.swNomaled = TRUE.
            END.
        END.

        /* --- Productie samengesteld --- */
        FOR EACH bonlijn NO-LOCK
            WHERE bonlijn.bonnr GE piFromBon AND bonlijn.bonnr LE piToBon
              AND (bonlijn.stempel EQ "":u OR bonlijn.stempel EQ "O":u OR bonlijn.stempel EQ "B":u)
              AND ((bonlijn.gereserv EQ 0 AND (bonlijn.gereserv NE bonlijn.effectief-gereserv OR bonlijn.effectief-gereserv EQ 0))
                OR (bonlijn.te-leveren GT bonlijn.gereserv))
              AND bonlijn.swLed EQ FALSE
              AND bonlijn.swSikta EQ FALSE,
            FIRST bon OF bonlijn NO-LOCK,
            FIRST artikel NO-LOCK WHERE artikel.artnr EQ bonlijn.artnr AND artikel.stock EQ TRUE
            BREAK BY bonlijn.bonnr BY bonlijn.swLed BY bonlijn.swProductie DESCENDING:

            IF bonlijn.swProductie AND bonlijn.swLed EQ FALSE THEN
            DO:
                IF bonlijn.lijnnr EQ piActionLine THEN plEligible = TRUE.
                IF FIRST-OF(bonlijn.bonnr) THEN
                DO:
                    FIND FIRST ttQueue WHERE ttQueue.bonnr EQ bonlijn.bonnr AND ttQueue.groepnr EQ 0 NO-ERROR.
                    IF NOT AVAILABLE ttQueue THEN
                    DO:
                        CreateRow(bonlijn.bonnr, 0, bon.lev-dat).
                        FIND FIRST ttQueue WHERE ttQueue.bonnr EQ bonlijn.bonnr AND ttQueue.groepnr EQ 0 NO-ERROR.
                    END.
                    IF AVAILABLE ttQueue AND (bonlijn.bon-datum + iDringSamenDirect) LT TODAY THEN
                        ttQueue.dringend = TRUE.
                END.
            END.

            /* Enough stock for production? */
            IF bonlijn.swProductie AND bonlijn.swLed EQ FALSE THEN
            DO:
                FIND FIRST ttQueue WHERE ttQueue.bonnr EQ bonlijn.bonnr AND ttQueue.groepnr EQ 0 NO-ERROR.
                IF AVAILABLE ttQueue THEN
                DO:
                    ASSIGN dProd = 99999999 dAantal = 0.
                    FOR EACH artlijn NO-LOCK WHERE artlijn.artnr EQ artikel.artnr:
                        FOR EACH bonlijn_productie NO-LOCK
                            WHERE bonlijn_productie.bonnr   EQ bonlijn.bonnr
                              AND bonlijn_productie.blijnnr EQ bonlijn.lijnnr
                              AND bonlijn_productie.artnr   EQ artlijn.l-artnr:
                            IF artlijn.aantal NE 0 THEN
                                dAantal = TRUNCATE(bonlijn_productie.gereserv / artlijn.aantal, 3).
                        END.
                        IF dAantal LT dProd THEN dProd = dAantal.
                    END.
                    IF dProd LE 0 OR dProd EQ 99999999 THEN
                        ASSIGN ttQueue.swProductie = TRUE dProd = 0.
                    IF dProd NE 0 THEN
                        ttQueue.swReservatie = TRUE.
                END.
            END.
        END.

        IF piActionLine GT 0 THEN RETURN.

        /* --- Verwijderde reservaties (no bonlijn reference here) --- */
        FOR EACH reservatie NO-LOCK WHERE reservatie.sw-delete EQ TRUE
            AND (reservatie.groepnr EQ 0 OR reservatie.swLed EQ FALSE):
            FIND FIRST ttQueue WHERE ttQueue.bonnr EQ reservatie.bonnr AND ttQueue.groepnr EQ 0 NO-ERROR.
            IF NOT AVAILABLE ttQueue THEN
            DO:
                CREATE ttQueue.
                ASSIGN
                    ttQueue.bonnr        = reservatie.bonnr
                    ttQueue.groepnr      = 0
                    ttQueue.datum        = reservatie.datum
                    ttQueue.naam         = reservatie.naam
                    ttQueue.stempel      = "D":u
                    ttQueue.swReservatie = TRUE
                    ttQueue.verwijderd   = TRUE
                    .
            END.
            IF ttQueue.verwijderd AND ttQueue.deleteOpm EQ "":u AND TRIM(reservatie.delete-opm) NE "":u THEN
                ttQueue.deleteOpm = reservatie.delete-opm.
        END.

    END METHOD.

    METHOD PRIVATE LOGICAL MaatBevestigd( INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER ):
        RETURN CAN-FIND(FIRST bon_led WHERE bon_led.bonnr EQ piBonnr AND bon_led.groepnr EQ piGroepnr
            AND bon_led.led_lijn EQ 0 AND bon_led.lijnnr EQ 31 AND bon_led.switch1 EQ TRUE).
    END METHOD.

    /* Productie mode: one row per (bon, LVB groepnr) */
    METHOD PRIVATE VOID VulProductie( INPUT piFromBon AS INTEGER, INPUT piToBon AS INTEGER,
        INPUT piActionLine AS INTEGER, OUTPUT plEligible AS LOGICAL ):

        DEFINE VARIABLE dProd          AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAantal        AS DECIMAL NO-UNDO.
        DEFINE VARIABLE lMaatBevestigd AS LOGICAL NO-UNDO.
        DEFINE VARIABLE daDeadline     AS DATE    NO-UNDO.

        plEligible = FALSE.

        /* --- Reservaties --- */
        FOR EACH bonlijn NO-LOCK
            WHERE bonlijn.bonnr GE piFromBon AND bonlijn.bonnr LE piToBon
              AND (bonlijn.stempel EQ "":u OR bonlijn.stempel EQ "O":u OR bonlijn.stempel EQ "B":u)
              AND ((bonlijn.gereserv NE 0 AND bonlijn.gereserv NE bonlijn.effectief-gereserv)
                OR (bonlijn.te-leveren LT 0 AND bonlijn.gereserv EQ 0))
              AND bonlijn.swSikta EQ FALSE,
            FIRST bon OF bonlijn NO-LOCK,
            FIRST artikel NO-LOCK WHERE artikel.artnr EQ bonlijn.artnr AND artikel.stock EQ TRUE
            BREAK BY bonlijn.bonnr BY bonlijn.groepnr BY bonlijn.swLed DESCENDING BY bonlijn.swProductie:

            IF (FIRST-OF(bonlijn.groepnr) OR bonlijn.lijnnr EQ piActionLine)
                AND bonlijn.swLed AND bonlijn.swProductie EQ FALSE
                AND MaatBevestigd(bonlijn.bonnr, bonlijn.groepnr) THEN
            DO:
                IF bonlijn.lijnnr EQ piActionLine THEN plEligible = TRUE.
                IF FIRST-OF(bonlijn.groepnr) THEN
                DO:
                    FIND FIRST bon_led NO-LOCK
                        WHERE bon_led.bonnr EQ bonlijn.bonnr AND bon_led.groepnr EQ bonlijn.groepnr
                          AND bon_led.led_lijn EQ 0 AND bon_led.lijnnr EQ 30 NO-ERROR.
                    daDeadline = IF AVAILABLE bon_led THEN bon_led.datum ELSE bonlijn.bon-datum.
                    daDeadline = ProdDatum(daDeadline).

                    CreateRow(bonlijn.bonnr, bonlijn.groepnr, daDeadline).
                    FIND FIRST ttQueue WHERE ttQueue.bonnr EQ bonlijn.bonnr AND ttQueue.groepnr EQ bonlijn.groepnr NO-ERROR.
                    IF AVAILABLE ttQueue AND daDeadline NE ? AND (daDeadline + iDringReservProd) LT TODAY THEN
                        ttQueue.dringend = TRUE.
                END.
            END.
        END.

        /* --- Productie samengesteld --- */
        FOR EACH bonlijn NO-LOCK
            WHERE bonlijn.bonnr GE piFromBon AND bonlijn.bonnr LE piToBon
              AND (bonlijn.stempel EQ "":u OR bonlijn.stempel EQ "O":u OR bonlijn.stempel EQ "B":u)
              AND ((bonlijn.gereserv EQ 0 AND (bonlijn.gereserv NE bonlijn.effectief-gereserv OR bonlijn.effectief-gereserv EQ 0))
                OR (bonlijn.te-leveren GT bonlijn.gereserv))
              AND bonlijn.swSikta EQ FALSE,
            FIRST bon OF bonlijn NO-LOCK,
            FIRST artikel NO-LOCK WHERE artikel.artnr EQ bonlijn.artnr AND artikel.stock EQ TRUE
            BREAK BY bonlijn.bonnr BY bonlijn.groepnr BY bonlijn.swLed DESCENDING BY bonlijn.swProductie DESCENDING:

            IF FIRST-OF(bonlijn.groepnr) THEN
            DO:
                lMaatBevestigd = FALSE.
                IF bonlijn.swLed AND bonlijn.swProductie THEN
                DO:
                    lMaatBevestigd = MaatBevestigd(bonlijn.bonnr, bonlijn.groepnr).

                    IF lMaatBevestigd THEN
                    DO:
                        FIND FIRST bon_led NO-LOCK
                            WHERE bon_led.bonnr EQ bonlijn.bonnr AND bon_led.groepnr EQ bonlijn.groepnr
                              AND bon_led.led_lijn EQ 0 AND bon_led.lijnnr EQ 30 NO-ERROR.
                        daDeadline = IF AVAILABLE bon_led THEN bon_led.datum ELSE bonlijn.bon-datum.
                        daDeadline = ProdDatum(daDeadline).

                        FIND FIRST ttQueue WHERE ttQueue.bonnr EQ bonlijn.bonnr AND ttQueue.groepnr EQ bonlijn.groepnr NO-ERROR.
                        IF NOT AVAILABLE ttQueue THEN
                        DO:
                            CreateRow(bonlijn.bonnr, bonlijn.groepnr, daDeadline).
                            FIND FIRST ttQueue WHERE ttQueue.bonnr EQ bonlijn.bonnr AND ttQueue.groepnr EQ bonlijn.groepnr NO-ERROR.
                        END.
                        IF AVAILABLE ttQueue AND daDeadline NE ? AND (daDeadline + iDringSamenProd) LT TODAY THEN
                            ttQueue.dringend = TRUE.
                    END.
                END.
            END.

            /* Enough stock for production? */
            IF lMaatBevestigd AND bonlijn.swLed AND bonlijn.swProductie THEN
            DO:
                IF bonlijn.lijnnr EQ piActionLine THEN plEligible = TRUE.
                FIND FIRST ttQueue WHERE ttQueue.bonnr EQ bonlijn.bonnr AND ttQueue.groepnr EQ bonlijn.groepnr NO-ERROR.
                IF AVAILABLE ttQueue THEN
                DO:
                    ASSIGN dProd = 99999999 dAantal = 0.
                    FOR EACH artlijn NO-LOCK WHERE artlijn.artnr EQ artikel.artnr:
                        FOR EACH bonlijn_productie NO-LOCK
                            WHERE bonlijn_productie.bonnr   EQ bonlijn.bonnr
                              AND bonlijn_productie.blijnnr EQ bonlijn.lijnnr
                              AND bonlijn_productie.artnr   EQ artlijn.l-artnr:
                            IF artlijn.aantal NE 0 THEN
                                dAantal = TRUNCATE(bonlijn_productie.gereserv / artlijn.aantal, 3).
                        END.
                        IF dAantal LT dProd THEN dProd = dAantal.
                    END.
                    IF dProd LE 0 OR dProd EQ 99999999 THEN
                        ASSIGN ttQueue.swProductie = TRUE dProd = 0.
                    IF dProd NE 0 THEN
                        ttQueue.swReservatie = TRUE.
                END.
            END.
        END.

        IF piActionLine GT 0 THEN RETURN.

        /* --- Verwijderde reservaties (no bonlijn reference here) --- */
        FOR EACH reservatie NO-LOCK WHERE reservatie.sw-delete EQ TRUE
            AND reservatie.groepnr NE 0 AND reservatie.swLed EQ TRUE:
            FIND FIRST ttQueue WHERE ttQueue.bonnr EQ reservatie.bonnr AND ttQueue.groepnr EQ reservatie.groepnr NO-ERROR.
            IF NOT AVAILABLE ttQueue THEN
            DO:
                CREATE ttQueue.
                ASSIGN
                    ttQueue.bonnr        = reservatie.bonnr
                    ttQueue.groepnr      = reservatie.groepnr
                    ttQueue.datum        = reservatie.datum
                    ttQueue.naam         = reservatie.naam
                    ttQueue.stempel      = "D":u
                    ttQueue.swReservatie = TRUE
                    ttQueue.verwijderd   = TRUE
                    .
            END.
            IF ttQueue.verwijderd AND ttQueue.deleteOpm EQ "":u AND TRIM(reservatie.delete-opm) NE "":u THEN
                ttQueue.deleteOpm = reservatie.delete-opm.
        END.

    END METHOD.

    METHOD PRIVATE VOID AddDate( INPUT poObj AS JsonObject, INPUT pcName AS CHARACTER, INPUT pdaValue AS DATE ):

        IF pdaValue EQ ? THEN
            poObj:AddNull(pcName).
        ELSE
            poObj:Add(pcName,
                STRING(YEAR(pdaValue), "9999":u) + "-":u
              + STRING(MONTH(pdaValue), "99":u) + "-":u
              + STRING(DAY(pdaValue), "99":u)).

    END METHOD.

    METHOD PRIVATE VOID VulSikta( INPUT piFromBon AS INTEGER, INPUT piToBon AS INTEGER,
        INPUT piActionLine AS INTEGER, OUTPUT plEligible AS LOGICAL ):
        DEFINE VARIABLE cVariant AS CHARACTER NO-UNDO.

        plEligible = FALSE.

        FOR EACH bonlijn NO-LOCK WHERE bonlijn.bonnr GE piFromBon AND bonlijn.bonnr LE piToBon
            AND (bonlijn.stempel EQ "":u OR bonlijn.stempel EQ "O":u OR bonlijn.stempel EQ "B":u)
            AND (bonlijn.gereserv GT bonlijn.effectief-gereserv
                OR (bonlijn.te-leveren LT 0 AND bonlijn.gereserv EQ 0 AND bonlijn.effectief-gereserv EQ 0))
            AND NOT bonlijn.kolomtitel AND NOT bonlijn.infolijn AND NOT bonlijn.subtotaal,
            FIRST bon OF bonlijn NO-LOCK WHERE bon.stempel NE "O":u AND bon.stempel NE "D":u,
            FIRST artikel NO-LOCK WHERE artikel.artnr EQ bonlijn.artnr:

            cVariant = Variant(bonlijn.bonnr, bonlijn.lijnnr, bonlijn.artnr, bonlijn.swSikta, BUFFER artikel:HANDLE).
            IF cVariant NE "sikta_onderdeel":u AND cVariant NE "sikta_stock":u THEN NEXT.
            IF NOT artikel.stock AND (cVariant EQ "sikta_stock":u OR bonlijn.te-leveren LT 0) THEN NEXT.
            IF bonlijn.lijnnr EQ piActionLine THEN plEligible = TRUE.
            IF NOT CAN-FIND(FIRST ttQueue WHERE ttQueue.bonnr EQ bonlijn.bonnr AND ttQueue.groepnr EQ bonlijn.groepnr) THEN
                CreateRow(bonlijn.bonnr, bonlijn.groepnr, bonlijn.lev-dat).
        END.
    END METHOD.

    METHOD PUBLIC JsonObject GetQueue( INPUT pcMode AS CHARACTER ):

        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItems  AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oItem   AS JsonObject NO-UNDO.
        DEFINE VARIABLE lProd   AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE lWrites AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE lEligible AS LOGICAL  NO-UNDO.

        lWrites = WritesEnabled() AND VALID-HANDLE(ConfirmationField(BUFFER bonlijn:HANDLE)).
        IF pcMode NE "direct":u AND pcMode NE "productie":u AND NOT (pcMode EQ "sikta":u AND lWrites) THEN
            UNDO, THROW NEW Progress.Lang.AppError("Ongeldige parameter 'mode' (direct|productie)":u, 400).

        lProd = (pcMode EQ "productie":u).

        EMPTY TEMP-TABLE ttQueue.
        LoadSyspara().

        IF pcMode EQ "sikta":u THEN
            VulSikta(-2147483648, 2147483647, 0, OUTPUT lEligible).
        ELSE IF lProd THEN
            VulProductie(-2147483648, 2147483647, 0, OUTPUT lEligible).
        ELSE
            VulDirect(-2147483648, 2147483647, 0, OUTPUT lEligible).

        oItems = NEW JsonArray().

        FOR EACH ttQueue NO-LOCK BY ttQueue.verwijderd BY ttQueue.levDatum BY ttQueue.bonnr BY ttQueue.groepnr:
            oItem = NEW JsonObject().
            oItem:Add("bonnr":u, ttQueue.bonnr).
            oItem:Add("groepnr":u, ttQueue.groepnr).
            AddDate(oItem, "datum":u, ttQueue.datum).
            AddDate(oItem, "levDatum":u, ttQueue.levDatum).
            oItem:Add("naam":u, ttQueue.naam).
            oItem:Add("plaatsingWijze":u, ttQueue.plaatsingWijze).
            oItem:Add("transport":u, ttQueue.transport).
            oItem:Add("stempel":u, ttQueue.stempel).
            oItem:Add("lockId":u, ttQueue.lockId).
            oItem:Add("dringend":u, ttQueue.dringend).
            oItem:Add("swReservatie":u, ttQueue.swReservatie).
            oItem:Add("swProductie":u, ttQueue.swProductie).
            oItem:Add("swNomaled":u, ttQueue.swNomaled).
            oItem:Add("verwijderd":u, ttQueue.verwijderd).
            IF ttQueue.deleteOpm EQ ? OR ttQueue.deleteOpm EQ "":u THEN
                oItem:AddNull("deleteOpm":u).
            ELSE
                oItem:Add("deleteOpm":u, ttQueue.deleteOpm).
            oItems:Add(oItem).
        END.

        oResult = NEW JsonObject().
        oResult:Add("mode":u, pcMode).
        oResult:Add("dringendDagen":u, IF lProd THEN iDringReservProd ELSE iDringReservDirect).
        oResult:Add("items":u, oItems).
        oResult:Add("writesEnabled":u, lWrites).

        RETURN oResult.

    END METHOD.

    METHOD PUBLIC STATIC LOGICAL WritesEnabled():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        cFlag = OS-GETENV("NPP_RESERVATIE_WRITES_ENABLED":u).
        RETURN cFlag NE ? AND UPPER(TRIM(cFlag)) EQ "TRUE":u.
    END METHOD.

    METHOD PRIVATE HANDLE ConfirmationField( INPUT phLine AS HANDLE ):
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        hField = phLine:BUFFER-FIELD("gereserv-bevestigd":u) NO-ERROR.
        RETURN hField.
    END METHOD.

    METHOD PRIVATE CHARACTER Variant( INPUT piBonnr AS INTEGER, INPUT piLijnnr AS INTEGER,
        INPUT pcArtnr AS CHARACTER, INPUT plSikta AS LOGICAL, INPUT phArticle AS HANDLE ):
        IF NOT phArticle:AVAILABLE THEN RETURN "niet_beschikbaar":u.
        IF CAN-FIND(FIRST bonlijn_productie WHERE bonlijn_productie.bonnr EQ piBonnr
                AND bonlijn_productie.blijnnr EQ piLijnnr)
            OR CAN-FIND(FIRST artlijn WHERE artlijn.artnr EQ pcArtnr) THEN
            RETURN "samengesteld":u.
        IF pcArtnr BEGINS "NOMALED.FUR":u OR CAN-FIND(FIRST siktaspot
            WHERE siktaspot.categorie EQ "Type":u AND pcArtnr BEGINS siktaspot.waarde
                AND siktaspot.waarde NE "":u) THEN
            RETURN "sikta_stock":u.
        IF (phArticle:BUFFER-FIELD("led-kenmerk":u):BUFFER-VALUE EQ "SIKTA":u
                AND phArticle:BUFFER-FIELD("led-type":u):BUFFER-VALUE NE "SPOT":u)
            OR (plSikta AND CAN-FIND(FIRST siktadrivers WHERE siktadrivers.artnr EQ pcArtnr))
            OR (plSikta AND phArticle:BUFFER-FIELD("led-type":u):BUFFER-VALUE EQ "Drivers/controllers":u) THEN
            RETURN "sikta_onderdeel":u.
        IF plSikta THEN RETURN "niet_beschikbaar":u.
        RETURN "gewoon":u.
    END METHOD.

    METHOD PUBLIC JsonObject GetDetail( INPUT piBonnr AS INTEGER, INPUT piGroepnr AS INTEGER ):

        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oItems  AS JsonArray  NO-UNDO.
        DEFINE VARIABLE oItem   AS JsonObject NO-UNDO.
        DEFINE VARIABLE lItem   AS LOGICAL    NO-UNDO.
        DEFINE VARIABLE lWrites AS LOGICAL    NO-UNDO.

        FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ piBonnr NO-ERROR.
        IF NOT AVAILABLE bon THEN
            UNDO, THROW NEW Progress.Lang.AppError(SUBSTITUTE("Bon &1 not found":u, piBonnr), 404).

        EMPTY TEMP-TABLE ttDetail.
        lWrites = WritesEnabled() AND VALID-HANDLE(ConfirmationField(BUFFER bonlijn:HANDLE)).

        FOR EACH bonlijn NO-LOCK
            WHERE bonlijn.bonnr EQ piBonnr
              AND (piGroepnr LE 0 OR bonlijn.groepnr EQ piGroepnr)
            BY bonlijn.lijnnr:

            FIND FIRST artikel NO-LOCK WHERE artikel.artnr EQ bonlijn.artnr NO-ERROR.

            CREATE ttDetail.
            ASSIGN
                ttDetail.lijnnr            = bonlijn.lijnnr
                ttDetail.groepnr           = bonlijn.groepnr
                ttDetail.artnr             = (IF AVAILABLE artikel AND TRIM(artikel.x-ref) NE "":u THEN artikel.x-ref ELSE bonlijn.artnr)
                ttDetail.scanArtnr         = bonlijn.artnr
                ttDetail.omschrijving      = bonlijn.omschr
                ttDetail.teLeveren         = bonlijn.te-leveren
                ttDetail.gereserv          = bonlijn.gereserv
                ttDetail.effectiefGereserv = bonlijn.effectief-gereserv
                ttDetail.swEffectief       = bonlijn.swEffectief
                ttDetail.kolomtitel        = bonlijn.kolomtitel
                ttDetail.infolijn          = bonlijn.infolijn
                ttDetail.subtotaal         = bonlijn.subtotaal
                ttDetail.variant           = (IF lWrites THEN Variant(bonlijn.bonnr, bonlijn.lijnnr,
                    bonlijn.artnr, bonlijn.swSikta, BUFFER artikel:HANDLE) ELSE "":u)
                .

            lItem = NOT (bonlijn.kolomtitel OR bonlijn.infolijn OR bonlijn.subtotaal).

            IF NOT lItem THEN
                ttDetail.effectiefStatus = ?.
            ELSE IF NOT bonlijn.swEffectief THEN
                ttDetail.effectiefStatus = "niet_effectief":u.
            ELSE IF bonlijn.gereserv EQ bonlijn.effectief-gereserv THEN
                ttDetail.effectiefStatus = "volledig_effectief":u.
            ELSE IF bonlijn.effectief-gereserv EQ 0 THEN
                ttDetail.effectiefStatus = "geen_effectief":u.
            ELSE
                ttDetail.effectiefStatus = "gedeeltelijk_effectief":u.
        END.

        oItems = NEW JsonArray().

        FOR EACH ttDetail NO-LOCK BY ttDetail.lijnnr:
            oItem = NEW JsonObject().
            oItem:Add("lijnnr":u, ttDetail.lijnnr).
            oItem:Add("groepnr":u, ttDetail.groepnr).
            oItem:Add("artnr":u, ttDetail.artnr).
            oItem:Add("scanArtnr":u, ttDetail.scanArtnr).
            oItem:Add("omschrijving":u, ttDetail.omschrijving).
            oItem:Add("teLeveren":u, ttDetail.teLeveren).
            oItem:Add("gereserv":u, ttDetail.gereserv).
            oItem:Add("effectiefGereserv":u, ttDetail.effectiefGereserv).
            oItem:Add("swEffectief":u, ttDetail.swEffectief).
            IF ttDetail.effectiefStatus EQ ? THEN
                oItem:AddNull("effectiefStatus":u).
            ELSE
                oItem:Add("effectiefStatus":u, ttDetail.effectiefStatus).
            oItem:Add("kolomtitel":u, ttDetail.kolomtitel).
            oItem:Add("infolijn":u, ttDetail.infolijn).
            oItem:Add("subtotaal":u, ttDetail.subtotaal).
            IF ttDetail.variant NE "":u THEN oItem:Add("variant":u, ttDetail.variant).
            oItems:Add(oItem).
        END.

        oResult = NEW JsonObject().
        oResult:Add("bonnr":u, piBonnr).
        oResult:Add("groepnr":u, MAXIMUM(piGroepnr, 0)).
        oResult:Add("nBedrag":u, bon.n-bedrag).
        oResult:Add("items":u, oItems).
        oResult:Add("writesEnabled":u, lWrites).

        RETURN oResult.

    END METHOD.

    METHOD PRIVATE VOID CheckLine( INPUT piGroepnr AS INTEGER ):
        IF NOT AVAILABLE bActionLine OR bActionLine.groepnr NE piGroepnr THEN
            UNDO, THROW NEW AppError("Reservatielijn niet gevonden in deze bon/groep.":u, 404).
        IF bActionLine.LockID NE "":u OR bActionLine.swLock EQ TRUE THEN
            UNDO, THROW NEW AppError("De reservatielijn is in gebruik.":u, 409).
        IF bActionLine.kolomtitel OR bActionLine.infolijn OR bActionLine.subtotaal
            OR (bActionLine.stempel NE "":u AND LOOKUP(bActionLine.stempel, "O,B":u) EQ 0) THEN
            UNDO, THROW NEW AppError("Deze reservatielijn kan niet worden bevestigd.":u, 409).
    END METHOD.

    METHOD PRIVATE CHARACTER CheckArticle():
        DEFINE VARIABLE cVariant AS CHARACTER NO-UNDO.
        cVariant = Variant(bActionLine.bonnr, bActionLine.lijnnr, bActionLine.artnr,
            bActionLine.swSikta, BUFFER bActionArticle:HANDLE).
        IF cVariant EQ "samengesteld":u THEN
            UNDO, THROW NEW AppError("Samengestelde onderdelen blijven in LunaV12 (DB-04).":u, 409).
        IF NOT AVAILABLE bActionArticle THEN UNDO, THROW NEW AppError("Artikel niet gevonden.":u, 404).
        IF cVariant EQ "niet_beschikbaar":u THEN
            UNDO, THROW NEW AppError("Deze Sikta-variant blijft in LunaV12.":u, 409).
        IF NOT bActionArticle.stock AND (cVariant NE "sikta_onderdeel":u OR bActionLine.te-leveren LT 0) THEN
            UNDO, THROW NEW AppError("Deze lijn is niet beschikbaar voor voorraadreservatie.":u, 409).
        IF cVariant BEGINS "sikta":u AND bActionBon.stempel EQ "O":u THEN
            UNDO, THROW NEW AppError("Deze Sikta-bon is nog open.":u, 409).
        RETURN cVariant.
    END METHOD.

    METHOD PRIVATE VOID CheckWorklistAdmission( INPUT pcVariant AS CHARACTER ):
        DEFINE VARIABLE iBonnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iLijnnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iGroepnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE lEligible AS LOGICAL NO-UNDO.

        ASSIGN iBonnr = bActionLine.bonnr iLijnnr = bActionLine.lijnnr iGroepnr = bActionLine.groepnr.
        EMPTY TEMP-TABLE ttQueue.
        IF pcVariant EQ "gewoon":u THEN
        DO:
            VulDirect(iBonnr, iBonnr, iLijnnr, OUTPUT lEligible).
            IF lEligible AND CAN-FIND(FIRST ttQueue WHERE ttQueue.bonnr EQ iBonnr AND ttQueue.groepnr EQ 0) THEN
                RETURN.
            EMPTY TEMP-TABLE ttQueue.
            VulProductie(iBonnr, iBonnr, iLijnnr, OUTPUT lEligible).
        END.
        ELSE VulSikta(iBonnr, iBonnr, iLijnnr, OUTPUT lEligible).

        IF NOT lEligible OR NOT CAN-FIND(FIRST ttQueue WHERE ttQueue.bonnr EQ iBonnr AND ttQueue.groepnr EQ iGroepnr) THEN
            UNDO, THROW NEW AppError("Deze reservatielijn staat niet op de werklijst.":u, 409).
    END METHOD.

    METHOD PRIVATE VOID CheckBarcode( INPUT pcScan AS CHARACTER, INPUT pcArtnr AS CHARACTER ):
        DEFINE BUFFER bScan FOR artikel.
        DEFINE VARIABLE dNummer AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iNummer AS INTEGER NO-UNDO.
        DEFINE VARIABLE lMatch AS LOGICAL NO-UNDO.
        DEFINE VARIABLE iDashPos AS INTEGER NO-UNDO.
        DEFINE VARIABLE dLabelAantal AS DECIMAL NO-UNDO.

        FIND bScan NO-LOCK WHERE bScan.artnr EQ pcScan NO-ERROR.
        IF AVAILABLE bScan THEN
            lMatch = bScan.artnr EQ pcArtnr.
        ELSE
        DO:
            dNummer = DECIMAL(pcScan) NO-ERROR.
            IF NOT ERROR-STATUS:ERROR AND dNummer NE ? AND dNummer EQ TRUNCATE(dNummer, 0) THEN
            DO:
                iNummer = INTEGER(dNummer) NO-ERROR.
                IF NOT ERROR-STATUS:ERROR AND iNummer GT 0 THEN
                    lMatch = CAN-FIND(FIRST bScan WHERE bScan.nummer EQ iNummer AND bScan.artnr EQ pcArtnr).
            END.
            IF NOT lMatch THEN
                lMatch = CAN-FIND(FIRST bScan WHERE bScan.barcode EQ pcScan AND bScan.artnr EQ pcArtnr)
                    OR CAN-FIND(FIRST art-subcodes WHERE art-subcodes.barcode EQ pcScan
                        AND art-subcodes.artnr EQ pcArtnr).
            iDashPos = INDEX(pcScan, "-":u).
            IF NOT lMatch AND iDashPos GT 1 AND iDashPos LT LENGTH(pcScan) THEN
            DO:
                iNummer = INTEGER(SUBSTRING(pcScan, 1, iDashPos - 1)) NO-ERROR.
                IF NOT ERROR-STATUS:ERROR AND iNummer NE ? AND iNummer GT 0 THEN
                DO:
                    dLabelAantal = DECIMAL(SUBSTRING(pcScan, iDashPos + 1)) NO-ERROR.
                    IF NOT ERROR-STATUS:ERROR AND dLabelAantal NE ? THEN
                    DO:
                        FIND FIRST bScan WHERE bScan.nummer EQ iNummer
                            NO-LOCK USE-INDEX artikel-x09 NO-ERROR.
                        IF AVAILABLE bScan THEN
                            lMatch = bScan.artnr EQ pcArtnr.
                    END.
                END.
            END.
        END.
        IF NOT lMatch THEN UNDO, THROW NEW AppError("De barcode hoort niet bij deze reservatielijn.":u, 400).
    END METHOD.

    METHOD PRIVATE DECIMAL TargetAmount():
        RETURN (IF bActionLine.te-leveren LT 0 THEN bActionLine.te-leveren ELSE bActionLine.gereserv).
    END METHOD.

    METHOD PRIVATE DECIMAL OpenAmount():
        IF bActionLine.gereserv EQ ? OR bActionLine.effectief-gereserv EQ ? OR bActionLine.te-leveren EQ ? THEN
            UNDO, THROW NEW AppError("Het reservatiesaldo is onbekend.":u, 409).
        IF bActionLine.te-leveren LT 0 THEN
        DO:
            IF bActionLine.effectief-gereserv EQ bActionLine.te-leveren THEN RETURN 0.
            IF bActionLine.gereserv NE 0 OR bActionLine.effectief-gereserv NE 0 THEN
                UNDO, THROW NEW AppError("Deze retour is al gedeeltelijk verwerkt in LunaV12.":u, 409).
            RETURN bActionLine.te-leveren.
        END.
        RETURN MAXIMUM(0, bActionLine.gereserv - bActionLine.effectief-gereserv).
    END METHOD.

    METHOD PRIVATE VOID BookReturn( INPUT pcActor AS CHARACTER ):
        DEFINE BUFFER bLastLog FOR artlog.
        DEFINE VARIABLE iNext AS INTEGER NO-UNDO INITIAL 1.
        DEFINE VARIABLE dRate AS DECIMAL NO-UNDO INITIAL 1.

        DO TRANSACTION:
            FIND LAST bLastLog WHERE bLastLog.artnr EQ bActionArticle.artnr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bLastLog THEN UNDO, THROW NEW AppError("Het voorraadlogboek is in gebruik.":u, 409).
            IF AVAILABLE bLastLog THEN iNext = bLastLog.lijnnr + 1.

            FIND munt NO-LOCK WHERE munt.kode EQ bActionArticle.munt NO-ERROR.
            IF AVAILABLE munt THEN dRate = munt.koers.

            bActionArticle.aantal = bActionArticle.aantal - bActionLine.te-leveren.
            CREATE bActionLog.
            ASSIGN bActionLog.artnr    = bActionArticle.artnr
                   bActionLog.lijnnr   = iNext
                   bActionLog.datum    = TODAY
                   bActionLog.uur      = STRING(TIME, "HH:MM:SS":u)
                   bActionLog.docnr    = ArtlogDocnr:Format("BON":u, bActionLine.bonnr)
                   bActionLog.omschr   = bActionLine.omschr
                   bActionLog.kllev    = bActionBon.klnr
                   bActionLog.naam     = bActionBon.naam
                   bActionLog.beweging = "V":u
                   bActionLog.aantal   = - bActionLine.te-leveren
                   bActionLog.aprijs   = bActionArticle.aprijs
                   bActionLog.munt     = bActionArticle.munt
                   bActionLog.koers    = dRate
                   bActionLog.opm      = "RETOUR":u
                   bActionLog.id       = pcActor
               bActionLog.stock    = bActionArticle.aantal + bActionArticle.gereserveerd + bActionArticle.winkel + bActionArticle.x-aantal.
            RELEASE bActionLog.
            RELEASE bLastLog.
        END.
    END METHOD.

    METHOD PUBLIC JsonObject ProcessScan( INPUT piBonnr AS INTEGER, INPUT piLijnnr AS INTEGER,
        INPUT piGroepnr AS INTEGER, INPUT pcScan AS CHARACTER, INPUT plConfirm AS LOGICAL,
        INPUT pdAantal AS DECIMAL, INPUT pdTarget AS DECIMAL, INPUT pcActor AS CHARACTER ):

        DEFINE VARIABLE hMarker AS HANDLE NO-UNDO.
        DEFINE VARIABLE cScan AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cVariant AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cStatus AS CHARACTER NO-UNDO INITIAL "gescand":u.
        DEFINE VARIABLE dOpen AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dTarget AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dMarker AS DECIMAL NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        IF NOT WritesEnabled() THEN
            UNDO, THROW NEW AppError("Werkvloerreservaties wijzigen is uitgeschakeld.":u, 403).
        hMarker = ConfirmationField(BUFFER bActionLine:HANDLE).
        IF NOT VALID-HANDLE(hMarker) THEN
            UNDO, THROW NEW AppError("Reservatiebevestiging is niet beschikbaar in deze database.":u, 409).
        cScan = TRIM(pcScan).
        IF piBonnr LE 0 OR piLijnnr LE 0 OR piGroepnr LT 0
            OR cScan EQ ? OR LENGTH(cScan) LT 1 OR LENGTH(cScan) GT 128 THEN
            UNDO, THROW NEW AppError("Ongeldige bon, lijn, groep of barcode.":u, 400).

        DO TRANSACTION:
            IF plConfirm THEN
            DO:
                FIND bActionBon WHERE bActionBon.bonnr EQ piBonnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bActionBon THEN UNDO, THROW NEW AppError("De bon is in gebruik. Probeer opnieuw.":u, 409).
            END.
            ELSE FIND bActionBon NO-LOCK WHERE bActionBon.bonnr EQ piBonnr NO-ERROR.
            IF NOT AVAILABLE bActionBon THEN UNDO, THROW NEW AppError("Bon niet gevonden.":u, 404).
            IF bActionBon.LockID NE "":u OR bActionBon.stempel EQ "D":u THEN
                UNDO, THROW NEW AppError("De bon is in gebruik of verwerkt.":u, 409).
            IF plConfirm THEN
            DO:
                FIND bActionLine WHERE bActionLine.bonnr EQ piBonnr AND bActionLine.lijnnr EQ piLijnnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bActionLine THEN UNDO, THROW NEW AppError("De reservatielijn is in gebruik.":u, 409).
            END.
            ELSE FIND bActionLine NO-LOCK
                WHERE bActionLine.bonnr EQ piBonnr AND bActionLine.lijnnr EQ piLijnnr NO-ERROR.
            CheckLine(piGroepnr).
            CheckBarcode(cScan, bActionLine.artnr).
            FIND bActionArticle NO-LOCK WHERE bActionArticle.artnr EQ bActionLine.artnr NO-ERROR.
            cVariant = CheckArticle().
            ASSIGN dOpen = OpenAmount() dTarget = TargetAmount() dMarker = hMarker:BUFFER-VALUE.

            IF plConfirm AND (pdAantal EQ ? OR pdAantal EQ 0 OR pdTarget EQ ?) THEN
                UNDO, THROW NEW AppError("Geef de gescande hoeveelheid en het doelsaldo op.":u, 400).
            IF plConfirm AND pdTarget NE dTarget THEN
                UNDO, THROW NEW AppError("Het reservatiesaldo is gewijzigd. Scan opnieuw.":u, 409).
            IF dOpen EQ 0 AND dTarget NE 0 AND dMarker EQ dTarget THEN
                cStatus = "al_bevestigd":u.
            ELSE IF dTarget NE 0 AND dMarker EQ dTarget THEN
                UNDO, THROW NEW AppError("Het effectieve saldo wijkt af van de eerdere bevestiging.":u, 409).
            ELSE IF dOpen EQ 0 THEN
                UNDO, THROW NEW AppError("Er staat geen saldo open voor deze reservatielijn.":u, 409).
            ELSE CheckWorklistAdmission(cVariant).

            IF plConfirm AND dOpen NE 0 THEN
            DO:
                IF pdAantal NE dOpen THEN
                    UNDO, THROW NEW AppError("Bevestig alleen het volledige open saldo. Scan opnieuw.":u, 409).
                IF dTarget LT 0 THEN
                DO:
                    FIND bActionArticle WHERE bActionArticle.artnr EQ bActionLine.artnr
                        EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                    IF LOCKED bActionArticle THEN UNDO, THROW NEW AppError("Het artikel is in gebruik.":u, 409).
                    IF NOT AVAILABLE bActionArticle OR NOT bActionArticle.stock THEN
                        UNDO, THROW NEW AppError("Voorraadartikel niet beschikbaar voor retour.":u, 409).
                    BookReturn(pcActor).
                    IF cVariant EQ "sikta_stock":u THEN
                        bActionLine.gereserv = bActionLine.gereserv + dOpen.
                    ELSE bActionLine.gereserv = dTarget.
                END.
                ASSIGN bActionLine.effectief-gereserv = dTarget
                       bActionLine.swEffectief = TRUE
                       hMarker:BUFFER-VALUE = dTarget
                       cStatus = "bevestigd":u.
            END.
            RELEASE bActionArticle.
            RELEASE bActionLine.
            RELEASE bActionBon.
        END.

        oResult = NEW JsonObject().
        oResult:Add("status":u, cStatus).
        oResult:Add("variant":u, cVariant).
        oResult:Add("aantal":u, dOpen).
        oResult:Add("doel":u, dTarget).
        RETURN oResult.
    END METHOD.

END CLASS.
