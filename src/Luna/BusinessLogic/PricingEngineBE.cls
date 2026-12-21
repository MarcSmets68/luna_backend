/*------------------------------------------------------------------------
    File        : PricingEngineBE.cls
    Purpose     : Pure read-only pricing service (Iteratie A, K1-K5). Does
                  NOT write to offlijn/bonlijn or any other table - it only
                  looks up existing discount/price/promotion data and
                  returns a single computed result. 1:1 port of the legacy
                  `Include/Prijs.i` procedures (CprijsI/GprijsI/AprijsI) plus
                  the promotie ("actie") override that 4 independent legacy
                  call sites apply after those three, verified against
                  \\LHDC01\TESTLUNA$\LunaV12\Include\Prijs.i and
                  docs/db-analysis/schema_dump.txt (korting, art_prijs,
                  art_netto, artlijn, lever-voorzet, actie, syspara,
                  art_profiel tables).

    Deliberate simplifications vs. the legacy procedures (all documented
    inline at the point they're applied too):
      1. sw-uitverkoop (legacy CprijsI/GprijsI parameter) is always treated
         as TRUE here - i.e. artikel.uitverkoop alone decides the
         uitverkoop-override/early-return, exactly as if the legacy caller
         had always passed sw-uitverkoop = TRUE. No caller of this service
         needs to opt out of uitverkoop pricing in this iteration.

    Syntax      : Called from Luna.Web.PricingHandler (POST
                  /web/pricing/bereken).
    Description : The only layer allowed to touch the DB for this
                  feature - NO-LOCK throughout, no transaction (read-only).
    Author(s)   : Devin
    Created     : 2026-09-20
  ----------------------------------------------------------------------*/

USING Progress.Lang.*.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.PricingEngineBE:

    DEFINE TEMP-TABLE ttPricingResult NO-UNDO SERIALIZE-NAME "pricing":u
        FIELD artnr               AS CHARACTER SERIALIZE-NAME "artnr":u
        FIELD klnr                AS INTEGER   SERIALIZE-NAME "klnr":u
        FIELD aantal              AS DECIMAL   SERIALIZE-NAME "aantal":u
        FIELD vprijs              AS DECIMAL   SERIALIZE-NAME "vprijs":u
        FIELD aprijs              AS DECIMAL   SERIALIZE-NAME "aprijs":u
        FIELD korting             AS DECIMAL   SERIALIZE-NAME "korting":u
        FIELD kortingLocked       AS LOGICAL   SERIALIZE-NAME "kortingLocked":u
        FIELD promotieActief      AS LOGICAL   SERIALIZE-NAME "promotieActief":u
        FIELD nettoPrijsToegepast AS LOGICAL   SERIALIZE-NAME "nettoPrijsToegepast":u
        FIELD uitverkoopToegepast AS LOGICAL   SERIALIZE-NAME "uitverkoopToegepast":u
        INDEX idx-pk IS PRIMARY artnr klnr.

    /*------------------------------------------------------------------------------
        Purpose: Returns the "voorzetsel" (article-prefix) used throughout
                 the pricing lookups: the part of the artnr up to and
                 including the first "." - exactly the legacy
                 `SUBSTRING(artnr,1,INDEX(artnr,"."))` (empty string if
                 there is no "." in the artnr, since INDEX then returns 0
                 and SUBSTRING(x,1,0) = "").
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE CHARACTER Voorzetsel( INPUT pcArtnr AS CHARACTER ):

        DEFINE VARIABLE iDot AS INTEGER NO-UNDO.

        iDot = INDEX(pcArtnr, ".":u).

        IF iDot EQ 0 THEN
            RETURN "":u.

        RETURN SUBSTRING(pcArtnr, 1, iDot).

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Orchestrates the full pricing calculation for one
                 artnr/klnr/aantal/typeKorting combination, in the fixed
                 order BepaalKorting -> BepaalVerkoopprijs ->
                 BepaalAankoopprijs -> PasPromotieToe. Returns a HANDLE to
                 a 1-row ttPricingResult.
        Errors : AppError 400 - pcTypeKorting is not one of K1..K5.
                 AppError 404 - pcArtnr does not exist in artikel.
    ------------------------------------------------------------------------------*/
    METHOD PUBLIC HANDLE BerekenPrijs(
        INPUT pcArtnr           AS CHARACTER,
        INPUT piKlnr            AS INTEGER,
        INPUT pdAantal          AS DECIMAL,
        INPUT pcTypeKorting     AS CHARACTER,
        INPUT pdDocumentKorting AS DECIMAL ):

        RETURN BerekenPrijs(pcArtnr, piKlnr, pdAantal, pcTypeKorting, pdDocumentKorting, "", FALSE, TRUE).
    END METHOD.

    METHOD PUBLIC HANDLE BerekenPrijs(
        INPUT pcArtnr AS CHARACTER, INPUT piKlnr AS INTEGER, INPUT pdAantal AS DECIMAL,
        INPUT pcTypeKorting AS CHARACTER, INPUT pdDocumentKorting AS DECIMAL,
        INPUT pcSoort AS CHARACTER, INPUT plGroep AS LOGICAL, INPUT plUitverkoop AS LOGICAL ):

        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bSyspara FOR syspara.
        DEFINE VARIABLE cSoort               AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKlantSoort          AS CHARACTER NO-UNDO INITIAL "*":u.
        DEFINE VARIABLE lGroep               AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lProfiel             AS LOGICAL NO-UNDO.
        DEFINE VARIABLE dKorting             AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dVerkoopprijs        AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dAankoopprijs        AS DECIMAL NO-UNDO.
        DEFINE VARIABLE lKortingLocked       AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lNettoPrijsToegepast AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lUitverkoopToegepast AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lPromotieActief      AS LOGICAL NO-UNDO.
        DEFINE VARIABLE lPromoLocked         AS LOGICAL NO-UNDO.

        IF LOOKUP(pcTypeKorting, "K1,K2,K3,K4,K5":u) EQ 0 THEN
            UNDO, THROW NEW Progress.Lang.AppError(
                SUBSTITUTE("Unknown typeKorting '&1', expected K1-K5":u, pcTypeKorting), 400).

        IF NOT CAN-FIND(FIRST artikel WHERE artikel.artnr EQ pcArtnr) THEN
            UNDO, THROW NEW Progress.Lang.AppError(SUBSTITUTE("Artikel &1 not found":u, pcArtnr), 404).

        FIND FIRST bKlant NO-LOCK WHERE bKlant.klnr EQ piKlnr NO-ERROR.
        IF AVAILABLE bKlant THEN
            cKlantSoort = IF pcTypeKorting EQ "K2":u THEN bKlant.soort2 ELSE bKlant.soort.
        cSoort = IF pcSoort EQ "" OR pcSoort EQ ? THEN cKlantSoort ELSE pcSoort.

        FIND FIRST bSyspara NO-LOCK NO-ERROR.
        IF AVAILABLE bSyspara THEN
            ASSIGN lGroep = plGroep AND bSyspara.swAfzondKorting
                   lProfiel = bSyspara.swLed.

        dKorting = BepaalKorting(pcArtnr, piKlnr, cKlantSoort, pcTypeKorting, pdDocumentKorting,
            lGroep, lProfiel, plUitverkoop).
        dVerkoopprijs = BepaalVerkoopprijs(pcArtnr, (IF lGroep THEN "" ELSE cSoort), pdAantal,
            plUitverkoop, OUTPUT lNettoPrijsToegepast, OUTPUT lUitverkoopToegepast).
        dAankoopprijs = BepaalAankoopprijs(pcArtnr, pdAantal, dVerkoopprijs).

        IF lNettoPrijsToegepast AND NOT lUitverkoopToegepast THEN
            ASSIGN dKorting = 0
                   lKortingLocked = TRUE.

        PasPromotieToe(pcArtnr, INPUT-OUTPUT dVerkoopprijs, INPUT-OUTPUT dKorting,
            OUTPUT lPromotieActief, OUTPUT lPromoLocked).

        EMPTY TEMP-TABLE ttPricingResult.
        CREATE ttPricingResult.
        ASSIGN
            ttPricingResult.artnr               = pcArtnr
            ttPricingResult.klnr                = piKlnr
            ttPricingResult.aantal              = pdAantal
            ttPricingResult.vprijs              = dVerkoopprijs
            ttPricingResult.aprijs              = dAankoopprijs
            ttPricingResult.korting             = dKorting
            ttPricingResult.kortingLocked       = lKortingLocked OR lPromoLocked
            ttPricingResult.promotieActief      = lPromotieActief
            ttPricingResult.nettoPrijsToegepast = lNettoPrijsToegepast
            ttPricingResult.uitverkoopToegepast = lUitverkoopToegepast
            .

        RETURN TEMP-TABLE ttPricingResult:HANDLE.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: 1:1 port of legacy CprijsI (Include/Prijs.i). K3 returns 0
                 (the fixed document-level amount itself is out of scope -
                 a later iteration's concern), as does K5. K4 caps the
                 input percentage by prefix. K1/K2 both run the identical
                 15-step klnr/artnr hierarchy lookup against `korting`,
                 capped by lever-voorzet.maxKorting.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE DECIMAL BepaalKorting(
        INPUT pcArtnr AS CHARACTER, INPUT piKlnr AS INTEGER, INPUT pcSoort AS CHARACTER,
        INPUT pcTypeKorting AS CHARACTER, INPUT pdDocumentKorting AS DECIMAL,
        INPUT plGroep AS LOGICAL, INPUT plProfiel AS LOGICAL, INPUT plUitverkoop AS LOGICAL ):

        DEFINE BUFFER bArtikel FOR artikel.

        DEFINE VARIABLE cKlkode      AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKlstr       AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cArtstr      AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cVoorzetsel  AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cProfgroep   AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dMaxKorting  AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dKorting     AS DECIMAL   NO-UNDO.

        IF pcTypeKorting EQ "K3":u OR pcTypeKorting EQ "K5":u THEN
            RETURN 0.

        IF pcTypeKorting EQ "K4":u THEN
            RETURN BeperkKorting(pcArtnr, pdDocumentKorting).

        /* K1/K2 - identical 15-step hierarchy lookup. */
        cKlkode = STRING(piKlnr).

        FIND FIRST bArtikel NO-LOCK WHERE bArtikel.artnr EQ pcArtnr NO-ERROR.
        IF AVAILABLE bArtikel THEN
        DO:
            ASSIGN
                cArtstr     = bArtikel.groep
                cVoorzetsel = Voorzetsel(pcArtnr)
                .

            IF bArtikel.uitverkoop AND plUitverkoop THEN
                RETURN bArtikel.korting.

            FIND FIRST art_profiel NO-LOCK WHERE art_profiel.artnr EQ bArtikel.artnr NO-ERROR.
            IF plProfiel AND AVAILABLE art_profiel THEN
                cProfgroep = art_profiel.profielgroep.
            ELSE
                cProfgroep = "":u.
        END.
        ELSE
            ASSIGN
                cArtstr     = "*":u
                cVoorzetsel = "":u
                cProfgroep  = "":u
                .

        cKlstr = IF pcSoort EQ "" OR pcSoort EQ ? THEN "*":u ELSE pcSoort.

        FIND FIRST lever-voorzet NO-LOCK WHERE lever-voorzet.voorzetsel EQ cVoorzetsel NO-ERROR.
        IF AVAILABLE lever-voorzet THEN
            dMaxKorting = lever-voorzet.maxKorting.
        ELSE
            dMaxKorting = 0.

        FIND FIRST korting NO-LOCK
            WHERE korting.klnr EQ cKlkode AND korting.artnr EQ pcArtnr AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting AND cProfgroep NE "":u THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ cKlkode AND korting.artnr EQ cProfgroep AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ cKlkode AND korting.artnr EQ cVoorzetsel AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ cKlkode AND korting.artnr EQ cArtstr AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ cKlkode AND korting.artnr EQ "*":u AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ cKlstr AND korting.artnr EQ pcArtnr AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting AND cProfgroep NE "":u THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ cKlstr AND korting.artnr EQ cProfgroep AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ cKlstr AND korting.artnr EQ cVoorzetsel AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ cKlstr AND korting.artnr EQ cArtstr AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ cKlstr AND korting.artnr EQ "*":u AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ "*":u AND korting.artnr EQ pcArtnr AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting AND cProfgroep NE "":u THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ "*":u AND korting.artnr EQ cProfgroep AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ "*":u AND korting.artnr EQ cVoorzetsel AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ "*":u AND korting.artnr EQ cArtstr AND korting.swGroep EQ plGroep NO-ERROR.

        IF NOT AVAILABLE korting THEN
            FIND FIRST korting NO-LOCK
                WHERE korting.klnr EQ "*":u AND korting.artnr EQ "*":u AND korting.swGroep EQ plGroep NO-ERROR.

        IF AVAILABLE korting THEN
        DO:
            dKorting = korting.korting.
            IF dMaxKorting GT 0 AND dMaxKorting LT dKorting THEN
                dKorting = dMaxKorting.
        END.
        ELSE
            dKorting = 0.

        RETURN dKorting.

    END METHOD.

    METHOD PUBLIC DECIMAL BeperkKorting(INPUT pcArtnr AS CHARACTER, INPUT pdKorting AS DECIMAL):
        DEFINE BUFFER bVoorzet FOR lever-voorzet.

        IF pcArtnr NE "" THEN
            FIND FIRST bVoorzet NO-LOCK WHERE pcArtnr BEGINS bVoorzet.voorzetsel NO-ERROR.
        IF AVAILABLE bVoorzet AND bVoorzet.maxKorting NE 0 THEN
            RETURN MINIMUM(pdKorting, bVoorzet.maxKorting).
        RETURN pdKorting.
    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: 1:1 port of legacy GprijsI (Include/Prijs.i): base
                 verkoopprijs, composite-BOM recomputation, exact-match
                 art_netto override, uitverkoop override.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE DECIMAL BepaalVerkoopprijs(
        INPUT pcArtnr AS CHARACTER, INPUT pcSoort AS CHARACTER, INPUT pdAantal AS DECIMAL,
        INPUT plUitverkoop AS LOGICAL,
        OUTPUT plNettoPrijsToegepast AS LOGICAL,
        OUTPUT plUitverkoopToegepast AS LOGICAL ):

        DEFINE BUFFER bArtikel    FOR artikel.
        DEFINE BUFFER bAltArtikel FOR artikel.
        DEFINE BUFFER bSyspara    FOR syspara.

        DEFINE VARIABLE dVprijs        AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dWPrijs        AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dHoev          AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dDeHoev        AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE cArtnrMontage  AS CHARACTER NO-UNDO.

        plNettoPrijsToegepast = FALSE.
        plUitverkoopToegepast = FALSE.

        FIND FIRST bArtikel NO-LOCK WHERE bArtikel.artnr EQ pcArtnr NO-ERROR.
        IF NOT AVAILABLE bArtikel THEN
            RETURN 0.

        dVprijs = bArtikel.vprijs.

        FIND FIRST bSyspara NO-LOCK NO-ERROR.
        IF AVAILABLE bSyspara AND bSyspara.swPrijsSamengesteld AND bArtikel.soort THEN
        DO:
            dHoev = IF pdAantal EQ 0 THEN 1 ELSE pdAantal.
            cArtnrMontage = bSyspara.artnr-WBmontage.

            dWPrijs = 0.
            FOR EACH artlijn OF bArtikel NO-LOCK
                WHERE NOT CAN-FIND(FIRST artikel WHERE artikel.artnr EQ artlijn.l-artnr AND artikel.swZoekblok EQ TRUE):

                FIND FIRST bAltArtikel NO-LOCK WHERE bAltArtikel.artnr EQ artlijn.l-artnr NO-ERROR.
                IF AVAILABLE bAltArtikel THEN
                DO:
                    IF artlijn.swVast AND bAltArtikel.artnr NE cArtnrMontage THEN
                        dDeHoev = 1.
                    ELSE IF artlijn.swVast AND bAltArtikel.artnr EQ cArtnrMontage THEN
                        dDeHoev = MAXIMUM(1, dHoev).
                    ELSE
                        dDeHoev = dHoev.

                    dWPrijs = dWPrijs + (dDeHoev * (artlijn.aantal * bAltArtikel.vprijs)).
                END.
            END.

            dVprijs = dWPrijs / dHoev.
        END.

        IF AVAILABLE bSyspara AND bSyspara.swNettoPrijs AND pcSoort NE "" AND pcSoort NE ? THEN
        DO:
            FIND FIRST art_netto NO-LOCK
                WHERE art_netto.artnr EQ pcArtnr
                AND   art_netto.soort EQ pcSoort
                AND   art_netto.aantal EQ pdAantal NO-ERROR.
            IF AVAILABLE art_netto THEN
                ASSIGN
                    dVprijs               = art_netto.vprijs
                    plNettoPrijsToegepast = TRUE
                    .
        END.

        IF plUitverkoop AND bArtikel.uitverkoop AND bArtikel.uit-prijs NE 0 THEN
            ASSIGN
                dVprijs               = bArtikel.uit-prijs / 1.21
                plUitverkoopToegepast = TRUE
                .

        RETURN dVprijs.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: 1:1 port of legacy AprijsI (Include/Prijs.i): staffel
                 art_prijs lookup, composite-BOM recomputation (using
                 component aprijs), lever/lever-voorzet-based fallback.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE DECIMAL BepaalAankoopprijs(
        INPUT pcArtnr AS CHARACTER, INPUT pdAantal AS DECIMAL, INPUT pdVerkoopprijs AS DECIMAL ):

        DEFINE BUFFER bArtikel    FOR artikel.
        DEFINE BUFFER bAltArtikel FOR artikel.
        DEFINE BUFFER bSyspara    FOR syspara.

        DEFINE VARIABLE dAprijs       AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dWPrijs       AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dHoev         AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dDeHoev       AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dBasis        AS DECIMAL   NO-UNDO.

        FIND FIRST bArtikel NO-LOCK WHERE bArtikel.artnr EQ pcArtnr NO-ERROR.
        IF NOT AVAILABLE bArtikel THEN
            RETURN 0.

        dHoev = IF pdAantal EQ 0 THEN 1 ELSE pdAantal.

        FIND FIRST bSyspara NO-LOCK NO-ERROR.
        IF AVAILABLE bSyspara AND bSyspara.swStaffel THEN
        DO:
            FIND LAST art_prijs NO-LOCK
                WHERE art_prijs.artnr EQ pcArtnr AND art_prijs.aantal LE pdAantal NO-ERROR.
            IF AVAILABLE art_prijs THEN
                dAprijs = art_prijs.aprijs.
        END.

        IF dAprijs EQ 0 THEN
        DO:
            IF bArtikel.soort THEN
            DO:
                dWPrijs = 0.
                FOR EACH artlijn OF bArtikel NO-LOCK
                    WHERE NOT CAN-FIND(FIRST artikel WHERE artikel.artnr EQ artlijn.l-artnr AND artikel.swZoekblok EQ TRUE):

                    FIND FIRST bAltArtikel NO-LOCK WHERE bAltArtikel.artnr EQ artlijn.l-artnr NO-ERROR.
                    IF AVAILABLE bAltArtikel THEN
                    DO:
                        dDeHoev = IF artlijn.swVast THEN 1 ELSE dHoev.

                        dWPrijs = dWPrijs + (dDeHoev * (artlijn.aantal * bAltArtikel.aprijs)).
                    END.
                END.

                dAprijs = dWPrijs / dHoev.
            END.
            ELSE
            DO:
                IF bArtikel.aprijs EQ 0 THEN
                DO:
                    FIND FIRST lever NO-LOCK WHERE lever.levnr EQ bArtikel.levnr NO-ERROR.
                    IF AVAILABLE lever THEN
                    DO:
                        FIND FIRST lever-voorzet NO-LOCK
                            WHERE lever-voorzet.levnr EQ bArtikel.levnr
                            AND   bArtikel.artnr BEGINS lever-voorzet.voorzetsel NO-ERROR.
                        IF AVAILABLE lever-voorzet AND lever-voorzet.swNoAankoop EQ FALSE THEN
                        DO:
                            IF bArtikel.vprijs EQ 0 THEN
                                dBasis = pdVerkoopprijs.
                            ELSE
                                dBasis = bArtikel.vprijs.

                            dAprijs = dBasis - (dBasis * lever-voorzet.korting / 100).
                        END.
                    END.
                END.
                ELSE
                    dAprijs = bArtikel.aprijs.
            END.
        END.

        RETURN dAprijs.

    END METHOD.

    /*------------------------------------------------------------------------------
        Purpose: Applies an active promotie ("actie") override on top of the
                 verkoopprijs/korting already computed, confirmed against 4
                 independent legacy call sites.
        Notes  : plLocked simplification (see class header note 4) - since
                 BepaalKorting never locks the result itself, plLocked here
                 is simply set equal to plPromotieActief: TRUE only when an
                 active promotie actually overrides the price.
    ------------------------------------------------------------------------------*/
    METHOD PRIVATE VOID PasPromotieToe(
        INPUT pcArtnr AS CHARACTER,
        INPUT-OUTPUT pdVerkoopprijs AS DECIMAL,
        INPUT-OUTPUT pdKorting AS DECIMAL,
        OUTPUT plPromotieActief AS LOGICAL,
        OUTPUT plLocked AS LOGICAL ):

        FIND FIRST actie NO-LOCK
            WHERE actie.artnr EQ pcArtnr
            AND   actie.vdatum LE TODAY
            AND   actie.tdatum GE TODAY NO-ERROR.

        IF AVAILABLE actie AND actie.vprijs NE 0 THEN
            ASSIGN
                pdVerkoopprijs   = actie.vprijs
                pdKorting        = 0
                plPromotieActief = TRUE
                plLocked          = TRUE
                .
        ELSE
            ASSIGN
                plPromotieActief = FALSE
                plLocked          = FALSE
                .

    END METHOD.

END CLASS.
