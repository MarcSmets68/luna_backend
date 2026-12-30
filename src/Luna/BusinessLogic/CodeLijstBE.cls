USING Progress.Lang.AppError.
USING Progress.Json.ObjectModel.JsonArray.
USING Progress.Json.ObjectModel.JsonDataType.
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.ObjectModelParser.
USING Luna.BusinessLogic.AuthBE.
USING Luna.BusinessLogic.CodeLijstHelper.

BLOCK-LEVEL ON ERROR UNDO, THROW.

CLASS Luna.BusinessLogic.CodeLijstBE:

    DEFINE PRIVATE VARIABLE lAuthenticated AS LOGICAL NO-UNDO.
    DEFINE PRIVATE VARIABLE lSwProductie AS LOGICAL NO-UNDO.

    DEFINE PRIVATE TEMP-TABLE ttLijst NO-UNDO
        FIELD lijst AS CHARACTER
        FIELD labelText AS CHARACTER
        FIELD category AS CHARACTER
        FIELD policy AS CHARACTER
        FIELD keyField AS CHARACTER
        FIELD secondaryKeyField AS CHARACTER
        FIELD tertiaryKeyField AS CHARACTER
        FIELD sortField AS CHARACTER
        FIELD fixedKeys AS CHARACTER
        FIELD deleteBlocked AS LOGICAL
        INDEX idxLijst IS PRIMARY UNIQUE lijst.

    DEFINE PRIVATE TEMP-TABLE ttVeld NO-UNDO
        FIELD lijst AS CHARACTER
        FIELD veld AS CHARACTER CASE-SENSITIVE
        FIELD labelText AS CHARACTER
        FIELD fieldType AS CHARACTER
        FIELD maxLen AS INTEGER
        FIELD arraySize AS INTEGER
        FIELD minValue AS DECIMAL INITIAL ?
        FIELD maxValue AS DECIMAL INITIAL ?
        FIELD exclusiveMinValue AS DECIMAL INITIAL ?
        FIELD decimalPlaces AS INTEGER INITIAL ?
        FIELD multiline AS LOGICAL
        FIELD readOnlyField AS LOGICAL
        FIELD createOnly AS LOGICAL
        FIELD requiredOnCreate AS LOGICAL
        FIELD volgorde AS INTEGER
        INDEX idxVeld IS PRIMARY UNIQUE lijst veld
        INDEX idxVolgorde lijst volgorde.

    CONSTRUCTOR PUBLIC CodeLijstBE(INPUT plAuthenticated AS LOGICAL, INPUT plSwProductie AS LOGICAL):
        ASSIGN lAuthenticated = plAuthenticated
               lSwProductie = plSwProductie.

        RegisterLijst("vrtgw":u, "Vertegenwoordigers":u, "klant-verkoop":u, 5,
            "naam:Naam:35,tel:Telefoon:20,email:E-mail:80,passief:Passief:0":u).
        RegisterLijst("groep":u, "Productgroepen":u, "artikelen-projecten":u, 5,
            "omschr:Omschrijving:35":u).
        RegisterLijst("soort":u, "Soorten":u, "klant-verkoop":u, 5,
            "omschr:Omschrijving:35,standaard:Standaard:0":u).
        RegisterLijst("type":u, "Types":u, "artikelen-projecten":u, 5,
            "omschr:Omschrijving:35,vomschr:Vertaalde omschrijvingen:40:4":u).
        RegisterLijst("type_onderdeel":u, "Types onderdelen":u, "artikelen-projecten":u, 15,
            "standaard:Standaard:0":u).
        RegisterLijst("aktiviteit":u, "Activiteiten":u, "klant-verkoop":u, 5,
            "omschr:Omschrijving:35,standaard:Standaard:0":u).
        RegisterLijst("aanspreking":u, "Aansprekingen":u, "klant-verkoop":u, 5,
            "omschr:Omschrijving:35,vomschr:Vertaalde omschrijvingen:60:4,standaard:Standaard:0":u).
        RegisterLijst("proj_type":u, "Projecttypes":u, "artikelen-projecten":u, 20,
            "":u).
        RegisterLijst("bemiddeling":u, "Bemiddeling":u, "klant-verkoop":u, 1,
            "omschr:Omschrijving:35":u).
        RegisterLijst("eindklant":u, "Eindklant":u, "klant-verkoop":u, 1,
            "omschr:Omschrijving:35":u).
        RegisterLijst("verkoop":u, "Verkoop":u, "klant-verkoop":u, 1,
            "omschr:Omschrijving:35":u).
        RegisterLijst("btermijn":u, "Betalingstermijnen":u, "voorwaarden":u, 3,
            "omschr:Omschrijving:35,vomschr:Vertaalde omschrijvingen:1500:4,termijn:Termijn:decimal:0,boekhouding:Boekhoudcode:4,standaard:Standaard:0":u).
        RegisterLijst("bwijze":u, "Betalingswijzen":u, "voorwaarden":u, 5,
            "omschr:Omschrijving:35,standaard:Standaard:0":u).
        RegisterLijst("transport":u, "Transport":u, "voorwaarden":u, 5,
            "omschr:Omschrijving:35,vomschr:Vertaalde omschrijvingen:60:4,standaard:Standaard:0":u).
        RegisterLijst("vwde":u, "Betalingsvoorwaarden (offerte)":u, "voorwaarden":u, 5,
            "opm:Tekst:2000:4:multiline,standaard:Standaard:0":u).
        RegisterLijst("herstelstatus":u, "Herstelstatussen":u, "voorwaarden":u, 30,
            "volgnr:Volgorde:integer,swVast:Vaste status:0,swMagazijn:Magazijn:0,swTerPlaatse:Ter plaatse:0,controletijd:Overschrijdingstermijn:decimal":u,
            "stempel":u, "Status":u, "volgnr":u).
        RegisterLijst("led_kleursoort":u, "Kleursoorten":u, "kleur-lak":u, 5, "omschr:Omschrijving:30":u).
        RegisterLijst("led_sp":u, "Special Powder":u, "kleur-lak":u, 5,
            "omschrijving:Omschrijving:40,hexKleur:Hexkleur:6,rgbWaarde:RGB-waarde:11":u).
        RegisterLijst("led_sc":u, "Speciale kleuren":u, "kleur-lak":u, 15,
            "omschrijving:Omschrijving:50,hexKleur:Hexkleur:6,rgbWaarde:RGB-waarde:11,kleurkode:Kabelkleurcode:15":u,
            "sc":u, "SC":u, "":u).
        RegisterLijst("led_kleurkode":u, "Pickingkleuren":u, "kleur-lak":u, 5,
            "omschr:Omschrijving:15,bgkleur:Achtergrondkleur:integer,fgkleur:Voorgrondkleur:integer":u).
        RegisterLijst("led_profkleur":u, "Profielkleuren":u, "kleur-lak":u, 5,
            "omschr:Omschrijving:15,tekening:Tekening:50,kleurkode:Kabelkleurcode:15":u).
        RegisterLijst("led_profielgroep":u, "Profielgroepen":u, "kleur-lak":u, 15,
            "dagen_productie:Productiedagen:integer:0":u).
        RegisterLijst("led_ral":u, "RAL":u, "kleur-lak":u, 0,
            "omschrijving:Omschrijving:30,hexKleur:Hexkleur:6,rgbWaarde:RGB-waarde:11":u,
            "ral":u, "RAL":u, "":u).
        RegisterLijst("led_ncs":u, "NCS":u, "kleur-lak":u, 11,
            "omschrijving:Omschrijving:30,hexKleur:Hexkleur:6,rgbWaarde:RGB-waarde:11":u,
            "ncs":u, "NCS":u, "":u).
        RegisterLijst("btw-kode":u, "BTW-codes":u, "financieel":u, 1,
            "omschr:Omschrijving:35,btw:BTW (%):decimal:0:100:2,boekhouding:Boekhoudcode:2,reknr:Rekening:integer:0,reknr-recup:Recupelrekening:integer:0,vomschr:Vertaalde omschrijvingen:35:4,standaard:Standaard:0":u).
        RegisterLijst("btw-regime":u, "BTW-regimes":u, "financieel":u, 0,
            "omschr:Omschrijving:35,sw1:BTW berekenen:0,boekhouding:Boekhoudcode:2,reknr:Rekening:integer:0,reknr-recup:Recupelrekening:integer:0,vomschr:Vertaalde omschrijvingen:2000:4:multiline,standaard:Standaard:0":u).
        RegisterLijst("recupel":u, "Recupel":u, "financieel":u, 8,
            "omschr:Omschrijving:40,recupel:Bedrag:decimal:0::2":u).
        RegisterLijst("munt":u, "Munten":u, "financieel":u, 3,
            "omschr:Omschrijving:35,koers:Koers:decimal:::4:0,afrond:Afronding:integer:0,standaard:Standaard:0":u).
        RegisterLijst("rekening":u, "Rekeningen":u, "financieel":u, 0,
            "omschr:Omschrijving:35,standaard:Standaard:0":u, "reknr":u, "Rekening":u, "":u).
        RegisterLijst("bank":u, "Banken":u, "financieel":u, 8,
            "naam:Naam:40,bicnr:BIC:8":u).
        RegisterLijst("land":u, "Landen":u, "regio-talen":u, 3,
            "omschr:Omschrijving:35,tel-prefix:Telefoonprefix:5,standaard:Standaard:0":u).
        ConfigureP6("land":u, "":u, "":u, FALSE, TRUE).
        RegisterLijst("taal":u, "Talen":u, "regio-talen":u, 1,
            "omschr:Omschrijving:35,boekhouding:Boekhoudcode:1,standaard:Standaard:0":u).
        ConfigureP6("taal":u, "":u, "":u, FALSE, TRUE).
        RegisterLijst("post":u, "Postcodes":u, "regio-talen":u, 8,
            "land:Land:3,stad:Stad:25,boekhouding:Boekhoudcode:integer:0:9999":u,
            "postnr":u, "Postcode":u, "land":u).
        ConfigureP6("post":u, "land":u, "":u, FALSE, FALSE).
        RegisterLijst("aanmaan":u, "Aanmaningsteksten":u, "documentteksten":u, 3,
            "taal:Taal:1,omschr:Omschrijving:30,tekst1:Tekst 1:1500:0:multiline,tekst2:Tekst 2:500:0:multiline":u).
        ConfigureP6("aanmaan":u, "taal":u, "":u, FALSE, FALSE).
        RegisterLijst("mail_tekst":u, "Mailteksten":u, "documentteksten":u, 20,
            "titel:Titel:30:4,subject:Onderwerp:60:4,opm:Tekst:2000:4:multiline":u,
            "omschr":u, "Omschrijving":u, "":u).
        ConfigureP6("mail_tekst":u, "":u, "":u, TRUE, TRUE).
        RegisterLijst("offerte_tekst":u, "Offerteteksten":u, "documentteksten":u, 20,
            "bruto_intro:Bruto-intro:5000:4:multiline,bruto_slot:Bruto-slot:2500:4:multiline,netto_intro:Netto-intro:5000:4:multiline,netto_slot:Netto-slot:2500:4:multiline":u,
            "tekst":u, "Tekstcode":u, "":u).
        RegisterLijst("tekst":u, "Tekstblokken":u, "documentteksten":u, 35,
            "opm:Tekst:500:4:multiline":u, "omschr":u, "Omschrijving":u, "":u).
        RegisterLijst("vakantie":u, "Vakantieteksten":u, "documentteksten":u, 1,
            "opm:Tekst:2000:0:multiline":u, "taal":u, "Taal":u, "":u).
        ConfigureP6("vakantie":u, "":u, "N,F":u, FALSE, TRUE).
        RegisterLijst("privacy":u, "Privacyteksten":u, "documentteksten":u, 1,
            "opm:Tekst:2000:0:multiline":u, "taal":u, "Taal":u, "":u).
        ConfigureP6("privacy":u, "":u, "N,F":u, TRUE, TRUE).
        RegisterLijst("verkvwde":u, "Verkoopsvoorwaarden":u, "documentteksten":u, 1,
            "tekst-nl:Tekst NL:8000:0:multiline,tekst-fr:Tekst FR:8000:0:multiline":u, "kode":u, "Code":u, "":u).
        ConfigureP6("verkvwde":u, "":u, "X":u, TRUE, TRUE).

        RegisterSikta("siktasoort":u, "Sikta soorten":u, "waarde":u, "Soort":u, 4, "":u, "":u,
            "SiktaTypes:Types:40":u).
        RegisterSikta("siktaspot":u, "Sikta spotcodes":u, "categorie":u, "Categorie":u, 10, "waarde":u, "":u,
            "waarde:Code:4,omschr:Omschrijving:40,swPortal:Portaal:0,artnr:Artikel:50,UniekNr:Uniek nummer:integer":u).
        RegisterSikta("siktamontages":u, "Sikta montages":u, "waarde":u, "Montage":u, 4, "SiktaType":u, "":u,
            "SiktaType:Type:4,artnr:Artikel:50,swKleurVariant:Kleurvariant:0":u).
        RegisterSikta("siktafilters":u, "Sikta filters":u, "waarde":u, "Filter":u, 4, "SiktaType":u, "IPwaarde":u,
            "SiktaType:Type:4,IPwaarde:IP-waarde:4,artnr:Artikel:50":u).
        RegisterSikta("siktadrivers":u, "Sikta drivers":u, "waarde":u, "Driver":u, 4, "lichtkleur":u, "":u,
            "lichtkleur:Lichtkleur:4,artnr:Artikel:50":u).
        RegisterSikta("siktaextra":u, "Sikta extra montageonderdelen":u, "waarde":u, "Extra":u, 4, "SiktaType":u, "":u,
            "SiktaType:Type:4,montagewaarde:Montage:4,artnr:Artikel:50":u).
        RegisterSikta("siktabasis_artikel":u, "Sikta basisartikelen":u, "SiktaCode":u, "Sikta-code":u, 9, "artnr":u, "":u,
            "artnr:Artikel:50,soort:Soort:5,aantal:Aantal:decimal:::3,swException:Uitzondering:0,swNaked:Naakt:0":u).
        RegisterSikta("siktaspot_artikel":u, "Sikta spotartikelen":u, "categorie":u, "Categorie":u, 10, "type":u, "waarde":u,
            "type:Type:4,waarde:Code:4,artnr:Artikel:50,omschr:Omschrijving:150":u).

        FIND ttVeld WHERE ttVeld.lijst EQ "siktaspot":u AND ttVeld.veld EQ "UniekNr":u.
        ttVeld.readOnlyField = TRUE.
        FIND ttVeld WHERE ttVeld.lijst EQ "siktaextra":u AND ttVeld.veld EQ "montagewaarde":u.
        ASSIGN ttVeld.createOnly = TRUE
               ttVeld.requiredOnCreate = TRUE.
        FIND ttVeld WHERE ttVeld.lijst EQ "siktabasis_artikel":u AND ttVeld.veld EQ "aantal":u.
        ttVeld.requiredOnCreate = TRUE.
        FIND ttVeld WHERE ttVeld.lijst EQ "siktaspot_artikel":u AND ttVeld.veld EQ "artnr":u.
        ttVeld.requiredOnCreate = TRUE.
        RELEASE ttVeld.
    END CONSTRUCTOR.

    METHOD PRIVATE VOID RegisterSikta(INPUT pcLijst AS CHARACTER, INPUT pcLabel AS CHARACTER,
        INPUT pcPrimary AS CHARACTER, INPUT pcPrimaryLabel AS CHARACTER, INPUT piKeyLength AS INTEGER,
        INPUT pcSecondary AS CHARACTER, INPUT pcTertiary AS CHARACTER, INPUT pcFields AS CHARACTER):
        RegisterLijst(pcLijst, pcLabel, "sikta":u, piKeyLength, pcFields, pcPrimary, pcPrimaryLabel, "":u).
        FIND ttLijst WHERE ttLijst.lijst EQ pcLijst.
        ASSIGN ttLijst.policy = "sikta":u
               ttLijst.secondaryKeyField = pcSecondary
               ttLijst.tertiaryKeyField = pcTertiary
               ttLijst.deleteBlocked = TRUE.
        RELEASE ttLijst.
    END METHOD.

    METHOD PRIVATE VOID ConfigureP6(INPUT pcLijst AS CHARACTER, INPUT pcSecondary AS CHARACTER,
        INPUT pcFixedKeys AS CHARACTER, INPUT plAdminOnly AS LOGICAL, INPUT plDeleteBlocked AS LOGICAL):
        FIND ttLijst WHERE ttLijst.lijst EQ pcLijst.
        ASSIGN ttLijst.secondaryKeyField = pcSecondary
               ttLijst.fixedKeys = pcFixedKeys
               ttLijst.deleteBlocked = plDeleteBlocked.
        IF plAdminOnly THEN ttLijst.policy = "public_read_admin_write":u.
        RELEASE ttLijst.
    END METHOD.

    METHOD PRIVATE VOID RegisterLijst(INPUT pcLijst AS CHARACTER, INPUT pcLabel AS CHARACTER,
        INPUT pcCategory AS CHARACTER, INPUT piKeyLength AS INTEGER, INPUT pcFields AS CHARACTER):
        RegisterLijst(pcLijst, pcLabel, pcCategory, piKeyLength, pcFields, "kode":u, "Code":u, "":u).
    END METHOD.

    METHOD PRIVATE VOID RegisterLijst(INPUT pcLijst AS CHARACTER, INPUT pcLabel AS CHARACTER,
        INPUT pcCategory AS CHARACTER, INPUT piKeyLength AS INTEGER, INPUT pcFields AS CHARACTER,
        INPUT pcKeyField AS CHARACTER, INPUT pcKeyLabel AS CHARACTER, INPUT pcSortField AS CHARACTER):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE cField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSpec AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iParts AS INTEGER NO-UNDO.
        DEFINE VARIABLE lIntegerKey AS LOGICAL NO-UNDO.

        CREATE ttLijst.
        ASSIGN ttLijst.lijst = pcLijst
               ttLijst.labelText = pcLabel
               ttLijst.category = pcCategory
               ttLijst.policy = (IF pcCategory EQ "financieel":u THEN "admin":u
                   ELSE IF LOOKUP(pcLijst, "led_ral,led_ncs":u) GT 0 THEN "read_only":u ELSE "admin_1_2":u)
               ttLijst.keyField = pcKeyField
               ttLijst.sortField = pcSortField.
        RELEASE ttLijst.

        lIntegerKey = LOOKUP(pcLijst, "led_ral,btw-regime,rekening":u) GT 0.
        RegisterVeld(pcLijst, pcKeyField, pcKeyLabel, (IF lIntegerKey THEN "integer":u ELSE "string":u),
            piKeyLength, 0, (IF lIntegerKey AND pcCategory EQ "financieel":u THEN 0 ELSE ?), FALSE, 0).
        DO i = 1 TO NUM-ENTRIES(pcFields):
            ASSIGN cField = ENTRY(i, pcFields)
                   cSpec = ENTRY(3, cField, ":":u)
                   iParts = NUM-ENTRIES(cField, ":":u).
            IF cSpec EQ "integer":u OR cSpec EQ "decimal":u THEN DO:
                RegisterVeld(pcLijst, ENTRY(1, cField, ":":u), ENTRY(2, cField, ":":u), cSpec, 0, 0,
                    (IF iParts GE 4 AND ENTRY(4, cField, ":":u) NE "":u THEN DECIMAL(ENTRY(4, cField, ":":u)) ELSE ?), FALSE, i).
                IF iParts GE 5 THEN DO:
                    FIND ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.volgorde EQ i.
                    IF ENTRY(5, cField, ":":u) NE "":u THEN ttVeld.maxValue = DECIMAL(ENTRY(5, cField, ":":u)).
                    IF iParts GE 6 THEN ttVeld.decimalPlaces = INTEGER(ENTRY(6, cField, ":":u)).
                    IF iParts GE 7 THEN ttVeld.exclusiveMinValue = DECIMAL(ENTRY(7, cField, ":":u)).
                    RELEASE ttVeld.
                END.
            END.
            ELSE
                RegisterVeld(pcLijst, ENTRY(1, cField, ":":u), ENTRY(2, cField, ":":u),
                    (IF iParts GE 4 AND ENTRY(4, cField, ":":u) NE "0":u THEN "string[]":u
                        ELSE IF cSpec EQ "0":u THEN "boolean":u ELSE "string":u),
                    INTEGER(cSpec), (IF iParts GE 4 THEN INTEGER(ENTRY(4, cField, ":":u)) ELSE 0), ?,
                    (IF iParts GE 5 THEN ENTRY(5, cField, ":":u) EQ "multiline":u ELSE FALSE), i).
        END.
    END METHOD.

    METHOD PRIVATE VOID RegisterVeld(INPUT pcLijst AS CHARACTER, INPUT pcVeld AS CHARACTER,
        INPUT pcLabel AS CHARACTER, INPUT pcType AS CHARACTER, INPUT piMax AS INTEGER, INPUT piSize AS INTEGER,
        INPUT pdMin AS DECIMAL, INPUT plMultiline AS LOGICAL, INPUT piOrder AS INTEGER):
        CREATE ttVeld.
        ASSIGN ttVeld.lijst = pcLijst
               ttVeld.veld = pcVeld
               ttVeld.labelText = pcLabel
               ttVeld.fieldType = pcType
               ttVeld.maxLen = piMax
               ttVeld.arraySize = piSize
               ttVeld.minValue = pdMin
               ttVeld.multiline = plMultiline
               ttVeld.volgorde = piOrder.
        RELEASE ttVeld.
    END METHOD.

    METHOD PRIVATE VOID ResolveLijst(INPUT pcLijst AS CHARACTER, OUTPUT pcPolicy AS CHARACTER,
        OUTPUT pcKeyField AS CHARACTER, OUTPUT pcSortField AS CHARACTER,
        OUTPUT pcSecondaryField AS CHARACTER, OUTPUT pcTertiaryField AS CHARACTER, OUTPUT pcFixedKeys AS CHARACTER):
        FIND ttLijst WHERE ttLijst.lijst EQ pcLijst NO-ERROR.
        IF NOT AVAILABLE ttLijst THEN
            UNDO, THROW NEW AppError("Onbekende codelijst.":u, 404).
        ASSIGN pcPolicy = ttLijst.policy
               pcKeyField = ttLijst.keyField
               pcSortField = ttLijst.sortField
               pcSecondaryField = ttLijst.secondaryKeyField
               pcTertiaryField = ttLijst.tertiaryKeyField
               pcFixedKeys = ttLijst.fixedKeys.
    END METHOD.

    METHOD PRIVATE LOGICAL SupportsUpdate(INPUT pcLijst AS CHARACTER):
        RETURN CAN-FIND(FIRST ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.volgorde GT 0).
    END METHOD.

    METHOD PRIVATE LOGICAL DeleteDisabled(INPUT pcLijst AS CHARACTER):
        RETURN LOOKUP(pcLijst, "led_kleursoort,led_sp,led_sc,btw-kode":u) GT 0
            OR CAN-FIND(FIRST ttLijst WHERE ttLijst.lijst EQ pcLijst AND ttLijst.deleteBlocked).
    END METHOD.

    METHOD PRIVATE LOGICAL CanRead(INPUT pcPolicy AS CHARACTER, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        IF pcPolicy EQ "sikta":u THEN RETURN lAuthenticated EQ TRUE.
        RETURN pcPolicy NE "admin":u OR plAdmin EQ TRUE OR AuthBE:IsFacturatieNiveau(piNiveau).
    END METHOD.

    METHOD PRIVATE VOID RequireReadAccess(INPUT pcPolicy AS CHARACTER, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        IF pcPolicy EQ "sikta":u AND NOT lAuthenticated THEN
            UNDO, THROW NEW AppError("Meld u aan om deze codelijst te raadplegen.":u, 401).
        IF NOT CanRead(pcPolicy, piNiveau, plAdmin) THEN
            UNDO, THROW NEW AppError("U mag deze codelijst niet raadplegen.":u, 403).
    END METHOD.

    METHOD PUBLIC JsonObject GetMetadata(INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oList AS JsonObject NO-UNDO.
        DEFINE VARIABLE oField AS JsonObject NO-UNDO.
        DEFINE VARIABLE aLists AS JsonArray NO-UNDO.
        DEFINE VARIABLE aFields AS JsonArray NO-UNDO.
        DEFINE VARIABLE aKeyFields AS JsonArray NO-UNDO.

        aLists = NEW JsonArray().
        FOR EACH ttLijst BY ttLijst.category BY ttLijst.labelText:
            IF NOT CanRead(ttLijst.policy, piNiveau, plAdmin) THEN NEXT.
            oList = NEW JsonObject().
            oList:Add("key":u, ttLijst.lijst).
            oList:Add("label":u, ttLijst.labelText).
            oList:Add("category":u, ttLijst.category).
            oList:Add("keyField":u, ttLijst.keyField).
            IF ttLijst.secondaryKeyField NE "":u OR ttLijst.category EQ "sikta":u THEN DO:
                aKeyFields = NEW JsonArray().
                IF ttLijst.lijst EQ "post":u THEN aKeyFields:Add(ttLijst.secondaryKeyField).
                aKeyFields:Add(ttLijst.keyField).
                IF ttLijst.lijst NE "post":u AND ttLijst.secondaryKeyField NE "":u THEN
                    aKeyFields:Add(ttLijst.secondaryKeyField).
                IF ttLijst.tertiaryKeyField NE "":u THEN aKeyFields:Add(ttLijst.tertiaryKeyField).
                oList:Add("keyFields":u, aKeyFields).
            END.
            IF ttLijst.fixedKeys NE "":u THEN oList:Add("canCreate":u, FALSE).
            oList:Add("supportsUpdate":u, ttLijst.policy NE "read_only":u AND SupportsUpdate(ttLijst.lijst)).
            oList:Add("supportsStandard":u,
                CAN-FIND(FIRST ttVeld WHERE ttVeld.lijst EQ ttLijst.lijst AND ttVeld.veld EQ "standaard":u)).
            oList:Add("supportsPassief":u,
                CAN-FIND(FIRST ttVeld WHERE ttVeld.lijst EQ ttLijst.lijst AND ttVeld.veld EQ "passief":u)).
            oList:Add("canWrite":u, CodeLijstHelper:CanWrite(piNiveau, plAdmin, ttLijst.policy, lSwProductie)).
            oList:Add("canDelete":u, ttLijst.policy NE "read_only":u AND NOT DeleteDisabled(ttLijst.lijst)).
            aFields = NEW JsonArray().
            FOR EACH ttVeld WHERE ttVeld.lijst EQ ttLijst.lijst BY ttVeld.volgorde:
                oField = NEW JsonObject().
                oField:Add("key":u, ttVeld.veld).
                oField:Add("label":u, ttVeld.labelText).
                oField:Add("type":u, ttVeld.fieldType).
                IF ttVeld.maxLen GT 0 THEN oField:Add("maxLength":u, ttVeld.maxLen).
                IF ttVeld.arraySize GT 0 THEN oField:Add("arrayLength":u, ttVeld.arraySize).
                IF ttVeld.minValue NE ? THEN oField:Add("min":u, ttVeld.minValue).
                IF ttVeld.maxValue NE ? THEN oField:Add("max":u, ttVeld.maxValue).
                IF ttVeld.exclusiveMinValue NE ? THEN oField:Add("exclusiveMin":u, ttVeld.exclusiveMinValue).
                IF ttVeld.decimalPlaces NE ? THEN oField:Add("decimals":u, ttVeld.decimalPlaces).
                IF ttVeld.multiline THEN oField:Add("multiline":u, TRUE).
                IF ttVeld.createOnly THEN oField:Add("createOnly":u, TRUE).
                IF ttVeld.requiredOnCreate THEN oField:Add("requiredOnCreate":u, TRUE).
                oField:Add("editable":u, ttLijst.policy NE "read_only":u AND ttVeld.volgorde GT 0
                    AND NOT ttVeld.readOnlyField AND NOT ttVeld.createOnly
                    AND ttVeld.veld NE ttLijst.secondaryKeyField AND ttVeld.veld NE ttLijst.tertiaryKeyField).
                aFields:Add(oField).
            END.
            oList:Add("fields":u, aFields).
            aLists:Add(oList).
        END.
        oResult = NEW JsonObject().
        oResult:Add("lijsten":u, aLists).
        RETURN oResult.
    END METHOD.

    METHOD PRIVATE JsonObject CopyRow(INPUT pcLijst AS CHARACTER, INPUT phRow AS HANDLE):
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE aValues AS JsonArray NO-UNDO.
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        oRow = NEW JsonObject().
        FOR EACH ttVeld WHERE ttVeld.lijst EQ pcLijst:
            hField = phRow:BUFFER-FIELD(ttVeld.veld).
            IF ttVeld.arraySize GT 0 THEN DO:
                aValues = NEW JsonArray().
                DO i = 1 TO ttVeld.arraySize:
                    aValues:Add(STRING(hField:BUFFER-VALUE(i))).
                END.
                oRow:Add(ttVeld.veld, aValues).
            END.
            ELSE IF ttVeld.fieldType EQ "boolean":u THEN
                oRow:Add(ttVeld.veld, LOGICAL(hField:BUFFER-VALUE)).
            ELSE IF ttVeld.fieldType EQ "integer":u THEN
                oRow:Add(ttVeld.veld, INTEGER(hField:BUFFER-VALUE)).
            ELSE IF ttVeld.fieldType EQ "decimal":u THEN
                oRow:Add(ttVeld.veld, DECIMAL(hField:BUFFER-VALUE)).
            ELSE
                oRow:Add(ttVeld.veld, STRING(hField:BUFFER-VALUE)).
        END.
        RETURN oRow.
    END METHOD.

    METHOD PRIVATE LOGICAL MatchesQuery(INPUT poRow AS JsonObject, INPUT pcQuery AS CHARACTER,
        INPUT pcKeyField AS CHARACTER, INPUT plIntegerKey AS LOGICAL,
        INPUT pcSecondaryField AS CHARACTER, INPUT pcTertiaryField AS CHARACTER):
        DEFINE VARIABLE cField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cFields AS CHARACTER NO-UNDO.
        DEFINE VARIABLE aValues AS JsonArray NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE j AS INTEGER NO-UNDO.

        IF pcQuery EQ "":u OR pcQuery EQ ? THEN RETURN TRUE.
        cFields = pcKeyField + ",omschr,naam,omschrijving,land,stad,taal":u.
        IF pcSecondaryField NE "":u THEN cFields = cFields + ",":u + pcSecondaryField.
        IF pcTertiaryField NE "":u THEN cFields = cFields + ",":u + pcTertiaryField.
        DO i = 1 TO NUM-ENTRIES(cFields):
            cField = ENTRY(i, cFields).
            IF NOT poRow:Has(cField) OR poRow:IsNull(cField) THEN NEXT.
            IF cField EQ pcKeyField AND plIntegerKey THEN DO:
                IF INDEX(STRING(poRow:GetInteger(cField)), pcQuery) GT 0 THEN RETURN TRUE.
            END.
            ELSE IF INDEX(LC(poRow:GetCharacter(cField)), pcQuery) GT 0 THEN RETURN TRUE.
        END.
        DO i = 1 TO 2:
            cField = ENTRY(i, "vomschr,opm":u).
            IF NOT poRow:Has(cField) OR poRow:IsNull(cField) THEN NEXT.
            IF poRow:GetType(cField) EQ JsonDataType:STRING THEN DO:
                IF INDEX(LC(poRow:GetCharacter(cField)), pcQuery) GT 0 THEN RETURN TRUE.
                NEXT.
            END.
            aValues = poRow:GetJsonArray(cField).
            DO j = 1 TO aValues:Length:
                IF NOT aValues:IsNull(j) AND INDEX(LC(aValues:GetCharacter(j)), pcQuery) GT 0 THEN RETURN TRUE.
            END.
        END.
        RETURN FALSE.
    END METHOD.

    METHOD PUBLIC JsonObject ListItems(INPUT pcLijst AS CHARACTER, INPUT pcQuery AS CHARACTER,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE hQuery AS HANDLE NO-UNDO.
        DEFINE VARIABLE oResult AS JsonObject NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE aItems AS JsonArray NO-UNDO.
        DEFINE VARIABLE cPolicy AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKeyField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cFixedKeys AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSecondaryField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTertiaryField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE lIntegerKey AS LOGICAL NO-UNDO.

        ASSIGN pcLijst = LC(pcLijst)
               pcQuery = LC(TRIM(pcQuery)).
        ResolveLijst(pcLijst, OUTPUT cPolicy, OUTPUT cKeyField, OUTPUT cSort,
            OUTPUT cSecondaryField, OUTPUT cTertiaryField, OUTPUT cFixedKeys).
        RequireReadAccess(cPolicy, piNiveau, plAdmin).
        lIntegerKey = IsIntegerKey(pcLijst, cKeyField).
        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + pcLijst).
        aItems = NEW JsonArray().
        IF cFixedKeys NE "":u THEN DO i = 1 TO NUM-ENTRIES(cFixedKeys):
            cKode = ENTRY(i, cFixedKeys).
            hRow:FIND-FIRST(KeyWhere(pcLijst, cKeyField, cKode, "":u, "":u, "":u, "":u), NO-LOCK) NO-ERROR.
            aItems:Add((IF hRow:AVAILABLE THEN CopyRow(pcLijst, hRow) ELSE EmptyFixedRow(pcLijst, cKeyField, cKode))).
        END.
        ELSE DO:
            cSort = (IF cSort NE "":u THEN " BY ":u + cSort ELSE "":u) + " BY ":u + cKeyField
                + (IF cSecondaryField NE "":u AND cSecondaryField NE cSort
                    THEN " BY ":u + cSecondaryField ELSE "":u)
                + (IF cTertiaryField NE "":u AND cTertiaryField NE cSort
                    THEN " BY ":u + cTertiaryField ELSE "":u).
            CREATE QUERY hQuery.
            hQuery:SET-BUFFERS(hRow).
            hQuery:QUERY-PREPARE("FOR EACH ":u + hRow:NAME + " NO-LOCK":u + cSort).
            hQuery:QUERY-OPEN().
            DO WHILE hQuery:GET-NEXT(NO-LOCK):
                oRow = CopyRow(pcLijst, hRow).
                IF MatchesQuery(oRow, pcQuery, cKeyField, lIntegerKey, cSecondaryField, cTertiaryField) THEN aItems:Add(oRow).
            END.
        END.
        oResult = NEW JsonObject().
        oResult:Add("lijst":u, pcLijst).
        oResult:Add("items":u, aItems).
        oResult:Add("total":u, aItems:Length).
        oResult:Add("canWrite":u, CodeLijstHelper:CanWrite(piNiveau, plAdmin, cPolicy, lSwProductie)).
        oResult:Add("canDelete":u, cPolicy NE "read_only":u AND NOT DeleteDisabled(pcLijst)).
        RETURN oResult.
        FINALLY:
            IF VALID-HANDLE(hQuery) THEN DELETE OBJECT hQuery.
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE JsonObject EmptyFixedRow(INPUT pcLijst AS CHARACTER, INPUT pcKeyField AS CHARACTER,
        INPUT pcKode AS CHARACTER):
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.

        oRow = NEW JsonObject().
        oRow:Add(pcKeyField, pcKode).
        FOR EACH ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.volgorde GT 0:
            oRow:Add(ttVeld.veld, "":u).
        END.
        RETURN oRow.
    END METHOD.

    METHOD PRIVATE LOGICAL IsIntegerKey(INPUT pcLijst AS CHARACTER, INPUT pcKeyField AS CHARACTER):
        FIND ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.veld EQ pcKeyField.
        RETURN ttVeld.fieldType EQ "integer":u.
    END METHOD.

    METHOD PRIVATE INTEGER ParseIntegerKey(INPUT pcKeyField AS CHARACTER, INPUT pcKode AS CHARACTER):
        DEFINE VARIABLE iKode AS INTEGER NO-UNDO.
        iKode = INTEGER(pcKode) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iKode EQ ? OR pcKode EQ "":u
            OR TRIM(pcKode, "0123456789":u) NE "":u THEN
            UNDO, THROW NEW AppError((IF pcKeyField EQ "ral":u THEN "RAL moet een geheel getal zijn.":u
                ELSE SUBSTITUTE("&1 moet een niet-negatief geheel getal zijn.":u, pcKeyField)), 400).
        RETURN iKode.
    END METHOD.

    METHOD PRIVATE CHARACTER KeyWhere(INPUT pcLijst AS CHARACTER, INPUT pcKeyField AS CHARACTER,
        INPUT pcKode AS CHARACTER, INPUT pcSecondaryField AS CHARACTER, INPUT pcSecondary AS CHARACTER,
        INPUT pcTertiaryField AS CHARACTER, INPUT pcTertiary AS CHARACTER):
        IF IsIntegerKey(pcLijst, pcKeyField) THEN
            RETURN "WHERE ":u + pcKeyField + " EQ ":u + STRING(ParseIntegerKey(pcKeyField, pcKode)).
        RETURN "WHERE ":u + pcKeyField + " EQ ":u + QuoteKey(pcKode)
            + (IF pcSecondaryField NE "":u THEN
                " AND ":u + pcSecondaryField + " EQ ":u + QuoteKey(pcSecondary) ELSE "":u)
            + (IF pcTertiaryField NE "":u THEN
                " AND ":u + pcTertiaryField + " EQ ":u + QuoteKey(pcTertiary) ELSE "":u).
    END METHOD.

    METHOD PRIVATE CHARACTER QuoteKey(INPUT pcValue AS CHARACTER):
        RETURN QUOTER(REPLACE(pcValue, CHR(126), CHR(126) + CHR(126))).
    END METHOD.

    METHOD PRIVATE VOID DecodeKey(INPUT pcLijst AS CHARACTER, INPUT pcKeyField AS CHARACTER,
        INPUT pcSecondaryField AS CHARACTER, INPUT pcTertiaryField AS CHARACTER, INPUT pcFixedKeys AS CHARACTER,
        INPUT-OUTPUT pcKode AS CHARACTER, OUTPUT pcSecondary AS CHARACTER, OUTPUT pcTertiary AS CHARACTER):
        DEFINE VARIABLE oParser AS ObjectModelParser NO-UNDO.
        DEFINE VARIABLE aParts AS JsonArray NO-UNDO.
        DEFINE VARIABLE iPrimary AS INTEGER NO-UNDO.
        DEFINE VARIABLE iArity AS INTEGER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE cKey AS LONGCHAR NO-UNDO.

        ASSIGN pcSecondary = "":u
               pcTertiary = "":u.
        IF pcFixedKeys NE "":u THEN DO:
            IF LENGTH(pcKode) NE 1 OR LOOKUP(pcKode, pcFixedKeys) EQ 0 THEN
                UNDO, THROW NEW AppError("Onbekende vaste code.":u, 400).
            pcKode = CAPS(pcKode).
        END.
        IF pcSecondaryField EQ "":u THEN RETURN.
        ASSIGN cKey = pcKode
               oParser = NEW ObjectModelParser()
               iArity = (IF pcTertiaryField EQ "":u THEN 2 ELSE 3).
        aParts = CAST(oParser:Parse(cKey), JsonArray) NO-ERROR.
        IF NOT VALID-OBJECT(aParts) THEN
            UNDO, THROW NEW AppError((IF iArity EQ 2 THEN "Geef beide sleutelvelden als JSON-array op.":u
                ELSE "Geef de drie sleutelvelden als JSON-array op.":u), 400).
        IF aParts:Length NE iArity THEN
            UNDO, THROW NEW AppError((IF iArity EQ 2 THEN "Geef beide sleutelvelden op.":u
                ELSE "Geef de drie sleutelvelden op.":u), 400).
        DO i = 1 TO iArity:
            IF aParts:GetType(i) NE JsonDataType:STRING THEN
                UNDO, THROW NEW AppError((IF iArity EQ 2 THEN "Beide sleutelvelden moeten tekst zijn.":u
                    ELSE "De drie sleutelvelden moeten tekst zijn.":u), 400).
        END.
        ASSIGN iPrimary = (IF pcLijst EQ "post":u THEN 2 ELSE 1)
               pcKode = aParts:GetCharacter(iPrimary)
               pcSecondary = aParts:GetCharacter(3 - iPrimary).
        CheckKeyText(pcLijst, pcKeyField, pcKode).
        CheckKeyText(pcLijst, pcSecondaryField, pcSecondary).
        IF iArity EQ 3 THEN DO:
            pcTertiary = aParts:GetCharacter(3).
            CheckKeyText(pcLijst, pcTertiaryField, pcTertiary).
        END.
    END METHOD.

    METHOD PUBLIC JsonObject GetItem(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE cPolicy AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKeyField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cWhere AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSecondary AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSecondaryField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTertiary AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTertiaryField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cFixedKeys AS CHARACTER NO-UNDO.

        pcLijst = LC(pcLijst).
        ResolveLijst(pcLijst, OUTPUT cPolicy, OUTPUT cKeyField, OUTPUT cSort,
            OUTPUT cSecondaryField, OUTPUT cTertiaryField, OUTPUT cFixedKeys).
        RequireReadAccess(cPolicy, piNiveau, plAdmin).
        DecodeKey(pcLijst, cKeyField, cSecondaryField, cTertiaryField, cFixedKeys,
            INPUT-OUTPUT pcKode, OUTPUT cSecondary, OUTPUT cTertiary).
        cWhere = KeyWhere(pcLijst, cKeyField, pcKode, cSecondaryField, cSecondary, cTertiaryField, cTertiary).
        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + pcLijst).
        hRow:FIND-FIRST(cWhere, NO-LOCK) NO-ERROR.
        IF NOT hRow:AVAILABLE AND cFixedKeys NE "":u THEN RETURN EmptyFixedRow(pcLijst, cKeyField, pcKode).
        IF NOT hRow:AVAILABLE THEN
            UNDO, THROW NEW AppError("Code niet gevonden.":u, 404).
        RETURN CopyRow(pcLijst, hRow).
        FINALLY:
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE VOID CheckText(INPUT pcVeld AS CHARACTER, INPUT pcText AS CHARACTER, INPUT piMax AS INTEGER):
        IF pcText EQ ? OR LENGTH(pcText) GT piMax THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet tekst van maximaal &2 tekens zijn.":u, pcVeld, piMax), 400).
    END METHOD.

    METHOD PRIVATE VOID CheckKeyText(INPUT pcLijst AS CHARACTER, INPUT pcKeyField AS CHARACTER, INPUT pcKode AS CHARACTER):
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        FIND ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.veld EQ pcKeyField.
        CheckText(pcKeyField, pcKode, ttVeld.maxLen).
        IF TRIM(pcKode) EQ "":u OR LENGTH(TRIM(pcKode)) NE LENGTH(pcKode) THEN
            UNDO, THROW NEW AppError("Geef een code zonder spaties aan het begin of einde op.":u, 400).
        DO i = 1 TO LENGTH(pcKode):
            IF ASC(SUBSTRING(pcKode, i, 1)) LT 32 THEN
                UNDO, THROW NEW AppError("De code mag geen stuurtekens bevatten.":u, 400).
        END.
    END METHOD.

    METHOD PRIVATE VOID ValidateNumber(INPUT poBody AS JsonObject, INPUT pcVeld AS CHARACTER,
        INPUT pcType AS CHARACTER, INPUT pdMin AS DECIMAL, INPUT pdMax AS DECIMAL,
        INPUT pdExclusiveMin AS DECIMAL, INPUT piDecimals AS INTEGER):
        DEFINE VARIABLE dValue AS DECIMAL NO-UNDO.
        DEFINE VARIABLE iValue AS INTEGER NO-UNDO.

        IF poBody:GetType(pcVeld) NE JsonDataType:NUMBER THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet een getal zijn.":u, pcVeld), 400).
        dValue = poBody:GetDecimal(pcVeld) NO-ERROR.
        IF ERROR-STATUS:NUM-MESSAGES GT 0 OR dValue EQ ? THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 is geen geldig getal.":u, pcVeld), 400).
        IF pcType EQ "integer":u THEN DO:
            iValue = poBody:GetInteger(pcVeld) NO-ERROR.
            IF ERROR-STATUS:NUM-MESSAGES GT 0 OR iValue EQ ? OR dValue NE iValue THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet een geldig geheel getal zijn.":u, pcVeld), 400).
        END.
        IF pdMin NE ? AND dValue LT pdMin THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet minimaal &2 zijn.":u, pcVeld, pdMin), 400).
        IF pdMax NE ? AND dValue GT pdMax THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 mag maximaal &2 zijn.":u, pcVeld, pdMax), 400).
        IF pdExclusiveMin NE ? AND dValue LE pdExclusiveMin THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet groter zijn dan &2.":u, pcVeld, pdExclusiveMin), 400).
        IF piDecimals NE ? AND dValue NE ROUND(dValue, piDecimals) THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("&1 mag maximaal &2 decimalen hebben.":u, pcVeld, piDecimals), 400).
    END METHOD.

    METHOD PRIVATE VOID ValidateBody(INPUT pcLijst AS CHARACTER, INPUT pcKeyField AS CHARACTER,
        INPUT pcSecondaryField AS CHARACTER, INPUT pcTertiaryField AS CHARACTER,
        INPUT poBody AS JsonObject, INPUT plCreate AS LOGICAL):
        DEFINE VARIABLE cNames AS CHARACTER EXTENT NO-UNDO.
        DEFINE VARIABLE cName AS CHARACTER CASE-SENSITIVE NO-UNDO.
        DEFINE VARIABLE cKode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE aValues AS JsonArray NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE j AS INTEGER NO-UNDO.

        IF NOT VALID-OBJECT(poBody) OR (plCreate AND NOT poBody:Has(pcKeyField)) THEN
            UNDO, THROW NEW AppError("Geef een code op.":u, 400).
        IF plCreate AND pcSecondaryField NE "":u AND NOT poBody:Has(pcSecondaryField) THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Geef &1 op.":u, pcSecondaryField), 400).
        IF plCreate AND pcTertiaryField NE "":u AND NOT poBody:Has(pcTertiaryField) THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Geef &1 op.":u, pcTertiaryField), 400).
        IF plCreate AND pcLijst EQ "munt":u AND NOT poBody:Has("koers":u) THEN
            UNDO, THROW NEW AppError("Geef een koers op.":u, 400).
        IF plCreate THEN DO:
            FOR EACH ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.requiredOnCreate:
                IF NOT poBody:Has(ttVeld.veld) THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("Geef &1 op.":u, ttVeld.veld), 400).
            END.
        END.
        cNames = poBody:GetNames().
        IF EXTENT(cNames) EQ 0 OR EXTENT(cNames) EQ ? THEN
            UNDO, THROW NEW AppError("Geef minstens een veld op.":u, 400).

        DO i = 1 TO EXTENT(cNames):
            cName = cNames[i].
            IF (cName EQ pcKeyField OR cName EQ pcSecondaryField OR cName EQ pcTertiaryField) AND NOT plCreate THEN
                UNDO, THROW NEW AppError("De primaire code kan niet worden gewijzigd.":u, 400).
            FIND ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.veld EQ cName NO-ERROR.
            IF NOT AVAILABLE ttVeld THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("Onbekend veld: &1.":u, cName), 400).
            IF ttVeld.readOnlyField OR (ttVeld.createOnly AND NOT plCreate) THEN
                UNDO, THROW NEW AppError(SUBSTITUTE("&1 kan niet worden gewijzigd.":u, cName), 400).
            IF ttVeld.arraySize GT 0 THEN DO:
                IF poBody:GetType(cName) NE JsonDataType:ARRAY THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet een lijst met teksten zijn.":u, cName), 400).
                aValues = poBody:GetJsonArray(cName).
                IF aValues:Length NE ttVeld.arraySize THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet &2 teksten bevatten.":u, cName, ttVeld.arraySize), 400).
                DO j = 1 TO aValues:Length:
                    IF aValues:GetType(j) NE JsonDataType:STRING THEN
                        UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet teksten bevatten.":u, cName), 400).
                    CheckText(cName, aValues:GetCharacter(j), ttVeld.maxLen).
                END.
            END.
            ELSE IF ttVeld.fieldType EQ "boolean":u THEN DO:
                IF poBody:GetType(cName) NE JsonDataType:BOOLEAN THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet true of false zijn.":u, cName), 400).
            END.
            ELSE IF ttVeld.fieldType EQ "integer":u OR ttVeld.fieldType EQ "decimal":u THEN
                ValidateNumber(poBody, cName, ttVeld.fieldType, ttVeld.minValue, ttVeld.maxValue,
                    ttVeld.exclusiveMinValue, ttVeld.decimalPlaces).
            ELSE DO:
                IF poBody:GetType(cName) NE JsonDataType:STRING THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("&1 moet tekst zijn.":u, cName), 400).
                CheckText(cName, poBody:GetCharacter(cName), ttVeld.maxLen).
            END.
        END.
        IF LOOKUP(pcLijst, "led_sc,led_profkleur":u) GT 0 AND poBody:Has("kleurkode":u) THEN DO:
            cKode = poBody:GetCharacter("kleurkode":u).
            IF cKode NE "":u AND NOT CAN-FIND(FIRST led_kabel WHERE led_kabel.kleurkode EQ cKode NO-LOCK) THEN
                UNDO, THROW NEW AppError("Onbekende kabelkleurcode.":u, 400).
        END.
        IF plCreate AND NOT IsIntegerKey(pcLijst, pcKeyField) THEN
            CheckKeyText(pcLijst, pcKeyField, poBody:GetCharacter(pcKeyField)).
        IF plCreate AND pcSecondaryField NE "":u THEN
            CheckKeyText(pcLijst, pcSecondaryField, poBody:GetCharacter(pcSecondaryField)).
        IF plCreate AND pcTertiaryField NE "":u THEN
            CheckKeyText(pcLijst, pcTertiaryField, poBody:GetCharacter(pcTertiaryField)).
    END METHOD.

    METHOD PRIVATE VOID ApplyFields(INPUT pcLijst AS CHARACTER, INPUT pcSecondaryField AS CHARACTER,
        INPUT pcTertiaryField AS CHARACTER,
        INPUT poBody AS JsonObject, INPUT phRow AS HANDLE):
        DEFINE VARIABLE hField AS HANDLE NO-UNDO.
        DEFINE VARIABLE aValues AS JsonArray NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        FOR EACH ttVeld WHERE ttVeld.lijst EQ pcLijst AND ttVeld.volgorde GT 0:
            IF ttVeld.veld EQ pcSecondaryField OR ttVeld.veld EQ pcTertiaryField OR NOT poBody:Has(ttVeld.veld) THEN NEXT.
            hField = phRow:BUFFER-FIELD(ttVeld.veld).
            IF ttVeld.arraySize GT 0 THEN DO:
                aValues = poBody:GetJsonArray(ttVeld.veld).
                DO i = 1 TO ttVeld.arraySize:
                    hField:BUFFER-VALUE(i) = aValues:GetCharacter(i).
                END.
            END.
            ELSE IF ttVeld.fieldType EQ "boolean":u THEN
                hField:BUFFER-VALUE = poBody:GetLogical(ttVeld.veld).
            ELSE IF ttVeld.fieldType EQ "integer":u THEN
                hField:BUFFER-VALUE = poBody:GetInteger(ttVeld.veld).
            ELSE IF ttVeld.fieldType EQ "decimal":u THEN
                hField:BUFFER-VALUE = poBody:GetDecimal(ttVeld.veld).
            ELSE
                hField:BUFFER-VALUE = poBody:GetCharacter(ttVeld.veld).
        END.
    END METHOD.

    METHOD PRIVATE VOID ValidateSiktaBody(INPUT pcLijst AS CHARACTER, INPUT poBody AS JsonObject, INPUT plCreate AS LOGICAL):
        DEFINE VARIABLE cType AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cCategories AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTypes AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTypeCode AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSeen AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        IF poBody:Has("artnr":u) THEN
            CheckSiktaArticle(poBody:GetCharacter("artnr":u),
                pcLijst EQ "siktabasis_artikel":u OR pcLijst EQ "siktaspot_artikel":u).
        IF poBody:Has("soort":u) AND NOT IsSiktaListEntry(poBody:GetCharacter("soort":u), "-,LED,LENS":u) THEN
            UNDO, THROW NEW AppError("Kies -, LED of LENS als soort.":u, 400).
        IF poBody:Has("aantal":u) AND poBody:GetDecimal("aantal":u) EQ 0 THEN
            UNDO, THROW NEW AppError("Aantal mag niet nul zijn.":u, 400).
        IF poBody:Has("montagewaarde":u) THEN
            CheckKeyText(pcLijst, "montagewaarde":u, poBody:GetCharacter("montagewaarde":u)).
        IF poBody:Has("SiktaTypes":u) THEN DO:
            cTypes = poBody:GetCharacter("SiktaTypes":u).
            DO i = 1 TO NUM-ENTRIES(cTypes):
                cTypeCode = ENTRY(i, cTypes).
                IF IsSiktaListEntry(cTypeCode, cSeen) THEN
                    UNDO, THROW NEW AppError("Een Sikta-type mag maar één keer voorkomen.":u, 400).
                CheckSiktaCode("Type":u, cTypeCode, ?).
                cSeen = cSeen + (IF i EQ 1 THEN "":u ELSE ",":u) + cTypeCode.
            END.
        END.
        IF NOT plCreate THEN RETURN.
        CASE pcLijst:
            WHEN "siktasoort":u THEN CheckSiktaCode("Soort":u, poBody:GetCharacter("waarde":u), "-":u).
            WHEN "siktaspot":u THEN DO:
                IF NOT IsSiktaListEntry(poBody:GetCharacter("categorie":u),
                    "Soort,Type,IP waarde,Lichtkleur,Bundel,Body,Hinge,Skirt,Coat,Outer Ring,Inner Ring,Montage,MonKleur,MonExtra,Driver,Filter":u) THEN
                    UNDO, THROW NEW AppError("Onbekende Sikta-categorie.":u, 400).
            END.
            WHEN "siktamontages":u THEN DO:
                CheckSiktaCode("Montage":u, poBody:GetCharacter("waarde":u), "0":u).
                CheckSiktaCode("Type":u, poBody:GetCharacter("SiktaType":u), "0":u).
            END.
            WHEN "siktafilters":u THEN DO:
                CheckSiktaCode("Filter":u, poBody:GetCharacter("waarde":u), "0":u).
                CheckSiktaCode("Type":u, poBody:GetCharacter("SiktaType":u), "0":u).
                CheckSiktaCode("IP waarde":u, poBody:GetCharacter("IPwaarde":u), "0":u).
            END.
            WHEN "siktadrivers":u THEN DO:
                CheckSiktaCode("Driver":u, poBody:GetCharacter("waarde":u), "0":u).
                CheckSiktaCode("Lichtkleur":u, poBody:GetCharacter("lichtkleur":u), "0":u).
            END.
            WHEN "siktaextra":u THEN DO:
                CheckSiktaCode("MonExtra":u, poBody:GetCharacter("waarde":u), "0":u).
                CheckSiktaCode("Type":u, poBody:GetCharacter("SiktaType":u), "0":u).
                cTypeCode = poBody:GetCharacter("montagewaarde":u).
                IF cTypeCode NE "0":u AND NOT cTypeCode BEGINS "R":u THEN
                    UNDO, THROW NEW AppError("Kies een geschikte Sikta-montage.":u, 400).
                CheckSiktaCode("Montage":u, cTypeCode, "0":u).
            END.
            WHEN "siktaspot_artikel":u THEN DO:
                cType = poBody:GetCharacter("type":u).
                IF NOT IsSiktaListEntry(cType, "S40M,S40J,S40R,S50M,S50J,S50R,S11L,S11H,S35F,S45F,S60F,S75F,S80F,S95F,S60T,S75T,S80T,S95T":u) THEN
                    UNDO, THROW NEW AppError("Onbekend type voor een Sikta-spotartikel.":u, 400).
                CASE SUBSTRING(cType, 4, 1):
                    WHEN "M":u OR WHEN "R":u OR WHEN "J":u THEN cCategories = "BODY,BODYPLATE,HINGE,SKIRT,COAT":u.
                    WHEN "F":u THEN cCategories = "HEATSINK,OUTERRING":u.
                    WHEN "T":u THEN cCategories = "HEATSINK,OUTERRING,INNERRING,TILTRING":u.
                    WHEN "H":u OR WHEN "L":u THEN cCategories = "BODY,CILINDER,DISC":u.
                END CASE.
                IF NOT IsSiktaListEntry(poBody:GetCharacter("categorie":u), cCategories) THEN
                    UNDO, THROW NEW AppError("Onbekende categorie voor dit Sikta-spotartikeltype.":u, 400).
            END.
        END CASE.
    END METHOD.

    METHOD PRIVATE LOGICAL IsSiktaListEntry(INPUT pcValue AS CHARACTER, INPUT pcEntries AS CHARACTER):
        RETURN INDEX(pcValue, ",":u) EQ 0 AND LOOKUP(pcValue, pcEntries) GT 0.
    END METHOD.

    METHOD PRIVATE VOID CheckSiktaCode(INPUT pcCategory AS CHARACTER, INPUT pcValue AS CHARACTER,
        INPUT pcPlaceholder AS CHARACTER):
        IF pcPlaceholder NE ? AND pcValue EQ pcPlaceholder THEN RETURN.
        IF NOT CAN-FIND(FIRST siktaspot WHERE siktaspot.categorie EQ pcCategory AND siktaspot.waarde EQ pcValue NO-LOCK) THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("Onbekende Sikta-code voor &1.":u, pcCategory), 400).
    END METHOD.

    METHOD PRIVATE VOID CheckSiktaArticle(INPUT pcArtnr AS CHARACTER, INPUT plRequired AS LOGICAL):
        IF pcArtnr EQ ? OR TRIM(pcArtnr) EQ "":u THEN DO:
            IF plRequired THEN UNDO, THROW NEW AppError("Geef een artikelnummer op.":u, 400).
            RETURN.
        END.
        IF NOT CAN-FIND(FIRST artikel WHERE artikel.artnr EQ pcArtnr NO-LOCK) THEN
            UNDO, THROW NEW AppError("Onbekend artikelnummer.":u, 400).
    END METHOD.

    METHOD PRIVATE VOID ResetStandard(INPUT pcLijst AS CHARACTER, INPUT pcKeyField AS CHARACTER, INPUT pcKode AS CHARACTER):
        DEFINE VARIABLE hOther AS HANDLE NO-UNDO.
        DEFINE VARIABLE hQuery AS HANDLE NO-UNDO.
        DEFINE VARIABLE hStandard AS HANDLE NO-UNDO.

        CREATE BUFFER hOther FOR TABLE ("LunaNew.":u + pcLijst).
        CREATE QUERY hQuery.
        hQuery:SET-BUFFERS(hOther).
        hQuery:QUERY-PREPARE("FOR EACH ":u + hOther:NAME + " NO-LOCK BY ":u + pcKeyField).
        hQuery:QUERY-OPEN().
        hStandard = hOther:BUFFER-FIELD("standaard":u).
        DO WHILE hQuery:GET-NEXT(NO-LOCK):
            IF STRING(hOther:BUFFER-FIELD(pcKeyField):BUFFER-VALUE) EQ pcKode THEN NEXT.
            hOther:FIND-CURRENT(EXCLUSIVE-LOCK, NO-WAIT) NO-ERROR.
            IF hOther:LOCKED THEN
                UNDO, THROW NEW AppError("Een andere code is in gebruik. Probeer opnieuw.":u, 409).
            IF hOther:AVAILABLE AND LOGICAL(hStandard:BUFFER-VALUE) NE FALSE THEN
                hStandard:BUFFER-VALUE = FALSE.
        END.
        FINALLY:
            IF VALID-HANDLE(hQuery) THEN DELETE OBJECT hQuery.
            IF VALID-HANDLE(hOther) THEN DELETE OBJECT hOther.
        END FINALLY.
    END METHOD.

    METHOD PUBLIC JsonObject CreateItem(INPUT pcLijst AS CHARACTER, INPUT poBody AS JsonObject,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        CheckCreateMethod(pcLijst, piNiveau, plAdmin).
        RETURN SaveItem(LC(pcLijst), "":u, poBody, piNiveau, plAdmin, pcUser, TRUE).
    END METHOD.

    METHOD PUBLIC VOID CheckCreateMethod(INPUT pcLijst AS CHARACTER, INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL):
        FIND ttLijst WHERE ttLijst.lijst EQ LC(pcLijst) AND ttLijst.fixedKeys NE "":u NO-ERROR.
        IF AVAILABLE ttLijst THEN DO:
            CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, ttLijst.policy).
            UNDO, THROW NEW AppError("Deze codelijst heeft vaste codes. Gebruik PUT.":u, 405).
        END.
    END METHOD.

    METHOD PUBLIC JsonObject UpdateItem(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER, INPUT poBody AS JsonObject,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        RETURN SaveItem(LC(pcLijst), pcKode, poBody, piNiveau, plAdmin, pcUser, FALSE).
    END METHOD.

    METHOD PRIVATE JsonObject SaveItem(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER, INPUT poBody AS JsonObject,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER, INPUT plCreate AS LOGICAL):
        DEFINE BUFFER bLand FOR land.
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.
        DEFINE VARIABLE cKeyField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cPolicy AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE lIntegerKey AS LOGICAL NO-UNDO.
        DEFINE VARIABLE cWhere AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSecondary AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cAuditAction AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSecondaryField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTertiaryField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTertiary AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cFixedKeys AS CHARACTER NO-UNDO.

        ResolveLijst(pcLijst, OUTPUT cPolicy, OUTPUT cKeyField, OUTPUT cSort,
            OUTPUT cSecondaryField, OUTPUT cTertiaryField, OUTPUT cFixedKeys).
        CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, cPolicy, lSwProductie).
        IF NOT plCreate AND NOT SupportsUpdate(pcLijst) THEN
            UNDO, THROW NEW AppError("Deze codelijst heeft geen wijzigbare velden.":u, 400).
        ValidateBody(pcLijst, cKeyField, cSecondaryField, cTertiaryField, poBody, plCreate).
        IF cPolicy EQ "sikta":u THEN ValidateSiktaBody(pcLijst, poBody, plCreate).
        lIntegerKey = IsIntegerKey(pcLijst, cKeyField).
        IF plCreate THEN DO:
            pcKode = (IF lIntegerKey THEN STRING(poBody:GetInteger(cKeyField)) ELSE poBody:GetCharacter(cKeyField)).
            IF cSecondaryField NE "":u THEN cSecondary = poBody:GetCharacter(cSecondaryField).
            IF cTertiaryField NE "":u THEN cTertiary = poBody:GetCharacter(cTertiaryField).
        END.
        ELSE DecodeKey(pcLijst, cKeyField, cSecondaryField, cTertiaryField, cFixedKeys,
            INPUT-OUTPUT pcKode, OUTPUT cSecondary, OUTPUT cTertiary).
        IF pcLijst EQ "siktabasis_artikel":u AND NOT plCreate THEN CheckSiktaArticle(cSecondary, TRUE).
        IF pcLijst EQ "aanmaan":u AND NOT CAN-FIND(FIRST taal WHERE taal.kode EQ cSecondary NO-LOCK) THEN
            UNDO, THROW NEW AppError("Onbekende taal.":u, 400).
        IF lIntegerKey THEN pcKode = STRING(ParseIntegerKey(cKeyField, pcKode)).
        cWhere = KeyWhere(pcLijst, cKeyField, pcKode, cSecondaryField, cSecondary, cTertiaryField, cTertiary).
        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + pcLijst).
        DO TRANSACTION ON ERROR UNDO, THROW:
            IF plCreate AND pcLijst EQ "post":u THEN DO:
                FIND bLand WHERE bLand.kode EQ cSecondary EXCLUSIVE-LOCK NO-WAIT NO-ERROR.
                IF LOCKED bLand THEN
                    UNDO, THROW NEW AppError("Het land is in gebruik. Probeer opnieuw.":u, 409).
                IF NOT AVAILABLE bLand THEN
                    UNDO, THROW NEW AppError("Onbekend land.":u, 400).
                RELEASE bLand.
            END.
            hRow:FIND-FIRST(cWhere, EXCLUSIVE-LOCK, NO-WAIT) NO-ERROR.
            IF hRow:LOCKED THEN
                UNDO, THROW NEW AppError("De code is in gebruik. Probeer opnieuw.":u, 409).
            IF plCreate AND hRow:AVAILABLE THEN
                UNDO, THROW NEW AppError("Deze code bestaat al.":u, 409).
            CheckNonUniqueKey(pcLijst, pcKode, cSecondary, hRow).
            cAuditAction = "update":u.
            IF NOT hRow:AVAILABLE THEN DO:
                IF NOT plCreate AND cFixedKeys EQ "":u THEN
                    UNDO, THROW NEW AppError("Code niet gevonden.":u, 404).
                cAuditAction = "create":u.
                hRow:BUFFER-CREATE().
                IF lIntegerKey THEN hRow:BUFFER-FIELD(cKeyField):BUFFER-VALUE = INTEGER(pcKode).
                ELSE hRow:BUFFER-FIELD(cKeyField):BUFFER-VALUE = pcKode.
                IF cSecondaryField NE "":u THEN
                    hRow:BUFFER-FIELD(cSecondaryField):BUFFER-VALUE = cSecondary.
                IF cTertiaryField NE "":u THEN
                    hRow:BUFFER-FIELD(cTertiaryField):BUFFER-VALUE = cTertiary.
                IF pcLijst EQ "siktabasis_artikel":u AND NOT poBody:Has("soort":u) THEN
                    hRow:BUFFER-FIELD("soort":u):BUFFER-VALUE = "-":u.
            END.

            IF pcLijst EQ "siktaspot_artikel":u AND NOT poBody:Has("artnr":u) THEN
                CheckSiktaArticle(STRING(hRow:BUFFER-FIELD("artnr":u):BUFFER-VALUE), TRUE).
            IF pcLijst EQ "siktabasis_artikel":u AND NOT poBody:Has("aantal":u)
                AND (hRow:BUFFER-FIELD("aantal":u):BUFFER-VALUE EQ 0
                    OR hRow:BUFFER-FIELD("aantal":u):BUFFER-VALUE EQ ?) THEN
                UNDO, THROW NEW AppError("Aantal mag niet nul zijn.":u, 400).
            IF NOT plCreate AND pcLijst EQ "herstelstatus":u AND poBody:Has("swVast":u) THEN DO:
                IF NOT poBody:GetLogical("swVast":u) AND LOGICAL(hRow:BUFFER-FIELD("swVast":u):BUFFER-VALUE) EQ TRUE THEN
                    UNDO, THROW NEW AppError("Vaste herstelstatus kan niet ongedaan gemaakt worden.":u, 400).
            END.
            IF pcLijst NE "rekening":u AND poBody:Has("standaard":u) AND poBody:GetLogical("standaard":u) THEN
                ResetStandard(pcLijst, cKeyField, pcKode).
            ApplyFields(pcLijst, cSecondaryField, cTertiaryField, poBody, hRow).
            hRow:BUFFER-VALIDATE().
            oRow = CopyRow(pcLijst, hRow).
            hRow:BUFFER-RELEASE().

            CATCH oError AS Progress.Lang.SysError:
                DO i = 1 TO oError:NumMessages:
                    IF oError:GetMessageNum(i) EQ 132 THEN
                        UNDO, THROW NEW AppError("Deze code bestaat al.":u, 409).
                END.
                UNDO, THROW oError.
            END CATCH.
        END.
        CodeLijstHelper:LogAudit(cAuditAction, pcLijst, AuditKey(pcLijst, pcKode, cSecondary, cTertiary), pcUser).
        RETURN oRow.
        FINALLY:
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE CHARACTER AuditKey(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER,
        INPUT pcSecondary AS CHARACTER, INPUT pcTertiary AS CHARACTER):
        IF pcLijst EQ "post":u THEN RETURN SUBSTITUTE("&1, &2":u, pcSecondary, pcKode).
        IF pcTertiary NE "":u THEN RETURN SUBSTITUTE("&1, &2, &3":u, pcKode, pcSecondary, pcTertiary).
        IF pcSecondary NE "":u THEN RETURN SUBSTITUTE("&1, &2":u, pcKode, pcSecondary).
        RETURN pcKode.
    END METHOD.

    METHOD PRIVATE VOID CheckNonUniqueKey(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER,
        INPUT pcSecondary AS CHARACTER, INPUT phRow AS HANDLE):
        DEFINE VARIABLE rCurrent AS ROWID NO-UNDO.

        IF phRow:AVAILABLE THEN rCurrent = phRow:ROWID.
        CASE pcLijst:
            WHEN "post":u THEN DO:
                IF phRow:AVAILABLE AND CAN-FIND(FIRST post WHERE post.land EQ pcSecondary
                    AND post.postnr EQ pcKode AND ROWID(post) NE rCurrent NO-LOCK) THEN
                    UNDO, THROW NEW AppError("Deze postcode bestaat meer dan eens.":u, 409).
            END.
            WHEN "verkvwde":u THEN DO:
                IF (phRow:AVAILABLE AND CAN-FIND(FIRST verkvwde WHERE ROWID(verkvwde) NE rCurrent NO-LOCK))
                    OR (NOT phRow:AVAILABLE AND CAN-FIND(FIRST verkvwde NO-LOCK)) THEN
                    UNDO, THROW NEW AppError("Onverwachte extra rij voor de verkoopsvoorwaarden.":u, 409).
            END.
        END CASE.
    END METHOD.

    METHOD PUBLIC VOID DeleteItem(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER,
        INPUT piNiveau AS INTEGER, INPUT plAdmin AS LOGICAL, INPUT pcUser AS CHARACTER):
        DEFINE VARIABLE hRow AS HANDLE NO-UNDO.
        DEFINE VARIABLE cUsed AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cKeyField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cPolicy AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSort AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cWhere AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSecondary AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cSecondaryField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTertiaryField AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cTertiary AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cFixedKeys AS CHARACTER NO-UNDO.
        DEFINE VARIABLE iKode AS INTEGER NO-UNDO.
        DEFINE VARIABLE cBic AS CHARACTER NO-UNDO.

        pcLijst = LC(pcLijst).
        IF pcKode EQ "":u AND NOT CAN-FIND(FIRST ttLijst WHERE ttLijst.lijst EQ pcLijst AND ttLijst.policy EQ "sikta":u) THEN
            UNDO, THROW NEW AppError("Geef de te verwijderen code op.":u, 400).
        ResolveLijst(pcLijst, OUTPUT cPolicy, OUTPUT cKeyField, OUTPUT cSort,
            OUTPUT cSecondaryField, OUTPUT cTertiaryField, OUTPUT cFixedKeys).
        IF cPolicy EQ "sikta":u THEN CodeLijstHelper:DeleteDisabledUntilDatabasePhase().
        IF pcLijst EQ "mail_tekst":u THEN
            UNDO, THROW NEW AppError("Mailteksten kunnen niet worden verwijderd.":u, 405).
        CodeLijstHelper:RequireWriteAccess(piNiveau, plAdmin, cPolicy).
        IF cFixedKeys NE "":u THEN
            UNDO, THROW NEW AppError("Vaste codes kunnen niet worden verwijderd.":u, 405).
        IF DeleteDisabled(pcLijst) THEN CodeLijstHelper:DeleteDisabledUntilDatabasePhase().
        DecodeKey(pcLijst, cKeyField, cSecondaryField, cTertiaryField, cFixedKeys,
            INPUT-OUTPUT pcKode, OUTPUT cSecondary, OUTPUT cTertiary).
        IF IsIntegerKey(pcLijst, cKeyField) THEN DO:
            iKode = ParseIntegerKey(cKeyField, pcKode).
            pcKode = STRING(iKode).
        END.
        cWhere = KeyWhere(pcLijst, cKeyField, pcKode, cSecondaryField, cSecondary, cTertiaryField, cTertiary).
        cUsed = Referenties(pcLijst, pcKode, iKode, cSecondary).
        IF pcLijst NE "herstelstatus":u AND cUsed NE "":u THEN
            UNDO, THROW NEW AppError(SUBSTITUTE("De code is in gebruik in: &1.":u, LEFT-TRIM(cUsed, ", ":u)), 409).

        CREATE BUFFER hRow FOR TABLE ("LunaNew.":u + pcLijst).
        DO TRANSACTION:
            hRow:FIND-FIRST(cWhere, EXCLUSIVE-LOCK, NO-WAIT) NO-ERROR.
            IF hRow:LOCKED THEN
                UNDO, THROW NEW AppError("De code is in gebruik. Probeer opnieuw.":u, 409).
            IF NOT hRow:AVAILABLE THEN
                UNDO, THROW NEW AppError("Code niet gevonden.":u, 404).
            CheckNonUniqueKey(pcLijst, pcKode, cSecondary, hRow).
            IF pcLijst EQ "bank":u THEN DO:
                cBic = hRow:BUFFER-FIELD("bicnr":u):BUFFER-VALUE.
                IF cBic NE ? AND cBic NE "":u AND CAN-FIND(FIRST lever WHERE lever.bicnr EQ cBic NO-LOCK) THEN
                    UNDO, THROW NEW AppError("De code is in gebruik in: lever.":u, 409).
            END.
            IF pcLijst EQ "herstelstatus":u THEN DO:
                IF LOGICAL(hRow:BUFFER-FIELD("swVast":u):BUFFER-VALUE) EQ TRUE THEN
                    UNDO, THROW NEW AppError("Vaste herstelstatus kan niet verwijderd worden.":u, 409).
                IF cUsed NE "":u THEN
                    UNDO, THROW NEW AppError(SUBSTITUTE("De code is in gebruik in: &1.":u, LEFT-TRIM(cUsed, ", ":u)), 409).
            END.
            hRow:BUFFER-DELETE().
        END.
        CodeLijstHelper:LogAudit("delete":u, pcLijst, AuditKey(pcLijst, pcKode, cSecondary, cTertiary), pcUser).
        FINALLY:
            IF VALID-HANDLE(hRow) THEN DELETE OBJECT hRow.
        END FINALLY.
    END METHOD.

    METHOD PRIVATE CHARACTER Referenties(INPUT pcLijst AS CHARACTER, INPUT pcKode AS CHARACTER,
        INPUT piKode AS INTEGER, INPUT pcSecondary AS CHARACTER):
        DEFINE VARIABLE cUsed AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cEntry AS CHARACTER NO-UNDO.
        DEFINE VARIABLE i AS INTEGER NO-UNDO.

        CASE pcLijst:
            WHEN "aanmaan":u THEN DO:
                IF CAN-FIND(FIRST klant WHERE klant.aanmaning EQ pcKode NO-LOCK) THEN RETURN "klant":u.
            END.
            WHEN "post":u THEN DO:
                IF CAN-FIND(FIRST klant WHERE klant.postnr EQ pcKode AND klant.land EQ pcSecondary NO-LOCK) THEN RETURN "klant":u.
                IF CAN-FIND(FIRST lever WHERE lever.postnr EQ pcKode AND lever.land EQ pcSecondary NO-LOCK) THEN RETURN "lever":u.
            END.
            WHEN "btw-regime":u THEN DO:
                IF CAN-FIND(FIRST klant WHERE klant.btw-reg EQ piKode NO-LOCK) THEN RETURN "klant":u.
                IF CAN-FIND(FIRST lever WHERE lever.btw-reg EQ piKode NO-LOCK) THEN RETURN "lever":u.
                IF CAN-FIND(FIRST bon WHERE bon.btw-reg EQ piKode NO-LOCK) THEN RETURN "bon":u.
                IF CAN-FIND(FIRST factuur WHERE factuur.btw-reg EQ piKode NO-LOCK) THEN RETURN "factuur":u.
                IF CAN-FIND(FIRST offerte WHERE offerte.btw-reg EQ piKode NO-LOCK) THEN RETURN "offerte":u.
                IF CAN-FIND(FIRST order WHERE order.btw-reg EQ piKode NO-LOCK) THEN RETURN "order":u.
                IF CAN-FIND(FIRST pakbon WHERE pakbon.btw-reg EQ piKode NO-LOCK) THEN RETURN "pakbon":u.
                IF CAN-FIND(FIRST proforma WHERE proforma.btw-reg EQ piKode NO-LOCK) THEN RETURN "proforma":u.
                IF CAN-FIND(FIRST project WHERE project.btw-reg EQ piKode NO-LOCK) THEN RETURN "project":u.
            END.
            WHEN "recupel":u THEN DO:
                IF CAN-FIND(FIRST artikel WHERE artikel.recup-categorie EQ pcKode NO-LOCK) THEN RETURN "artikel":u.
            END.
            WHEN "munt":u THEN DO:
                IF CAN-FIND(FIRST klant WHERE klant.munt EQ pcKode NO-LOCK) THEN RETURN "klant":u.
                IF CAN-FIND(FIRST lever WHERE lever.munt EQ pcKode NO-LOCK) THEN RETURN "lever":u.
                IF CAN-FIND(FIRST artikel WHERE artikel.munt EQ pcKode NO-LOCK) THEN RETURN "artikel":u.
                IF CAN-FIND(FIRST bon WHERE bon.munt EQ pcKode NO-LOCK) THEN RETURN "bon":u.
                IF CAN-FIND(FIRST factuur WHERE factuur.munt EQ pcKode NO-LOCK) THEN RETURN "factuur":u.
                IF CAN-FIND(FIRST offerte WHERE offerte.munt EQ pcKode NO-LOCK) THEN RETURN "offerte":u.
                IF CAN-FIND(FIRST order WHERE order.munt EQ pcKode NO-LOCK) THEN RETURN "order":u.
                IF CAN-FIND(FIRST pakbon WHERE pakbon.munt EQ pcKode NO-LOCK) THEN RETURN "pakbon":u.
                IF CAN-FIND(FIRST proforma WHERE proforma.munt EQ pcKode NO-LOCK) THEN RETURN "proforma":u.
                IF CAN-FIND(FIRST betaal WHERE betaal.munt EQ pcKode NO-LOCK) THEN RETURN "betaal":u.
                IF CAN-FIND(FIRST voorschot WHERE voorschot.munt EQ pcKode NO-LOCK) THEN RETURN "voorschot":u.
                IF CAN-FIND(FIRST artlog WHERE artlog.munt EQ pcKode NO-LOCK) THEN RETURN "artlog":u.
                IF CAN-FIND(FIRST leverlijn WHERE leverlijn.munt EQ pcKode NO-LOCK) THEN RETURN "leverlijn":u.
            END.
            WHEN "rekening":u THEN DO:
                IF CAN-FIND(FIRST btw-kode WHERE btw-kode.reknr EQ piKode
                    OR btw-kode.reknr-recup EQ piKode NO-LOCK) THEN RETURN "btw-kode":u.
                IF CAN-FIND(FIRST btw-regime WHERE btw-regime.reknr EQ piKode
                    OR btw-regime.reknr-recup EQ piKode NO-LOCK) THEN RETURN "btw-regime":u.
                IF CAN-FIND(FIRST klant WHERE klant.reknr EQ piKode NO-LOCK) THEN RETURN "klant":u.
            END.
            WHEN "vrtgw":u THEN DO:
                IF CAN-FIND(FIRST afkeur WHERE afkeur.vrtgw EQ pcKode
                    OR afkeur.opgesteld EQ pcKode
                    OR afkeur.opvolger EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", afkeur":u.
                IF CAN-FIND(FIRST bon WHERE bon.vrtgw EQ pcKode
                    OR bon.project EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
                IF CAN-FIND(FIRST bon_herstel WHERE bon_herstel.technieker EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon_herstel":u.
                IF CAN-FIND(FIRST factuur WHERE factuur.vrtgw EQ pcKode
                    OR factuur.project EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", factuur":u.
                IF CAN-FIND(FIRST kas WHERE kas.vrtgw EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", kas":u.
                IF CAN-FIND(FIRST klant WHERE klant.vrtgw EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant":u.
                IF CAN-FIND(FIRST levering WHERE levering.vrtgw EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", levering":u.
                IF CAN-FIND(FIRST lever-prijs WHERE lever-prijs.vtgw EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", lever-prijs":u.
                IF CAN-FIND(FIRST offerte WHERE offerte.vrtgw EQ pcKode
                    OR offerte.project EQ pcKode
                    OR offerte.opvolging EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", offerte":u.
                IF CAN-FIND(FIRST off_intern WHERE off_intern.id EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", off_intern":u.
                IF CAN-FIND(FIRST order WHERE order.vrtgw EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", order":u.
                IF CAN-FIND(FIRST pakbon WHERE pakbon.vrtgw EQ pcKode
                    OR pakbon.project EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", pakbon":u.
                IF CAN-FIND(FIRST plaatsing WHERE plaatsing.vrtgw EQ pcKode
                    OR plaatsing.project EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", plaatsing":u.
                IF CAN-FIND(FIRST proforma WHERE proforma.vrtgw EQ pcKode
                    OR proforma.project EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", proforma":u.
                IF CAN-FIND(FIRST project WHERE project.ontwerper EQ pcKode
                    OR project.opvolger EQ pcKode
                    OR project.uitwerker EQ pcKode
                    OR project.uitwerker2 EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", project":u.
                IF CAN-FIND(FIRST proj_intern WHERE proj_intern.id EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", proj_intern":u.
            END.
            WHEN "groep":u THEN DO:
                IF CAN-FIND(FIRST artikel WHERE artikel.groep EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", artikel":u.
                IF CAN-FIND(FIRST lever-voorzet WHERE lever-voorzet.groep EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", lever-voorzet":u.
                IF CAN-FIND(FIRST korting WHERE korting.artnr EQ pcKode AND korting.swGroep NO-LOCK) THEN cUsed = cUsed + ", korting":u.
            END.
            WHEN "soort":u THEN DO:
                IF CAN-FIND(FIRST art_netto WHERE art_netto.soort EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", art_netto":u.
                IF CAN-FIND(FIRST bon WHERE bon.soort EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
                IF CAN-FIND(FIRST klant WHERE klant.soort EQ pcKode
                    OR klant.soort2 EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant":u.
                IF CAN-FIND(FIRST offerte WHERE offerte.soort EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", offerte":u.
                IF CAN-FIND(FIRST korting WHERE korting.klnr EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", korting":u.
            END.
            WHEN "type":u THEN DO:
                IF CAN-FIND(FIRST afkeur WHERE afkeur.type EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", afkeur":u.
            END.
            WHEN "type_onderdeel":u THEN DO:
                IF CAN-FIND(FIRST artikel WHERE artikel.type EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", artikel":u.
            END.
            WHEN "aktiviteit":u THEN DO:
                IF CAN-FIND(FIRST klant WHERE klant.aktiviteit EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant":u.
                IF CAN-FIND(FIRST proj_contact WHERE proj_contact.aktiviteit EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", proj_contact":u.
            END.
            WHEN "aanspreking":u THEN DO:
                IF CAN-FIND(FIRST klant WHERE klant.aanspreking EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant":u.
                IF CAN-FIND(FIRST klant-contact WHERE klant-contact.aanspreking EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant-contact":u.
            END.
            WHEN "proj_type":u THEN DO:
                IF CAN-FIND(FIRST project WHERE project.type EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", project":u.
            END.
            WHEN "bemiddeling":u THEN DO:
                IF CAN-FIND(FIRST bon WHERE bon.bemiddeling EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
            END.
            WHEN "eindklant":u THEN DO:
                IF CAN-FIND(FIRST bon WHERE bon.eindklant EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
            END.
            WHEN "verkoop":u THEN DO:
                IF CAN-FIND(FIRST bon WHERE bon.verkoop EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
            END.
            WHEN "btermijn":u THEN DO:
                IF CAN-FIND(FIRST klant WHERE klant.btermijn EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", klant":u.
                IF CAN-FIND(FIRST lever WHERE lever.btermijn EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", lever":u.
                IF CAN-FIND(FIRST bon WHERE bon.vperiode EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
                IF CAN-FIND(FIRST factuur WHERE factuur.vperiode EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", factuur":u.
                IF CAN-FIND(FIRST offerte WHERE offerte.vperiode EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", offerte":u.
                IF CAN-FIND(FIRST order WHERE order.vperiode EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", order":u.
                IF CAN-FIND(FIRST pakbon WHERE pakbon.vperiode EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", pakbon":u.
                IF CAN-FIND(FIRST proforma WHERE proforma.vperiode EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", proforma":u.
                IF CAN-FIND(FIRST project WHERE project.vperiode EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", project":u.
                IF CAN-FIND(FIRST syspara WHERE syspara.vperiode EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", syspara":u.
            END.
            WHEN "bwijze":u THEN DO:
                IF CAN-FIND(FIRST betlijn WHERE betlijn.bwijze EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", betlijn":u.
                IF CAN-FIND(FIRST levering WHERE levering.bwijze EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", levering":u.
                IF CAN-FIND(FIRST voorschot WHERE voorschot.bwijze EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", voorschot":u.
                IF CAN-FIND(FIRST project WHERE project.calculatie_bwijze EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", project":u.
            END.
            WHEN "transport":u THEN DO:
                IF CAN-FIND(FIRST bon WHERE bon.transport EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon":u.
                IF CAN-FIND(FIRST offerte WHERE offerte.transport EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", offerte":u.
                IF CAN-FIND(FIRST pakbon WHERE pakbon.transport EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", pakbon":u.
                IF CAN-FIND(FIRST lever WHERE lever.transport EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", lever":u.
                IF CAN-FIND(FIRST order WHERE order.transport EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", order":u.
                IF CAN-FIND(FIRST proforma WHERE proforma.transport EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", proforma":u.
                IF CAN-FIND(FIRST factuur WHERE factuur.transport EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", factuur":u.
            END.
            WHEN "vwde":u THEN DO:
                IF CAN-FIND(FIRST offerte WHERE offerte.vwde EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", offerte":u.
            END.
            WHEN "herstelstatus":u THEN DO:
                IF CAN-FIND(FIRST bon_herstel WHERE bon_herstel.stempel EQ pcKode NO-LOCK) THEN cUsed = cUsed + ", bon_herstel":u.
            END.
            WHEN "led_kleursoort":u THEN DO:
                IF CAN-FIND(FIRST led_kleurafwerking WHERE led_kleurafwerking.kleursoort EQ pcKode NO-LOCK) THEN RETURN "led_kleurafwerking":u.
                IF CAN-FIND(FIRST led_technieklever WHERE led_technieklever.kleursoort EQ pcKode NO-LOCK) THEN RETURN "led_technieklever":u.
                FOR EACH led_laktechniek NO-LOCK WHERE led_laktechniek.kleursoort NE "":u:
                    DO i = 1 TO NUM-ENTRIES(led_laktechniek.kleursoort):
                        cEntry = TRIM(ENTRY(i, led_laktechniek.kleursoort)).
                        IF cEntry EQ pcKode THEN RETURN "led_laktechniek":u.
                    END.
                END.
            END.
            WHEN "led_kleurkode":u THEN DO:
                IF CAN-FIND(FIRST led_kabel WHERE led_kabel.kleurkode EQ pcKode NO-LOCK) THEN RETURN "led_kabel":u.
                IF CAN-FIND(FIRST led_SC WHERE led_SC.kleurkode EQ pcKode NO-LOCK) THEN RETURN "led_SC":u.
                IF CAN-FIND(FIRST led_profkleur WHERE led_profkleur.kleurkode EQ pcKode NO-LOCK) THEN RETURN "led_profkleur":u.
                IF CAN-FIND(FIRST xxxled_afwerking WHERE xxxled_afwerking.kleurkode EQ pcKode NO-LOCK) THEN RETURN "xxxled_afwerking":u.
            END.
            WHEN "led_profkleur":u THEN DO:
                IF CAN-FIND(FIRST bonlijn WHERE bonlijn.profielkleur EQ pcKode NO-LOCK) THEN RETURN "bonlijn":u.
                IF CAN-FIND(FIRST weborder WHERE weborder.profielkleur EQ pcKode NO-LOCK) THEN RETURN "weborder":u.
            END.
            WHEN "led_profielgroep":u THEN DO:
                IF CAN-FIND(FIRST art_profiel WHERE art_profiel.profielgroep EQ pcKode NO-LOCK) THEN RETURN "art_profiel":u.
                IF CAN-FIND(FIRST led_profieltype WHERE led_profieltype.profielgroep EQ pcKode NO-LOCK) THEN RETURN "led_profieltype":u.
                IF CAN-FIND(FIRST QC_controlepunten WHERE QC_controlepunten.profielgroep EQ pcKode NO-LOCK) THEN RETURN "QC_controlepunten":u.
                IF CAN-FIND(FIRST weborder WHERE weborder.profielgroep EQ pcKode NO-LOCK) THEN RETURN "weborder":u.
                IF CAN-FIND(FIRST bonlijn WHERE bonlijn.profielgroep EQ pcKode NO-LOCK) THEN RETURN "bonlijn":u.
            END.
        END CASE.
        RETURN cUsed.
    END METHOD.

END CLASS.
