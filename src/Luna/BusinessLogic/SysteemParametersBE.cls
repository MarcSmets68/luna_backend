USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonDataType.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Lang.AppError.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.SysteemParametersBE:

    DEFINE PRIVATE VARIABLE lGroup3Writable AS LOGICAL NO-UNDO INITIAL FALSE.

    DEFINE PRIVATE TEMP-TABLE ttGroep NO-UNDO
        FIELD volgorde AS INTEGER
        FIELD sleutel AS CHARACTER
        FIELD label AS CHARACTER
        INDEX pk IS PRIMARY UNIQUE volgorde.

    DEFINE PRIVATE TEMP-TABLE ttVeld NO-UNDO
        FIELD groep AS INTEGER
        FIELD volgorde AS INTEGER
        FIELD veldnaam AS CHARACTER CASE-SENSITIVE
        FIELD label AS CHARACTER
        FIELD veldtype AS CHARACTER
        FIELD maxLength AS INTEGER
        FIELD multiline AS LOGICAL
        FIELD readOnly AS LOGICAL
        FIELD referentie AS CHARACTER
        INDEX pk IS PRIMARY UNIQUE groep volgorde
        INDEX naam UNIQUE veldnaam.

    DEFINE PRIVATE TEMP-TABLE ttWijziging NO-UNDO
        FIELD veldnaam AS CHARACTER CASE-SENSITIVE
        FIELD veldtype AS CHARACTER
        FIELD tekstwaarde AS CHARACTER
        FIELD getalwaarde AS DECIMAL
        FIELD vlagwaarde AS LOGICAL
        INDEX pk IS PRIMARY UNIQUE veldnaam.

    CONSTRUCTOR PUBLIC SysteemParametersBE():
        AddGroup(1, "bedrijfsgegevens":u, "Bedrijfsgegevens":u).
        AddField(1, "naam":u, "Naam":u, "string":u, 40, FALSE, FALSE, "":u).
        AddField(1, "adres":u, "Adres":u, "string":u, 40, FALSE, FALSE, "":u).
        AddField(1, "postnr":u, "Postnr.":u, "string":u, 8, FALSE, FALSE, "":u).
        AddField(1, "stad":u, "Stad":u, "string":u, 25, FALSE, FALSE, "":u).
        AddField(1, "telefoon":u, "Telefoon":u, "string":u, 30, FALSE, FALSE, "":u).
        AddField(1, "fax":u, "Fax":u, "string":u, 30, FALSE, FALSE, "":u).
        AddField(1, "btw":u, "Btw":u, "string":u, 30, FALSE, TRUE, "":u).
        AddField(1, "hr":u, "Handelsregister":u, "string":u, 30, FALSE, FALSE, "":u).
        AddField(1, "regnr":u, "Registratienummer":u, "string":u, 30, FALSE, FALSE, "":u).
        AddField(1, "e-mail":u, "E-mail":u, "string":u, 30, FALSE, NOT lGroup3Writable, "":u).
        AddField(1, "website":u, "Website":u, "string":u, 30, FALSE, FALSE, "":u).
        AddField(1, "bank":u, "Bank":u, "string":u, 50, FALSE, FALSE, "":u).
        AddField(1, "bicnr":u, "BIC":u, "string":u, 50, FALSE, FALSE, "":u).
        AddField(1, "zetel":u, "Maatschappelijke zetel":u, "string":u, 80, FALSE, FALSE, "":u).
        AddField(1, "admin":u, "Beheerders":u, "string":u, 20, FALSE, TRUE, "":u).

        AddGroup(2, "tellers":u, "Tellers & nummering":u).
        AddField(2, "batchnr":u, "Batchnummer":u, "integer":u, 0, FALSE, TRUE, "":u).
        AddField(2, "offnr-historiek":u, "Historisch offertenummer":u, "integer":u, 0, FALSE, TRUE, "":u).
        AddField(2, "led_nummer":u, "LED-nummer":u, "decimal":u, 0, FALSE, TRUE, "":u).

        AddGroup(3, "tarieven":u, "Tarieven, drempels & termijnen":u).
        AddField(3, "uurloon":u, "Uurloon":u, "decimal":u, 0, FALSE, TRUE, "":u).
        AddField(3, "calcul_prijs1":u, "Calculatieprijs 1 per m²":u, "decimal":u, 0, FALSE, TRUE, "":u).
        AddField(3, "calcul_prijs2":u, "Calculatieprijs 2 per m²":u, "decimal":u, 0, FALSE, TRUE, "":u).
        AddField(3, "min_opp":u, "Minimumoppervlakte":u, "integer":u, 0, FALSE, TRUE, "":u).
        AddField(3, "grens_onder":u, "Ondergrens":u, "decimal":u, 0, FALSE, TRUE, "":u).
        AddField(3, "grens_boven":u, "Bovengrens":u, "decimal":u, 0, FALSE, TRUE, "":u).
        AddField(3, "dagen_lever":u, "Dagen levering":u, "integer":u, 0, FALSE, FALSE, "":u).
        AddField(3, "dagen_project":u, "Dagen project":u, "integer":u, 0, FALSE, FALSE, "":u).
        AddField(3, "dagen_opvolging":u, "Dagen opvolging":u, "integer":u, 0, FALSE, FALSE, "":u).
        AddField(3, "dagen_controle":u, "Dagen controle":u, "integer":u, 0, FALSE, FALSE, "":u).
        AddField(3, "MaxIdleTime":u, "Maximale inactieve tijd":u, "integer":u, 0, FALSE, TRUE, "":u).
        AddField(3, "dagen_DringendReservDirect":u, "Dringende reservatie (direct)":u, "integer":u, 0, FALSE, FALSE, "":u).
        AddField(3, "dagen_DringendReservProd":u, "Dringende reservatie (productie)":u, "integer":u, 0, FALSE, FALSE, "":u).
        AddField(3, "dagen_DringendSamenDirect":u, "Dringende samenstelling (direct)":u, "integer":u, 0, FALSE, FALSE, "":u).
        AddField(3, "dagen_DringendSamenProd":u, "Dringende samenstelling (productie)":u, "integer":u, 0, FALSE, FALSE, "":u).
        AddField(3, "dagen_DringendVerzending":u, "Dringende verzending":u, "integer":u, 0, FALSE, FALSE, "":u).

        AddGroup(4, "referenties":u, "Standaard artikel-, klant- & leveranciersreferenties":u).
        AddField(4, "off-klantnr":u, "Standaard offerteklant":u, "integer":u, 0, FALSE, FALSE, "klant":u).
        AddField(4, "part-klantnr":u, "Particuliere klant":u, "integer":u, 0, FALSE, FALSE, "klant":u).
        AddField(4, "productie-levnr":u, "Productieleverancier":u, "integer":u, 0, FALSE, FALSE, "lever":u).
        AddField(4, "lakwerk-levnr":u, "Lakwerkleverancier":u, "integer":u, 0, FALSE, FALSE, "lever":u).
        AddField(4, "sc-levnr":u, "SC-leverancier":u, "integer":u, 0, FALSE, FALSE, "lever":u).
        AddField(4, "voorz-productie":u, "Productievoorzetsel":u, "string":u, 10, FALSE, FALSE, "lever-voorzet":u).
        AddField(4, "vperiode":u, "Betaaltermijn voorschot":u, "string":u, 3, FALSE, FALSE, "btermijn":u).
        AddField(4, "kort-artnr":u, "Kortingsartikel":u, "string":u, 50, FALSE, TRUE, "artikel":u).
        AddField(4, "kort-studie":u, "Korting studie":u, "string":u, 50, FALSE, TRUE, "artikel":u).
        AddField(4, "voorschot-artnr":u, "Voorschotartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-werkbon":u, "Werkbonartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-WBmontage":u, "Werkbon montage":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-kolomtitel":u, "Kolomtitelartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-infolijn":u, "Infolijnartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-montage":u, "Montageartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-semimontage":u, "Semimontageartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-kabel":u, "Kabelartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-aansluitklem":u, "Aansluitklemartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-nomatrack":u, "Nomatrackartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-powerconnector":u, "Powerconnectorartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-ndim-powerconnector":u, "Non-dim powerconnectorartikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-lakwerk-instelkost":u, "Instelkost lakwerk":u, "string":u, 50, FALSE, TRUE, "artikel":u).
        AddField(4, "artnr-easy-connection":u, "Easy connection-artikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).
        AddField(4, "artnr-kleursupplement":u, "Kleursupplementartikel":u, "string":u, 50, FALSE, TRUE, "artikel":u).
        AddField(4, "artnr-kleurtebepalen":u, "Kleur te bepalen-artikel":u, "string":u, 50, FALSE, FALSE, "artikel":u).

        AddGroup(5, "communicatie":u, "E-mail, Peppol & boekhouding":u).
        AddField(5, "email_technieker":u, "Technieker":u, "string":u, 80, FALSE, NOT lGroup3Writable, "":u).
        AddField(5, "email_facturatie":u, "Facturatie":u, "string":u, 80, FALSE, NOT lGroup3Writable, "":u).
        AddField(5, "email_administratie":u, "Administratie":u, "string":u, 80, FALSE, NOT lGroup3Writable, "":u).
        AddField(5, "email_orderverwerking":u, "Orderverwerking":u, "string":u, 80, FALSE, NOT lGroup3Writable, "":u).
        AddField(5, "email_klantendienst":u, "Klantendienst":u, "string":u, 80, FALSE, NOT lGroup3Writable, "":u).
        AddField(5, "email_magazijnier":u, "Magazijnier":u, "string":u, 80, FALSE, NOT lGroup3Writable, "":u).
        AddField(5, "mailkop":u, "Mailkop":u, "string":u, 1000, TRUE, NOT lGroup3Writable, "":u).
        AddField(5, "email_PEPPOL":u, "Peppol e-mail":u, "string":u, 80, FALSE, NOT lGroup3Writable, "":u).
        AddField(5, "peppol-kode":u, "Peppol-code":u, "string":u, 50, FALSE, NOT lGroup3Writable, "":u).
        AddField(5, "dosnr-boekhouding":u, "Boekhouddossier":u, "integer":u, 0, FALSE, NOT lGroup3Writable, "":u).
        AddField(5, "dagboek-boekhouding":u, "Boekhouddagboek":u, "string":u, 2, FALSE, NOT lGroup3Writable, "":u).
        AddField(5, "SmtpHost":u, "SMTP-host":u, "string":u, 50, FALSE, TRUE, "":u).

        AddGroup(6, "vlaggen":u, "Actieve opties & vlaggen":u).
        AddField(6, "swAfdruk":u, "Afdruk Bruto-Netto-Bruto/Korting":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swLijnen":u, "Lege lijnen mee overnemen":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swAfhaallijst":u, "Afhaallijst":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swAflevernota":u, "Aflevernota":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swProforma":u, "Proforma":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swAankoop":u, "Aankoopprijzen":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swVariante":u, "Variante in kleur":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swHoofdLetter":u, "Hoofdletters":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swPlanning":u, "Planningsagenda":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "sw4L":u, "4L-code tonen":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swWerkbon":u, "Werkbonnen":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swControlePrijzen":u, "Controle prijzen":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swAfzondKorting":u, "Afzonderlijke korting":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swTalen":u, "Andere talen (artikels)":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swOffRecupel":u, "Recupel (WORD link)":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swCheckPrijs":u, "Controle verkoopprijs":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swExterneStock":u, "Externe stock":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swReservatie":u, "Reservatie afdruk":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swReservDetail":u, "Detail bij reservatie":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swReservEffectief":u, "Effectieve reservatie":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swReservKleur":u, "Effectieve reservatie in kleur":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swOpvolging":u, "Opvolging factuur":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swContact":u, "Contactgegevens":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swAnnulatie":u, "Afdruk annulatie":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swEtiket":u, "Afdrukken etiketten":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swVoorschot":u, "Voorschotten":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swStaffel":u, "Staffel aankoopprijzen":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swVrtgw":u, "Verbeteren vrtgw":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swLeverBetaling":u, "Betalingen leveranciers":u, "boolean":u, 0, FALSE, NOT lGroup3Writable, "":u).
        AddField(6, "swRecupel":u, "Prijs incl. recupel tonen":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swLed":u, "Ledconfigurator":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swNomaled":u, "Nomaled":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swNummering":u, "Nummering met jaartal":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swAfdrukBon":u, "Afdruk Orderbev. bij Vzn":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swBijlage":u, "Bijlagen afdrukken":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swPrijsVraag":u, "Vraagstelling aan- en verkoopprijs":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swPrijsSamengesteld":u, "Prijs herberekenen bij samengesteld artikel":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swNoVerpakking":u, "Geen omrekening naar verpakkingseenheid":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swSortering":u, "Sortering (stock + OB samen)":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swPrintSortering":u, "Afdruk sortering (stock + OB samen)":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swStockMail":u, "Mail sturen bij stockaanpassing":u, "boolean":u, 0, FALSE, NOT lGroup3Writable, "":u).
        AddField(6, "swNietBestellen":u, "Samengestelde artikels niet bestellen":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swSubtotaal":u, "Vraagstelling subtotaal herrekenen":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swLeverdata":u, "Opvolging levertermijn":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swMap":u, "Map automatisch openen":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swMetenweten":u, "Meten is weten":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swSamengesteld":u, "Vraag samengesteld artikel":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swSamenSubtotaal":u, "Subtotaal aanmaken bij samengesteld":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swAutoProductie":u, "Automatische productie":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swSelectVrtgw":u, "Selectie vrtgw":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swSubLocatie":u, "Sublocaties":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swNettoPrijs":u, "Netto prijzen":u, "boolean":u, 0, FALSE, TRUE, "":u).
        AddField(6, "swVolgorde":u, "Volgorde overname VZN naar FAC":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swLengteVoorraad":u, "Voorraad per lengte":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swVariabel":u, "Variabele artikels bij samengesteld":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swMaster":u, "Masterartikel - subartikel":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swZoekblok":u, "Zoekblok (artikellijst)":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swFavorieten":u, "Favorieten":u, "boolean":u, 0, FALSE, FALSE, "":u).
        AddField(6, "swLichtstudie":u, "Lichtstudie":u, "boolean":u, 0, FALSE, FALSE, "":u).
    END CONSTRUCTOR.

    METHOD PRIVATE VOID AddGroup(INPUT piGroep AS INTEGER, INPUT pcKey AS CHARACTER, INPUT pcLabel AS CHARACTER):
        CREATE ttGroep.
        ASSIGN ttGroep.volgorde = piGroep
               ttGroep.sleutel = pcKey
               ttGroep.label = pcLabel.
    END METHOD.

    METHOD PRIVATE VOID AddField(INPUT piGroep AS INTEGER, INPUT pcName AS CHARACTER, INPUT pcLabel AS CHARACTER,
        INPUT pcType AS CHARACTER, INPUT piMaxLength AS INTEGER, INPUT plMultiline AS LOGICAL,
        INPUT plReadOnly AS LOGICAL, INPUT pcReferentie AS CHARACTER):
        DEFINE BUFFER bLast FOR ttVeld.
        DEFINE VARIABLE iVolgorde AS INTEGER NO-UNDO.

        FIND LAST bLast WHERE bLast.groep EQ piGroep USE-INDEX pk NO-ERROR.
        iVolgorde = IF AVAILABLE bLast THEN bLast.volgorde + 1 ELSE 1.
        CREATE ttVeld.
        ASSIGN ttVeld.groep = piGroep
               ttVeld.volgorde = iVolgorde
               ttVeld.veldnaam = pcName
               ttVeld.label = pcLabel
               ttVeld.veldtype = pcType
               ttVeld.maxLength = piMaxLength
               ttVeld.multiline = plMultiline
               ttVeld.readOnly = plReadOnly
               ttVeld.referentie = pcReferentie.
    END METHOD.

    METHOD PRIVATE VOID RequireDirectie(INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        IF NOT (plAdmin EQ TRUE OR AuthBE:IsNiveau1(piNiveau)) THEN
            UNDO, THROW NEW AppError("Alleen Directie/Beheer mag systeemparameters raadplegen.":u, 403).
    END METHOD.

    METHOD PUBLIC JsonObject GetParameters(INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE BUFFER bSys FOR syspara.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oGroep AS JsonObject NO-UNDO.
        DEFINE VARIABLE oVeld AS JsonObject NO-UNDO.
        DEFINE VARIABLE oWaarden AS JsonObject NO-UNDO.
        DEFINE VARIABLE aGroepen AS JsonArray NO-UNDO.
        DEFINE VARIABLE aVelden AS JsonArray NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.

        RequireDirectie(piNiveau, plAdmin).
        FIND FIRST bSys NO-LOCK NO-ERROR.
        IF NOT AVAILABLE bSys THEN
            UNDO, THROW NEW AppError("Systeemparameters niet gevonden.":u, 404).

        aGroepen = NEW JsonArray().
        oWaarden = NEW JsonObject().
        FOR EACH ttGroep BY ttGroep.volgorde:
            oGroep = NEW JsonObject().
            aVelden = NEW JsonArray().
            FOR EACH ttVeld WHERE ttVeld.groep EQ ttGroep.volgorde BY ttVeld.volgorde:
                oVeld = NEW JsonObject().
                oVeld:Add("name":u, ttVeld.veldnaam).
                oVeld:Add("label":u, ttVeld.label).
                oVeld:Add("type":u, ttVeld.veldtype).
                IF ttVeld.maxLength GT 0 THEN oVeld:Add("maxLength":u, ttVeld.maxLength).
                IF ttVeld.multiline THEN oVeld:Add("multiline":u, TRUE).
                oVeld:Add("readOnly":u, ttVeld.readOnly).
                aVelden:Add(oVeld).

                hField = BUFFER bSys:BUFFER-FIELD(ttVeld.veldnaam).
                IF hField:BUFFER-VALUE EQ ? THEN oWaarden:AddNull(ttVeld.veldnaam).
                ELSE DO:
                    CASE ttVeld.veldtype:
                        WHEN "string":u THEN oWaarden:Add(ttVeld.veldnaam, STRING(hField:BUFFER-VALUE)).
                        WHEN "integer":u THEN oWaarden:Add(ttVeld.veldnaam, INTEGER(hField:BUFFER-VALUE)).
                        WHEN "decimal":u THEN oWaarden:Add(ttVeld.veldnaam, DECIMAL(hField:BUFFER-VALUE)).
                        WHEN "boolean":u THEN oWaarden:Add(ttVeld.veldnaam, LOGICAL(hField:BUFFER-VALUE)).
                    END CASE.
                END.
            END.
            oGroep:Add("key":u, ttGroep.sleutel).
            oGroep:Add("label":u, ttGroep.label).
            oGroep:Add("velden":u, aVelden).
            aGroepen:Add(oGroep).
        END.
        RELEASE bSys.

        oResult = NEW JsonObject().
        oResult:Add("canWrite":u, CodeLijstHelper:CanWrite(piNiveau, plAdmin, "admin":u)).
        oResult:Add("groepen":u, aGroepen).
        oResult:Add("waarden":u, oWaarden).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE VOID ValidateReference(INPUT pcName AS CHARACTER, INPUT pcReference AS CHARACTER,
        INPUT pcText AS CHARACTER, INPUT piNumber AS INTEGER):
        DEFINE VARIABLE lValid AS LOGICAL NO-UNDO INITIAL TRUE.

        CASE pcReference:
            WHEN "artikel":u THEN
                lValid = pcText EQ "":u OR CAN-FIND(FIRST artikel WHERE artikel.artnr EQ pcText NO-LOCK).
            WHEN "klant":u THEN
                lValid = piNumber EQ 0 OR CAN-FIND(FIRST klant WHERE klant.klnr EQ piNumber NO-LOCK).
            WHEN "lever":u THEN
                lValid = piNumber EQ 0 OR CAN-FIND(FIRST lever WHERE lever.levnr EQ piNumber NO-LOCK).
            WHEN "lever-voorzet":u THEN
                lValid = pcText EQ "":u OR CAN-FIND(FIRST lever-voorzet WHERE lever-voorzet.voorzetsel EQ pcText NO-LOCK).
            WHEN "btermijn":u THEN
                lValid = pcText EQ "":u OR CAN-FIND(FIRST btermijn WHERE btermijn.kode EQ pcText NO-LOCK).
        END CASE.
        IF NOT lValid THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Onbekende referentie voor &1.":u, pcName), 400).
    END METHOD.

    METHOD PRIVATE VOID ValidateChanges(INPUT poBody AS JsonObject):
        DEFINE VARIABLE cNames AS CHARACTER EXTENT NO-UNDO.
        DEFINE VARIABLE cName AS CHARACTER CASE-SENSITIVE NO-UNDO.
        DEFINE VARIABLE iIndex AS INTEGER NO-UNDO.
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.

        IF NOT VALID-OBJECT(poBody) THEN
            UNDO, THROW NEW AppError("Geef een JSON-object op.":u, 400).
        cNames = poBody:GetNames().
        IF EXTENT(cNames) EQ 0 OR EXTENT(cNames) EQ ? THEN
            UNDO, THROW NEW AppError("Geef minstens een veld op.":u, 400).

        DO iIndex = 1 TO EXTENT(cNames):
            cName = cNames[iIndex].
            FIND ttVeld WHERE ttVeld.veldnaam EQ cName NO-ERROR.
            IF NOT AVAILABLE ttVeld OR NOT COMPARE(ttVeld.veldnaam, "EQ":u, cName, "RAW":u)
                OR LENGTH(ttVeld.veldnaam) NE LENGTH(cName) THEN
                UNDO, THROW NEW AppError("Onbekend systeemparameterveld.":u, 400).
            IF ttVeld.readOnly THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("&1 is alleen-lezen.":u, cName), 400).

            CREATE ttWijziging.
            ASSIGN ttWijziging.veldnaam = ttVeld.veldnaam
                   ttWijziging.veldtype = ttVeld.veldtype
                   iValue = 0.
            CASE ttVeld.veldtype:
                WHEN "string":u THEN DO:
                    IF poBody:GetType(cName) NE JsonDataType:STRING THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet tekst zijn.":u, cName), 400).
                    ttWijziging.tekstwaarde = poBody:GetCharacter(cName) NO-ERROR.
                    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR LENGTH(ttWijziging.tekstwaarde) GT ttVeld.maxLength THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("&1 mag maximaal &2 tekens bevatten.":u, cName, ttVeld.maxLength), 400).
                END.
                WHEN "integer":u OR WHEN "decimal":u THEN DO:
                    IF poBody:GetType(cName) NE JsonDataType:NUMBER THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet een getal zijn.":u, cName), 400).
                    ttWijziging.getalwaarde = poBody:GetDecimal(cName) NO-ERROR.
                    IF ERROR-STATUS:NUM-MESSAGES GT 0 OR ttWijziging.getalwaarde EQ ? THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("&1 is geen geldig getal.":u, cName), 400).
                    IF ttVeld.veldtype EQ "integer":u THEN DO:
                        iValue = poBody:GetInteger(cName) NO-ERROR.
                        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iValue EQ ? OR ttWijziging.getalwaarde NE iValue OR iValue LT 0 THEN
                            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet een niet-negatief geheel getal zijn.":u, cName), 400).
                    END.
                    ELSE IF ttWijziging.getalwaarde NE ROUND(ttWijziging.getalwaarde, 2) THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("&1 mag maximaal twee decimalen hebben.":u, cName), 400).
                END.
                WHEN "boolean":u THEN DO:
                    IF poBody:GetType(cName) NE JsonDataType:BOOLEAN THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet true of false zijn.":u, cName), 400).
                    ttWijziging.vlagwaarde = poBody:GetLogical(cName).
                END.
            END CASE.
            ValidateReference(cName, ttVeld.referentie, ttWijziging.tekstwaarde, iValue).
        END.
    END METHOD.

    METHOD PRIVATE LOGICAL ApplyChange(INPUT phField AS HANDLE, BUFFER pbWijziging FOR ttWijziging):
        DEFINE VARIABLE cOriginal AS CHARACTER NO-UNDO.

        CASE pbWijziging.veldtype:
            WHEN "string":u THEN DO:
                cOriginal = STRING(phField:BUFFER-VALUE).
                IF cOriginal NE ? AND LENGTH(cOriginal) EQ LENGTH(pbWijziging.tekstwaarde)
                    AND COMPARE(cOriginal, "EQ":u, pbWijziging.tekstwaarde, "RAW":u) THEN RETURN FALSE.
                phField:BUFFER-VALUE = pbWijziging.tekstwaarde.
            END.
            WHEN "integer":u THEN DO:
                IF INTEGER(phField:BUFFER-VALUE) EQ INTEGER(pbWijziging.getalwaarde) THEN RETURN FALSE.
                phField:BUFFER-VALUE = INTEGER(pbWijziging.getalwaarde).
            END.
            WHEN "decimal":u THEN DO:
                IF DECIMAL(phField:BUFFER-VALUE) EQ pbWijziging.getalwaarde THEN RETURN FALSE.
                phField:BUFFER-VALUE = pbWijziging.getalwaarde.
            END.
            WHEN "boolean":u THEN DO:
                IF LOGICAL(phField:BUFFER-VALUE) EQ pbWijziging.vlagwaarde THEN RETURN FALSE.
                phField:BUFFER-VALUE = pbWijziging.vlagwaarde.
            END.
        END CASE.
        RETURN TRUE.
    END METHOD.

    METHOD PUBLIC JsonObject UpdateParameters(INPUT poBody AS JsonObject, INPUT piNiveau AS INTEGER,
        INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        DEFINE BUFFER bSys FOR syspara.
        DEFINE VARIABLE cChanged AS CHARACTER NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.

        RequireDirectie(piNiveau, plAdmin).
        IF NOT CodeLijstHelper:CanWrite(piNiveau, plAdmin, "admin":u) THEN
            UNDO, THROW NEW AppError("Deze omgeving is alleen-lezen.":u, 403).

        EMPTY TEMP-TABLE ttWijziging.
        ValidateChanges(poBody).
        DO TRANSACTION:
            FIND FIRST bSys EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
            IF LOCKED bSys THEN
                UNDO, THROW NEW AppError("De systeemparameters worden elders gewijzigd.":u, 409).
            IF NOT AVAILABLE bSys THEN
                UNDO, THROW NEW AppError("Systeemparameters niet gevonden.":u, 404).

            FOR EACH ttWijziging:
                hField = BUFFER bSys:BUFFER-FIELD(ttWijziging.veldnaam).
                IF ApplyChange(hField, BUFFER ttWijziging) THEN
                    cChanged = cChanged + (IF cChanged EQ "":u THEN "":u ELSE ",":u) + ttWijziging.veldnaam.
            END.
            RELEASE bSys.
        END.
        IF cChanged NE "":u THEN
            CodeLijstHelper:LogAudit("UPDATE":u, "syspara":u, cChanged, pcUser).
        RETURN GetParameters(piNiveau, plAdmin).
    END METHOD.

END CLASS.
