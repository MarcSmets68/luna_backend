USING Progress.Lang.AppError.
USING Progress.Lang.SysError.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.JsonError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.ProjectPlaatsingBE:

    DEFINE PRIVATE VARIABLE cAdres AS CHARACTER NO-UNDO INITIAL "naam,naam1,adres,postnr,stad".
    DEFINE PRIVATE VARIABLE cWerf AS CHARACTER NO-UNDO INITIAL "lnaam,lnaam1,ladres,lpostnr,lstad".
    DEFINE PRIVATE VARIABLE cProject AS CHARACTER NO-UNDO INITIAL
        "datum,klnr,klnr1,klnr2,klnr3,u-ref,ontwerper,uitwerker,uitwerker2,opvolger,type,land,btw-nr,kort-kont,korting,vperiode,btw-reg,commissie,comm_perc,comm_bedrag,opm,contact-nr,timing,datum_aanvang,datum_elec,datum_bezetting,datum_plaatsing,datum_ingebruik,datum_toebehoren,check_toebehoren,datum_inbouw,check_inbouw,datum_opbouw,check_opbouw".
    DEFINE PRIVATE VARIABLE cPlaatsing AS CHARACTER NO-UNDO INITIAL
        "datum,klnr,vrtgw,project,factuur,plaatsing,plaatsingsdatum,prijs,magazijn,sw_voorbereiding,voorbereiding,sw_opvolging,opvolging,opm,facturatie".
    DEFINE PRIVATE VARIABLE cContact AS CHARACTER NO-UNDO INITIAL
        "klnr,naam,aktiviteit,net-tel,tel,net-fax,fax,gsm,email".
    DEFINE PRIVATE VARIABLE cIntern AS CHARACTER NO-UNDO INITIAL "datum,opm,aantal_uren,id".
    DEFINE PRIVATE VARIABLE cNotitie AS CHARACTER NO-UNDO INITIAL "datum,id,opm".

    METHOD PUBLIC STATIC LOGICAL IsWritesEnabled():
        DEFINE VARIABLE cFlag AS CHARACTER NO-UNDO.
        cFlag = OS-GETENV("PROJECT_PLAATSING_WRITES_ENABLED":u).
        RETURN cFlag NE ? AND CAPS(TRIM(cFlag)) EQ "TRUE":u.
    END METHOD.

    METHOD PUBLIC STATIC VOID RequireWrites():
        IF NOT IsWritesEnabled() THEN
            UNDO, THROW NEW AppError("Project- en plaatsingswrites zijn uitgeschakeld.":u, 403).
    END METHOD.

    METHOD PRIVATE JsonObject ReadFields(INPUT phBuffer AS HANDLE, INPUT pcFields AS CHARACTER):
        DEFINE VARIABLE oFields AS JsonObject NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE cName AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lValue AS LOGICAL NO-UNDO.

        oFields = NEW JsonObject().
        DO i = 1 TO NUM-ENTRIES(pcFields):
            cName = ENTRY(i, pcFields).
            hField = phBuffer:BUFFER-FIELD(cName).
            CASE hField:DATA-TYPE:
                WHEN "CHARACTER":u THEN oFields:Add(cName, STRING(hField:BUFFER-VALUE)).
                WHEN "INTEGER":u THEN oFields:Add(cName, INTEGER(hField:BUFFER-VALUE)).
                WHEN "DECIMAL":u THEN oFields:Add(cName, DECIMAL(hField:BUFFER-VALUE)).
                WHEN "LOGICAL":u THEN DO:
                    lValue = hField:BUFFER-VALUE.
                    oFields:Add(cName, lValue).
                END.
                WHEN "DATE":u THEN oFields:Add(cName, DATE(hField:BUFFER-VALUE)).
            END CASE.
        END.
        RETURN oFields.
    END METHOD.

    METHOD PRIVATE VOID ApplyFields(INPUT phBuffer AS HANDLE, INPUT poFields AS JsonObject,
                                   INPUT pcFields AS CHARACTER):
        DEFINE VARIABLE cNames AS CHARACTER EXTENT NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE cName AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cValue AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cRoundTrip AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cCodepage AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iMax AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        cNames = poFields:GetNames().
        cCodepage = DBCODEPAGE("LunaNew":u).
        DO i = 1 TO EXTENT(cNames):
            cName = cNames[i].
            IF LOOKUP(cName, pcFields) EQ 0 THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("Veld &1 kan niet worden opgeslagen.":u, cName), 400).
            hField = phBuffer:BUFFER-FIELD(cName).
            IF poFields:IsNull(cName) THEN DO:
                hField:BUFFER-VALUE = ?.
                NEXT.
            END.
            CASE hField:DATA-TYPE:
                WHEN "CHARACTER":u THEN DO:
                    cValue = poFields:GetCharacter(cName).
                    iMax = INTEGER(ENTRY(1, ENTRY(2, hField:FORMAT, "(":u), ")":u)).
                    cRoundTrip = CODEPAGE-CONVERT(CODEPAGE-CONVERT(cValue, cCodepage),
                                                  SESSION:CPINTERNAL, cCodepage) NO-ERROR.
                    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR cRoundTrip EQ ?
                    OR MD5-DIGEST(cRoundTrip) NE MD5-DIGEST(cValue)
                    OR LENGTH(cValue) GT iMax THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("Ongeldige tekst of lengte voor &1.":u, cName), 400).
                    hField:BUFFER-VALUE = cValue.
                END.
                WHEN "INTEGER":u THEN hField:BUFFER-VALUE = poFields:GetInteger(cName).
                WHEN "DECIMAL":u THEN hField:BUFFER-VALUE = poFields:GetDecimal(cName).
                WHEN "LOGICAL":u THEN hField:BUFFER-VALUE = poFields:GetLogical(cName).
                WHEN "DATE":u THEN hField:BUFFER-VALUE = poFields:GetDate(cName).
            END CASE.
        END.
    END METHOD.

    METHOD PRIVATE VOID RequireCustomer(INPUT piKlnr AS INTEGER, BUFFER pbKlant FOR klant):
        IF piKlnr EQ ? OR piKlnr LE 0 THEN
            UNDO, THROW NEW AppError("Kies een klant.":u, 400).
        FIND pbKlant WHERE pbKlant.klnr EQ piKlnr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE pbKlant OR pbKlant.blokkeren NE FALSE THEN
            UNDO, THROW NEW AppError("Klant ontbreekt of is geblokkeerd.":u, 400).
    END METHOD.

    METHOD PRIVATE VOID AddressDefaults(INPUT phHeader AS HANDLE, BUFFER pbKlant FOR klant):
        phHeader:BUFFER-FIELD("naam":u):BUFFER-VALUE = pbKlant.naam.
        phHeader:BUFFER-FIELD("naam1":u):BUFFER-VALUE = pbKlant.naam1.
        phHeader:BUFFER-FIELD("adres":u):BUFFER-VALUE = pbKlant.adres.
        phHeader:BUFFER-FIELD("postnr":u):BUFFER-VALUE = pbKlant.postnr.
        phHeader:BUFFER-FIELD("stad":u):BUFFER-VALUE = pbKlant.stad.
    END METHOD.

    METHOD PRIVATE VOID PutForeignPost(INPUT pcLand AS CHARACTER, INPUT pcPostnr AS CHARACTER,
                                       INPUT pcStad AS CHARACTER):
        DEFINE BUFFER bPost FOR post.
        IF pcLand EQ ? OR pcLand EQ "":u OR pcLand EQ "BE":u
        OR pcStad EQ ? OR TRIM(pcStad) EQ "":u THEN RETURN.
        FIND FIRST bPost WHERE bPost.land EQ pcLand AND bPost.stad EQ pcStad NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bPost THEN DO:
            IF LENGTH(pcStad) GT 25 THEN
                UNDO, THROW NEW AppError("Buitenlandse postplaats mag maximaal 25 tekens bevatten.":u, 400).
            CREATE bPost.
            ASSIGN bPost.land = pcLand bPost.stad = pcStad bPost.postnr = pcPostnr.
        END.
    END METHOD.

    METHOD PRIVATE CHARACTER VersionOf(INPUT poState AS JsonObject):
        DEFINE VARIABLE lcState AS LONGCHAR NO-UNDO.
        poState:Write(lcState).
        RETURN STRING(HEX-ENCODE(SHA1-DIGEST(lcState))).
    END METHOD.

    METHOD PRIVATE VOID CheckVersion(INPUT poState AS JsonObject, INPUT poBody AS JsonObject):
        IF NOT poBody:Has("version":u) OR poBody:IsNull("version":u)
        OR poBody:GetCharacter("version":u) NE VersionOf(poState) THEN
            UNDO, THROW NEW AppError("Dossier is gewijzigd. Vernieuw het dossier voordat u opslaat.":u, 409).
    END METHOD.

    METHOD PRIVATE VOID ReportDuplicateKey(INPUT poError AS SysError):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DO i = 1 TO poError:NumMessages:
            IF poError:GetMessageNum(i) EQ 132 THEN
                UNDO, THROW NEW AppError("Nummer is inmiddels in gebruik. Vernieuw het dossier.":u, 409).
        END.
    END METHOD.

    METHOD PRIVATE VOID CheckKeys(INPUT poBody AS JsonObject, INPUT pcFields AS CHARACTER):
        DEFINE VARIABLE cNames AS CHARACTER EXTENT NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        cNames = poBody:GetNames().
        DO i = 1 TO EXTENT(cNames):
            IF LOOKUP(cNames[i], pcFields) EQ 0 THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("Onbekend veld &1.":u, cNames[i]), 400).
        END.
    END METHOD.

    METHOD PRIVATE INTEGER RowKey(INPUT poRow AS JsonObject, INPUT piMax AS INTEGER,
                                  INPUT piStep AS INTEGER, INPUT poCurrent AS JsonArray):
        DEFINE VARIABLE iKey AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE oCurrent AS JsonObject NO-UNDO.
        IF NOT poRow:Has("lijnnr":u) THEN RETURN piMax + piStep.
        iKey = poRow:GetInteger("lijnnr":u).
        DO i = 1 TO poCurrent:Length:
            oCurrent = poCurrent:GetJsonObject(i).
            IF iKey EQ oCurrent:GetInteger("lijnnr":u) THEN RETURN iKey.
        END.
        UNDO, THROW NEW AppError("Lijn behoort niet tot dit dossier of is gewijzigd.":u, 409).
    END METHOD.

    METHOD PUBLIC JsonObject Config():
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE lTiming AS LOGICAL NO-UNDO.
        DEFINE BUFFER bSys FOR syspara.
        oResult = NEW JsonObject().
        FIND FIRST bSys NO-LOCK NO-ERROR.
        lTiming = (IF AVAILABLE bSys THEN bSys.klant NE "Cone Lighting":u ELSE TRUE).
        oResult:Add("writesEnabled":u, IsWritesEnabled()).
        oResult:Add("geenTimingDefault":u, lTiming).
        oResult:Add("klantContactEnabled":u, AVAILABLE bSys AND bSys.swContact EQ TRUE).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject Projects(INPUT piProjectnr AS INTEGER, INPUT piKlnr AS INTEGER,
                                     INPUT piPage AS INTEGER):
        DEFINE BUFFER bProject FOR project.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
        DEFINE VARIABLE iSkip AS INTEGER NO-UNDO.
        DEFINE VARIABLE lMore AS LOGICAL NO-UNDO.
        oRows = NEW JsonArray().
        iSkip = (piPage - 1) * 25.
        FOR EACH bProject NO-LOCK WHERE (piProjectnr EQ 0 OR bProject.projectnr EQ piProjectnr)
            AND (piKlnr EQ 0 OR bProject.klnr EQ piKlnr) BY bProject.projectnr DESCENDING:
            IF iSkip GT 0 THEN DO:
                iSkip = iSkip - 1.
                NEXT.
            END.
            IF oRows:Length EQ 25 THEN DO:
                lMore = TRUE.
                LEAVE.
            END.
            oRows:Add(ReadFields(BUFFER bProject:HANDLE, "projectnr,klnr,naam,u-ref,datum,stempel,fase":u)).
        END.
        oResult = NEW JsonObject().
        oResult:Add("items":u, oRows).
        oResult:Add("page":u, piPage).
        oResult:Add("hasMore":u, lMore).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE JsonObject ProjectState(BUFFER pbHeader FOR project, INPUT plLock AS LOGICAL):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        oResult = NEW JsonObject().
        oResult:Add("kop":u, ReadFields(BUFFER pbHeader:HANDLE, cProject + ",":u + cAdres + ",":u + cWerf
            + ",projectnr,stempel,fase,besteld_toebehoren,besteld_inbouw,besteld_opbouw,klassementmap,calculatie,calculatie_betaald,calculatie_gefactureerd,calculatie_facnr,calculatie_invoice,calculatie_terug,calculatie_bdatum,calculatie_idatum,calculatie_tdatum,calculatie_bwijze,calculatie_betid,offertes":u)).
        oResult:Add("contacten":u, Readproj_contact(pbHeader.projectnr, plLock)).
        oResult:Add("uren":u, Readproj_intern(pbHeader.projectnr, plLock)).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject GetProject(INPUT piNr AS INTEGER):
        DEFINE BUFFER bHeader FOR project.
        DEFINE VARIABLE oState AS JsonObject NO-UNDO.
        FIND bHeader WHERE bHeader.projectnr EQ piNr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bHeader THEN
            UNDO, THROW NEW AppError("Project niet gevonden.":u, 404).
        oState = ProjectState(BUFFER bHeader, FALSE).
        oState:Add("version":u, VersionOf(oState)).
        RETURN oState.
    END METHOD.

    METHOD PUBLIC JsonObject SaveProject(INPUT piNr AS INTEGER, INPUT poBody AS JsonObject,
                                           INPUT pcUser AS CHARACTER):
        RETURN SaveProject(piNr, poBody, pcUser, FALSE).
    END METHOD.

    METHOD PUBLIC JsonObject SaveProject(INPUT piNr AS INTEGER, INPUT poBody AS JsonObject,
                                           INPUT pcUser AS CHARACTER, INPUT plAdmin AS LOGICAL):
        DEFINE BUFFER bHeader FOR project.
        DEFINE BUFFER bLast FOR project.
        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bSys FOR syspara.
        DEFINE BUFFER bAdres FOR klant-adr.
        DEFINE BUFFER bTermijn FOR btermijn.
        DEFINE BUFFER bBtw FOR btw-regime.
        DEFINE BUFFER bContact FOR klant-contact.
        DEFINE BUFFER bRol FOR klant.
        DEFINE VARIABLE iRol AS INTEGER NO-UNDO.
        DEFINE VARIABLE lCone AS LOGICAL NO-UNDO.
        DEFINE VARIABLE iNr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE oState AS JsonObject NO-UNDO.
        DEFINE VARIABLE oHead AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        RequireWrites().
        CheckKeys(poBody, "kop,version,contacten,uren":u).
        oHead = poBody:GetJsonObject("kop":u).
        DO TRANSACTION:
            IF piNr EQ 0 THEN DO:
                FIND LAST bLast USE-INDEX project-x1 EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bLast THEN
                    UNDO, THROW NEW AppError("Projectnummering is in gebruik. Probeer opnieuw.":u, 409).
                iNr = (IF AVAILABLE bLast THEN bLast.projectnr + 1 ELSE 1).
                CREATE bHeader.
                ASSIGN bHeader.projectnr = iNr bHeader.datum = TODAY.
                FIND FIRST bSys NO-LOCK NO-ERROR.
                lCone = AVAILABLE bSys AND bSys.klant EQ "Cone Lighting":u.
                FIND FIRST bTermijn WHERE bTermijn.standaard NO-LOCK NO-ERROR.
                FIND FIRST bBtw WHERE bBtw.standaard NO-LOCK NO-ERROR.
                ASSIGN bHeader.stempel = "O":u bHeader.fase = "Ontwerp":u
                    bHeader.timing = NOT lCone
                    bHeader.calculatie = "Geen":u
                    bHeader.calcul_prijs = (IF AVAILABLE bSys THEN bSys.calcul_prijs1 ELSE 0)
                    bHeader.ontwerper = pcUser
                    bHeader.uitwerker = (IF lCone THEN "":u ELSE pcUser)
                    bHeader.opvolger = (IF lCone THEN "":u ELSE pcUser)
                    bHeader.vperiode = (IF AVAILABLE bTermijn THEN bTermijn.kode ELSE "":u)
                    bHeader.btw-reg = (IF AVAILABLE bBtw THEN bBtw.kode ELSE 1).
                oState = NEW JsonObject().
                oState:Add("contacten":u, NEW JsonArray()).
                oState:Add("uren":u, NEW JsonArray()).
            END.
            ELSE DO:
                iNr = piNr.
                FIND bHeader WHERE bHeader.projectnr EQ iNr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bHeader THEN
                    UNDO, THROW NEW AppError("Project is in gebruik.":u, 409).
                IF NOT AVAILABLE bHeader THEN
                    UNDO, THROW NEW AppError("Project niet gevonden.":u, 404).
                IF bHeader.stempel NE "O":u OR bHeader.stempel EQ ? THEN
                    UNDO, THROW NEW AppError("Project staat niet open.":u, 409).
                oState = ProjectState(BUFFER bHeader, TRUE).
                CheckVersion(oState, poBody).
            END.

            iKlnr = (IF oHead:Has("klnr":u) THEN oHead:GetInteger("klnr":u) ELSE bHeader.klnr).
            RequireCustomer(iKlnr, BUFFER bKlant).
            IF piNr EQ 0 OR iKlnr NE bHeader.klnr THEN DO:
                AddressDefaults(BUFFER bHeader:HANDLE, BUFFER bKlant).
                ASSIGN bHeader.land = bKlant.land bHeader.btw-nr = bKlant.btw-nr
                    bHeader.kort-kont = bKlant.kort-kont bHeader.opm = bKlant.opm.
                FIND FIRST bAdres OF bKlant WHERE bAdres.standaard NO-LOCK NO-ERROR.
                IF NOT AVAILABLE bAdres THEN FIND FIRST bAdres OF bKlant NO-LOCK NO-ERROR.
                ASSIGN
                    bHeader.lnaam = (IF AVAILABLE bAdres THEN bAdres.naam ELSE bKlant.naam)
                    bHeader.lnaam1 = (IF AVAILABLE bAdres THEN bAdres.naam1 ELSE bKlant.naam1)
                    bHeader.ladres = (IF AVAILABLE bAdres THEN bAdres.adres ELSE bKlant.adres)
                    bHeader.lpostnr = (IF AVAILABLE bAdres THEN bAdres.postnr ELSE bKlant.postnr)
                    bHeader.lstad = (IF AVAILABLE bAdres THEN bAdres.stad ELSE bKlant.stad).
            END.
            ApplyFields(BUFFER bHeader:HANDLE, oHead, cProject + ",":u + cWerf + ",":u + cAdres).
            IF bHeader.datum EQ ? THEN
                UNDO, THROW NEW AppError("Vul een dossierdatum in.":u, 400).
            IF bHeader.timing EQ ? OR (NOT bHeader.timing AND bHeader.datum_toebehoren EQ ?
            AND bHeader.datum_inbouw EQ ? AND bHeader.datum_opbouw EQ ?) THEN
                UNDO, THROW NEW AppError("Vul bij timing minstens een datum te bestellen in.":u, 400).
            DO iRol = 1 TO 3:
                IF NOT oHead:Has("klnr":u + STRING(iRol)) THEN NEXT.
                iKlnr = oHead:GetInteger("klnr":u + STRING(iRol)).
                IF iKlnr GT 0 THEN RequireCustomer(iKlnr, BUFFER bRol).
            END.
            IF bHeader.contact-nr GT 0 AND
            (oHead:Has("contact-nr":u) OR oHead:Has("klnr1":u)) THEN DO:
                FIND FIRST bContact WHERE bContact.klnr EQ bHeader.klnr1
                    AND bContact.lijnnr EQ bHeader.contact-nr NO-LOCK NO-ERROR.
                IF NOT AVAILABLE bContact THEN
                    UNDO, THROW NEW AppError("Contact hoort niet bij klantrol 1.":u, 400).
            END.
            PutForeignPost(bHeader.land, bHeader.lpostnr, bHeader.lstad).
            IF poBody:Has("contacten":u) THEN
                Saveproj_contact(iNr, poBody:GetJsonArray("contacten":u),
                    oState:GetJsonArray("contacten":u)).
            IF poBody:Has("uren":u) THEN
                Saveproj_intern(iNr, poBody:GetJsonArray("uren":u),
                    oState:GetJsonArray("uren":u), pcUser, plAdmin).

            VALIDATE bHeader.
            oResult = ProjectState(BUFFER bHeader, FALSE).
            oResult:Add("version":u, VersionOf(oResult)).
            RELEASE bHeader.
        END.
        RETURN oResult.

        CATCH oJsonError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige velden of veldtypes in het dossier.":u, 400).
        END CATCH.
        CATCH oDbError AS SysError:
            ReportDuplicateKey(oDbError).
            UNDO, THROW oDbError.
        END CATCH.
    END METHOD.

    METHOD PRIVATE JsonArray Readproj_contact(INPUT piNr AS INTEGER, INPUT plLock AS LOGICAL):
        DEFINE BUFFER bScan FOR proj_contact.
        DEFINE BUFFER bLock FOR proj_contact.
        DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
        oRows = NEW JsonArray().
        FOR EACH bScan WHERE bScan.projectnr EQ piNr NO-LOCK BY bScan.lijnnr:
            IF plLock THEN DO:
                FIND bLock WHERE bLock.projectnr EQ piNr AND bLock.lijnnr EQ bScan.lijnnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bLock OR NOT AVAILABLE bLock THEN
                    UNDO, THROW NEW AppError("Dossierlijn is gewijzigd of in gebruik.":u, 409).
                oRows:Add(ReadFields(BUFFER bLock:HANDLE, "lijnnr,":u + cContact)).
                RELEASE bLock.
            END.
            ELSE oRows:Add(ReadFields(BUFFER bScan:HANDLE, "lijnnr,":u + cContact)).
        END.
        RETURN oRows.
    END METHOD.

    METHOD PRIVATE VOID Saveproj_contact(INPUT piNr AS INTEGER, INPUT poRows AS JsonArray,
        INPUT poCurrent AS JsonArray):
        DEFINE BUFFER bRow FOR proj_contact.
        DEFINE BUFFER bKlant FOR klant.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE oOld AS JsonObject NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iHighest AS INTEGER NO-UNDO.
        DEFINE VARIABLE iNr AS INTEGER NO-UNDO.
        DEFINE VARIABLE cDesired AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKeys AS CHARACTER NO-UNDO.

        IF poRows:Length GT 200 THEN
            UNDO, THROW NEW AppError("Maximaal 200 lijnen per invoerset.":u, 400).
        /* V12 numbers new children from the highest line still in the draft. */
        DO i = 1 TO poRows:Length:
            oRow = poRows:GetJsonObject(i).
            IF oRow:Has("lijnnr":u) THEN
                iHighest = MAXIMUM(iHighest, RowKey(oRow, 0, 1, poCurrent)).
        END.
        cKeys = ListKeys(poCurrent).
        FOR EACH bRow WHERE bRow.projectnr EQ piNr NO-LOCK:
            IF LOOKUP(STRING(bRow.lijnnr), cKeys) EQ 0 THEN
                UNDO, THROW NEW AppError("Dossierlijnen zijn inmiddels gewijzigd.":u, 409).
        END.
        DO i = 1 TO poRows:Length:
            oRow = poRows:GetJsonObject(i).
            iNr = RowKey(oRow, iHighest, 1, poCurrent).
            IF LOOKUP(STRING(iNr), cDesired) GT 0 THEN
                UNDO, THROW NEW AppError("Dubbele dossierlijn.":u, 400).
            cDesired = cDesired + (IF cDesired EQ "":u THEN "":u ELSE ",":u) + STRING(iNr).
            IF oRow:Has("lijnnr":u) THEN DO:
                FIND bRow WHERE bRow.projectnr EQ piNr AND bRow.lijnnr EQ iNr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bRow OR NOT AVAILABLE bRow THEN
                    UNDO, THROW NEW AppError("Dossierlijn is gewijzigd of in gebruik.":u, 409).
                oRow:Remove("lijnnr":u).
            END.
            ELSE DO:
                iHighest = iNr.
                /* The last deleted line number may be reused in the same draft. */
                FIND bRow WHERE bRow.projectnr EQ piNr AND bRow.lijnnr EQ iNr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bRow THEN
                    UNDO, THROW NEW AppError("Dossierlijn is in gebruik.":u, 409).
                IF AVAILABLE bRow THEN DELETE bRow.
                CREATE bRow.
                ASSIGN bRow.projectnr = piNr bRow.lijnnr = iNr.
            END.
            ApplyFields(BUFFER bRow:HANDLE, oRow, cContact).
            IF oRow:Has("klnr":u) AND bRow.klnr GT 0 THEN
                RequireCustomer(bRow.klnr, BUFFER bKlant).

            VALIDATE bRow.
            RELEASE bRow.
        END.
        DO i = 1 TO poCurrent:Length:
            oOld = poCurrent:GetJsonObject(i).
            iNr = oOld:GetInteger("lijnnr":u).
            IF LOOKUP(STRING(iNr), cDesired) GT 0 THEN NEXT.
            FIND bRow WHERE bRow.projectnr EQ piNr AND bRow.lijnnr EQ iNr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bRow OR NOT AVAILABLE bRow THEN
                UNDO, THROW NEW AppError("Dossierlijn is gewijzigd of in gebruik.":u, 409).
            DELETE bRow.
        END.

    END METHOD.

    METHOD PRIVATE JsonArray Readproj_intern(INPUT piNr AS INTEGER, INPUT plLock AS LOGICAL):
        DEFINE BUFFER bScan FOR proj_intern.
        DEFINE BUFFER bLock FOR proj_intern.
        DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
        oRows = NEW JsonArray().
        FOR EACH bScan WHERE bScan.projectnr EQ piNr NO-LOCK BY bScan.lijnnr:
            IF plLock THEN DO:
                FIND bLock WHERE bLock.projectnr EQ piNr AND bLock.lijnnr EQ bScan.lijnnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bLock OR NOT AVAILABLE bLock THEN
                    UNDO, THROW NEW AppError("Dossierlijn is gewijzigd of in gebruik.":u, 409).
                oRows:Add(ReadFields(BUFFER bLock:HANDLE, "lijnnr,":u + cIntern)).
                RELEASE bLock.
            END.
            ELSE oRows:Add(ReadFields(BUFFER bScan:HANDLE, "lijnnr,":u + cIntern)).
        END.
        RETURN oRows.
    END METHOD.

    METHOD PRIVATE VOID Saveproj_intern(INPUT piNr AS INTEGER, INPUT poRows AS JsonArray,
        INPUT poCurrent AS JsonArray, INPUT pcUser AS CHARACTER, INPUT plAdmin AS LOGICAL):
        DEFINE BUFFER bRow FOR proj_intern.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE oOld AS JsonObject NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iHighest AS INTEGER NO-UNDO.
        DEFINE VARIABLE iNr AS INTEGER NO-UNDO.
        DEFINE VARIABLE cDesired AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKeys AS CHARACTER NO-UNDO.

        IF poRows:Length GT 200 THEN
            UNDO, THROW NEW AppError("Maximaal 200 lijnen per invoerset.":u, 400).
        /* V12 numbers new children from the highest line still in the draft. */
        DO i = 1 TO poRows:Length:
            oRow = poRows:GetJsonObject(i).
            IF oRow:Has("lijnnr":u) THEN
                iHighest = MAXIMUM(iHighest, RowKey(oRow, 0, 1, poCurrent)).
        END.
        cKeys = ListKeys(poCurrent).
        FOR EACH bRow WHERE bRow.projectnr EQ piNr NO-LOCK:
            IF LOOKUP(STRING(bRow.lijnnr), cKeys) EQ 0 THEN
                UNDO, THROW NEW AppError("Dossierlijnen zijn inmiddels gewijzigd.":u, 409).
        END.
        DO i = 1 TO poRows:Length:
            oRow = poRows:GetJsonObject(i).
            iNr = RowKey(oRow, iHighest, 1, poCurrent).
            IF LOOKUP(STRING(iNr), cDesired) GT 0 THEN
                UNDO, THROW NEW AppError("Dubbele dossierlijn.":u, 400).
            cDesired = cDesired + (IF cDesired EQ "":u THEN "":u ELSE ",":u) + STRING(iNr).
            IF oRow:Has("lijnnr":u) THEN DO:
                FIND bRow WHERE bRow.projectnr EQ piNr AND bRow.lijnnr EQ iNr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bRow OR NOT AVAILABLE bRow THEN
                    UNDO, THROW NEW AppError("Dossierlijn is gewijzigd of in gebruik.":u, 409).
                oRow:Remove("lijnnr":u).
            END.
            ELSE DO:
                iHighest = iNr.
                /* The last deleted line number may be reused in the same draft. */
                FIND bRow WHERE bRow.projectnr EQ piNr AND bRow.lijnnr EQ iNr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bRow THEN
                    UNDO, THROW NEW AppError("Dossierlijn is in gebruik.":u, 409).
                IF AVAILABLE bRow THEN DELETE bRow.
                CREATE bRow.
                ASSIGN bRow.projectnr = piNr bRow.lijnnr = iNr bRow.datum = TODAY bRow.id = pcUser.
            END.
            IF NOT plAdmin AND oRow:Has("id":u)
                AND TRIM(oRow:GetCharacter("id":u)) NE TRIM(IF bRow.id EQ ? THEN "":u ELSE bRow.id) THEN
                UNDO, THROW NEW AppError("Alleen beheerders mogen de gebruiker van interne uren wijzigen.":u, 403).
            ApplyFields(BUFFER bRow:HANDLE, oRow, cIntern).

            VALIDATE bRow.
            RELEASE bRow.
        END.
        DO i = 1 TO poCurrent:Length:
            oOld = poCurrent:GetJsonObject(i).
            iNr = oOld:GetInteger("lijnnr":u).
            IF LOOKUP(STRING(iNr), cDesired) GT 0 THEN NEXT.
            FIND bRow WHERE bRow.projectnr EQ piNr AND bRow.lijnnr EQ iNr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bRow OR NOT AVAILABLE bRow THEN
                UNDO, THROW NEW AppError("Dossierlijn is gewijzigd of in gebruik.":u, 409).
            DELETE bRow.
        END.

    END METHOD.

    METHOD PRIVATE JsonObject PlaatsingState(BUFFER pbHeader FOR plaatsing, INPUT plLock AS LOGICAL):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        oResult = NEW JsonObject().
        oResult:Add("kop":u, ReadFields(BUFFER pbHeader:HANDLE, cPlaatsing + ",":u + cAdres + ",":u + cWerf
            + ",planr,bonnr,facnummers,datum-afsluiting,contact,klassementmap,werkbonmap":u)).
        oResult:Add("notities":u, Readplaatsinglijn(pbHeader.planr, plLock)).
        RETURN oResult.
    END METHOD.

    METHOD PUBLIC JsonObject GetPlaatsing(INPUT piNr AS INTEGER):
        DEFINE BUFFER bHeader FOR plaatsing.
        DEFINE VARIABLE oState AS JsonObject NO-UNDO.
        FIND bHeader WHERE bHeader.planr EQ piNr NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bHeader THEN
            UNDO, THROW NEW AppError("Plaatsing niet gevonden.":u, 404).
        oState = PlaatsingState(BUFFER bHeader, FALSE).
        oState:Add("version":u, VersionOf(oState)).
        RETURN oState.
    END METHOD.

    METHOD PUBLIC JsonObject SavePlaatsing(INPUT piNr AS INTEGER, INPUT poBody AS JsonObject,
                                           INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bHeader FOR plaatsing.
        DEFINE BUFFER bLast FOR plaatsing.
        DEFINE BUFFER bKlant FOR klant.
        DEFINE BUFFER bVrtgw FOR vrtgw.
        DEFINE VARIABLE dLast AS DATE NO-UNDO.
        DEFINE VARIABLE iNr AS INTEGER NO-UNDO.
        DEFINE VARIABLE iKlnr AS INTEGER NO-UNDO.
        DEFINE VARIABLE oState AS JsonObject NO-UNDO.
        DEFINE VARIABLE oHead AS JsonObject NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.

        RequireWrites().
        CheckKeys(poBody, "kop,version,notities":u).
        oHead = poBody:GetJsonObject("kop":u).
        DO TRANSACTION:
            IF piNr EQ 0 THEN DO:
                FIND LAST bLast USE-INDEX plaatsing-x1 EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bLast THEN
                    UNDO, THROW NEW AppError("Plaatsingsnummering is in gebruik. Probeer opnieuw.":u, 409).
                iNr = (IF AVAILABLE bLast THEN bLast.planr + 1 ELSE 1).
                CREATE bHeader.
                ASSIGN bHeader.planr = iNr bHeader.datum = TODAY.

                oState = NEW JsonObject().
                oState:Add("notities":u, NEW JsonArray()).
            END.
            ELSE DO:
                iNr = piNr.
                FIND bHeader WHERE bHeader.planr EQ iNr EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bHeader THEN
                    UNDO, THROW NEW AppError("Plaatsing is in gebruik.":u, 409).
                IF NOT AVAILABLE bHeader THEN
                    UNDO, THROW NEW AppError("Plaatsing niet gevonden.":u, 404).

                oState = PlaatsingState(BUFFER bHeader, TRUE).
                CheckVersion(oState, poBody).
            END.

            iKlnr = (IF oHead:Has("klnr":u) THEN oHead:GetInteger("klnr":u) ELSE bHeader.klnr).
            RequireCustomer(iKlnr, BUFFER bKlant).
            IF piNr EQ 0 OR iKlnr NE bHeader.klnr THEN DO:
                AddressDefaults(BUFFER bHeader:HANDLE, BUFFER bKlant).
                bHeader.vrtgw = bKlant.vrtgw.
            END.
            ApplyFields(BUFFER bHeader:HANDLE, oHead, cPlaatsing + ",":u + cWerf).
            IF bHeader.datum EQ ? THEN
                UNDO, THROW NEW AppError("Vul een dossierdatum in.":u, 400).
            IF (piNr EQ 0 OR oHead:Has("plaatsing":u))
            AND (bHeader.plaatsing EQ ? OR LOOKUP(bHeader.plaatsing, "Gratis,Aan uurloon":u) EQ 0) THEN
                UNDO, THROW NEW AppError("Kies Gratis of Aan uurloon.":u, 400).
            IF oHead:Has("project":u) AND bHeader.project NE "":u AND bHeader.project NE ? THEN DO:
                FIND bVrtgw WHERE bVrtgw.kode EQ bHeader.project NO-LOCK NO-ERROR.
                IF NOT AVAILABLE bVrtgw THEN
                    UNDO, THROW NEW AppError("Onbekende projectbeheerder.":u, 400).
            END.
            PutForeignPost(bKlant.land, bHeader.lpostnr, bHeader.lstad).
            IF poBody:Has("notities":u) THEN
                dLast = Saveplaatsinglijn(iNr, poBody:GetJsonArray("notities":u),
                    oState:GetJsonArray("notities":u), pcUser).
            ELSE IF bHeader.contact NE ? THEN
                dLast = LatestNoteDate(oState:GetJsonArray("notities":u)).
            IF dLast NE ? AND bHeader.contact NE ? AND bHeader.contact LT dLast THEN
                bHeader.contact = dLast.
            IF bHeader.contact EQ ? THEN bHeader.contact = bHeader.datum.

            VALIDATE bHeader.
            oResult = PlaatsingState(BUFFER bHeader, FALSE).
            oResult:Add("version":u, VersionOf(oResult)).
            RELEASE bHeader.
        END.
        RETURN oResult.

        CATCH oJsonError AS JsonError:
            UNDO, THROW NEW AppError("Ongeldige velden of veldtypes in het dossier.":u, 400).
        END CATCH.
        CATCH oDbError AS SysError:
            ReportDuplicateKey(oDbError).
            UNDO, THROW oDbError.
        END CATCH.
    END METHOD.

    METHOD PRIVATE DATE LatestNoteDate(INPUT poRows AS JsonArray):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE dDatum AS DATE NO-UNDO.
        DEFINE VARIABLE dLast AS DATE NO-UNDO.
        DO i = 1 TO poRows:Length:
            oRow = poRows:GetJsonObject(i).
            IF oRow:IsNull("datum":u) THEN NEXT.
            dDatum = oRow:GetDate("datum":u).
            IF dLast EQ ? OR dLast LT dDatum THEN dLast = dDatum.
        END.
        RETURN dLast.
    END METHOD.

    METHOD PRIVATE JsonArray Readplaatsinglijn(INPUT piNr AS INTEGER, INPUT plLock AS LOGICAL):
        DEFINE BUFFER bScan FOR plaatsinglijn.
        DEFINE BUFFER bLock FOR plaatsinglijn.
        DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
        oRows = NEW JsonArray().
        FOR EACH bScan WHERE bScan.planr EQ piNr NO-LOCK BY bScan.lijnnr:
            IF plLock THEN DO:
                FIND bLock WHERE bLock.planr EQ piNr AND bLock.lijnnr EQ bScan.lijnnr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bLock OR NOT AVAILABLE bLock THEN
                    UNDO, THROW NEW AppError("Dossierlijn is gewijzigd of in gebruik.":u, 409).
                oRows:Add(ReadFields(BUFFER bLock:HANDLE, "lijnnr,":u + cNotitie)).
                RELEASE bLock.
            END.
            ELSE oRows:Add(ReadFields(BUFFER bScan:HANDLE, "lijnnr,":u + cNotitie)).
        END.
        RETURN oRows.
    END METHOD.

    METHOD PRIVATE DATE Saveplaatsinglijn(INPUT piNr AS INTEGER, INPUT poRows AS JsonArray,
        INPUT poCurrent AS JsonArray, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bRow FOR plaatsinglijn.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE oOld AS JsonObject NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE iHighest AS INTEGER NO-UNDO.
        DEFINE VARIABLE iNr AS INTEGER NO-UNDO.
        DEFINE VARIABLE cDesired AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKeys AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dLast AS DATE NO-UNDO.
        IF poRows:Length GT 200 THEN
            UNDO, THROW NEW AppError("Maximaal 200 lijnen per invoerset.":u, 400).
        /* V12 numbers new children from the highest line still in the draft. */
        DO i = 1 TO poRows:Length:
            oRow = poRows:GetJsonObject(i).
            IF oRow:Has("lijnnr":u) THEN
                iHighest = MAXIMUM(iHighest, RowKey(oRow, 0, 1000, poCurrent)).
        END.
        cKeys = ListKeys(poCurrent).
        FOR EACH bRow WHERE bRow.planr EQ piNr NO-LOCK:
            IF LOOKUP(STRING(bRow.lijnnr), cKeys) EQ 0 THEN
                UNDO, THROW NEW AppError("Dossierlijnen zijn inmiddels gewijzigd.":u, 409).
        END.
        DO i = 1 TO poRows:Length:
            oRow = poRows:GetJsonObject(i).
            iNr = RowKey(oRow, iHighest, 1000, poCurrent).
            IF LOOKUP(STRING(iNr), cDesired) GT 0 THEN
                UNDO, THROW NEW AppError("Dubbele dossierlijn.":u, 400).
            cDesired = cDesired + (IF cDesired EQ "":u THEN "":u ELSE ",":u) + STRING(iNr).
            IF oRow:Has("lijnnr":u) THEN DO:
                FIND bRow WHERE bRow.planr EQ piNr AND bRow.lijnnr EQ iNr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bRow OR NOT AVAILABLE bRow THEN
                    UNDO, THROW NEW AppError("Dossierlijn is gewijzigd of in gebruik.":u, 409).
                oRow:Remove("lijnnr":u).
            END.
            ELSE DO:
                iHighest = iNr.
                /* The last deleted line number may be reused in the same draft. */
                FIND bRow WHERE bRow.planr EQ piNr AND bRow.lijnnr EQ iNr
                    EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bRow THEN
                    UNDO, THROW NEW AppError("Dossierlijn is in gebruik.":u, 409).
                IF AVAILABLE bRow THEN DELETE bRow.
                CREATE bRow.
                ASSIGN bRow.planr = piNr bRow.lijnnr = iNr bRow.datum = TODAY bRow.id = pcUser.
            END.
            ApplyFields(BUFFER bRow:HANDLE, oRow, "opm":u).
            IF bRow.datum NE ? AND (dLast EQ ? OR dLast LT bRow.datum) THEN
                dLast = bRow.datum.
            VALIDATE bRow.
            RELEASE bRow.
        END.
        DO i = 1 TO poCurrent:Length:
            oOld = poCurrent:GetJsonObject(i).
            iNr = oOld:GetInteger("lijnnr":u).
            IF LOOKUP(STRING(iNr), cDesired) GT 0 THEN NEXT.
            FIND bRow WHERE bRow.planr EQ piNr AND bRow.lijnnr EQ iNr
                EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bRow OR NOT AVAILABLE bRow THEN
                UNDO, THROW NEW AppError("Dossierlijn is gewijzigd of in gebruik.":u, 409).
            DELETE bRow.
        END.
        RETURN dLast.
    END METHOD.

    METHOD PRIVATE CHARACTER ListKeys(INPUT poRows AS JsonArray):
        DEFINE VARIABLE cKeys AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DO i = 1 TO poRows:Length:
            oRow = poRows:GetJsonObject(i).
            cKeys = cKeys + (IF i EQ 1 THEN "":u ELSE ",":u) + STRING(oRow:GetInteger("lijnnr":u)).
        END.
        RETURN cKeys.
    END METHOD.
END CLASS.
