/* Read-only F01/F05 customer finder. Connect only to LunaNew TEST 4500. */
BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE iShown AS INTEGER NO-UNDO.
DEFINE VARIABLE iPostcode AS INTEGER NO-UNDO.

FOR EACH klant NO-LOCK WHERE klant.klnr GT 0 AND klant.blokkeren EQ FALSE
    AND klant.land EQ "BE":u BY klant.klnr DESCENDING:
    IF klant.naam EQ ? OR TRIM(klant.naam) EQ "":u
        OR klant.adres EQ ? OR TRIM(klant.adres) EQ "":u
        OR klant.postnr EQ ? OR LENGTH(TRIM(klant.postnr)) NE 4
        OR klant.stad EQ ? OR TRIM(klant.stad) EQ "":u THEN NEXT.
    iPostcode = INTEGER(klant.postnr) NO-ERROR.
    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iPostcode LT 1000
        OR TRIM(klant.postnr) NE STRING(iPostcode, "9999":u) THEN NEXT.
    PUT UNFORMATTED "klnr=" klant.klnr " stad=" klant.stad SKIP.
    iShown = iShown + 1.
    IF iShown EQ 5 THEN LEAVE.
END.
IF iShown EQ 0 THEN PUT UNFORMATTED "Geen geschikte BE-klanten gevonden." SKIP.
