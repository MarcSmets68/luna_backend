/*------------------------------------------------------------------------------
    File        : Luna/BusinessLogic/SiktaKleurBE.cls
    Purpose     : Commercial description of a SIKTA spot and creation of its
                  custom colour variant. Port of LunaV12
                  GetSiktaSpotOmschrijving.p and SiktaKleurOnderdelen.p for
                  the surface-mounted families (hinge/skirt/coat).
    Notes       : A colour is "soort;kode;afwerking;techniek". MaakVariant
                  writes and must run inside the caller's transaction.
------------------------------------------------------------------------------*/

BLOCK-LEVEL ON ERROR UNDO, THROW.

USING Progress.Lang.*.
USING Luna.BusinessLogic.*.

CLASS Luna.BusinessLogic.SiktaKleurBE:

    METHOD PUBLIC CHARACTER Omschrijving(INPUT pcArtnr AS CHARACTER, INPUT pcHinge AS CHARACTER,
        INPUT pcSkirt AS CHARACTER, INPUT pcCoat AS CHARACTER):

        DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cText AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cPart AS CHARACTER NO-UNDO.
        DEFINE BUFFER bSpot FOR siktaspot.

        cType = SUBSTRING(pcArtnr, 1, 4).
        cText = PartText("BODY":u, cType, SUBSTRING(pcArtnr, 11, 2), "")
            + " ":u + PartText("HINGE":u, cType, SUBSTRING(pcArtnr, 13, 2), pcHinge)
            + " ":u + PartText("SKIRT":u, cType, SUBSTRING(pcArtnr, 15, 2), pcSkirt)
            + " ":u + PartText("COAT":u, cType, SUBSTRING(pcArtnr, 17, 2), pcCoat)
            + CHR(10).
        cText = cText + BaseText(SUBSTRING(pcArtnr, 1, 9), "LED":u) + CHR(10)
            + BaseText(SUBSTRING(pcArtnr, 1, 9), "LENS":u).

        cPart = SUBSTRING(pcArtnr, 6, 1).
        FIND FIRST bSpot NO-LOCK WHERE bSpot.categorie EQ "IP waarde":u AND bSpot.waarde EQ cPart NO-ERROR.
        IF AVAILABLE bSpot THEN RETURN REPLACE(cText, "#IP#":u, bSpot.omschr).
        RETURN REPLACE(cText, " #IP# ":u, " ":u).
    END METHOD.

    METHOD PUBLIC CHARACTER MaakVariant(INPUT pcArtnr AS CHARACTER, INPUT pcHinge AS CHARACTER,
        INPUT pcSkirt AS CHARACTER, INPUT pcCoat AS CHARACTER):

        DEFINE VARIABLE iUniek   AS INTEGER   NO-UNDO.
        DEFINE VARIABLE cNew     AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cType    AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dAankoop AS DECIMAL   NO-UNDO.
        DEFINE VARIABLE dVerkoop AS DECIMAL   NO-UNDO.
        DEFINE BUFFER bSource FOR artikel.
        DEFINE BUFFER bSpot   FOR artikel.
        DEFINE BUFFER bComp   FOR artikel.
        DEFINE BUFFER bType   FOR siktaspot.
        DEFINE BUFFER bOrig   FOR artlijn.
        DEFINE BUFFER bCopy   FOR artlijn.

        cType = SUBSTRING(pcArtnr, 1, 4).
        FIND FIRST bSource NO-LOCK WHERE bSource.artnr EQ pcArtnr NO-ERROR.
        IF NOT AVAILABLE bSource THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Artikel &1 bestaat niet.":u, pcArtnr), 404).

        FIND FIRST bType EXCLUSIVE-LOCK WHERE bType.categorie EQ "Type":u AND bType.waarde EQ cType NO-WAIT NO-ERROR.
        IF LOCKED bType THEN
            UNDO, THROW NEW AppError("SIKTA teller is in gebruik. Probeer opnieuw.":u, 409).
        IF NOT AVAILABLE bType THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("SIKTA type &1 ontbreekt.":u, cType), 404).
        ASSIGN
            iUniek       = bType.UniekNr + 1
            bType.UniekNr = iUniek
            cNew         = pcArtnr + "_":u + STRING(iUniek, "999999":u).
        RELEASE bType.

        CREATE bSpot.
        BUFFER-COPY bSource EXCEPT artnr nummer TO bSpot
            ASSIGN bSpot.artnr  = cNew
                   bSpot.nummer = NextNumber().
        ASSIGN
            bSpot.aantal         = 0
            bSpot.gereserveerd   = 0
            bSpot.besteld-kl     = 0
            bSpot.besteld-lv     = 0
            bSpot.pbesteld-kl    = 0
            bSpot.x-aantal       = 0
            bSpot.x-gereserveerd = 0.

        FOR EACH bOrig NO-LOCK WHERE bOrig.artnr EQ pcArtnr:
            CREATE bCopy.
            BUFFER-COPY bOrig EXCEPT artnr TO bCopy
                ASSIGN bCopy.artnr = cNew.
        END.

        bSpot.omschr-off = Omschrijving(pcArtnr, pcHinge, pcSkirt, pcCoat).

        IF SUBSTRING(pcArtnr, 13, 2) EQ "80":u THEN ColorPart(pcArtnr, cNew, "H.80":u, pcHinge).
        IF SUBSTRING(pcArtnr, 15, 2) EQ "80":u THEN ColorPart(pcArtnr, cNew, "S.80":u, pcSkirt).
        IF SUBSTRING(pcArtnr, 17, 2) EQ "80":u THEN ColorPart(pcArtnr, cNew, "C.80":u, pcCoat).

        FOR EACH bCopy NO-LOCK WHERE bCopy.artnr EQ cNew:
            FIND FIRST bComp NO-LOCK WHERE bComp.artnr EQ bCopy.l-artnr NO-ERROR.
            IF AVAILABLE bComp THEN
                ASSIGN dAankoop = dAankoop + FormPricingBE:ToBaseCurrency(bComp.aprijs, bComp.munt) * bCopy.aantal
                       dVerkoop = dVerkoop + bComp.vprijs * bCopy.aantal.
        END.
        ASSIGN bSpot.tot-aankoop = dAankoop
               bSpot.tot-verkoop = dVerkoop.

        RETURN cNew.
    END METHOD.

    /* Replaces the "80" base part of the copied BOM by its coloured article. */
    METHOD PRIVATE VOID ColorPart(INPUT pcArtnr AS CHARACTER, INPUT pcNew AS CHARACTER,
        INPUT pcMarker AS CHARACTER, INPUT pcColor AS CHARACTER):

        DEFINE VARIABLE cOrig    AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cColored AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cCoating AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOmschr  AS CHARACTER NO-UNDO.
        DEFINE BUFFER bBom  FOR artlijn.
        DEFINE BUFFER bCopy FOR artlijn.
        DEFINE BUFFER bArt  FOR artikel.
        DEFINE BUFFER bLak  FOR artikel.

        FIND FIRST bBom NO-LOCK WHERE bBom.artnr EQ pcArtnr AND INDEX(bBom.l-artnr, pcMarker) GT 0 NO-ERROR.
        IF NOT AVAILABLE bBom THEN RETURN.

        ASSIGN
            cOrig    = bBom.l-artnr
            cColored = cOrig + "_":u + REPLACE(pcColor, ";":u, "-":u).

        FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ cColored NO-ERROR.
        IF AVAILABLE bArt THEN cOmschr = bArt.omschr-n.
        ELSE
        DO:
            cOmschr = MaakKleurArtikel(cOrig, cColored, pcColor).

            /* only a new component: an existing one already has its coloured coating */
            FIND FIRST bLak EXCLUSIVE-LOCK WHERE bLak.artnr EQ cColored NO-ERROR.
            IF AVAILABLE bLak AND bLak.led-coating NE "" THEN
            DO:
                cCoating = bLak.led-coating + "_":u + REPLACE(pcColor, ";":u, "-":u).
                IF NOT CAN-FIND(FIRST bArt WHERE bArt.artnr EQ cCoating) THEN
                    cOmschr = MaakKleurArtikel(bLak.led-coating, cCoating, pcColor).
                bLak.led-coating = cCoating.
            END.
        END.

        FIND FIRST bCopy EXCLUSIVE-LOCK WHERE bCopy.artnr EQ pcNew AND bCopy.l-artnr EQ cOrig NO-ERROR.
        IF AVAILABLE bCopy THEN
            ASSIGN bCopy.l-artnr = cColored
                   bCopy.omschr  = cOmschr.
    END METHOD.

    METHOD PRIVATE CHARACTER MaakKleurArtikel(INPUT pcArtnr AS CHARACTER, INPUT pcColorArtnr AS CHARACTER,
        INPUT pcColor AS CHARACTER):

        DEFINE VARIABLE cSoort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTechn AS CHARACTER NO-UNDO.
        DEFINE BUFFER bOrig FOR artikel.
        DEFINE BUFFER bNew  FOR artikel.
        DEFINE BUFFER bLev  FOR led_technieklever.

        FIND FIRST bOrig NO-LOCK WHERE bOrig.artnr EQ pcArtnr NO-ERROR.
        IF NOT AVAILABLE bOrig THEN RETURN "".

        ASSIGN
            cSoort = ENTRY(1, pcColor, ";":u)
            cTechn = ENTRY(4, pcColor, ";":u).

        CREATE bNew.
        BUFFER-COPY bOrig EXCEPT artnr nummer TO bNew
            ASSIGN bNew.artnr  = pcColorArtnr
                   bNew.nummer = NextNumber().
        ASSIGN
            bNew.omschr-n       = REPLACE(bNew.omschr-n, "#Color":u, ColorText(pcColor))
            bNew.aantal         = 0
            bNew.gereserveerd   = 0
            bNew.besteld-kl     = 0
            bNew.besteld-lv     = 0
            bNew.pbesteld-kl    = 0
            bNew.x-aantal       = 0
            bNew.x-gereserveerd = 0.

        FIND FIRST bLev NO-LOCK WHERE bLev.laktechniek EQ cTechn AND bLev.kleursoort EQ cSoort
            AND bLev.led-type EQ "SIKTA":u NO-ERROR.
        IF AVAILABLE bLev THEN
            ASSIGN bNew.levnr         = bLev.levnr
                   bNew.opstart-prijs = bLev.instelkost.

        RETURN bNew.omschr-n.
    END METHOD.

    METHOD PRIVATE DECIMAL NextNumber():
        DEFINE BUFFER bLast FOR artikel.

        FIND LAST bLast NO-LOCK USE-INDEX artikel-x09 NO-ERROR.
        RETURN (IF AVAILABLE bLast THEN bLast.nummer + 1 ELSE 1).
    END METHOD.

    METHOD PRIVATE CHARACTER PartText(INPUT pcCategorie AS CHARACTER, INPUT pcType AS CHARACTER,
        INPUT pcWaarde AS CHARACTER, INPUT pcColor AS CHARACTER):

        DEFINE VARIABLE cText AS CHARACTER NO-UNDO.
        DEFINE BUFFER bText FOR siktaspot_artikel.

        FIND FIRST bText NO-LOCK WHERE bText.categorie EQ pcCategorie AND bText.type EQ pcType
            AND bText.waarde EQ pcWaarde NO-ERROR.
        IF AVAILABLE bText THEN cText = bText.omschr.
        IF pcWaarde EQ "80":u AND pcCategorie NE "BODY":u THEN
            cText = REPLACE(cText, "#Color":u, ColorText(pcColor)).
        RETURN cText.
    END METHOD.

    METHOD PRIVATE CHARACTER ColorText(INPUT pcColor AS CHARACTER):
        DEFINE VARIABLE cSoort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKode  AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cAfw   AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTechn AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cText  AS CHARACTER NO-UNDO.
        DEFINE BUFFER bSoort FOR led_kleursoort.
        DEFINE BUFFER bSP    FOR led_SP.
        DEFINE BUFFER bSC    FOR led_sc.
        DEFINE BUFFER bAfw   FOR led_kleurafwerking.
        DEFINE BUFFER bTechn FOR led_laktechniek.

        IF NUM-ENTRIES(pcColor, ";":u) NE 4 THEN RETURN "".
        ASSIGN
            cSoort = ENTRY(1, pcColor, ";":u)
            cKode  = ENTRY(2, pcColor, ";":u)
            cAfw   = ENTRY(3, pcColor, ";":u)
            cTechn = ENTRY(4, pcColor, ";":u).
        IF cSoort EQ "TBD":u THEN RETURN "nog te bepalen":u.

        FIND FIRST bSoort NO-LOCK WHERE bSoort.kode EQ cSoort NO-ERROR.
        IF AVAILABLE bSoort THEN cText = bSoort.omschr.
        CASE cSoort:
            WHEN "SP":u THEN
            DO:
                FIND FIRST bSP NO-LOCK WHERE bSP.kode EQ cKode NO-ERROR.
                IF AVAILABLE bSP THEN cText = cText + " ":u + bSP.omschrijving.
            END.
            WHEN "NCS":u OR WHEN "RAL":u THEN cText = cText + " ":u + cKode.
            WHEN "SC":u THEN
            DO:
                FIND FIRST bSC NO-LOCK WHERE bSC.sc EQ cKode NO-ERROR.
                IF AVAILABLE bSC THEN cText = cText + " ":u + bSC.omschrijving.
            END.
        END CASE.
        FIND FIRST bAfw NO-LOCK WHERE bAfw.kleursoort EQ cSoort AND bAfw.kode EQ cAfw NO-ERROR.
        IF AVAILABLE bAfw AND bAfw.kode NE "X":u THEN cText = cText + " ":u + bAfw.omschr.
        FIND FIRST bTechn NO-LOCK WHERE bTechn.kode EQ cTechn NO-ERROR.
        IF AVAILABLE bTechn AND bTechn.kode NE "NVT":u THEN cText = cText + " ":u + bTechn.omschr.
        RETURN cText.
    END METHOD.

    METHOD PRIVATE CHARACTER BaseText(INPUT pcCode AS CHARACTER, INPUT pcSoort AS CHARACTER):
        DEFINE BUFFER bBasis FOR siktabasis_artikel.
        DEFINE BUFFER bArt   FOR artikel.

        FIND FIRST bBasis NO-LOCK WHERE bBasis.SiktaCode EQ pcCode AND bBasis.soort EQ pcSoort NO-ERROR.
        IF NOT AVAILABLE bBasis THEN RETURN "".
        FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ bBasis.artnr NO-ERROR.
        RETURN (IF AVAILABLE bArt THEN bArt.omschr-off ELSE "").
    END METHOD.

END CLASS.
