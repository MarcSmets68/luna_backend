USING Luna.BusinessLogic.BonBE.
USING Luna.BusinessLogic.ArtlogDocnr.
USING Luna.BusinessLogic.BonLijnBE.
USING Luna.BusinessLogic.FactuurBE.
USING Luna.BusinessLogic.FacLijnBE.
USING Luna.BusinessLogic.PakbonBE.
USING Luna.BusinessLogic.PakLijnBE.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

DEFINE BUFFER bpakbon FOR pakbon.
DEFINE BUFFER bpaklijn FOR paklijn.
DEFINE BUFFER bbon FOR bon.
DEFINE BUFFER bbonlijn FOR bonlijn.
DEFINE BUFFER breservatie FOR reservatie.
DEFINE BUFFER bartikel FOR artikel.
DEFINE BUFFER bklant FOR klant.
DEFINE BUFFER bartlog FOR artlog.
DEFINE BUFFER bfactuur FOR factuur.
DEFINE BUFFER bfaclijn FOR faclijn.
DEFINE BUFFER bbetaal FOR betaal.
DEFINE BUFFER bbetlijn FOR betlijn.
DEFINE BUFFER bvoorschot FOR voorschot.
DEFINE BUFFER bbellijst FOR bellijst.
DEFINE VARIABLE cMode AS CHARACTER NO-UNDO.
DEFINE VARIABLE iPak AS INTEGER NO-UNDO.
DEFINE VARIABLE iFac AS INTEGER NO-UNDO.
DEFINE VARIABLE iCount AS INTEGER NO-UNDO.
DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.

FUNCTION FixtureCustomer RETURNS LOGICAL (INPUT piKlnr AS INTEGER):
    DEFINE BUFFER bCustomer FOR klant.
    FIND bCustomer WHERE bCustomer.klnr EQ piKlnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bCustomer THEN RETURN FALSE.
    RETURN (CAPS(bCustomer.naam) MATCHES "*TEST*" AND bCustomer.munt EQ "EUR"
        AND CAN-FIND(FIRST btw-regime WHERE btw-regime.kode EQ bCustomer.btw-reg)
        AND CAN-FIND(FIRST btermijn WHERE btermijn.kode EQ bCustomer.btermijn
            AND btermijn.termijn NE ?)) EQ TRUE.
END FUNCTION.

FUNCTION FixtureArticle RETURNS LOGICAL (INPUT pcArt AS CHARACTER, INPUT piMinimum AS INTEGER):
    DEFINE BUFFER bArticle FOR artikel.
    FIND bArticle WHERE bArticle.artnr EQ pcArt NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bArticle THEN RETURN FALSE.
    RETURN (bArticle.stock AND NOT bArticle.soort AND NOT bArticle.toonzaal
        AND NOT bArticle.uitverkoop AND bArticle.aantal NE ? AND bArticle.aantal GE piMinimum
        AND bArticle.besteld-kl NE ? AND bArticle.gereserveerd NE ?
        AND bArticle.aantal - bArticle.besteld-kl - bArticle.gereserveerd GE piMinimum
        AND CAN-FIND(FIRST btw-kode WHERE btw-kode.kode EQ bArticle.btw-kode AND btw-kode.btw NE ?)) EQ TRUE.
END FUNCTION.

FUNCTION CreatedKey RETURNS INTEGER (INPUT phItems AS HANDLE, INPUT pcField AS CHARACTER):
    DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
    hRow = phItems:DEFAULT-BUFFER-HANDLE.
    IF NOT hRow:FIND-FIRST() THEN
        UNDO, THROW NEW AppError("Fixture create returned no row.").
    RETURN hRow:BUFFER-FIELD(pcField):BUFFER-VALUE.
END FUNCTION.

FUNCTION Ordinary RETURNS LOGICAL (INPUT pcArt AS CHARACTER):
    RETURN CAN-FIND(FIRST bartikel WHERE bartikel.artnr EQ pcArt AND bartikel.stock
        AND NOT bartikel.soort AND NOT bartikel.toonzaal).
END FUNCTION.

FUNCTION PakGate RETURNS LOGICAL (INPUT piPak AS INTEGER):
    DEFINE BUFFER h FOR pakbon.
    DEFINE BUFFER l FOR paklijn.
    DEFINE BUFFER o FOR bon.
    DEFINE BUFFER ol FOR bonlijn.
    DEFINE BUFFER r FOR reservatie.
    DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.
    cDoc = ArtlogDocnr:Format("PAK", piPak).
    FIND h WHERE h.paknr EQ piPak NO-LOCK NO-ERROR.
    IF NOT AVAILABLE h THEN RETURN FALSE.
    IF (h.stempel EQ "O" AND h.validatie EQ FALSE AND h.afgedrukt EQ FALSE AND h.facnr EQ 0
        AND NOT h.swProforma AND h.projectnr EQ 0 AND h.plaatsing-wijze NE "Te plaatsen"
        AND h.munt EQ "EUR" AND h.korting EQ 0 AND h.kort-kont EQ 0
        AND NOT CAN-FIND(FIRST voorschot WHERE voorschot.klnr EQ h.klnr AND voorschot.paknr EQ piPak)) NE TRUE THEN RETURN FALSE.
    FIND FIRST l WHERE l.paknr EQ piPak NO-LOCK NO-ERROR.
    IF NOT AVAILABLE l THEN RETURN FALSE.
    IF (l.te-leveren EQ 1 AND l.aantal EQ 1 AND l.bedrag GT 0 AND l.totaal-recupel EQ 0
        AND l.stempel NE "D" AND NOT l.swLed AND NOT l.swSikta AND l.groepnr EQ 0
        AND NOT l.kolomtitel AND NOT l.infolijn AND NOT l.subtotaal AND Ordinary(l.artnr)
        AND l.bonnr GT 0 AND l.blijnnr GT 0
        AND NOT CAN-FIND(FIRST paklijn WHERE paklijn.paknr EQ piPak AND paklijn.lijnnr NE l.lijnnr)) NE TRUE THEN RETURN FALSE.
    FIND o WHERE o.bonnr EQ l.bonnr NO-LOCK NO-ERROR.
    FIND ol WHERE ol.bonnr EQ l.bonnr AND ol.lijnnr EQ l.blijnnr NO-LOCK NO-ERROR.
    IF NOT AVAILABLE o OR NOT AVAILABLE ol THEN RETURN FALSE.
    IF (o.klnr EQ h.klnr AND o.planr EQ 0 AND o.commissie EQ 0 AND o.munt EQ "EUR"
        AND ol.artnr EQ l.artnr AND ol.te-leveren EQ 1 AND ol.gereserv EQ 1
        AND ol.effectief-gereserv EQ 1 AND ol.afgehaald EQ l.afgehaald
        AND NOT CAN-FIND(FIRST bonlijn WHERE bonlijn.bonnr EQ l.bonnr AND bonlijn.lijnnr NE l.blijnnr)
        AND CAN-FIND(FIRST r WHERE r.bonnr EQ l.bonnr AND r.lijnnr EQ l.blijnnr AND r.artnr EQ l.artnr)
        AND NOT CAN-FIND(FIRST r WHERE r.bonnr EQ l.bonnr AND r.lijnnr EQ l.blijnnr AND r.artnr NE l.artnr)
        AND NOT CAN-FIND(FIRST artlog WHERE artlog.artnr EQ l.artnr
            AND (artlog.docnr EQ cDoc OR artlog.docnr EQ REPLACE(cDoc, ".", ",")))) NE TRUE THEN RETURN FALSE.
    RETURN TRUE.
END FUNCTION.

FUNCTION FacGate RETURNS LOGICAL (INPUT piFac AS INTEGER):
    DEFINE BUFFER h FOR factuur.
    DEFINE BUFFER l FOR faclijn.
    DEFINE BUFFER a FOR artikel.
    DEFINE VARIABLE cDoc AS CHARACTER NO-UNDO.
    cDoc = ArtlogDocnr:Format("FAC", piFac).
    FIND h WHERE h.facnr EQ piFac NO-LOCK NO-ERROR.
    IF NOT AVAILABLE h THEN RETURN FALSE.
    IF (h.stempel EQ "O" AND h.type AND h.datum NE ? AND h.munt EQ "EUR"
        AND h.korting EQ 0 AND h.kort-kont EQ 0 AND h.voorschot EQ 0
        AND NOT CAN-FIND(FIRST betaal WHERE betaal.facnr EQ piFac)
        AND NOT CAN-FIND(FIRST betlijn WHERE betlijn.facnr EQ piFac)
        AND NOT CAN-FIND(FIRST voorschot WHERE voorschot.klnr EQ h.klnr AND voorschot.facnr EQ piFac)) NE TRUE THEN RETURN FALSE.
    FIND FIRST l WHERE l.facnr EQ piFac NO-LOCK NO-ERROR.
    IF NOT AVAILABLE l THEN RETURN FALSE.
    IF (l.paknr EQ 0 AND l.bonnr EQ 0 AND l.blijnnr EQ 0 AND l.aantal EQ 1
        AND l.bedrag GT 0 AND l.totaal-recupel EQ 0 AND l.groepnr EQ 0
        AND NOT l.kolomtitel AND NOT l.infolijn AND NOT l.subtotaal AND Ordinary(l.artnr)
        AND NOT CAN-FIND(FIRST faclijn WHERE faclijn.facnr EQ piFac AND faclijn.lijnnr NE l.lijnnr)
        AND NOT CAN-FIND(FIRST artlog WHERE artlog.artnr EQ l.artnr
            AND (artlog.docnr EQ cDoc OR artlog.docnr EQ REPLACE(cDoc, ".", ",")))) NE TRUE THEN RETURN FALSE.
    RETURN CAN-FIND(FIRST a WHERE a.artnr EQ l.artnr AND a.aantal GE 1).
END FUNCTION.

PROCEDURE RowValues:
    DEFINE INPUT PARAMETER phBuffer AS HANDLE NO-UNDO.
    DEFINE INPUT PARAMETER pcFields AS CHARACTER NO-UNDO.
    DEFINE VARIABLE hField AS HANDLE NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.
    DEFINE VARIABLE j AS INTEGER NO-UNDO.

    PUT UNFORMATTED "[" phBuffer:TABLE "]" SKIP.
    DO i = 1 TO NUM-ENTRIES(pcFields, " "):
        hField = phBuffer:BUFFER-FIELD(ENTRY(i, pcFields, " ")).
        IF hField:EXTENT EQ 0 THEN
            EXPORT DELIMITER "|" hField:NAME hField:BUFFER-VALUE.
        ELSE DO j = 1 TO hField:EXTENT:
            EXPORT DELIMITER "|" hField:NAME j hField:BUFFER-VALUE(j).
        END.
    END.
    PUT SKIP.
END PROCEDURE.

PROCEDURE ArticleRows:
    DEFINE INPUT PARAMETER pcArt AS CHARACTER NO-UNDO.
    FIND bartikel WHERE bartikel.artnr EQ pcArt NO-LOCK NO-ERROR.
    IF NOT AVAILABLE bartikel THEN RETURN ERROR "Article missing".
    RUN RowValues(INPUT (BUFFER bartikel:HANDLE), "artnr aantal gereserveerd besteld-kl winkel x-aantal uitverkoop").
    FOR EACH bartlog NO-LOCK WHERE bartlog.artnr EQ pcArt AND bartlog.docnr EQ cDoc BY bartlog.lijnnr:
        RUN RowValues(INPUT (BUFFER bartlog:HANDLE), "artnr lijnnr docnr datum uur omschr kllev naam beweging aantal aprijs munt koers ref-lev opm id stock").
    END.
END PROCEDURE.

PROCEDURE RequireFixtureDatabase:
    DEFINE VARIABLE cParams AS CHARACTER NO-UNDO.
    DEFINE VARIABLE cParam AS CHARACTER NO-UNDO.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.

    IF NOT SESSION:BATCH-MODE OR TRANSACTION OR NUM-DBS NE 1 OR LDBNAME(1) NE "LunaNew" THEN
        UNDO, THROW NEW AppError("Fixture setup requires an independent LunaNew batch session.").
    cParams = DBPARAM(1).
    IF cParams EQ ? OR LOOKUP("-H lhdc01", cParams) EQ 0 OR LOOKUP("-S 4500", cParams) EQ 0 THEN
        UNDO, THROW NEW AppError("Fixture setup requires LunaNew on lhdc01:4500.").
    DO i = 1 TO NUM-ENTRIES(cParams):
        cParam = ENTRY(i, cParams).
        IF (cParam BEGINS "-S " AND cParam NE "-S 4500")
            OR (cParam BEGINS "-H " AND cParam NE "-H lhdc01") THEN
            UNDO, THROW NEW AppError("Conflicting fixture database parameters.").
    END.
END PROCEDURE.

PROCEDURE FixtureInputs:
    DEFINE BUFFER bCustomer FOR klant.
    DEFINE BUFFER bArticle FOR artikel.
    DEFINE VARIABLE i AS INTEGER NO-UNDO.

    FOR EACH bCustomer NO-LOCK WHERE CAPS(bCustomer.naam) MATCHES "*TEST*" BY bCustomer.klnr:
        IF NOT FixtureCustomer(bCustomer.klnr) THEN NEXT.
        PUT UNFORMATTED "FIXTURE_CUSTOMER=" bCustomer.klnr "|" bCustomer.naam SKIP.
        i = i + 1.
        IF i EQ 20 THEN LEAVE.
    END.
    i = 0.
    FOR EACH bArticle NO-LOCK WHERE bArticle.stock AND bArticle.aantal GE 2 BY bArticle.artnr:
        IF NOT FixtureArticle(bArticle.artnr, 2) THEN NEXT.
        PUT UNFORMATTED "FIXTURE_ARTICLE=" bArticle.artnr "|" bArticle.aantal SKIP.
        i = i + 1.
        IF i EQ 20 THEN LEAVE.
    END.
END PROCEDURE.

PROCEDURE FixtureSetup:
    DEFINE INPUT PARAMETER piKlnr AS INTEGER NO-UNDO.
    DEFINE INPUT PARAMETER pcArt AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER pcApproval AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER plCreate AS LOGICAL NO-UNDO.
    DEFINE BUFFER bCustomer FOR klant.
    DEFINE BUFFER bArticle FOR artikel.
    DEFINE BUFFER bLastFactuur FOR factuur.
    DEFINE BUFFER bNewFactuur FOR factuur.
    DEFINE BUFFER bNewPak FOR pakbon.
    DEFINE BUFFER bNewBonLijn FOR bonlijn.
    DEFINE BUFFER bNewReservation FOR reservatie.
    DEFINE VARIABLE oHeader AS JsonObject NO-UNDO.
    DEFINE VARIABLE oLine AS JsonObject NO-UNDO.
    DEFINE VARIABLE oBon AS BonBE NO-UNDO.
    DEFINE VARIABLE oBonLijn AS BonLijnBE NO-UNDO.
    DEFINE VARIABLE oFactuur AS FactuurBE NO-UNDO.
    DEFINE VARIABLE oFacLijn AS FacLijnBE NO-UNDO.
    DEFINE VARIABLE oPakbon AS PakbonBE NO-UNDO.
    DEFINE VARIABLE oPakLijn AS PakLijnBE NO-UNDO.
    DEFINE VARIABLE lcPlan AS LONGCHAR NO-UNDO.
    DEFINE VARIABLE cApproval AS CHARACTER NO-UNDO.
    DEFINE VARIABLE iBon AS INTEGER NO-UNDO.
    DEFINE VARIABLE iBonLijn AS INTEGER NO-UNDO.
    DEFINE VARIABLE dBesteld AS DECIMAL NO-UNDO.

    IF piKlnr EQ ? OR piKlnr LE 0 OR pcArt EQ ? OR TRIM(pcArt) EQ "" THEN
        UNDO, THROW NEW AppError("Provide the approved test customer and article.").
    DO TRANSACTION:
        IF plCreate THEN DO:
            FIND bCustomer WHERE bCustomer.klnr EQ piKlnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            FIND bArticle WHERE bArticle.artnr EQ pcArt EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        END.
        ELSE DO:
            FIND bCustomer WHERE bCustomer.klnr EQ piKlnr NO-LOCK NO-ERROR.
            FIND bArticle WHERE bArticle.artnr EQ pcArt NO-LOCK NO-ERROR.
        END.
        IF NOT AVAILABLE bCustomer OR NOT AVAILABLE bArticle THEN
            UNDO, THROW NEW AppError("Fixture customer or article is missing or locked.").
        IF NOT FixtureCustomer(piKlnr) OR NOT FixtureArticle(pcArt, 2) OR bCustomer.besteld EQ ? THEN
            UNDO, THROW NEW AppError("Fixture customer or article does not qualify.").

        FIND LAST bLastFactuur USE-INDEX factuur-x1 NO-LOCK NO-ERROR.
        iFac = (IF AVAILABLE bLastFactuur THEN bLastFactuur.facnr ELSE 0) + 1.
        RELEASE bLastFactuur.
        IF iFac LT 1 OR iFac GT 9999999 OR iFac MODULO 10000 EQ 0 THEN
            UNDO, THROW NEW AppError("V12 next invoice number is outside the pilot range or an anchor.").
        oHeader = NEW JsonObject().
        oHeader:Add("action", "create one ZTEST fixture pair on LunaNew:4500").
        oHeader:Add("date", ISO-DATE(TODAY)).
        oHeader:Add("klnr", piKlnr).
        oHeader:Add("naam", bCustomer.naam).
        oHeader:Add("btw-reg", bCustomer.btw-reg).
        oHeader:Add("vperiode", bCustomer.btermijn).
        oHeader:Add("klant-besteld", bCustomer.besteld).
        oHeader:Add("artnr", bArticle.artnr).
        oHeader:Add("btw-kode", bArticle.btw-kode).
        oHeader:Add("aantal", bArticle.aantal).
        oHeader:Add("besteld-kl", bArticle.besteld-kl).
        oHeader:Add("gereserveerd", bArticle.gereserveerd).
        oHeader:Add("facnr", iFac).
        oHeader:Write(lcPlan).
        cApproval = STRING(HEX-ENCODE(SHA1-DIGEST(lcPlan))).

        IF NOT plCreate THEN DO:
            PUT UNFORMATTED STRING(lcPlan) SKIP "FIXTURE_APPROVAL=" cApproval SKIP.
            RETURN.
        END.
        IF pcApproval NE cApproval THEN
            UNDO, THROW NEW AppError("Fixture approval does not match the locked inputs or V12 next number.").

        PUT UNFORMATTED "SETUP_ORIGINAL" SKIP STRING(lcPlan) SKIP.
        RUN RowValues(INPUT (BUFFER bCustomer:HANDLE), "klnr naam btw-reg btermijn besteld to-boekhouding").
        RUN RowValues(INPUT (BUFFER bArticle:HANDLE), "artnr aantal gereserveerd besteld-kl winkel x-aantal uitverkoop").
        dBesteld = bArticle.besteld-kl.

        oHeader = NEW JsonObject().
        oHeader:Add("klnr", piKlnr).
        oHeader:Add("naam", bCustomer.naam).
        oHeader:Add("munt", "EUR").
        oHeader:Add("stempel", "V").
        oHeader:Add("type", "TEST").
        oHeader:Add("datum", ISO-DATE(TODAY)).
        oHeader:Add("opm", "ZTEST piece 7").
        oBon = NEW BonBE().
        iBon = CreatedKey(oBon:CreateBon(oHeader), "bonnr").
        oLine = NEW JsonObject().
        oLine:Add("artnr", bArticle.artnr).
        oLine:Add("omschrijving", "ZTEST piece 7").
        oLine:Add("aantal", 1).
        oLine:Add("teLeveren", 1).
        oLine:Add("vprijs", 10).
        oLine:Add("bedrag", 10).
        oLine:Add("btwKode", bArticle.btw-kode).
        oLine:Add("klnr", piKlnr).
        oBonLijn = NEW BonLijnBE().
        iBonLijn = CreatedKey(oBonLijn:CreateBonLijn(iBon, oLine), "lijnnr").
        FIND bNewBonLijn WHERE bNewBonLijn.bonnr EQ iBon AND bNewBonLijn.lijnnr EQ iBonLijn EXCLUSIVE-LOCK.
        FIND CURRENT bArticle EXCLUSIVE-LOCK.
        IF bNewBonLijn.gereserv NE 1 OR bArticle.besteld-kl NE dBesteld + 1 THEN
            UNDO, THROW NEW AppError("The standard order create did not reserve one piece.").
        ASSIGN bNewBonLijn.effectief-gereserv = 1
            bNewBonLijn.swEffectief = TRUE
            bArticle.aantal = bArticle.aantal - 1
            bArticle.gereserveerd = bArticle.gereserveerd + 1
            bCustomer.besteld = bCustomer.besteld + 10.
        CREATE bNewReservation.
        ASSIGN bNewReservation.bonnr = iBon bNewReservation.lijnnr = iBonLijn
            bNewReservation.artnr = bArticle.artnr bNewReservation.aantal = 1
            bNewReservation.datum = TODAY bNewReservation.naam = bCustomer.naam
            bNewReservation.klnr = piKlnr bNewReservation.omschr = bNewBonLijn.omschr.

        oHeader:Remove("stempel").
        oHeader:Add("stempel", "O").
        oPakbon = NEW PakbonBE().
        iPak = CreatedKey(oPakbon:CreatePakbon(oHeader), "paknr").
        FIND bNewPak WHERE bNewPak.paknr EQ iPak EXCLUSIVE-LOCK.
        bNewPak.btw-reg = bCustomer.btw-reg.
        oLine:Add("bonnr", iBon).
        oLine:Add("blijnnr", iBonLijn).
        oLine:Add("omschr", "ZTEST piece 7").
        oPakLijn = NEW PakLijnBE().
        oPakLijn:CreatePakLijn(iPak, oLine).

        oHeader:Add("facnr", iFac).
        oFactuur = NEW FactuurBE().
        oFactuur:CreateFactuur(oHeader).
        FIND bNewFactuur WHERE bNewFactuur.facnr EQ iFac EXCLUSIVE-LOCK.
        ASSIGN bNewFactuur.btw-reg = bCustomer.btw-reg
            bNewFactuur.vperiode = bCustomer.btermijn
            bNewFactuur.taal = bCustomer.taal.
        oLine:Remove("bonnr").
        oLine:Remove("blijnnr").
        oLine:Add("lijnnr", 1).
        oLine:Add("verkoopprijs", 10).
        oFacLijn = NEW FacLijnBE().
        oFacLijn:CreateFacLijn(iFac, oLine).

        IF iPak GT 9999999 OR NOT PakGate(iPak) OR NOT FacGate(iFac) THEN
            UNDO, THROW NEW AppError("Created rows failed the pilot gates; fixture creation rolled back.").
        VALIDATE bNewFactuur.
        VALIDATE bNewReservation.
        PUT UNFORMATTED "SETUP_BASELINE" SKIP.
        RUN SnapshotRows.
        PUT UNFORMATTED "FIXTURE_BON=" iBon SKIP "FIXTURE_BONLIJN=" iBonLijn SKIP.
        PUT UNFORMATTED "FIXTURE_PAK=" iPak SKIP "FIXTURE_FAC=" iFac SKIP.
    END.
    PUT UNFORMATTED "FIXTURE_COMMITTED" SKIP.
END PROCEDURE.

PROCEDURE UnlinkedFixture:
    DEFINE INPUT PARAMETER pcApproval AS CHARACTER NO-UNDO.
    DEFINE INPUT PARAMETER plCreate AS LOGICAL NO-UNDO.
    DEFINE BUFFER bLastPak FOR pakbon.
    DEFINE BUFFER bSys FOR syspara.
    DEFINE VARIABLE oPlan AS JsonObject NO-UNDO.
    DEFINE VARIABLE oHeader AS JsonObject NO-UNDO.
    DEFINE VARIABLE oLine AS JsonObject NO-UNDO.
    DEFINE VARIABLE oPak AS PakbonBE NO-UNDO.
    DEFINE VARIABLE oPakLijn AS PakLijnBE NO-UNDO.
    DEFINE VARIABLE lcPlan AS LONGCHAR NO-UNDO.
    DEFINE VARIABLE cApproval AS CHARACTER NO-UNDO.
    DEFINE VARIABLE iNextPak AS INTEGER NO-UNDO.
    DEFINE VARIABLE lPickup AS LOGICAL NO-UNDO.

    DO TRANSACTION ON ERROR UNDO, THROW:
        IF plCreate THEN DO:
            FIND bklant WHERE bklant.klnr EQ 11790 SHARE-LOCK NO-WAIT NO-ERROR.
            FIND bartikel WHERE bartikel.artnr EQ "123.206227" SHARE-LOCK NO-WAIT NO-ERROR.
        END.
        ELSE DO:
            FIND bklant WHERE bklant.klnr EQ 11790 NO-LOCK NO-ERROR.
            FIND bartikel WHERE bartikel.artnr EQ "123.206227" NO-LOCK NO-ERROR.
        END.
        FIND FIRST bSys NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bklant OR NOT AVAILABLE bartikel OR NOT AVAILABLE bSys THEN
            UNDO, THROW NEW AppError("Fixture inputs missing or locked.").
        IF NOT FixtureCustomer(11790) OR NOT FixtureArticle("123.206227", 1)
            OR (TRIM(bklant.vrtgw) NE "" AND bklant.vrtgw NE ?) NE TRUE THEN
            UNDO, THROW NEW AppError("Fixture customer or article does not qualify.").
        lPickup = (bSys.swAfhaallijst AND LOOKUP(bSys.klant, "Lichthuis,Reigel") EQ 0) EQ TRUE.
        FIND LAST bLastPak USE-INDEX pakbon-x1 NO-LOCK NO-ERROR.
        iNextPak = (IF AVAILABLE bLastPak THEN bLastPak.paknr ELSE 0) + 1.
        RELEASE bLastPak.
        IF iNextPak LT 1 OR iNextPak GT 9999999 THEN
            UNDO, THROW NEW AppError("Next pakbon number is outside the pilot range.").
        oPlan = NEW JsonObject().
        oPlan:Add("action", "create one unlinked EUR pakbon with one line of EUR 10 on LunaNew:4500").
        oPlan:Add("date", ISO-DATE(TODAY)).
        oPlan:Add("paknr", iNextPak).
        oPlan:Add("klnr", bklant.klnr).
        oPlan:Add("customer", bklant.naam).
        oPlan:Add("vatRegime", bklant.btw-reg).
        oPlan:Add("term", bklant.btermijn).
        oPlan:Add("representative", bklant.vrtgw).
        oPlan:Add("pickup", lPickup).
        oPlan:Add("article", bartikel.artnr).
        oPlan:Add("vatCode", bartikel.btw-kode).
        oPlan:Add("stock", bartikel.aantal).
        oPlan:Add("reserved", bartikel.gereserveerd).
        oPlan:Add("ordered", bartikel.besteld-kl).
        oPlan:Write(lcPlan).
        cApproval = STRING(HEX-ENCODE(SHA1-DIGEST(lcPlan))).
        PUT UNFORMATTED STRING(lcPlan) SKIP.
        IF NOT plCreate THEN DO:
            PUT UNFORMATTED "FIXTURE_APPROVAL=" cApproval SKIP.
            RETURN.
        END.
        IF pcApproval NE cApproval THEN
            UNDO, THROW NEW AppError("Fixture approval no longer matches the inputs and next pakbon number.").

        oHeader = NEW JsonObject().
        oHeader:Add("klnr", 11790).
        oHeader:Add("naam", bklant.naam).
        oHeader:Add("stempel", "O").
        oHeader:Add("munt", "EUR").
        oHeader:Add("datum", ISO-DATE(TODAY)).
        oHeader:Add("uRef", "ZTEST zonder orderbron").
        oPak = NEW PakbonBE().
        iPak = CreatedKey(oPak:CreatePakbon(oHeader), "paknr").
        IF iPak NE iNextPak THEN UNDO, THROW NEW AppError("Next pakbon number changed.").
        FIND bpakbon WHERE bpakbon.paknr EQ iPak EXCLUSIVE-LOCK.
        ASSIGN bpakbon.btw-reg = bklant.btw-reg bpakbon.taal = bklant.taal
            bpakbon.vperiode = bklant.btermijn bpakbon.vrtgw = bklant.vrtgw
            bpakbon.afgehaald = lPickup.
        oLine = NEW JsonObject().
        oLine:Add("artnr", bartikel.artnr).
        oLine:Add("omschr", "ZTEST zonder orderbron").
        oLine:Add("stempel", "O").
        oLine:Add("klnr", 11790).
        oLine:Add("aantal", 1).
        oLine:Add("teLeveren", 1).
        oLine:Add("vprijs", 10).
        oLine:Add("bedrag", 10).
        oLine:Add("btwKode", bartikel.btw-kode).
        oLine:Add("bonnr", 0).
        oLine:Add("blijnnr", 0).
        oPakLijn = NEW PakLijnBE().
        oPakLijn:CreatePakLijn(iPak, oLine).
        RUN UnlinkedSnapshot("unlinked-before").
    END.
    PUT UNFORMATTED "FIXTURE_PAK=" iPak SKIP "FIXTURE_COMMITTED" SKIP.
END PROCEDURE.

PROCEDURE UnlinkedSnapshot:
    DEFINE INPUT PARAMETER pcPhase AS CHARACTER NO-UNDO.
    DEFINE BUFFER bSys FOR syspara.
    DEFINE BUFFER bLastFac FOR factuur.
    DEFINE VARIABLE oMeta AS JsonObject NO-UNDO.
    DEFINE VARIABLE lcMeta AS LONGCHAR NO-UNDO.
    DEFINE VARIABLE iNextFac AS INTEGER NO-UNDO.
    DEFINE VARIABLE iPakLogs AS INTEGER NO-UNDO.
    DEFINE VARIABLE iFacLogs AS INTEGER NO-UNDO.
    DEFINE VARIABLE iAllLogs AS INTEGER NO-UNDO.

    FIND bpakbon WHERE bpakbon.paknr EQ iPak NO-LOCK.
    FIND FIRST bpaklijn WHERE bpaklijn.paknr EQ iPak NO-LOCK.
    FIND bklant WHERE bklant.klnr EQ 11790 NO-LOCK.
    FIND bartikel WHERE bartikel.artnr EQ "123.206227" NO-LOCK.
    FIND FIRST bSys NO-LOCK.
    IF (bpakbon.klnr EQ bklant.klnr AND bpakbon.u-ref EQ "ZTEST zonder orderbron"
        AND bpakbon.munt EQ "EUR" AND NOT bpakbon.swProforma AND bpakbon.plaatsing-wijze NE "Te plaatsen"
        AND bpakbon.projectnr EQ 0 AND bpakbon.btw-reg EQ bklant.btw-reg
        AND (bSys.swAfhaallijst EQ FALSE OR LOOKUP(bSys.klant, "Lichthuis,Reigel") GT 0 OR bpakbon.afgehaald)
        AND bpaklijn.bonnr EQ 0 AND bpaklijn.blijnnr EQ 0 AND bpaklijn.artnr EQ bartikel.artnr
        AND bpaklijn.aantal EQ 1 AND bpaklijn.vprijs EQ 10 AND bpaklijn.bedrag EQ 10
        AND bpaklijn.btw-kode EQ bartikel.btw-kode AND bpaklijn.groepnr EQ 0
        AND NOT bpaklijn.kolomtitel AND NOT bpaklijn.infolijn AND NOT bpaklijn.subtotaal
        AND NOT bpaklijn.swLed AND NOT bpaklijn.swSikta AND Ordinary(bpaklijn.artnr)
        AND NOT CAN-FIND(FIRST paklijn WHERE paklijn.paknr EQ iPak AND paklijn.lijnnr NE bpaklijn.lijnnr)
        AND NOT CAN-FIND(FIRST voorschot WHERE voorschot.klnr EQ 11790 AND voorschot.paknr EQ iPak)) NE TRUE THEN
        UNDO, THROW NEW AppError("Pakbon is not the approved unlinked fixture.").
    IF pcPhase EQ "unlinked-before" AND (bpakbon.stempel EQ "O" AND NOT bpakbon.validatie
        AND NOT bpakbon.afgedrukt AND bpakbon.facnr EQ 0 AND bpaklijn.te-leveren EQ 1
        AND bpaklijn.stempel EQ "O" AND FixtureArticle(bpaklijn.artnr, 1)) NE TRUE THEN
        UNDO, THROW NEW AppError("Unlinked fixture is not open.").
    IF pcPhase EQ "unlinked-middle" AND (bpakbon.stempel EQ "V" AND bpakbon.validatie
        AND bpakbon.afgedrukt AND bpakbon.facnr EQ 0 AND bpaklijn.te-leveren EQ 1) NE TRUE THEN
        UNDO, THROW NEW AppError("Unlinked fixture was not finalised as expected.").

    RUN RowValues(INPUT (BUFFER bpakbon:HANDLE), "paknr klnr stempel validatie afgedrukt compleet afgehaald facnr datum munt btw-reg vperiode vrtgw u-ref n-bedrag b-bedrag tot-btw btwkode").
    RUN RowValues(INPUT (BUFFER bpaklijn:HANDLE), "paknr lijnnr bonnr blijnnr artnr stempel aantal te-leveren vprijs btw-kode bedrag").
    RUN RowValues(INPUT (BUFFER bklant:HANDLE), "klnr besteld to-boekhouding").
    cDoc = ArtlogDocnr:Format("PAK", iPak).
    RUN ArticleRows(bpaklijn.artnr).
    FOR EACH bartlog NO-LOCK WHERE bartlog.artnr EQ bpaklijn.artnr BY bartlog.lijnnr:
        iAllLogs = iAllLogs + 1.
        IF bartlog.docnr NE cDoc THEN NEXT.
        IF (bartlog.aantal EQ -1 AND bartlog.beweging EQ "V" AND bartlog.kllev EQ 11790) NE TRUE THEN
            UNDO, THROW NEW AppError("Unexpected pakbon stock movement.").
        iPakLogs = iPakLogs + 1.
    END.
    IF iPakLogs NE (IF pcPhase EQ "unlinked-before" THEN 0 ELSE 1) THEN
        UNDO, THROW NEW AppError("Unexpected number of pakbon stock movements.").

    IF pcPhase EQ "unlinked-after" THEN DO:
        IF (bpakbon.stempel EQ "D" AND bpakbon.facnr EQ iFac AND bpaklijn.stempel EQ "D"
            AND bpaklijn.te-leveren EQ 0) NE TRUE THEN
            UNDO, THROW NEW AppError("Invoicing did not consume the approved pakbon line.").
        FIND bfactuur WHERE bfactuur.facnr EQ iFac NO-LOCK.
        FIND FIRST bfaclijn WHERE bfaclijn.facnr EQ iFac NO-LOCK.
        FIND FIRST bbetaal WHERE bbetaal.facnr EQ iFac NO-LOCK.
        FIND FIRST bbellijst WHERE bbellijst.facnr EQ iFac AND NOT bbellijst.swProforma NO-LOCK.
        IF (bfactuur.klnr EQ 11790 AND bfactuur.stempel EQ "V" AND bfactuur.type
            AND bfactuur.totaal EQ bfactuur.b-bedrag AND bfactuur.totaal GT 0 AND bklant.to-boekhouding
            AND bfaclijn.paknr EQ iPak AND bfaclijn.plijnnr EQ bpaklijn.lijnnr AND bfaclijn.type EQ "P"
            AND bfaclijn.bonnr EQ 0 AND bfaclijn.blijnnr EQ 0
            AND bfaclijn.artnr EQ bpaklijn.artnr AND bfaclijn.aantal EQ 1
            AND bbetaal.klnr EQ 11790 AND bbetaal.bedrag EQ bfactuur.totaal AND bbetaal.saldo EQ bfactuur.totaal
            AND bbellijst.klnr EQ 11790
            AND NOT CAN-FIND(FIRST faclijn WHERE faclijn.facnr EQ iFac AND faclijn.lijnnr NE bfaclijn.lijnnr)
            AND NOT CAN-FIND(FIRST betlijn WHERE betlijn.facnr EQ iFac)
            AND NOT CAN-FIND(FIRST voorschot WHERE voorschot.klnr EQ 11790 AND voorschot.facnr EQ iFac)) NE TRUE THEN
            UNDO, THROW NEW AppError("Unexpected invoice, source or payment rows.").
        RUN RowValues(INPUT (BUFFER bfactuur:HANDLE), "facnr klnr stempel type datum munt btw-reg vperiode vervaldat n-bedrag b-bedrag tot-btw voorschot totaal").
        RUN RowValues(INPUT (BUFFER bfaclijn:HANDLE), "facnr lijnnr paknr plijnnr bonnr blijnnr artnr type aantal bedrag btw-kode").
        RUN RowValues(INPUT (BUFFER bbetaal:HANDLE), "facnr klnr datum bedrag saldo vervaldat type munt aanm swBetaald").
        RUN RowValues(INPUT (BUFFER bbellijst:HANDLE), "facnr klnr swProforma aanm-datum1").
        cDoc = ArtlogDocnr:Format("FAC", iFac).
        FOR EACH bartlog NO-LOCK WHERE bartlog.artnr EQ bpaklijn.artnr AND bartlog.docnr EQ cDoc BY bartlog.lijnnr:
            RUN RowValues(INPUT (BUFFER bartlog:HANDLE), "artnr lijnnr docnr beweging aantal stock").
            iFacLogs = iFacLogs + 1.
        END.
        IF iFacLogs NE 0 THEN UNDO, THROW NEW AppError("Invoice booked stock again.").
    END.
    ELSE DO:
        FIND LAST bLastFac USE-INDEX factuur-x1 NO-LOCK NO-ERROR.
        iNextFac = (IF AVAILABLE bLastFac THEN bLastFac.facnr ELSE 0) + 1.
        IF iNextFac LT 1 OR iNextFac GT 9999999 OR iNextFac MODULO 10000 EQ 0 THEN
            UNDO, THROW NEW AppError("Next invoice number is outside the pilot range or an anchor.").
    END.
    FIND bartikel WHERE bartikel.artnr EQ bpaklijn.artnr NO-LOCK.
    oMeta = NEW JsonObject().
    oMeta:Add("lijnnr", bpaklijn.lijnnr).
    oMeta:Add("nextFac", iNextFac).
    oMeta:Add("stock", bartikel.aantal).
    oMeta:Add("reserved", bartikel.gereserveerd).
    oMeta:Add("ordered", bartikel.besteld-kl).
    oMeta:Add("shop", bartikel.winkel).
    oMeta:Add("xStock", bartikel.x-aantal).
    oMeta:Add("clearance", bartikel.uitverkoop).
    oMeta:Add("logCount", iAllLogs).
    oMeta:Write(lcMeta).
    PUT UNFORMATTED "META=" STRING(lcMeta) SKIP.
END PROCEDURE.

SESSION:NUMERIC-FORMAT = "AMERICAN".
cMode = ENTRY(1, SESSION:PARAMETER, "|").
IF LOOKUP(cMode, "unlinked-plan,unlinked-create,unlinked-before,unlinked-middle,unlinked-after") GT 0 THEN DO:
    RUN RequireFixtureDatabase.
    CASE cMode:
        WHEN "unlinked-plan" THEN RUN UnlinkedFixture("", FALSE).
        WHEN "unlinked-create" THEN RUN UnlinkedFixture(ENTRY(2, SESSION:PARAMETER, "|"), TRUE).
        OTHERWISE DO:
            iPak = INTEGER(ENTRY(2, SESSION:PARAMETER, "|")).
            IF cMode EQ "unlinked-after" THEN iFac = INTEGER(ENTRY(3, SESSION:PARAMETER, "|")).
            IF iPak EQ ? OR iPak LT 1 OR iPak GT 9999999
                OR (cMode EQ "unlinked-after" AND (iFac EQ ? OR iFac LT 1 OR iFac GT 9999999)) THEN
                UNDO, THROW NEW AppError("Invalid pilot document numbers.").
            RUN UnlinkedSnapshot(cMode).
        END.
    END CASE.
    PUT UNFORMATTED "SNAPSHOT_OK" SKIP.
    RETURN.
END.
IF LOOKUP(cMode, "fixture-inputs,fixture-plan,fixture-create") GT 0 THEN DO:
    RUN RequireFixtureDatabase.
    CASE cMode:
        WHEN "fixture-inputs" THEN
            RUN FixtureInputs.
        WHEN "fixture-plan" THEN DO:
            IF NUM-ENTRIES(SESSION:PARAMETER, "|") NE 3 THEN
                UNDO, THROW NEW AppError("Fixture plan requires klnr and artnr.").
            RUN FixtureSetup(INTEGER(ENTRY(2, SESSION:PARAMETER, "|")), ENTRY(3, SESSION:PARAMETER, "|"), "", FALSE).
        END.
        WHEN "fixture-create" THEN DO:
            IF NUM-ENTRIES(SESSION:PARAMETER, "|") NE 4 THEN
                UNDO, THROW NEW AppError("Fixture create requires klnr, artnr and approval.").
            RUN FixtureSetup(INTEGER(ENTRY(2, SESSION:PARAMETER, "|")), ENTRY(3, SESSION:PARAMETER, "|"),
                ENTRY(4, SESSION:PARAMETER, "|"), TRUE).
        END.
    END CASE.
    PUT UNFORMATTED "SNAPSHOT_OK" SKIP.
    RETURN.
END.
IF cMode EQ "find" THEN DO:
    iCount = 0.
    FOR EACH bpakbon NO-LOCK WHERE bpakbon.stempel EQ "O" BY bpakbon.paknr DESCENDING:
        IF NOT PakGate(bpakbon.paknr) THEN NEXT.
        PUT UNFORMATTED "CANDIDATE_PAK=" bpakbon.paknr SKIP.
        iCount = iCount + 1.
        IF iCount EQ 5 THEN LEAVE.
    END.
    iCount = 0.
    FOR EACH bfactuur NO-LOCK WHERE bfactuur.stempel EQ "O" BY bfactuur.facnr DESCENDING:
        IF NOT FacGate(bfactuur.facnr) THEN NEXT.
        PUT UNFORMATTED "CANDIDATE_FAC=" bfactuur.facnr SKIP.
        iCount = iCount + 1.
        IF iCount EQ 5 THEN LEAVE.
    END.
    PUT UNFORMATTED "SNAPSHOT_OK" SKIP.
    RETURN.
END.
IF LOOKUP(cMode, "baseline,snapshot") EQ 0 OR NUM-ENTRIES(SESSION:PARAMETER, "|") NE 3 THEN RETURN.
ASSIGN iPak = INTEGER(ENTRY(2, SESSION:PARAMETER, "|"))
    iFac = INTEGER(ENTRY(3, SESSION:PARAMETER, "|")).
IF iPak EQ ? OR iPak LE 0 OR iFac EQ ? OR iFac LE 0 THEN RETURN.
IF cMode EQ "baseline" AND (NOT PakGate(iPak) OR NOT FacGate(iFac)) THEN RETURN ERROR "Selected rows no longer match pilot gates".

RUN SnapshotRows.
PUT UNFORMATTED "SNAPSHOT_OK" SKIP.

PROCEDURE SnapshotRows:
FIND bpakbon WHERE bpakbon.paknr EQ iPak NO-LOCK.
RUN RowValues(INPUT (BUFFER bpakbon:HANDLE), "paknr klnr stempel validatie afgedrukt compleet facnr datum munt btw-reg n-bedrag recupel-bedrag kort-bedrag b-bedrag kvk-bedrag voorschot tot-btw btwkode btwtekst btwbasis btwbedrag").
FIND bklant WHERE bklant.klnr EQ bpakbon.klnr NO-LOCK.
RUN RowValues(INPUT (BUFFER bklant:HANDLE), "klnr besteld to-boekhouding").
cDoc = ArtlogDocnr:Format("PAK", iPak).
FOR EACH bpaklijn NO-LOCK WHERE bpaklijn.paknr EQ iPak BY bpaklijn.lijnnr:
    RUN RowValues(INPUT (BUFFER bpaklijn:HANDLE), "paknr lijnnr bonnr blijnnr artnr stempel aantal te-leveren afgehaald bedrag brutoprijs").
    FIND bbon WHERE bbon.bonnr EQ bpaklijn.bonnr NO-LOCK.
    RUN RowValues(INPUT (BUFFER bbon:HANDLE), "bonnr klnr stempel verzonden").
    FIND bbonlijn WHERE bbonlijn.bonnr EQ bpaklijn.bonnr AND bbonlijn.lijnnr EQ bpaklijn.blijnnr NO-LOCK.
    RUN RowValues(INPUT (BUFFER bbonlijn:HANDLE), "bonnr lijnnr artnr stempel te-leveren gereserv effectief-gereserv afgehaald").
    FOR EACH breservatie NO-LOCK WHERE breservatie.bonnr EQ bpaklijn.bonnr
        AND breservatie.lijnnr EQ bpaklijn.blijnnr BY breservatie.artnr:
        RUN RowValues(INPUT (BUFFER breservatie:HANDLE), "bonnr lijnnr artnr aantal datum klnr naam omschr").
    END.
    RUN ArticleRows(bpaklijn.artnr).
END.
FOR EACH bvoorschot NO-LOCK WHERE bvoorschot.klnr EQ bpakbon.klnr AND bvoorschot.paknr EQ iPak BY bvoorschot.lijnnr:
    RUN RowValues(INPUT (BUFFER bvoorschot:HANDLE), "klnr lijnnr paknr facnr bedrag swProforma swFactuur swLichtstudie").
END.

FIND bfactuur WHERE bfactuur.facnr EQ iFac NO-LOCK.
RUN RowValues(INPUT (BUFFER bfactuur:HANDLE), "facnr klnr stempel type datum munt btw-reg vperiode vervaldat bdatum swBetaald boekhouding swNoReferte swNomaled n-bedrag recupel-bedrag kort-bedrag b-bedrag kvk-bedrag voorschot totaal tot-btw btwkode btwtekst btwbasis btwbedrag").
FIND bklant WHERE bklant.klnr EQ bfactuur.klnr NO-LOCK.
RUN RowValues(INPUT (BUFFER bklant:HANDLE), "klnr besteld to-boekhouding").
cDoc = ArtlogDocnr:Format("FAC", iFac).
FOR EACH bfaclijn NO-LOCK WHERE bfaclijn.facnr EQ iFac BY bfaclijn.lijnnr:
    RUN RowValues(INPUT (BUFFER bfaclijn:HANDLE), "facnr lijnnr paknr bonnr blijnnr artnr aantal bedrag brutoprijs").
    RUN ArticleRows(bfaclijn.artnr).
END.
FOR EACH bbetaal NO-LOCK WHERE bbetaal.facnr EQ iFac:
    RUN RowValues(INPUT (BUFFER bbetaal:HANDLE), "facnr klnr datum bedrag saldo vervaldat type munt aanm swBetaald").
END.
FOR EACH bbetlijn NO-LOCK WHERE bbetlijn.facnr EQ iFac BY bbetlijn.lijnnr:
    RUN RowValues(INPUT (BUFFER bbetlijn:HANDLE), "facnr lijnnr bdatum bet-bedrag bwijze").
END.
FOR EACH bvoorschot NO-LOCK WHERE bvoorschot.klnr EQ bfactuur.klnr AND bvoorschot.facnr EQ iFac BY bvoorschot.lijnnr:
    RUN RowValues(INPUT (BUFFER bvoorschot:HANDLE), "klnr lijnnr paknr facnr bedrag swProforma swFactuur swLichtstudie").
END.
FOR EACH bbellijst NO-LOCK WHERE bbellijst.facnr EQ iFac BY bbellijst.klnr BY bbellijst.swProforma:
    RUN RowValues(INPUT (BUFFER bbellijst:HANDLE), "facnr klnr swProforma aanm-datum1").
END.
END PROCEDURE.
