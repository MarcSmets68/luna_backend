PROCEDURE Herprijs:
    DEFINE INPUT PARAMETER pcArt AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER piKlant AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER pcNettoSoort AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcKlantSoort AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pdAantal AS DECIMAL NO-UNDO.
    DEFINE INPUT PARAMETER plGroep AS LOGICAL NO-UNDO.
    DEFINE INPUT PARAMETER plUitverkoop AS LOGICAL NO-UNDO.
    DEFINE INPUT PARAMETER pcType AS CHARACTER NO-UNDO.
    DEFINE OUTPUT PARAMETER pdPrijs AS DECIMAL NO-UNDO.
    DEFINE OUTPUT PARAMETER pdKost AS DECIMAL NO-UNDO.
    DEFINE OUTPUT PARAMETER pdKorting AS DECIMAL NO-UNDO.
    DEFINE BUFFER bArt FOR artikel.
    DEFINE BUFFER bDeel FOR artikel.
    DEFINE BUFFER bKort FOR korting.
    DEFINE VARIABLE cVoorzet AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cProfiel AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cKlant AS CHARACTER EXTENT 3 NO-UNDO.
    DEFINE VARIABLE cSleutel AS CHARACTER EXTENT 5 NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.
    DEFINE VARIABLE j AS INTEGER NO-UNDO.
    DEFINE VARIABLE lExact AS LOGICAL NO-UNDO.
    DEFINE VARIABLE dSamenPrijs AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dSamenKost AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dHoev AS DECIMAL NO-UNDO.

    FIND FIRST bArt NO-LOCK WHERE bArt.artnr EQ pcArt NO-ERROR.
    IF NOT AVAILABLE bArt THEN RETURN ERROR SUBSTITUTE("Artikel &1 ontbreekt in prijsreferentie.":u, pcArt).
    ASSIGN pdPrijs = bArt.vprijs pdKost = bArt.aprijs pdKorting = 0
           i = INDEX(pcArt, ".":u)
           cVoorzet = IF i GT 0 THEN SUBSTRING(pcArt, 1, i) ELSE "".
    IF bArt.soort AND pdAantal NE 0 THEN DO:
        FOR EACH artlijn OF bArt NO-LOCK:
            FIND FIRST bDeel NO-LOCK WHERE bDeel.artnr EQ artlijn.l-artnr AND NOT bDeel.swZoekblok NO-ERROR.
            IF NOT AVAILABLE bDeel THEN NEXT.
            dHoev = IF NOT artlijn.swVast THEN pdAantal
                    ELSE IF bDeel.artnr EQ syspara.artnr-WBmontage THEN MAXIMUM(1, pdAantal) ELSE 1.
            ASSIGN dSamenPrijs = dSamenPrijs + dHoev * artlijn.aantal * bDeel.vprijs
                dSamenKost = dSamenKost + (IF artlijn.swVast THEN 1 ELSE pdAantal) * artlijn.aantal * bDeel.aprijs.
        END.
        IF syspara.swPrijsSamengesteld THEN pdPrijs = dSamenPrijs / pdAantal.
        pdKost = dSamenKost / pdAantal.
    END.
    IF syspara.swNettoPrijs AND pcNettoSoort NE "" THEN DO:
        FIND FIRST art_netto NO-LOCK WHERE art_netto.artnr EQ pcArt AND art_netto.soort EQ pcNettoSoort
            AND art_netto.aantal EQ pdAantal NO-ERROR.
        IF AVAILABLE art_netto THEN ASSIGN pdPrijs = art_netto.vprijs lExact = TRUE.
    END.
    IF bArt.uitverkoop AND plUitverkoop AND bArt.uit-prijs NE 0 THEN pdPrijs = bArt.uit-prijs / 1.21.
    IF syspara.swStaffel THEN DO:
        FIND LAST art_prijs NO-LOCK WHERE art_prijs.artnr EQ pcArt AND art_prijs.aantal LE pdAantal NO-ERROR.
        IF AVAILABLE art_prijs AND art_prijs.aprijs NE 0 THEN pdKost = art_prijs.aprijs.
    END.
    IF NOT bArt.soort AND pdKost EQ 0 THEN DO:
        FIND FIRST lever-voorzet NO-LOCK WHERE lever-voorzet.levnr EQ bArt.levnr
            AND pcArt BEGINS lever-voorzet.voorzetsel NO-ERROR.
        IF AVAILABLE lever-voorzet AND NOT lever-voorzet.swNoAankoop THEN
            pdKost = (IF bArt.vprijs EQ 0 THEN pdPrijs ELSE bArt.vprijs) * (1 - lever-voorzet.korting / 100).
    END.

    IF pcType EQ "K1":u OR pcType EQ "K2":u THEN DO:
        IF bArt.uitverkoop AND plUitverkoop THEN pdKorting = bArt.korting.
        ELSE DO:
            FIND FIRST art_profiel NO-LOCK WHERE art_profiel.artnr EQ pcArt NO-ERROR.
            IF AVAILABLE art_profiel AND syspara.swLed THEN cProfiel = art_profiel.profielgroep.
            ASSIGN cKlant[1] = STRING(piKlant) cKlant[2] = pcKlantSoort cKlant[3] = "*":u
                   cSleutel[1] = pcArt cSleutel[2] = cProfiel cSleutel[3] = cVoorzet
                   cSleutel[4] = bArt.groep cSleutel[5] = "*":u.
            lookupLoop:
            DO i = 1 TO 3:
                DO j = 1 TO 5:
                    IF j EQ 2 AND cSleutel[j] EQ "" THEN NEXT.
                    FIND FIRST bKort NO-LOCK WHERE bKort.klnr EQ cKlant[i] AND bKort.artnr EQ cSleutel[j]
                        AND bKort.swGroep EQ (plGroep AND syspara.swAfzondKorting) NO-ERROR.
                    IF AVAILABLE bKort THEN DO:
                        pdKorting = bKort.korting.
                        FIND FIRST lever-voorzet NO-LOCK WHERE lever-voorzet.voorzetsel EQ cVoorzet NO-ERROR.
                        IF AVAILABLE lever-voorzet AND lever-voorzet.maxKorting GT 0 THEN
                            pdKorting = MINIMUM(pdKorting, lever-voorzet.maxKorting).
                        LEAVE lookupLoop.
                    END.
                END.
            END.
        END.
    END.
    IF lExact THEN pdKorting = 0.
    FIND FIRST actie NO-LOCK WHERE actie.artnr EQ pcArt AND actie.vdatum LE TODAY AND actie.tdatum GE TODAY NO-ERROR.
    IF AVAILABLE actie AND actie.vprijs NE 0 THEN ASSIGN pdPrijs = actie.vprijs pdKorting = 0.
END PROCEDURE.
