BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
DEFINE VARIABLE iProject AS INTEGER NO-UNDO.
DEFINE VARIABLE iPlaatsing AS INTEGER NO-UNDO.
DEFINE VARIABLE iPostcode AS INTEGER NO-UNDO.

IF NUM-ENTRIES(SESSION:PARAMETER) NE 3 THEN RETURN.
ASSIGN iKlnr = INTEGER(ENTRY(1, SESSION:PARAMETER))
       iProject = INTEGER(ENTRY(2, SESSION:PARAMETER))
       iPlaatsing = INTEGER(ENTRY(3, SESSION:PARAMETER)).
IF iKlnr LE 0 THEN RETURN.

FIND klant WHERE klant.klnr EQ iKlnr NO-LOCK NO-ERROR.
IF NOT AVAILABLE klant THEN RETURN.
IF klant.blokkeren NE FALSE OR klant.land NE "BE":u
    OR klant.naam EQ ? OR TRIM(klant.naam) EQ "":u
    OR klant.adres EQ ? OR TRIM(klant.adres) EQ "":u
    OR klant.postnr EQ ? OR LENGTH(TRIM(klant.postnr)) NE 4
    OR klant.stad EQ ? OR TRIM(klant.stad) EQ "":u THEN RETURN.
iPostcode = INTEGER(klant.postnr) NO-ERROR.
IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iPostcode LT 1000
    OR TRIM(klant.postnr) NE STRING(iPostcode, "9999":u) THEN RETURN.
PUT UNFORMATTED "customer=" iKlnr SKIP.

IF iProject GT 0 THEN
    FIND project WHERE project.projectnr EQ iProject NO-LOCK NO-ERROR.
ELSE
    FIND LAST project USE-INDEX project-x1 NO-LOCK NO-ERROR.
PUT UNFORMATTED "project.number=" (IF AVAILABLE project THEN project.projectnr ELSE 0) SKIP.
IF AVAILABLE project AND iProject GT 0 THEN DO:
    PUT UNFORMATTED "project.klnr=" project.klnr SKIP
        "project.ref=" project.u-ref SKIP "project.stempel=" project.stempel SKIP
        "project.fase=" project.fase SKIP.
    FOR EACH proj_contact WHERE proj_contact.projectnr EQ iProject NO-LOCK BY proj_contact.lijnnr:
        PUT UNFORMATTED "project.contact." proj_contact.lijnnr "=" proj_contact.naam SKIP.
    END.
    FOR EACH proj_intern WHERE proj_intern.projectnr EQ iProject NO-LOCK BY proj_intern.lijnnr:
        PUT UNFORMATTED "project.hours." proj_intern.lijnnr "=" proj_intern.opm SKIP.
    END.
END.

IF iPlaatsing GT 0 THEN
    FIND plaatsing WHERE plaatsing.planr EQ iPlaatsing NO-LOCK NO-ERROR.
ELSE
    FIND LAST plaatsing USE-INDEX plaatsing-x1 NO-LOCK NO-ERROR.
PUT UNFORMATTED "place.number=" (IF AVAILABLE plaatsing THEN plaatsing.planr ELSE 0) SKIP.
IF AVAILABLE plaatsing AND iPlaatsing GT 0 THEN DO:
    PUT UNFORMATTED "place.klnr=" plaatsing.klnr SKIP
        "place.order=" plaatsing.bonnr SKIP "place.invoices=" plaatsing.facnummers SKIP
        "place.closed=" plaatsing.datum-afsluiting SKIP
        "place.way=" plaatsing.plaatsing SKIP "place.site=" plaatsing.ladres SKIP.
    FOR EACH plaatsinglijn WHERE plaatsinglijn.planr EQ iPlaatsing NO-LOCK BY plaatsinglijn.lijnnr:
        PUT UNFORMATTED "place.note." plaatsinglijn.lijnnr "=" plaatsinglijn.opm SKIP.
    END.
END.
PUT UNFORMATTED "SNAPSHOT_OK" SKIP.
