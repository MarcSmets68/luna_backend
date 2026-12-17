USING Progress.Lang.*.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonObject.
USING Luna.BusinessLogic.ArtlogDocnr.
USING Luna.BusinessLogic.BonBE.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.NPPUitvoeringBE:

    DEFINE BUFFER bBon FOR bon.
    DEFINE BUFFER bLine FOR bonlijn.
    DEFINE BUFFER bOther FOR bonlijn.
    DEFINE BUFFER bStatus FOR bon_led.
    DEFINE BUFFER bTime FOR productietijd.
    DEFINE BUFFER bLast FOR productietijd.
    DEFINE BUFFER bArticle FOR artikel.

    METHOD PRIVATE LOGICAL WritesEnabled():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        cFlag = OS-GETENV("NPP_UITVOERING_WRITES_ENABLED":u).
        RETURN cFlag NE ? AND TRIM(cFlag) EQ "true":u.
    END METHOD.

    METHOD PRIVATE CHARACTER Programme(INPUT pcMode AS CHARACTER):
        CASE pcMode:
            WHEN "zagen":u THEN RETURN "ZAGEN":u.
            WHEN "assemblage":u THEN RETURN "PRODUCTIE":u.
            WHEN "sikta":u THEN RETURN "PRODUCTIE SIKTA":u.
            WHEN "fur":u THEN RETURN "PRODUCTIE FUR":u.
            WHEN "verpakking":u THEN RETURN "VERPAKKING":u.
        END CASE.
        UNDO, THROW NEW AppError("Onbekende uitvoeringstaak.":u, 400).
    END METHOD.

    METHOD PRIVATE LOGICAL Eligible(BUFFER pbLine FOR bonlijn, INPUT pcMode AS CHARACTER):
        IF pbLine.stempel EQ "D":u OR pbLine.hold NE FALSE OR pbLine.groepnr EQ ?
            OR pbLine.groepnr LT 0 OR pbLine.artnr EQ "" OR pbLine.artnr EQ ?
            OR pbLine.infolijn OR pbLine.kolomtitel OR pbLine.subtotaal THEN RETURN FALSE.
        IF pcMode EQ "sikta":u OR pcMode EQ "fur":u THEN
            RETURN pbLine.te-leveren GT 0 AND pbLine.gereserv LT pbLine.te-leveren
                AND (IF pcMode EQ "fur":u THEN pbLine.artnr BEGINS "NOMALED.FUR":u
                     ELSE NOT (pbLine.artnr BEGINS "NOMALED.FUR":u)
                         AND CAN-FIND(FIRST siktaspot WHERE siktaspot.categorie EQ "Type":u
                             AND siktaspot.waarde NE "":u AND pbLine.artnr BEGINS siktaspot.waarde)).
        IF NOT (pbLine.montage AND pbLine.swLed) THEN RETURN FALSE.
        IF pcMode EQ "verpakking":u THEN
            RETURN pbLine.ledmontage AND NOT pbLine.swEffectief
                AND pbLine.gereserv GT 0 AND pbLine.montage-datum NE ?.
        RETURN pbLine.gereserv EQ 0 AND pbLine.montage-datum EQ ?
            AND (pcMode EQ "zagen":u OR NOT pbLine.ledmontage).
    END METHOD.

    METHOD PRIVATE CHARACTER WorkState(INPUT pcProgramme AS CHARACTER, OUTPUT pcOwner AS CHARACTER):
        pcOwner = "":u.
        FIND LAST bLast NO-LOCK WHERE bLast.artnr EQ bLine.artnr
            AND bLast.bonnr EQ bLine.bonnr AND bLast.groepnr EQ bLine.groepnr
            AND bLast.programma EQ pcProgramme
            AND LOOKUP(bLast.actie, "Start,Herstart,Pauze,Stop,Afgewerkt,Klaar,Afgebroken":u) GT 0 NO-ERROR.
        IF NOT AVAILABLE bLast THEN RETURN "open":u.
        pcOwner = bLast.id.
        CASE bLast.actie:
            WHEN "Start":u OR WHEN "Herstart":u THEN RETURN "actief":u.
            WHEN "Pauze":u THEN RETURN "gepauzeerd":u.
            WHEN "Afgewerkt":u OR WHEN "Klaar":u THEN RETURN "afgewerkt":u.
        END CASE.
        RETURN "gestopt":u.
    END METHOD.

    METHOD PRIVATE LOGICAL CanStopZagen(INPUT pcMode AS CHARACTER, INPUT pcState AS CHARACTER, INPUT pcOwner AS CHARACTER):
        RETURN pcMode EQ "zagen":u AND bLine.montage-datum NE ?
            AND LOOKUP(pcState, "actief,gepauzeerd":u) GT 0
            AND pcOwner NE ? AND pcOwner NE "":u AND pcOwner NE "LUNA":u AND bLine.LockID EQ pcOwner.
    END METHOD.

    METHOD PRIVATE JsonObject TaskRow(INPUT pcMode AS CHARACTER):
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        oRow = NEW JsonObject().
        oRow:Add("mode":u, pcMode).
        oRow:Add("bonnr":u, bLine.bonnr).
        oRow:Add("groepnr":u, bLine.groepnr).
        oRow:Add("lijnnr":u, bLine.lijnnr).
        oRow:Add("klant":u, bBon.naam).
        oRow:Add("artnr":u, bLine.artnr).
        oRow:Add("omschrijving":u, bLine.omschr).
        oRow:Add("aantal":u, bLine.te-leveren).
        oRow:Add("gereserveerd":u, bLine.gereserv).
        oRow:Add("effectiefGereserveerd":u, bLine.effectief-gereserv).
        IF bBon.lev-dat EQ ? THEN oRow:AddNull("levDatum":u).
        ELSE oRow:Add("levDatum":u, STRING(YEAR(bBon.lev-dat), "9999":u) + "-":u
            + STRING(MONTH(bBon.lev-dat), "99":u) + "-":u + STRING(DAY(bBon.lev-dat), "99":u)).
        RETURN oRow.
    END METHOD.

    METHOD PUBLIC JsonObject GetQueue(INPUT pcMode AS CHARACTER):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
        DEFINE VARIABLE cProgramme AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOwner AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cState AS CHARACTER NO-UNDO.

        cProgramme = Programme(pcMode).
        oRows = NEW JsonArray().
        FOR EACH bLine NO-LOCK WHERE bLine.stempel NE "D":u AND bLine.hold EQ FALSE
                AND (pcMode EQ "sikta":u OR pcMode EQ "fur":u OR (bLine.montage AND bLine.swLed)),
            FIRST bBon NO-LOCK WHERE bBon.bonnr EQ bLine.bonnr
                AND bBon.stempel NE "O":u AND bBon.stempel NE "D":u
            BY (bBon.lev-dat EQ ?) BY bBon.lev-dat BY bLine.bonnr BY bLine.groepnr BY bLine.lijnnr:
            IF pcMode EQ "zagen":u THEN DO:
                cState = WorkState(cProgramme, OUTPUT cOwner).
                IF cState EQ "afgewerkt":u OR (NOT Eligible(BUFFER bLine, pcMode)
                    AND NOT CanStopZagen(pcMode, cState, cOwner)) THEN NEXT.
            END.
            ELSE IF NOT Eligible(BUFFER bLine, pcMode) THEN NEXT.
            oRows:Add(TaskRow(pcMode)).
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, oRows).
        oResult:Add("writesEnabled":u, WritesEnabled()).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE JsonObject Detail(INPUT pcMode AS CHARACTER):
        DEFINE BUFFER bPart FOR bon_led.
        DEFINE BUFFER bComponent FOR bonlijn_productie.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oParts AS JsonArray NO-UNDO.
        DEFINE VARIABLE oPart AS JsonObject NO-UNDO.
        DEFINE VARIABLE cOwner AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cState AS CHARACTER NO-UNDO.

        cState = WorkState(Programme(pcMode), OUTPUT cOwner).
        IF pcMode EQ "assemblage":u AND cState EQ "afgewerkt":u AND Eligible(BUFFER bLine, pcMode) THEN
            ASSIGN cState = "open":u cOwner = "":u.
        oResult = TaskRow(pcMode).
        oResult:Add("status":u, cState).
        oResult:Add("operator":u, cOwner).
        oResult:Add("writesEnabled":u, WritesEnabled()).
        oResult:Add("beschikbaar":u, Eligible(BUFFER bLine, pcMode)
            AND bBon.stempel NE "O":u AND bBon.stempel NE "D":u).
        oResult:Add("alleenStoppen":u, CanStopZagen(pcMode, cState, cOwner)
            AND NOT Eligible(BUFFER bLine, pcMode) AND bBon.stempel NE "O":u AND bBon.stempel NE "D":u).
        oParts = NEW JsonArray().
        IF pcMode EQ "sikta":u OR pcMode EQ "fur":u THEN
            FOR EACH bComponent NO-LOCK WHERE bComponent.bonnr EQ bLine.bonnr
                    AND bComponent.blijnnr EQ bLine.lijnnr BY bComponent.lijnnr:
                oPart = NEW JsonObject().
                oPart:Add("lijnnr":u, bComponent.lijnnr).
                oPart:Add("artnr":u, bComponent.artnr).
                oPart:Add("omschrijving":u, bComponent.omschr).
                oPart:Add("aantal":u, bComponent.aantal).
                oParts:Add(oPart).
            END.
        ELSE
            FOR EACH bPart NO-LOCK WHERE bPart.bonnr EQ bLine.bonnr AND bPart.groepnr EQ bLine.groepnr
                    AND bPart.led_lijn GT 0 AND bPart.led_lijn LT 100
                BY bPart.led_lijn BY bPart.lijnnr:
                oPart = NEW JsonObject().
                oPart:Add("lijnnr":u, bPart.lijnnr).
                oPart:Add("configuratie":u, bPart.led_lijn).
                oPart:Add("artnr":u, bPart.artnr).
                oPart:Add("omschrijving":u, bPart.opm).
                oParts:Add(oPart).
            END.
        oResult:Add("onderdelen":u, oParts).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID RequireSelection(INPUT piGroep AS INTEGER):
        IF NOT AVAILABLE bBon OR NOT AVAILABLE bLine OR bLine.groepnr NE piGroep THEN
            UNDO, THROW NEW AppError("Deze bon/groep/regel bestaat niet.":u, 404).
    END METHOD.

    METHOD PUBLIC JsonObject GetDetail(INPUT pcMode AS CHARACTER, INPUT piBon AS INTEGER,
        INPUT piGroep AS INTEGER, INPUT piLijn AS INTEGER):
        DEFINE VARIABLE cProgramme AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOwner AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cState AS CHARACTER NO-UNDO.
        cProgramme = Programme(pcMode).
        FIND bBon NO-LOCK WHERE bBon.bonnr EQ piBon NO-ERROR.
        FIND bLine NO-LOCK WHERE bLine.bonnr EQ piBon AND bLine.lijnnr EQ piLijn NO-ERROR.
        RequireSelection(piGroep).
        IF NOT Eligible(BUFFER bLine, pcMode) THEN DO:
            cState = WorkState(cProgramme, OUTPUT cOwner).
            IF cState NE "afgewerkt":u AND NOT CanStopZagen(pcMode, cState, cOwner) THEN
                UNDO, THROW NEW AppError("Deze regel staat niet op de gekozen werklijst.":u, 404).
        END.
        RETURN Detail(pcMode).
    END METHOD.

    METHOD PRIVATE VOID LockStatus(INPUT piLed AS INTEGER, INPUT piRow AS INTEGER,
        INPUT pcKind AS CHARACTER):
        FIND bStatus WHERE bStatus.bonnr EQ bLine.bonnr
            AND bStatus.groepnr EQ bLine.groepnr AND bStatus.led_lijn EQ piLed
            AND bStatus.lijnnr EQ piRow EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bStatus THEN
            UNDO, THROW NEW AppError("De groepsstatus is in gebruik.":u, 409).
        IF NOT AVAILABLE bStatus THEN
        DO:
            CREATE bStatus.
            ASSIGN bStatus.bonnr = bLine.bonnr bStatus.groepnr = bLine.groepnr
                bStatus.led_lijn = piLed bStatus.lijnnr = piRow bStatus.soort = pcKind.
            IF piLed EQ 0 THEN bStatus.artnr = "K00":u.
        END.
    END METHOD.

    METHOD PRIVATE VOID SetStatus(INPUT piStep AS INTEGER, INPUT pcStatus AS CHARACTER,
        INPUT pcActor AS CHARACTER, INPUT plDone AS LOGICAL):
        LockStatus(0, 90, "STATUS":u).
        ASSIGN bStatus.switch1 = plDone bStatus.comp = pcActor bStatus.datum = TODAY bStatus.opm = pcStatus.
        RELEASE bStatus.
        LockStatus(100, piStep, "PRODUCTIESTAP":u).
        ASSIGN bStatus.switch1 = FALSE bStatus.comp = pcActor bStatus.opm = pcStatus.
        RELEASE bStatus.
    END METHOD.

    METHOD PRIVATE VOID AppendTime(INPUT pcProgramme AS CHARACTER, INPUT pcAction AS CHARACTER,
        INPUT pcActor AS CHARACTER):
        DEFINE VARIABLE iNext AS INTEGER NO-UNDO INITIAL 1.
        FIND LAST bLast WHERE bLast.artnr EQ bLine.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bLast THEN
            UNDO, THROW NEW AppError("De tijdregistratie is in gebruik.":u, 409).
        IF AVAILABLE bLast THEN iNext = bLast.volgnr + 1.
        CREATE bTime.
        ASSIGN bTime.artnr = bLine.artnr bTime.volgnr = iNext bTime.datum = TODAY
            bTime.uur = STRING(TIME, "HH:MM:SS":u) bTime.bonnr = bLine.bonnr
            bTime.groepnr = bLine.groepnr bTime.programma = pcProgramme
            bTime.actie = pcAction bTime.id = pcActor.
        VALIDATE bTime.
        RELEASE bTime.
        RELEASE bLast.
    END METHOD.

    METHOD PRIVATE VOID RequireReservations(INPUT pcMode AS CHARACTER):
        DEFINE BUFFER bPurchase FOR ordlijn.
        DEFINE BUFFER bPart FOR bonlijn_productie.
        DEFINE BUFFER bDrawing FOR bon_led.
        DEFINE BUFFER bComponent FOR artikel.
        DEFINE BUFFER bFixedBom FOR artlijn.

        IF pcMode EQ "assemblage":u THEN
        DO:
            IF bLine.besteld LE 0 OR bLine.besteld EQ ?
                OR NOT CAN-FIND(FIRST bDrawing WHERE bDrawing.bonnr EQ bLine.bonnr
                    AND bDrawing.groepnr EQ bLine.groepnr AND bDrawing.led_lijn EQ 0
                    AND bDrawing.lijnnr EQ 70) THEN
                UNDO, THROW NEW AppError("Rond eerst de productievoorbereiding af.":u, 409).
            FOR EACH bOther NO-LOCK WHERE bOther.bonnr EQ bLine.bonnr AND bOther.groepnr EQ bLine.groepnr
                AND bOther.lijnnr NE bLine.lijnnr AND bOther.stempel NE "D":u AND bOther.hold EQ FALSE
                AND NOT bOther.infolijn AND NOT bOther.kolomtitel AND NOT bOther.subtotaal:
                IF bOther.gereserv GT bOther.effectief-gereserv THEN
                    UNDO, THROW NEW AppError("Bevestig eerst de open reservaties.":u, 409).
            END.
        END.
        IF pcMode EQ "sikta":u OR pcMode EQ "fur":u THEN
        DO:
            IF bLine.productie-datum NE ? AND CAN-FIND(FIRST bFixedBom
                WHERE bFixedBom.artnr EQ bLine.artnr AND bFixedBom.swVast EQ TRUE) THEN
                UNDO, THROW NEW AppError("Deze bonlijn is al geproduceerd. Controleer eerst de vaste BOM-afboeking.":u, 409).
            IF CAN-FIND(FIRST bPurchase WHERE bPurchase.bonnr EQ bLine.bonnr
                AND bPurchase.blijnnr EQ bLine.lijnnr AND (bPurchase.volgnr EQ 0 OR bPurchase.volgnr EQ ?)
                AND bPurchase.stempel NE "D":u AND bPurchase.te-leveren GT 0) THEN
                UNDO, THROW NEW AppError("Er staat nog een inkoopbestelling open voor deze bonlijn.":u, 409).
            FOR EACH bPart NO-LOCK WHERE bPart.bonnr EQ bLine.bonnr AND bPart.blijnnr EQ bLine.lijnnr:
                FIND bComponent NO-LOCK WHERE bComponent.artnr EQ bPart.artnr NO-ERROR.
                IF NOT AVAILABLE bComponent OR (bComponent.type NE "led_montage":u AND bPart.swEffectief NE TRUE) THEN
                    UNDO, THROW NEW AppError("Bevestig eerst de reservering van de productieonderdelen.":u, 409).
            END.
        END.
    END METHOD.

    METHOD PUBLIC JsonObject ApplyAction(INPUT pcMode AS CHARACTER, INPUT piBon AS INTEGER,
        INPUT piGroep AS INTEGER, INPUT piLijn AS INTEGER, INPUT pcAction AS CHARACTER,
        INPUT pcActor AS CHARACTER, INPUT pcLocation AS CHARACTER):
        DEFINE VARIABLE cProgramme AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOther AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cOwner AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cState AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cEvent AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cLocation AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lStopZagen AS LOGICAL NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        IF NOT WritesEnabled() THEN
            UNDO, THROW NEW AppError("Uitvoeringsacties zijn uitgeschakeld.":u, 403).
        IF pcActor EQ ? OR TRIM(pcActor) EQ "" OR pcActor EQ "LUNA":u THEN
            UNDO, THROW NEW AppError("Geen geldige uitvoerder.":u, 403).
        cProgramme = Programme(pcMode).
        cLocation = TRIM(pcLocation).
        IF cLocation EQ ? OR INDEX(cLocation, "/":u) GT 0 OR LENGTH(cLocation) GT 10 THEN
            UNDO, THROW NEW AppError("Geef één magazijnlocatie van maximaal 10 tekens op.":u, 400).
        IF LOOKUP(pcAction, "start,pauze,stop,afwerken":u) EQ 0 THEN
            UNDO, THROW NEW AppError("Onbekende uitvoeringsactie.":u, 400).

        DO TRANSACTION:
            FIND bBon WHERE bBon.bonnr EQ piBon EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bBon THEN UNDO, THROW NEW AppError("De bon is in gebruik.":u, 409).
            FIND bLine WHERE bLine.bonnr EQ piBon AND bLine.lijnnr EQ piLijn EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bLine THEN UNDO, THROW NEW AppError("De bonlijn is in gebruik.":u, 409).
            RequireSelection(piGroep).
            IF pcAction EQ "stop":u THEN DO:
                cState = WorkState(cProgramme, OUTPUT cOwner).
                lStopZagen = CanStopZagen(pcMode, cState, cOwner).
            END.
            IF bBon.stempel EQ "O":u OR bBon.stempel EQ "D":u
                OR (NOT Eligible(BUFFER bLine, pcMode) AND NOT lStopZagen)
                OR NOT (bBon.LockID EQ "LUNA":u OR bBon.LockID EQ "" OR bBon.LockID EQ pcActor)
                OR NOT (bLine.LockID EQ "LUNA":u OR bLine.LockID EQ "" OR bLine.LockID EQ pcActor) THEN
                UNDO, THROW NEW AppError("Deze regel is niet meer beschikbaar voor deze taak.":u, 409).

            FOR EACH bOther NO-LOCK WHERE bOther.bonnr EQ piBon AND bOther.groepnr EQ piGroep
                    AND bOther.lijnnr NE piLijn AND bOther.stempel NE "D":u:
                IF (pcMode EQ "assemblage":u AND bOther.montage AND bOther.swLed
                        AND bOther.montage-datum EQ ?)
                   OR (Eligible(BUFFER bOther, pcMode) AND
                       (bOther.artnr EQ bLine.artnr OR pcMode EQ "verpakking":u)) THEN
                    UNDO, THROW NEW AppError("De groep bevat meerdere regels voor dezelfde taakstatus.":u, 409).
            END.
            DO i = 1 TO 5:
                cOther = ENTRY(i, "ZAGEN,PRODUCTIE,PRODUCTIE SIKTA,PRODUCTIE FUR,VERPAKKING":u).
                IF cOther NE cProgramme AND
                    LOOKUP(WorkState(cOther, OUTPUT cOwner), "actief,gepauzeerd":u) GT 0 THEN
                    UNDO, THROW NEW AppError("Sluit eerst de actieve taak voor deze regel af.":u, 409).
            END.
            cState = WorkState(cProgramme, OUTPUT cOwner).
            IF LOOKUP(cState, "actief,gepauzeerd":u) GT 0
                AND (cOwner NE pcActor OR bLine.LockID NE pcActor) THEN
                UNDO, THROW NEW AppError("Een andere uitvoerder heeft deze taak geopend.":u, 409).
            IF bLine.LockID EQ pcActor AND LOOKUP(cState, "actief,gepauzeerd":u) EQ 0 THEN
                UNDO, THROW NEW AppError("De bestaande claim kan niet aan deze taak worden gekoppeld.":u, 409).

            CASE pcAction:
                WHEN "start":u THEN DO:
                    IF LOOKUP(cState, "open,gestopt,gepauzeerd":u) EQ 0
                        AND NOT (pcMode EQ "assemblage":u AND cState EQ "afgewerkt":u) THEN
                        UNDO, THROW NEW AppError("Deze taak kan nu niet gestart worden.":u, 409).
                    RequireReservations(pcMode).
                    cEvent = IF cState EQ "gepauzeerd":u THEN "Herstart":u ELSE "Start":u.
                END.
                WHEN "pauze":u THEN DO:
                    IF cState NE "actief":u THEN UNDO, THROW NEW AppError("De taak is niet actief.":u, 409).
                    cEvent = "Pauze":u.
                END.
                WHEN "stop":u THEN DO:
                    IF LOOKUP(cState, "actief,gepauzeerd":u) EQ 0 THEN
                        UNDO, THROW NEW AppError("De taak is niet actief of gepauzeerd.":u, 409).
                    cEvent = "Stop":u.
                END.
                WHEN "afwerken":u THEN DO:
                    IF cState NE "actief":u THEN UNDO, THROW NEW AppError("De taak is niet actief.":u, 409).
                    RequireReservations(pcMode).
                    cEvent = IF pcMode EQ "verpakking":u THEN "Klaar":u ELSE "Afgewerkt":u.
                END.
            END CASE.

            FIND bArticle WHERE bArticle.artnr EQ bLine.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bArticle OR NOT AVAILABLE bArticle THEN
                UNDO, THROW NEW AppError("Het taakartikel is niet beschikbaar.":u, 409).

            IF LOOKUP(pcMode, "sikta,fur":u) GT 0 AND cEvent EQ "Start":u THEN
                bLine.besteld = bLine.te-leveren - bLine.gereserv.
            ApplyTask(pcMode, pcAction, pcActor, cLocation).
            IF pcAction EQ "afwerken":u AND LOOKUP(pcMode, "verpakking,sikta,fur":u) GT 0 THEN
                AppendTime(cProgramme, "Locatie":u, pcActor).
            IF pcAction EQ "afwerken":u AND LOOKUP(pcMode, "sikta,fur":u) GT 0 THEN
                AppendTime(cProgramme, "Verw.onderdelen":u, pcActor).
            AppendTime(cProgramme, cEvent, pcActor).
            oResult = Detail(pcMode).
            RELEASE bArticle.
            RELEASE bLine.
            RELEASE bBon.
            CATCH oDbError AS Progress.Lang.SysError:
                IF oDbError:GetMessageNum(1) EQ 132 THEN
                    UNDO, THROW NEW AppError("Gelijktijdige boeking: herlaad de taak en probeer opnieuw.":u, 409).
                UNDO, THROW oDbError.
            END CATCH.
        END.
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID ApplyTask(INPUT pcMode AS CHARACTER, INPUT pcAction AS CHARACTER,
        INPUT pcActor AS CHARACTER, INPUT pcLocation AS CHARACTER):
        DEFINE VARIABLE lDone AS LOGICAL NO-UNDO.
        DEFINE VARIABLE cStatus AS CHARACTER NO-UNDO.
        lDone = pcAction EQ "afwerken":u.
        bLine.LockID = IF pcAction EQ "start":u OR pcAction EQ "pauze":u THEN pcActor ELSE "LUNA":u.
        CASE pcMode:
            WHEN "assemblage":u THEN DO:
                CASE pcAction:
                    WHEN "start":u THEN cStatus = "IN PRODUCTIE":u.
                    WHEN "pauze":u THEN cStatus = "PRODUCTIE GEPAUZEERD":u.
                    WHEN "stop":u THEN cStatus = "PRODUCTIE ONDERBROKEN":u.
                    WHEN "afwerken":u THEN cStatus = "PRODUCTIE KLAAR":u.
                END CASE.
                SetStatus(7, cStatus, pcActor, lDone).
                IF lDone THEN DO:
                    LockStatus(0, 44, "INFOLIJN":u).
                    ASSIGN bStatus.opm = STRING(TODAY) bStatus.datum = TODAY bStatus.comp = pcActor
                        bLine.ledmontage = TRUE.
                    RELEASE bStatus.
                END.
            END.
            WHEN "verpakking":u THEN DO:
                CASE pcAction:
                    WHEN "start":u THEN cStatus = "VERPAKKING IN UITVOERING":u.
                    WHEN "stop":u THEN cStatus = "VERPAKKING ONDERBROKEN":u.
                    WHEN "afwerken":u THEN cStatus = "VERPAKT":u.
                END CASE.
                IF pcAction NE "pauze":u THEN SetStatus(9, cStatus, pcActor, lDone).
                IF lDone THEN DO:
                    SetLocation(pcLocation).
                    bLine.swEffectief = TRUE.
                END.
            END.
            WHEN "sikta":u OR WHEN "fur":u THEN DO:
                IF lDone THEN DO:
                    SetLocation(pcLocation).
                    FinishSikta(pcActor).
                END.
            END.
        END CASE.
    END METHOD.

    METHOD PRIVATE VOID SetLocation(INPUT pcLocation AS CHARACTER):
        IF pcLocation EQ "":u THEN RETURN.
        IF bBon.magazijn EQ ? OR bBon.magazijn EQ "":u THEN bBon.magazijn = pcLocation.
        ELSE IF LOOKUP(pcLocation, bBon.magazijn, "/":u) EQ 0 THEN
            bBon.magazijn = bBon.magazijn + "/":u + pcLocation.
    END METHOD.

    METHOD PRIVATE VOID FinishSikta(INPUT pcActor AS CHARACTER):
        DEFINE BUFFER bPart FOR bonlijn_productie.
        DEFINE BUFFER bPick FOR bonlijn_productie.
        DEFINE BUFFER bComponent FOR artikel.
        DEFINE BUFFER bBom FOR artlijn.
        DEFINE BUFFER bDuplicate FOR artlijn.
        DEFINE BUFFER bRequired FOR artlijn.
        DEFINE BUFFER bOrderLine FOR ordlijn.
        DEFINE VARIABLE dProduction AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dUsed AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dFactor AS DECIMAL NO-UNDO.
        DEFINE VARIABLE dOffAantal AS DECIMAL NO-UNDO INITIAL ?.
        DEFINE VARIABLE cFixedUsed AS CHARACTER NO-UNDO.
        DEFINE VARIABLE oBonBE AS BonBE NO-UNDO.

        dProduction = bLine.besteld.
        IF dProduction EQ ? OR dProduction LE 0 OR dProduction NE bLine.te-leveren - bLine.gereserv THEN
            UNDO, THROW NEW AppError("Het te produceren saldo is gewijzigd. Stop en start de taak opnieuw.":u, 409).

        FOR EACH bRequired NO-LOCK WHERE bRequired.artnr EQ bArticle.artnr:
            FIND FIRST bPart WHERE bPart.bonnr EQ bLine.bonnr
                AND bPart.blijnnr EQ bLine.lijnnr AND bPart.artnr EQ bRequired.l-artnr
                AND bPart.lijnnr EQ bRequired.lijnnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bPart THEN
                UNDO, THROW NEW AppError("Een productieonderdeel is in gebruik of gewijzigd.":u, 409).
            IF NOT AVAILABLE bPart AND NOT CAN-FIND(FIRST bDuplicate WHERE bDuplicate.artnr EQ bRequired.artnr
                AND bDuplicate.l-artnr EQ bRequired.l-artnr AND bDuplicate.lijnnr NE bRequired.lijnnr) THEN DO:
                FIND FIRST bPart WHERE bPart.bonnr EQ bLine.bonnr
                    AND bPart.blijnnr EQ bLine.lijnnr AND bPart.artnr EQ bRequired.l-artnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bPart THEN
                    UNDO, THROW NEW AppError("Een productieonderdeel is in gebruik of gewijzigd.":u, 409).
            END.
            IF NOT AVAILABLE bPart THEN
                UNDO, THROW NEW AppError("Een BOM-onderdeel ontbreekt op de productiebonlijn.":u, 409).
            RELEASE bPart.
        END.

        FOR EACH bPick NO-LOCK WHERE bPick.bonnr EQ bLine.bonnr AND bPick.blijnnr EQ bLine.lijnnr
            BY bPick.artnr BY bPick.lijnnr:
            FIND bPart WHERE ROWID(bPart) EQ ROWID(bPick) EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bPart OR NOT AVAILABLE bPart THEN
                UNDO, THROW NEW AppError("Een productieonderdeel is in gebruik of gewijzigd.":u, 409).
            FIND bComponent WHERE bComponent.artnr EQ bPart.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bComponent OR NOT AVAILABLE bComponent OR bComponent.artnr EQ bArticle.artnr THEN
                UNDO, THROW NEW AppError("Een onderdeelartikel is niet beschikbaar voor afboeking.":u, 409).

            FIND bBom NO-LOCK WHERE bBom.artnr EQ bArticle.artnr AND bBom.lijnnr EQ bPart.lijnnr
                AND bBom.l-artnr EQ bPart.artnr NO-ERROR.
            IF NOT AVAILABLE bBom THEN DO:
                FIND FIRST bBom NO-LOCK WHERE bBom.artnr EQ bArticle.artnr AND bBom.l-artnr EQ bPart.artnr NO-ERROR.
                IF AVAILABLE bBom AND CAN-FIND(FIRST bDuplicate WHERE bDuplicate.artnr EQ bArticle.artnr
                    AND bDuplicate.l-artnr EQ bPart.artnr AND bDuplicate.lijnnr NE bBom.lijnnr) THEN
                    UNDO, THROW NEW AppError("Het productieonderdeel heeft geen eenduidige BOM-factor.":u, 409).
            END.
            dFactor = IF AVAILABLE bBom THEN bBom.aantal ELSE 1.
            IF AVAILABLE bBom AND bBom.swVast THEN DO:
                IF dOffAantal EQ ? THEN DO:
                    oBonBE = NEW BonBE().
                    dOffAantal = oBonBE:GetOffAantal(BUFFER bBon, BUFFER bLine).
                END.
                dUsed = dFactor * dOffAantal.
                IF bPart.aantal NE dUsed OR LOOKUP(STRING(bBom.lijnnr), cFixedUsed) GT 0 THEN
                    UNDO, THROW NEW AppError("De vaste BOM-hoeveelheid komt niet eenduidig overeen met de open productieregels.":u, 409).
                cFixedUsed = cFixedUsed + STRING(bBom.lijnnr) + ",":u.
            END.
            ELSE dUsed = dProduction * dFactor.
            IF dUsed EQ ? OR dUsed LE 0 OR bPart.aantal EQ ? OR bPart.aantal LT dUsed THEN
                UNDO, THROW NEW AppError("Onvoldoende open hoeveelheid van een productieonderdeel.":u, 409).

            IF bPart.aantal EQ dUsed AND CAN-FIND(FIRST bOrderLine WHERE bOrderLine.bonnr EQ bPart.bonnr
                AND bOrderLine.blijnnr EQ bPart.blijnnr AND bOrderLine.volgnr EQ bPart.lijnnr
                AND bOrderLine.stempel NE "D":u) THEN
                UNDO, THROW NEW AppError("Een actieve inkooplink blokkeert het verwijderen van het productieonderdeel.":u, 409).

            IF bComponent.type NE "led_montage":u THEN DO:
                IF bPart.swEffectief NE TRUE OR bPart.gereserv EQ ? OR bPart.effectief-gereserv EQ ?
                    OR bComponent.gereserveerd EQ ? OR bPart.gereserv LT dUsed
                    OR bPart.effectief-gereserv LT dUsed OR bComponent.gereserveerd LT dUsed THEN
                    UNDO, THROW NEW AppError("Een productieonderdeel is niet voldoende effectief gereserveerd.":u, 409).
                ASSIGN bComponent.gereserveerd = bComponent.gereserveerd - dUsed
                    bPart.gereserv = bPart.gereserv - dUsed
                    bPart.effectief-gereserv = bPart.effectief-gereserv - dUsed.
                ProductionLog(BUFFER bComponent, - dUsed, bPart.omschr, pcActor).
            END.
            bPart.aantal = bPart.aantal - dUsed.
            IF bPart.aantal EQ 0 THEN DELETE bPart.
            ELSE IF bPart.effectief-gereserv EQ 0 THEN bPart.swEffectief = FALSE.
            RELEASE bPart.
            RELEASE bComponent.
        END.

        ASSIGN bArticle.gereserveerd = bArticle.gereserveerd + dProduction
            bLine.gereserv = bLine.gereserv + dProduction
            bLine.effectief-gereserv = bLine.effectief-gereserv + dProduction
            bLine.besteld = bLine.besteld - dProduction
            bLine.swEffectief = TRUE
            bLine.LockID = "":u
            bLine.montage-datum = TODAY
            bLine.productie-datum = TODAY
            bLine.productie-id = pcActor.
        ProductionLog(BUFFER bArticle, dProduction, bLine.omschr, pcActor).
    END METHOD.

    METHOD PRIVATE VOID ProductionLog(BUFFER pbArticle FOR artikel, INPUT pdAmount AS DECIMAL,
        INPUT pcOmschrijving AS CHARACTER, INPUT pcActor AS CHARACTER):
        DEFINE BUFFER bLog FOR artlog.
        DEFINE BUFFER bPrevious FOR artlog.
        DEFINE BUFFER bCurrency FOR munt.
        DEFINE VARIABLE iNext AS INTEGER NO-UNDO INITIAL 1.
        FIND LAST bPrevious WHERE bPrevious.artnr EQ pbArticle.artnr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
        IF LOCKED bPrevious THEN UNDO, THROW NEW AppError("Het voorraadlogboek is in gebruik.":u, 409).
        IF AVAILABLE bPrevious THEN iNext = bPrevious.lijnnr + 1.
        FIND bCurrency NO-LOCK WHERE bCurrency.kode EQ pbArticle.munt NO-ERROR.
        CREATE bLog.
        ASSIGN bLog.artnr = pbArticle.artnr bLog.lijnnr = iNext bLog.datum = TODAY
            bLog.uur = STRING(TIME, "HH:MM:SS":u)
            bLog.docnr = ArtlogDocnr:Format("BON":u, bLine.bonnr)
            bLog.omschr = pcOmschrijving bLog.kllev = bBon.klnr bLog.naam = bBon.naam
            bLog.beweging = "P":u bLog.aantal = pdAmount bLog.aprijs = pbArticle.aprijs
            bLog.munt = pbArticle.munt bLog.koers = (IF AVAILABLE bCurrency THEN bCurrency.koers ELSE 1)
            bLog.opm = "PRODUCTIE SIKTA":u bLog.id = pcActor
            bLog.stock = pbArticle.aantal + pbArticle.gereserveerd + pbArticle.winkel + pbArticle.x-aantal.
        VALIDATE bLog.
        RELEASE bLog.
        RELEASE bPrevious.
    END METHOD.
END CLASS.
