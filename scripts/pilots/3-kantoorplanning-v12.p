/*------------------------------------------------------------------------
    File        : 3-kantoorplanning-v12.p
    Purpose     : Independent LunaV12 read-only baseline for Week 3
                  kantoorplanning parity on LunaNew TEST 4500.
                  -param "YYYY-MM-DD|YYYY-MM-DD|C:\path\to\out.json"
  ----------------------------------------------------------------------*/

USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.

DEFINE VARIABLE cParam   AS CHARACTER  NO-UNDO.
DEFINE VARIABLE cVan     AS CHARACTER  NO-UNDO.
DEFINE VARIABLE cTot     AS CHARACTER  NO-UNDO.
DEFINE VARIABLE cOutPath AS CHARACTER  NO-UNDO.
DEFINE VARIABLE dVan     AS DATE       NO-UNDO.
DEFINE VARIABLE dTot     AS DATE       NO-UNDO.

DEFINE VARIABLE oOut          AS JsonObject NO-UNDO.
DEFINE VARIABLE aKlantorders  AS JsonArray  NO-UNDO.
DEFINE VARIABLE aInkoop       AS JsonArray  NO-UNDO.
DEFINE VARIABLE aProductie    AS JsonArray  NO-UNDO.
DEFINE VARIABLE aLeveringen   AS JsonArray  NO-UNDO.
DEFINE VARIABLE aPlaatsingen  AS JsonArray  NO-UNDO.
DEFINE VARIABLE oRow          AS JsonObject NO-UNDO.
DEFINE VARIABLE dPlanDatum    AS DATE       NO-UNDO.
DEFINE VARIABLE cSoort        AS CHARACTER  NO-UNDO.

cParam = SESSION:PARAMETER.
IF NUM-ENTRIES(cParam, "|":u) NE 3 THEN DO:
    MESSAGE "Expected -param YYYY-MM-DD|YYYY-MM-DD|out.json".
    QUIT.
END.

ASSIGN
    cVan     = ENTRY(1, cParam, "|":u)
    cTot     = ENTRY(2, cParam, "|":u)
    cOutPath = ENTRY(3, cParam, "|":u)
    dVan     = DATE(INTEGER(ENTRY(2, cVan, "-":u)), INTEGER(ENTRY(3, cVan, "-":u)), INTEGER(ENTRY(1, cVan, "-":u)))
    dTot     = DATE(INTEGER(ENTRY(2, cTot, "-":u)), INTEGER(ENTRY(3, cTot, "-":u)), INTEGER(ENTRY(1, cTot, "-":u)))
    aKlantorders = NEW JsonArray()
    aInkoop      = NEW JsonArray()
    aProductie   = NEW JsonArray()
    aLeveringen  = NEW JsonArray()
    aPlaatsingen = NEW JsonArray().

/* 1. Klantorders (Bon.w lev-dat + bon_led lijn 30 K00) + Productie.w + LstTePlaatsen.w */
FOR EACH bon NO-LOCK WHERE bon.stempel NE "D":u AND (bon.stempel EQ "O":u OR bon.stempel EQ "V":u OR bon.stempel EQ "B":u) BY bon.bonnr:
    IF bon.lev-dat NE ? AND bon.lev-dat GE dVan AND bon.lev-dat LE dTot THEN DO:
        oRow = NEW JsonObject().
        oRow:Add("key":u, SUBSTITUTE("klantorder|&1||leverdatum":u, bon.bonnr)).
        oRow:Add("datum":u, bon.lev-dat).
        aKlantorders:Add(oRow).
    END.

    FOR EACH bon_led NO-LOCK
        WHERE bon_led.bonnr    EQ bon.bonnr
          AND bon_led.led_lijn EQ 0
          AND bon_led.lijnnr   EQ 30
          AND bon_led.artnr    EQ "K00":u:
        IF bon_led.datum NE ? AND bon_led.datum GE dVan AND bon_led.datum LE dTot
           AND (bon.lev-dat EQ ? OR bon_led.datum NE bon.lev-dat) THEN DO:
            oRow = NEW JsonObject().
            oRow:Add("key":u, SUBSTITUTE("klantorder|&1|&2|gewenste-deadline":u, bon.bonnr, bon_led.groepnr)).
            oRow:Add("datum":u, bon_led.datum).
            aKlantorders:Add(oRow).
        END.
    END.

    IF bon.plaatsing-wijze EQ "Te plaatsen":u
       AND bon.datum NE ? AND bon.datum GE dVan AND bon.datum LE dTot THEN DO:
        oRow = NEW JsonObject().
        oRow:Add("key":u, SUBSTITUTE("plaatsing|te-plaatsen|&1":u, bon.bonnr)).
        oRow:Add("datum":u, bon.datum).
        aPlaatsingen:Add(oRow).
    END.

    IF bon.lev-dat NE ? AND bon.lev-dat GE dVan AND bon.lev-dat LE dTot THEN DO:
        FOR EACH bonlijn NO-LOCK
            WHERE bonlijn.bonnr      EQ bon.bonnr
              AND bonlijn.kolomtitel EQ FALSE
              AND bonlijn.infolijn   EQ FALSE
              AND bonlijn.subtotaal  EQ FALSE
              AND bonlijn.te-leveren GT 0
              AND bonlijn.gereserv   LT bonlijn.te-leveren,
            FIRST artikel OF bonlijn NO-LOCK WHERE artikel.soort EQ TRUE:
            oRow = NEW JsonObject().
            oRow:Add("key":u, SUBSTITUTE("productie|&1|&2":u, bon.bonnr, bonlijn.lijnnr)).
            oRow:Add("datum":u, bon.lev-dat).
            aProductie:Add(oRow).
        END.
    END.
END.

/* 2. Inkoop (Zoek/WijzOrd.w) */
FOR EACH order NO-LOCK WHERE order.stempel EQ "O":u OR order.stempel EQ "V":u OR order.stempel EQ "B":u BY order.ordnr:
    FOR EACH ordlijn NO-LOCK WHERE ordlijn.ordnr EQ order.ordnr AND ordlijn.stempel NE "D":u BY ordlijn.lijnnr:
        IF ordlijn.lev-dat NE ? AND ordlijn.lev-dat GE dVan AND ordlijn.lev-dat LE dTot THEN DO:
            oRow = NEW JsonObject().
            oRow:Add("key":u, SUBSTITUTE("inkoop|&1|&2":u, ordlijn.ordnr, ordlijn.lijnnr)).
            oRow:Add("datum":u, ordlijn.lev-dat).
            aInkoop:Add(oRow).
        END.
    END.
END.

/* 3. Leveringen (open pakbon + levering) */
FOR EACH pakbon NO-LOCK WHERE pakbon.stempel EQ "O":u OR pakbon.stempel EQ "V":u OR pakbon.stempel EQ "B":u BY pakbon.paknr:
    dPlanDatum = (IF pakbon.verzending NE ? THEN pakbon.verzending ELSE pakbon.datum).
    IF dPlanDatum NE ? AND dPlanDatum GE dVan AND dPlanDatum LE dTot THEN DO:
        oRow = NEW JsonObject().
        oRow:Add("key":u, SUBSTITUTE("levering|pakbon|&1":u, pakbon.paknr)).
        oRow:Add("datum":u, dPlanDatum).
        aLeveringen:Add(oRow).
    END.
END.

FOR EACH levering NO-LOCK WHERE levering.datum GE dVan AND levering.datum LE dTot AND levering.stempel NE "D":u BY levering.datum BY levering.bonnr:
    oRow = NEW JsonObject().
    oRow:Add("key":u, SUBSTITUTE("levering|afleveringsnota|&1":u, levering.bonnr)).
    oRow:Add("datum":u, levering.datum).
    aLeveringen:Add(oRow).
END.

/* 4. Plaatsingsdossiers (Plaatsing.w) */
FOR EACH plaatsing NO-LOCK BY plaatsing.planr:
    IF plaatsing.plaatsingsdatum NE ? THEN
        ASSIGN dPlanDatum = plaatsing.plaatsingsdatum cSoort = "plaatsingsdatum":u.
    ELSE IF plaatsing.datum-afsluiting EQ ? THEN
        ASSIGN dPlanDatum = plaatsing.datum cSoort = "plaatsing-dossierdatum":u.
    ELSE NEXT.

    IF dPlanDatum NE ? AND dPlanDatum GE dVan AND dPlanDatum LE dTot THEN DO:
        oRow = NEW JsonObject().
        oRow:Add("key":u, SUBSTITUTE("plaatsing|dossier|&1":u, plaatsing.planr)).
        oRow:Add("datum":u, dPlanDatum).
        aPlaatsingen:Add(oRow).
    END.
END.

oOut = NEW JsonObject().
oOut:Add("datumVan":u, dVan).
oOut:Add("datumTot":u, dTot).
oOut:Add("klantorders":u, aKlantorders).
oOut:Add("inkoop":u, aInkoop).
oOut:Add("productie":u, aProductie).
oOut:Add("leveringen":u, aLeveringen).
oOut:Add("plaatsingen":u, aPlaatsingen).
oOut:WriteFile(cOutPath, TRUE).
