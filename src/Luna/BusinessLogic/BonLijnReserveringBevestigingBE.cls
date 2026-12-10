/*------------------------------------------------------------------------
    File        : BonLijnReserveringBevestigingBE.cls
    Purpose     : Business Entity backing
                  POST /web/bon/{bonnr}/lijn/{lijnnr}/reservering/bevestig
                  - "confirms" (moves from pending to confirmed) the
                  ENTIRE currently-held reservation for a single bonlijn.
                  Kept separate from Luna.BusinessLogic.BonLijnReserveringBE
                  (which owns the existing delta-adjustment reservation
                  action) - mirrors the existing pattern of one focused BE
                  per sub-resource action. See
                  docs/architecture/bon-auto-reservering-design.md section 2 for
                  the full design.
    Logica      : All-or-nothing, NOT idempotent (Marc rejected the new
                  `bonlijn.gereserv-bevestigd` field that a partial/
                  idempotent design would have needed - see design doc
                  section 2.1). Single public method Bevestig(piBonnr, piLijnnr) -
                  no amount parameter. Effects (all in one transaction):
                  1. dAmount = bonlijn.gereserv (the entire currently-held
                     amount - no partial option).
                  2. FIND FIRST artikel EXCLUSIVE-LOCK WHERE artikel.artnr
                     EQ bonlijn.artnr (no-op if not found, same permissive
                     convention as the create/manual paths).
                  3. artikel.besteld-kl = MAX(0, artikel.besteld-kl - dAmount);
                     artikel.gereserveerd += dAmount.
                  4. No BOM sub-component walk - sub-components only ever
                     track the single pbesteld-kl bucket (never a
                     confirmed/pending split, per design doc section 1), so there
                     is nothing to move there on confirm. Do NOT "fix" this
                     by calling BonBE:ApplyBomReservationDelta here.
                  5. Re-evaluate a herstellingsbon's status after confirmation.
                  Known, accepted limitation (design doc section 2.1): calling
                  this twice on the same line silently double-increments
                  artikel.gereserveerd by the full bonlijn.gereserv amount
                  a second time - there is no stored field to detect
                  "already confirmed". Mitigation is client-side only
                  (hide/disable the Bevestigen button after first use) -
                  not server-guaranteed. This is a deliberate, documented
                  trade-off, not a bug to silently patch around here.
    Syntax      : Called from Luna.Web.BonHandler
                  (POST /web/bon/{bonnr}/lijn/{lijnnr}/reservering/bevestig)
    Description : Owns all DB access for this feature - no direct DB
                  access is allowed from the WebHandler layer. NO-LOCK for
                  the initial bon existence read, EXCLUSIVE-LOCK within a
                  transaction for the bonlijn/artikel writes.
    Author(s)   : Devin
    Created     : 2026-09-24
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.
USING Luna.BusinessLogic.BonLijnBE.
USING Luna.BusinessLogic.BonHerstelBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.BonLijnReserveringBevestigingBE:

    /* Deliberately an instance attribute, not a method-local variable -
       see the detailed explanation in
       Luna.BusinessLogic.BonLijnReserveringBE (identical bug, identical
       fix, found live 2026-09-24: "Invalid handle... points to a deleted
       object" (3135) / "Cannot access the WRITE-JSON attribute..." (3140)
       on every call to this endpoint, including the gereserv EQ 0 no-op
       path). In short: Bevestig() fetches the updated bonlijn via
       BonLijnBE:GetBonLijn() and returns its temp-table HANDLE to the
       caller; a method-local BonLijnBE variable would be destroyed (ABL
       objects are reference-counted) the instant Bevestig() returns,
       invalidating that HANDLE before BonHandler can serialize it. An
       instance attribute ties its lifetime to THIS-OBJECT, which stays
       alive for as long as BonHandler's own local
       BonLijnReserveringBevestigingBE variable does. */
    DEFINE PRIVATE VARIABLE oBonLijnBE AS BonLijnBE NO-UNDO.

    /*------------------------------------------------------------------------------
        Purpose: Confirms the entire currently-held reservation
                 (bonlijn.gereserv) for a single bonlijn, moving that
                 amount from artikel.besteld-kl (pending) to
                 artikel.gereserveerd (confirmed). Returns the full,
                 updated bonlijn (same shape as BonLijnBE:GetBonLijn) -
                 bonlijn.gereserv itself is unchanged by this call (only
                 WHERE it's accounted for on artikel changes).
        Errors : AppError 404 - bon or bonlijn not found.
                 AppError 409 - bonlijn.stempel EQ "D" (geleverd), same
                                message convention as PUT .../lijn/{lijnnr}.
        Notes  : 200 OK no-op if the bon is open or bonlijn.gereserv EQ 0 - nothing
                 to confirm, e.g. a subtotaal/kolomtitel/infolijn row or a
                 shortfall-to-zero line. Not idempotent otherwise - see
                 class header / design doc section 2.1.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE Bevestig( INPUT piBonnr AS INTEGER, INPUT piLijnnr AS INTEGER ):

        DEFINE VARIABLE dAmount    AS DECIMAL NO-UNDO.
        DEFINE VARIABLE hResult    AS HANDLE NO-UNDO.

        DO TRANSACTION:
            FIND FIRST bon EXCLUSIVE-LOCK WHERE bon.bonnr EQ piBonnr NO-WAIT NO-ERROR.
            IF LOCKED bon THEN
                UNDO, THROW NEW Progress.Lang.AppError("bon is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bon THEN
                UNDO, THROW NEW Progress.Lang.AppError(SUBSTITUTE("Bon &1 not found":u, piBonnr), 404).

            FIND FIRST bonlijn EXCLUSIVE-LOCK
                WHERE bonlijn.bonnr  EQ piBonnr
                  AND bonlijn.lijnnr EQ piLijnnr NO-WAIT NO-ERROR.
            IF LOCKED bonlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError("bonlijn is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT AVAILABLE bonlijn THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bonlijn &1/&2 not found":u, piBonnr, piLijnnr), 404).

            IF bonlijn.stempel EQ "D":u THEN
                UNDO, THROW NEW Progress.Lang.AppError(
                    SUBSTITUTE("Bonlijn &1/&2 has stempel 'D' (geleverd) and cannot be updated":u,
                        piBonnr, piLijnnr), 409).

            IF bon.stempel NE "O":u AND bonlijn.gereserv GT 0 THEN
            DO:
                dAmount = bonlijn.gereserv.

                FIND FIRST artikel EXCLUSIVE-LOCK WHERE artikel.artnr EQ bonlijn.artnr NO-WAIT NO-ERROR.
                IF LOCKED artikel THEN
                    UNDO, THROW NEW Progress.Lang.AppError("artikel is in gebruik. Probeer opnieuw.":u, 409).
                IF AVAILABLE artikel THEN
                    ASSIGN
                        artikel.besteld-kl   = MAX(0, artikel.besteld-kl - dAmount)
                        artikel.gereserveerd = artikel.gereserveerd + dAmount
                        .
                RELEASE artikel.
                IF bon.type EQ "HERSTELLING":u THEN
                    NEW BonHerstelBE():CheckAutoTransitionToInHerstelling(piBonnr).
            END.
            RELEASE bon.
        END.

        oBonLijnBE = NEW BonLijnBE().
        hResult    = oBonLijnBE:GetBonLijn( piBonnr, piLijnnr ).

        RETURN hResult.

    END METHOD.

END CLASS.
