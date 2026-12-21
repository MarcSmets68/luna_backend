BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.LakproductieExportBE:

    DEFINE PRIVATE STREAM sCsv.
    DEFINE PRIVATE TEMP-TABLE ttVerkoop NO-UNDO
        FIELD artnr LIKE artikel.artnr
        FIELD v12   LIKE artikel.aantal
        FIELD v9    LIKE artikel.aantal
        FIELD v6    LIKE artikel.aantal
        FIELD v3    LIKE artikel.aantal
        FIELD v1    LIKE artikel.aantal
        INDEX byArtnr IS UNIQUE PRIMARY artnr.

    METHOD PUBLIC VOID ExportCsv(OUTPUT pmCsv AS MEMPTR):
        DEFINE VARIABLE cFile AS CHARACTER NO-UNDO.

        cFile = SESSION:TEMP-DIRECTORY + "/lakproductie-" + GUID(GENERATE-UUID) + ".csv".
        WriteCsv(cFile).
        COPY-LOB FROM FILE cFile TO pmCsv.
        FINALLY:
            OS-DELETE VALUE(cFile).
        END FINALLY.
    END METHOD.

    METHOD PRIVATE VOID WriteCsv(INPUT pcFile AS CHARACTER):
        DEFINE VARIABLE cDateFormat AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lStreamOpen AS LOGICAL NO-UNDO.

        EMPTY TEMP-TABLE ttVerkoop.
        BuildVerkoop().

        cDateFormat = SESSION:DATE-FORMAT.
        SESSION:DATE-FORMAT = "dmy".
        OUTPUT STREAM sCsv TO VALUE(pcFile) CONVERT TARGET "ISO8859-15".
        lStreamOpen = TRUE.

        EXPORT STREAM sCsv DELIMITER ";"
            "Bonnr" "Datum" "Klnr" "Klantnaam" "Lijnnr" "Prod. Lijnnr" "LVB" "SIKTAnr" "Artnr" "Omschrijving"
            "Alu onderdeel" "LAK artikel" "Kleursoort" "Kleurkode" "Afwerking" "Techniek" "Aantal" "Gereserveerd"
            "Besteld" "Deadline" "Status" "Type afwerking" "LAK Levnr" "LAK naam" "Ordnr" "Order Levnr"
            "Order naam" "Order datum" "LED type" "LED kenmerk" "Verkoop 12" "Verkoop 9" "Verkoop 6" "Verkoop 3"
            "Verkoop 1" "Voorraad" "Gereserveerd voorraad" "Ext.voorraad" "Ext.gereserveerd" "Maat bevestigd"
            "Kleur nog te bepalen" "PréProductie" "Préproductie OK".

        WriteOrders().
        WriteProductielijnen().
        WriteVoorraad().

        FINALLY:
            IF lStreamOpen THEN OUTPUT STREAM sCsv CLOSE.
            IF cDateFormat NE "" THEN SESSION:DATE-FORMAT = cDateFormat.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE VOID BuildVerkoop():
        FOR EACH bonlijn NO-LOCK
            WHERE bonlijn.bon-datum >= TODAY - 365
              AND NOT bonlijn.kolomtitel AND NOT bonlijn.infolijn AND NOT bonlijn.subtotaal
              AND bonlijn.artnr <> "":
            AddVerkoop(bonlijn.artnr, bonlijn.aantal, bonlijn.bon-datum).
            FIND FIRST artikel WHERE artikel.artnr = bonlijn.artnr NO-LOCK NO-ERROR.
            IF AVAILABLE artikel AND artikel.soort THEN
                FOR EACH artlijn WHERE artlijn.artnr = bonlijn.artnr NO-LOCK:
                    AddVerkoop(artlijn.l-artnr, bonlijn.aantal * artlijn.aantal, bonlijn.bon-datum).
                END.
        END.
    END METHOD.

    METHOD PRIVATE VOID AddVerkoop(INPUT pcArtnr AS CHARACTER,
            INPUT pdAantal AS DECIMAL,
            INPUT pdtDatum AS DATE):
        FIND FIRST ttVerkoop WHERE ttVerkoop.artnr = pcArtnr NO-ERROR.
        IF NOT AVAILABLE ttVerkoop THEN DO:
            CREATE ttVerkoop.
            ttVerkoop.artnr = pcArtnr.
        END.
        ttVerkoop.v12 = ttVerkoop.v12 + pdAantal.
        IF pdtDatum >= TODAY - 274 THEN ttVerkoop.v9 = ttVerkoop.v9 + pdAantal.
        IF pdtDatum >= TODAY - 182 THEN ttVerkoop.v6 = ttVerkoop.v6 + pdAantal.
        IF pdtDatum >= TODAY - 91  THEN ttVerkoop.v3 = ttVerkoop.v3 + pdAantal.
        IF pdtDatum >= TODAY - 30  THEN ttVerkoop.v1 = ttVerkoop.v1 + pdAantal.
    END METHOD.

    METHOD PRIVATE VOID WriteOrders():
        FOR EACH bonlijn NO-LOCK
            WHERE bonlijn.te-leveren <> 0 AND bonlijn.artnr <> ""
              AND NOT bonlijn.kolomtitel AND NOT bonlijn.infolijn AND NOT bonlijn.subtotaal,
            FIRST artikel WHERE artikel.artnr = bonlijn.artnr AND artikel.led-alu <> "" NO-LOCK
            BREAK BY bonlijn.bonnr BY bonlijn.lijnnr:
            IF FIRST-OF(bonlijn.bonnr) THEN
                FIND FIRST bon WHERE bon.bonnr = bonlijn.bonnr NO-LOCK.

            WriteOrderRow(BUFFER bon, BUFFER bonlijn, BUFFER artikel,
                FALSE, 0, bonlijn.artnr, bonlijn.omschr, bonlijn.te-leveren, bonlijn.gereserv, bonlijn.besteld,
                (IF artikel.led-kenmerk = "SIKTA" THEN "" ELSE bonlijn.SiktaKleurKodes[1])).
        END.
    END METHOD.

    METHOD PRIVATE VOID WriteProductielijnen():
        DEFINE VARIABLE cKleur AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOmschrijving AS CHARACTER NO-UNDO.

        FOR EACH bonlijn_productie NO-LOCK,
            FIRST artikel WHERE artikel.artnr = bonlijn_productie.artnr AND artikel.led-alu <> "" NO-LOCK,
            FIRST bonlijn WHERE bonlijn.bonnr = bonlijn_productie.bonnr
                AND bonlijn.lijnnr = bonlijn_productie.blijnnr NO-LOCK
            BREAK BY bonlijn_productie.bonnr BY bonlijn_productie.blijnnr:
            IF FIRST-OF(bonlijn_productie.bonnr) THEN
                FIND FIRST bon WHERE bon.bonnr = bonlijn_productie.bonnr NO-LOCK.

            ASSIGN cOmschrijving = artikel.omschr-n cKleur = "".
            IF artikel.led-kenmerk <> "SIKTA" THEN cKleur = bonlijn.SiktaKleurKodes[1].
            ELSE IF LENGTH(bonlijn.artnr) >= 12 AND INDEX(bonlijn.artnr, "80", 11) > 0 THEN DO:
                cType = SUBSTRING(bonlijn.artnr, 4, 1).
                IF cType = "F" OR cType = "T" THEN DO:
                    IF INDEX(cOmschrijving, "FIX") > 0 AND bonlijn.SiktaKleurKodes[4] <> "" THEN
                        cKleur = bonlijn.SiktaKleurKodes[4].
                    ELSE IF INDEX(cOmschrijving, "TILT") > 0 THEN cKleur = bonlijn.SiktaKleurKodes[5].
                END.
                ELSE IF cType = "M" OR cType = "J" THEN DO:
                    IF INDEX(cOmschrijving, "HINGE") > 0 AND bonlijn.SiktaKleurKodes[1] <> "" THEN
                        cKleur = bonlijn.SiktaKleurKodes[1].
                    ELSE IF INDEX(cOmschrijving, "SKIRT") > 0 AND bonlijn.SiktaKleurKodes[2] <> "" THEN
                        cKleur = bonlijn.SiktaKleurKodes[2].
                    ELSE IF INDEX(cOmschrijving, "COAT") > 0 THEN cKleur = bonlijn.SiktaKleurKodes[3].
                END.
            END.

            WriteOrderRow(BUFFER bon, BUFFER bonlijn, BUFFER artikel,
                TRUE, bonlijn_productie.lijnnr, bonlijn_productie.artnr, cOmschrijving, bonlijn_productie.aantal,
                bonlijn_productie.gereserv, bonlijn_productie.besteld, cKleur).
        END.
    END METHOD.

    METHOD PRIVATE VOID WriteOrderRow(BUFFER bBon FOR bon,
            BUFFER bLijn FOR bonlijn,
            BUFFER bArtikel FOR artikel,
            INPUT plProductie AS LOGICAL,
            INPUT piProdLijnnr AS INTEGER,
            INPUT pcArtnr AS CHARACTER,
            INPUT pcOmschrijving AS CHARACTER,
            INPUT pdAantal AS DECIMAL,
            INPUT pdGereserv AS DECIMAL,
            INPUT pdBesteld AS DECIMAL,
            INPUT pcKleur AS CHARACTER):
        DEFINE BUFFER bMontage FOR bonlijn.
        DEFINE VARIABLE dtDeadline AS DATE NO-UNDO.
        DEFINE VARIABLE dtMontage AS DATE NO-UNDO.
        DEFINE VARIABLE cMaat AS CHARACTER NO-UNDO INITIAL "NVT".
        DEFINE VARIABLE lKleurOnbepaald AS LOGICAL NO-UNDO INITIAL TRUE.
        DEFINE VARIABLE cStatus AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iLakLevnr LIKE lever.levnr NO-UNDO.
        DEFINE VARIABLE cLakNaam LIKE lever.naam NO-UNDO.
        DEFINE VARIABLE iOrdnr LIKE order.ordnr NO-UNDO INITIAL 0.
        DEFINE VARIABLE iOrderLevnr LIKE order.levnr NO-UNDO INITIAL 0.
        DEFINE VARIABLE cOrderNaam LIKE order.naam NO-UNDO INITIAL "".
        DEFINE VARIABLE dtOrder AS DATE NO-UNDO.
        DEFINE VARIABLE cKleursoort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKleurkode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cAfwerking AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTechniek AS CHARACTER NO-UNDO.

        dtDeadline = (IF bBon.lev-dat <> ? THEN bBon.lev-dat ELSE bBon.datum).
        IF bLijn.swLed THEN DO:
            FIND FIRST bon_led WHERE bon_led.bonnr = bLijn.bonnr AND bon_led.groepnr = bLijn.groepnr
                AND bon_led.led_lijn = 0 AND bon_led.lijnnr = 30 NO-LOCK NO-ERROR.
            IF AVAILABLE bon_led THEN dtDeadline = bon_led.datum.

            FIND FIRST bon_led WHERE bon_led.bonnr = bLijn.bonnr AND bon_led.groepnr = bLijn.groepnr
                AND bon_led.led_lijn = 0 AND bon_led.lijnnr = 31 NO-LOCK NO-ERROR.
            cMaat = (IF AVAILABLE bon_led AND bon_led.switch1 THEN "Ja" ELSE "Nee").

            FIND FIRST bon_led WHERE bon_led.bonnr = bLijn.bonnr AND bon_led.groepnr = bLijn.groepnr
                AND bon_led.led_lijn = 1 AND bon_led.lijnnr = 1 NO-LOCK NO-ERROR.
            lKleurOnbepaald = AVAILABLE bon_led AND bon_led.switch1.
        END.

        IF bArtikel.swVoorbewerking THEN DO:
            FIND FIRST bMontage WHERE bMontage.bonnr = bLijn.bonnr AND bMontage.groepnr = bLijn.groepnr
                AND bMontage.montage NO-LOCK NO-ERROR.
            IF AVAILABLE bMontage THEN dtMontage = bMontage.premontage-datum.
        END.

        IF pdGereserv <> 0 THEN
            cStatus = (IF pdGereserv <> pdAantal THEN "Deels gereserveerd" ELSE "Gereserveerd").
        ELSE cStatus = (IF pdBesteld <> 0 THEN "Besteld" ELSE "Nog te bestellen").

        FindLakLeverancier(bArtikel.led-coating, OUTPUT iLakLevnr, OUTPUT cLakNaam).
        IF pdBesteld <> 0 THEN DO:
            IF plProductie THEN
                FIND FIRST ordlijn WHERE ordlijn.bonnr = bLijn.bonnr AND ordlijn.blijnnr = bLijn.lijnnr
                    AND ordlijn.volgnr = piProdLijnnr NO-LOCK NO-ERROR.
            ELSE
                FIND FIRST ordlijn WHERE ordlijn.bonnr = bLijn.bonnr AND ordlijn.blijnnr = bLijn.lijnnr
                    NO-LOCK NO-ERROR.
            IF AVAILABLE ordlijn THEN DO:
                FIND FIRST order WHERE order.ordnr = ordlijn.ordnr NO-LOCK NO-ERROR.
                IF AVAILABLE order THEN
                    ASSIGN iOrdnr = order.ordnr iOrderLevnr = order.levnr cOrderNaam = order.naam dtOrder = order.datum.
            END.
        END.

        FindKleur(pcKleur, OUTPUT cKleursoort, OUTPUT cKleurkode, OUTPUT cAfwerking, OUTPUT cTechniek).
        FIND FIRST ttVerkoop WHERE ttVerkoop.artnr = pcArtnr NO-ERROR.

        EXPORT STREAM sCsv DELIMITER ";"
            bLijn.bonnr bBon.datum bBon.klnr bBon.naam bLijn.lijnnr piProdLijnnr bLijn.groepnr bLijn.subgroepnr
            pcArtnr pcOmschrijving bArtikel.led-alu bArtikel.led-coating cKleursoort cKleurkode cAfwerking cTechniek
            pdAantal pdGereserv pdBesteld (IF dtDeadline <> ? THEN STRING(dtDeadline, "99/99/9999") ELSE "")
            cStatus bArtikel.typeAfwerking iLakLevnr cLakNaam iOrdnr iOrderLevnr cOrderNaam
            (IF dtOrder <> ? THEN STRING(dtOrder, "99/99/9999") ELSE "") bArtikel.led-type bArtikel.led-kenmerk
            (IF AVAILABLE ttVerkoop THEN ttVerkoop.v12 ELSE 0) (IF AVAILABLE ttVerkoop THEN ttVerkoop.v9 ELSE 0)
            (IF AVAILABLE ttVerkoop THEN ttVerkoop.v6 ELSE 0) (IF AVAILABLE ttVerkoop THEN ttVerkoop.v3 ELSE 0)
            (IF AVAILABLE ttVerkoop THEN ttVerkoop.v1 ELSE 0)
            bArtikel.aantal bArtikel.gereserv bArtikel.x-aantal bArtikel.x-gereserv cMaat
            (IF lKleurOnbepaald THEN "X" ELSE "") (IF bArtikel.swVoorbewerking THEN "Ja" ELSE "Nee")
            (IF dtMontage <> ? THEN STRING(dtMontage, "99/99/9999") ELSE "").
    END METHOD.

    METHOD PRIVATE VOID WriteVoorraad():
        DEFINE VARIABLE dBeschikbaar LIKE artikel.aantal NO-UNDO.
        DEFINE VARIABLE dBesteld LIKE artikel.besteld-lv NO-UNDO.
        DEFINE VARIABLE iLakLevnr LIKE lever.levnr NO-UNDO.
        DEFINE VARIABLE cLakNaam LIKE lever.naam NO-UNDO.

        FOR EACH artikel WHERE artikel.led-alu <> "" AND artikel.stock NO-LOCK BY artikel.artnr:
            dBesteld = 0.
            FOR EACH ordlijn WHERE ordlijn.artnr = artikel.artnr AND ordlijn.te-leveren <> 0 NO-LOCK:
                dBesteld = dBesteld + ordlijn.te-leveren.
            END.
            dBeschikbaar = artikel.aantal + artikel.x-aantal + dBesteld.
            IF (dBeschikbaar < artikel.minv) <> TRUE THEN NEXT.

            FindLakLeverancier(artikel.led-coating, OUTPUT iLakLevnr, OUTPUT cLakNaam).
            FIND FIRST ttVerkoop WHERE ttVerkoop.artnr = artikel.artnr NO-ERROR.
            EXPORT STREAM sCsv DELIMITER ";"
                0 "" 0 "" 0 0 0 0 artikel.artnr artikel.omschr-n artikel.led-alu artikel.led-coating
                "" "" "" "" (artikel.maxv - dBeschikbaar) 0 0 "" "" artikel.typeAfwerking
                iLakLevnr cLakNaam 0 0 "" "" artikel.led-type artikel.led-kenmerk
                (IF AVAILABLE ttVerkoop THEN ttVerkoop.v12 ELSE 0) (IF AVAILABLE ttVerkoop THEN ttVerkoop.v9 ELSE 0)
                (IF AVAILABLE ttVerkoop THEN ttVerkoop.v6 ELSE 0) (IF AVAILABLE ttVerkoop THEN ttVerkoop.v3 ELSE 0)
                (IF AVAILABLE ttVerkoop THEN ttVerkoop.v1 ELSE 0)
                artikel.aantal artikel.gereserv artikel.x-aantal artikel.x-gereserv "NVT" "" "Nee" "".
        END.
    END METHOD.

    METHOD PRIVATE VOID FindLakLeverancier(INPUT pcCoating AS CHARACTER,
            OUTPUT piLevnr AS INTEGER,
            OUTPUT pcNaam AS CHARACTER):
        DEFINE BUFFER bCoating FOR artikel.

        ASSIGN piLevnr = 0 pcNaam = "".
        FIND FIRST bCoating WHERE bCoating.artnr = pcCoating NO-LOCK NO-ERROR.
        IF AVAILABLE bCoating THEN DO:
            FIND FIRST lever WHERE lever.levnr = bCoating.levnr NO-LOCK NO-ERROR.
            IF AVAILABLE lever THEN ASSIGN piLevnr = lever.levnr pcNaam = lever.naam.
        END.
    END METHOD.

    METHOD PRIVATE VOID FindKleur(INPUT pcKleur AS CHARACTER,
            OUTPUT pcSoort AS CHARACTER,
            OUTPUT pcKode AS CHARACTER,
            OUTPUT pcAfwerking AS CHARACTER,
            OUTPUT pcTechniek AS CHARACTER):
        ASSIGN pcSoort = "" pcKode = "" pcAfwerking = "" pcTechniek = "".
        IF pcKleur = ? OR NUM-ENTRIES(pcKleur, ";") <> 4 THEN RETURN.
        ASSIGN
            pcSoort = ENTRY(1, pcKleur, ";")
            pcKode = ENTRY(2, pcKleur, ";")
            pcAfwerking = ENTRY(3, pcKleur, ";")
            pcTechniek = ENTRY(4, pcKleur, ";").

        FIND FIRST led_laktechniek WHERE led_laktechniek.kode = pcTechniek NO-LOCK NO-ERROR.
        IF AVAILABLE led_laktechniek THEN
            pcTechniek = (IF led_laktechniek.kode = "NVT" THEN "" ELSE led_laktechniek.omschr).

        CASE pcSoort:
            WHEN "SC" THEN DO:
                FIND FIRST led_sc WHERE led_sc.sc = pcKode NO-LOCK NO-ERROR.
                IF AVAILABLE led_sc THEN pcKode = led_sc.omschr.
            END.
            WHEN "SP" THEN DO:
                FIND FIRST led_sp WHERE led_sp.kode = pcKode NO-LOCK NO-ERROR.
                IF AVAILABLE led_sp THEN pcKode = led_sp.omschr.
            END.
        END CASE.

        IF LOOKUP(pcSoort, "NCS,RAL,SC,SP") > 0 THEN DO:
            IF pcAfwerking = "X" THEN pcAfwerking = "".
            ELSE DO:
                FIND FIRST led_kleurafwerking WHERE led_kleurafwerking.kleursoort = pcSoort
                    AND led_kleurafwerking.kode = pcAfwerking NO-LOCK NO-ERROR.
                IF AVAILABLE led_kleurafwerking THEN pcAfwerking = led_kleurafwerking.omschr.
            END.
        END.
    END METHOD.

END CLASS.
