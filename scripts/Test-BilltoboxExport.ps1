#requires -Version 5.1
param(
    [Parameter(Mandatory)][string]$UblSchemaRoot,
    [string]$SchematronDirectory,
    [string]$JavaPath = 'java',
    [string]$ZipPath,
    [string]$EvidenceDirectory,
    [string]$SnapshotPath
)

$ErrorActionPreference = 'Stop'
$culture = [Globalization.CultureInfo]::InvariantCulture
$schemaRoot = (Resolve-Path -LiteralPath $UblSchemaRoot).Path
$pilot = Join-Path $PSScriptRoot 'pilots/Run-BilltoboxReadOnly.ps1'
$tokens = $errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($pilot, [ref]$tokens, [ref]$errors)
if ($errors) { throw ($errors | Out-String) }
$schema = @($ast.EndBlock.Statements | ForEach-Object { $_.Extent.Text })
$first = [array]::IndexOf($schema, '$schemaSet = [Xml.Schema.XmlSchemaSet]::new()')
$last = [array]::IndexOf($schema, '$schemaSet.Compile()')
if ($first -lt 0 -or $last -lt $first) { throw 'Pilot schema loader not found.' }
. ([scriptblock]::Create($schema[$first..$last] -join "`n"))
foreach ($function in $ast.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $_.Name -in 'Read-Amount', 'Assert-Amounts', 'Get-BilltoboxBookkeepingReason',
            'Get-BilltoboxG3Label', 'Get-BilltoboxDeliveryCountry', 'Test-BilltoboxSchematron'
}) {
    . ([scriptblock]::Create($function.Extent.Text))
}

function New-Party([string]$Role, [string]$Name, [string]$Number, [string]$ExtraAddress,
        [string]$Country = 'BE', [switch]$NoEndpoint) {
    $endpoint = if ($Number -and -not $NoEndpoint) {
        if ($Country -eq 'BE') { '<cbc:EndpointID schemeID="0208">' + $Number + '</cbc:EndpointID>' }
        elseif ($Country -eq 'NL') { '<cbc:EndpointID schemeID="9944">NL' + $Number + '</cbc:EndpointID>' }
    }
    $vat = if ($Number) {
        "<cac:PartyTaxScheme><cbc:CompanyID>$Country$Number</cbc:CompanyID><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme>"
    }
    $extra = if ($ExtraAddress) { "<cbc:AdditionalStreetName>$ExtraAddress</cbc:AdditionalStreetName>" }
    @"
<cac:Accounting${Role}Party><cac:Party>$endpoint
  <cac:PartyName><cbc:Name>$Name</cbc:Name></cac:PartyName>
  <cac:PostalAddress><cbc:StreetName>Straat 1</cbc:StreetName>$extra<cbc:CityName>Mol</cbc:CityName>
    <cbc:PostalZone>2400</cbc:PostalZone><cac:Country><cbc:IdentificationCode>$Country</cbc:IdentificationCode></cac:Country>
  </cac:PostalAddress>$vat
  <cac:PartyLegalEntity><cbc:RegistrationName>$Name</cbc:RegistrationName></cac:PartyLegalEntity>
</cac:Party></cac:Accounting${Role}Party>
"@
}

function New-Fixture([string]$Kind, [switch]$ReverseCharge, [switch]$NoBuyerVat, [string]$ExtraAddress,
        [switch]$DutchBuyer, [switch]$NoBuyerReference, [switch]$PrivateBuyerWithVat, [switch]$InvalidBuyerKbo,
        [switch]$InvalidDutchVat, [switch]$UnmappedForeignBuyer, [switch]$IntraCommunity,
        [string]$DeliveryDate, [string]$DeliveryCountry, [string]$Note) {
    $id = if ($Kind -eq 'Invoice') { '2280323' } else { '2280324' }
    $type = if ($Kind -eq 'Invoice') { '380' } else { '381' }
    $due = if ($Kind -eq 'Invoice') { '<cbc:DueDate>2026-12-31</cbc:DueDate>' }
    $quantity = if ($Kind -eq 'Invoice') { 'InvoicedQuantity' } else { 'CreditedQuantity' }
    $file = if ($Kind -eq 'Invoice') { "factuur-$id.pdf" } else { "creditnota-$id.pdf" }
    $seller = New-Party 'Supplier' 'Winkel &amp; Co.' '0123456749'
    $number = if ($InvalidBuyerKbo) { '0765432147' } elseif (-not $NoBuyerVat) { '0765432146' }
    $buyer = if ($InvalidDutchVat) { New-Party 'Customer' 'Klant' '123456789A01' $ExtraAddress 'NL' -NoEndpoint }
             elseif ($DutchBuyer -or $IntraCommunity) { New-Party 'Customer' 'Klant' '123456789B01' $ExtraAddress 'NL' }
             elseif ($UnmappedForeignBuyer) { New-Party 'Customer' 'Klant' '123456789' $ExtraAddress 'DE' }
             else { New-Party 'Customer' 'Klant' $number $ExtraAddress -NoEndpoint:($PrivateBuyerWithVat -or $InvalidBuyerKbo) }
    $buyerReference = if ($NoBuyerReference) { '12345' } else { 'PO-38' }
    $taxCategory = if ($ReverseCharge) { 'AE' } elseif ($IntraCommunity) { 'K' } else { 'S' }
    $rate = if ($ReverseCharge -or $IntraCommunity) { '0' } else { '21' }
    $tax = if ($ReverseCharge -or $IntraCommunity) { '0.00' } else { '21.00' }
    $gross = if ($ReverseCharge -or $IntraCommunity) { '100.00' } else { '121.00' }
    $reason = if ($ReverseCharge) { '<cbc:TaxExemptionReasonCode>VATEX-EU-AE</cbc:TaxExemptionReasonCode>' }
              elseif ($IntraCommunity) { '<cbc:TaxExemptionReason>Intracommunautaire levering</cbc:TaxExemptionReason>' }
    $delivery = if ($DeliveryDate -or $DeliveryCountry) {
        $date = if ($DeliveryDate) { "<cbc:ActualDeliveryDate>$DeliveryDate</cbc:ActualDeliveryDate>" }
        $location = if ($DeliveryCountry) {
            "<cac:DeliveryLocation><cac:Address><cac:Country><cbc:IdentificationCode>$DeliveryCountry</cbc:IdentificationCode></cac:Country></cac:Address></cac:DeliveryLocation>"
        }
        "<cac:Delivery>$date$location</cac:Delivery>"
    }
    $scheme = '<cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme>'
    $noteElement = if ($Note) { "<cbc:Note>$Note</cbc:Note>" }
    @"
<${Kind} xmlns="urn:oasis:names:specification:ubl:schema:xsd:${Kind}-2"
  xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2"
  xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2">
  <cbc:UBLVersionID>2.1</cbc:UBLVersionID>
  <cbc:CustomizationID>urn:cen.eu:en16931:2017#compliant#urn:fdc:peppol.eu:2017:poacc:billing:3.0</cbc:CustomizationID>
  <cbc:ProfileID>urn:fdc:peppol.eu:2017:poacc:billing:01:1.0</cbc:ProfileID>
  <cbc:ID>$id</cbc:ID><cbc:IssueDate>2026-12-01</cbc:IssueDate>$due
  <cbc:${Kind}TypeCode>$type</cbc:${Kind}TypeCode>$noteElement<cbc:DocumentCurrencyCode>EUR</cbc:DocumentCurrencyCode>
  <cbc:BuyerReference>$buyerReference</cbc:BuyerReference>
  <cac:AdditionalDocumentReference><cbc:ID>$file</cbc:ID><cac:Attachment>
    <cbc:EmbeddedDocumentBinaryObject mimeCode="application/pdf" filename="$file">JVBERi0xLjQKJSVFT0YK</cbc:EmbeddedDocumentBinaryObject>
  </cac:Attachment></cac:AdditionalDocumentReference>
  $seller
  $buyer
  $delivery
  <cac:TaxTotal><cbc:TaxAmount currencyID="EUR">$tax</cbc:TaxAmount><cac:TaxSubtotal>
    <cbc:TaxableAmount currencyID="EUR">100.00</cbc:TaxableAmount><cbc:TaxAmount currencyID="EUR">$tax</cbc:TaxAmount>
    <cac:TaxCategory><cbc:ID>$taxCategory</cbc:ID><cbc:Percent>$rate</cbc:Percent>$reason$scheme</cac:TaxCategory>
  </cac:TaxSubtotal></cac:TaxTotal>
  <cac:LegalMonetaryTotal>
    <cbc:LineExtensionAmount currencyID="EUR">100.00</cbc:LineExtensionAmount><cbc:TaxExclusiveAmount currencyID="EUR">100.00</cbc:TaxExclusiveAmount>
    <cbc:TaxInclusiveAmount currencyID="EUR">$gross</cbc:TaxInclusiveAmount><cbc:PayableAmount currencyID="EUR">$gross</cbc:PayableAmount>
  </cac:LegalMonetaryTotal>
  <cac:${Kind}Line><cbc:ID>1</cbc:ID><cbc:${quantity} unitCode="C62">1</cbc:${quantity}>
    <cbc:LineExtensionAmount currencyID="EUR">100.00</cbc:LineExtensionAmount><cac:Item>
      <cbc:Name>BTW-basis $rate% (zie PDF)</cbc:Name>
      <cac:ClassifiedTaxCategory><cbc:ID>$taxCategory</cbc:ID><cbc:Percent>$rate</cbc:Percent>$scheme</cac:ClassifiedTaxCategory>
    </cac:Item><cac:Price><cbc:PriceAmount currencyID="EUR">100.00</cbc:PriceAmount></cac:Price>
  </cac:${Kind}Line>
</${Kind}>
"@
}

$settings = [Xml.XmlReaderSettings]::new()
$settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
$settings.ValidationType = [Xml.ValidationType]::Schema
$settings.Schemas = $schemaSet

if ($SchematronDirectory) {
    $saxon = (Resolve-Path -LiteralPath (Join-Path $SchematronDirectory 'Saxon-HE-10.9.jar')).Path
    $stylesheets = @('EN16931-UBL-validation.xslt', 'CEN-EN16931-UBL.xsl', 'PEPPOL-EN16931-UBL.xsl' |
        ForEach-Object { (Resolve-Path -LiteralPath (Join-Path $SchematronDirectory $_)).Path })
}
if ($ZipPath) {
    if (-not $SchematronDirectory -or -not $EvidenceDirectory) {
        throw 'Provide -SchematronDirectory and a new -EvidenceDirectory for ZIP validation.'
    }
    if (Test-Path -LiteralPath $EvidenceDirectory) { throw 'Choose a new evidence folder.' }
    $evidence = (New-Item -ItemType Directory -Path $EvidenceDirectory).FullName
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $ZipPath).Path)
    $fatalCount = $warningCount = $documentCount = $bookkeepingCount = $peppolCount = $g3Count = 0
    try {
        $source = @{}
        if ($SnapshotPath) {
            foreach ($row in (Get-Content -LiteralPath $SnapshotPath -Raw | ConvertFrom-Json)) {
                $source.Add([string]$row.id, $row)
            }
        }
        foreach ($entry in $archive.Entries) {
            if ($entry.FullName -cnotmatch '^(factuur|creditnota)-([0-9]+)\.xml$') { throw 'Unexpected ZIP entry.' }
            $kind = if ($Matches[1] -ceq 'factuur') { 'Invoice' } else { 'CreditNote' }
            $id = $Matches[2]
            $documentCount++
            $xmlPath = Join-Path $evidence $entry.Name
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $xmlPath)
            $doc = [Xml.XmlDocument]::new()
            try {
                $reader = [Xml.XmlReader]::Create($xmlPath, $settings)
                try { $doc.Load($reader) } finally { $reader.Dispose() }
                if ($doc.DocumentElement.LocalName -cne $kind -or
                    $doc.DocumentElement.NamespaceURI -cne "urn:oasis:names:specification:ubl:schema:xsd:$kind-2") {
                    throw 'Wrong UBL root for the ZIP entry.'
                }
            } catch {
                Write-Output "$($entry.Name): 1 fatal, 0 warnings (UBL 2.1: $($_.Exception.Message); Schematron not run)."
                $fatalCount++
                continue
            }
            $ns = [Xml.XmlNamespaceManager]::new($doc.NameTable)
            $ns.AddNamespace('cac', 'urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2')
            $ns.AddNamespace('cbc', 'urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2')
            if ($doc.SelectSingleNode('/*/cbc:ID', $ns).InnerText -cne $id) { throw "Wrong document ID for $($entry.Name)." }
            $g3 = Get-BilltoboxG3Label $doc $ns $source[$id]
            if ($g3) {
                $g3Count++
                Write-Output "$g3. UBL 2.1 OK; EN 16931 / Peppol BIS niet getoetst."
                continue
            }
            $reason = Get-BilltoboxBookkeepingReason $doc $ns $source[$id].buyerVatRegime
            $rules = 'EN 16931 / Peppol BIS'
            if ($reason) {
                $bookkeepingCount++
                $rules = 'EN 16931'
                Write-Output "$($entry.Name): niet Peppol-geschikt (boekhouding-only) - $reason. Peppol BIS niet getoetst."
            } else { $peppolCount++ }
            $findings = @(Test-BilltoboxSchematron $xmlPath $evidence $JavaPath $saxon $stylesheets $reason 3>&1)
            $fatal = @($findings | Where-Object { $_ -is [string] })
            $warnings = @($findings | Where-Object { $_ -is [Management.Automation.WarningRecord] })
            Write-Output "$($entry.Name): UBL 2.1 OK; $($fatal.Count) fatal, $($warnings.Count) warnings ($rules)."
            $findings | ForEach-Object { Write-Output "  $_" }
            $fatalCount += $fatal.Count
            $warningCount += $warnings.Count
        }
    } finally { $archive.Dispose() }
    if (-not $documentCount) { throw 'No documents in the ZIP.' }
    Write-Output "Validation scope: $peppolCount documents submitted to Peppol BIS checks; $bookkeepingCount bookkeeping-only (UBL 2.1 / EN 16931); $g3Count G3 (UBL 2.1)."
    Write-Output "ZIP validation: $documentCount documents, $fatalCount fatal, $warningCount warnings."
    if ($fatalCount) { throw 'ZIP failed validation.' }
    if (-not $peppolCount) { throw 'No Peppol-eligible document was validated.' }
    return
}

$g3Buyer = 'niet via Peppol verzendbaar (G3) - 2280323: zakelijke koper zonder btw-/ondernemingsnummer'
$missingDate = 'intracommunautaire levering zonder opgeslagen afleveringsdatum'
$g3Date = "niet via Peppol verzendbaar (G3) - 2280323: $missingDate"
$g3Delivery = "niet via Peppol verzendbaar (G3) - 2280323: afwijkend afleveradres zonder opgeslagen afleverland; $missingDate"
$fixtures = [ordered]@{
    'normal' = (New-Fixture 'Invoice')
    'naam1' = (New-Fixture 'Invoice' -ExtraAddress 'Afdeling &amp; Co.')
    'reverse-charge-invoice' = (New-Fixture 'Invoice' -ReverseCharge)
    'reverse-charge-credit' = (New-Fixture 'CreditNote' -ReverseCharge)
    'intra-community-undated' = (New-Fixture 'Invoice' -IntraCommunity)
    'intra-community-dated' = (New-Fixture 'Invoice' -IntraCommunity -DeliveryDate '2026-11-30')
    'intra-community-billing-delivery' = (New-Fixture 'Invoice' -IntraCommunity -DeliveryCountry 'NL' -DeliveryDate '2026-11-30')
    'intra-community-billing-delivery-undated' = (New-Fixture 'Invoice' -IntraCommunity -DeliveryCountry 'NL')
    'private-invoice' = (New-Fixture 'Invoice' -NoBuyerVat)
    'private-credit' = (New-Fixture 'CreditNote' -NoBuyerVat)
    'private-with-vat' = (New-Fixture 'Invoice' -PrivateBuyerWithVat)
    'private-with-legacy-endpoint' = (New-Fixture 'Invoice')
    'invalid-buyer-kbo' = (New-Fixture 'Invoice' -InvalidBuyerKbo)
    'dutch-buyer' = (New-Fixture 'Invoice' -DutchBuyer)
    'invalid-dutch-vat' = (New-Fixture 'Invoice' -InvalidDutchVat)
    'unmapped-foreign-buyer' = (New-Fixture 'Invoice' -UnmappedForeignBuyer)
    'buyer-reference-fallback' = (New-Fixture 'Invoice' -NoBuyerReference)
    'g3-missing-buyer-id' = (New-Fixture 'Invoice' -NoBuyerVat -Note "$g3Buyer`nRecupel inbegrepen in de BTW-basis: 1 EUR")
    'g3-separate-delivery' = (New-Fixture 'Invoice' -IntraCommunity -Note $g3Delivery)
    'g3-missing-delivery-date' = (New-Fixture 'Invoice' -IntraCommunity -DeliveryCountry 'NL' -Note $g3Date)
}
$bookkeepingReasons = @{}
$g3Labels = @{}
foreach ($name in $fixtures.Keys) {
    $reader = [Xml.XmlReader]::Create([IO.StringReader]::new($fixtures[$name]), $settings)
    $doc = [Xml.XmlDocument]::new()
    try { $doc.Load($reader) } finally { $reader.Dispose() }
    $ns = [Xml.XmlNamespaceManager]::new($doc.NameTable)
    $ns.AddNamespace('cac', 'urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2')
    $ns.AddNamespace('cbc', 'urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2')
    $buyerVatRegime = if ($name -like 'private-*') { 5 }
    $reason = Get-BilltoboxBookkeepingReason $doc $ns $buyerVatRegime
    if ([bool]$reason -ne ($name -like 'private-*' -or $name -eq 'unmapped-foreign-buyer')) {
        throw "Unexpected bookkeeping-only classification for ${name}: $reason"
    }
    $bookkeepingReasons[$name] = $reason
    $sourceRow = switch ($name) {
        'private-invoice' { [pscustomobject]@{ buyerVatRegime = 5 } }
        'invalid-buyer-kbo' { [pscustomobject]@{ buyerVatRegime = 1 } }
        'g3-missing-buyer-id' { [pscustomobject]@{ buyerVatRegime = 1 } }
        'g3-separate-delivery' { [pscustomobject]@{
            buyerVatRegime = 4; billingCountry = 'NL'; billingStreet = 'Main Street'; deliveryStreet = 'Other Street'; deliveryDate = ''
        } }
        'g3-missing-delivery-date' { [pscustomobject]@{ buyerVatRegime = 4; billingCountry = 'NL'; deliveryDate = '' } }
        'intra-community-billing-delivery' { [pscustomobject]@{ buyerVatRegime = 4; billingCountry = 'NL'; deliveryDate = '2026-11-30' } }
    }
    $g3 = Get-BilltoboxG3Label $doc $ns $sourceRow -RequireExportLabel
    $expectedG3 = switch ($name) {
        'g3-missing-buyer-id' { $g3Buyer }
        'g3-separate-delivery' { $g3Delivery }
        'g3-missing-delivery-date' { $g3Date }
    }
    if ($g3 -cne $expectedG3 -or (Get-BilltoboxG3Label $doc $ns $null) -cne $expectedG3) {
        throw "Unexpected G3 classification for ${name}: $g3"
    }
    $g3Labels[$name] = $g3
    if ($name -eq 'intra-community-billing-delivery-undated') {
        $oldSnapshot = [pscustomobject]@{ buyerVatRegime = 4; deliveryDate = '' }
        if ((Get-BilltoboxG3Label $doc $ns $oldSnapshot) -cne $g3Date) {
            throw 'A confirmed missing delivery date must be reported in older exports.'
        }
        $oldSnapshot.deliveryDate = '2026-11-30'
        if (Get-BilltoboxG3Label $doc $ns $oldSnapshot) { throw 'A writer omission must not be classified as missing source data.' }
    }
    $row = @{ id = $name; net = 100; recupel = 0; vat = 21; gross = 121; prepaid = 0; payable = 121 }
    if ($name -like 'reverse-charge-*' -or $name -like 'intra-community-*' -or
        $name -in 'g3-separate-delivery', 'g3-missing-delivery-date') {
        $row.vat = 0; $row.gross = 100; $row.payable = 100
    }
    $kind = $doc.DocumentElement.LocalName
    Assert-Amounts $doc $ns 'EUR' $kind $row
    if ($name -eq 'buyer-reference-fallback' -and (
        $doc.SelectSingleNode('/*/cbc:BuyerReference', $ns).InnerText -cne '12345' -or
        $doc.SelectSingleNode('/*/cac:OrderReference', $ns))) {
        throw 'A missing buyer reference must use the customer number without an order reference.'
    }
    if ($name -eq 'dutch-buyer') {
        $party = '/*/cac:AccountingCustomerParty/cac:Party'
        if ($doc.SelectSingleNode("$party/cbc:EndpointID[@schemeID='9944']", $ns).InnerText -cne 'NL123456789B01' -or
            $doc.SelectSingleNode("$party/cac:PartyTaxScheme/cbc:CompanyID", $ns).InnerText -cne 'NL123456789B01') {
            throw 'A well-formed Dutch VAT number must be retained as VAT and used with its Dutch endpoint scheme.'
        }
    }
    if ($name -eq 'naam1') {
        $party = '/*/cac:AccountingCustomerParty/cac:Party'
        if ($doc.SelectNodes("$party/cac:PartyName", $ns).Count -ne 1 -or
            $doc.SelectSingleNode("$party/cac:PostalAddress/cbc:AdditionalStreetName", $ns).InnerText -cne 'Afdeling & Co.') {
            throw 'The second buyer name must appear only as an address line.'
        }
    }
    $doc.SelectSingleNode("/*/cac:${kind}Line/cbc:LineExtensionAmount", $ns).InnerText = '99.99'
    try {
        Assert-Amounts $doc $ns 'EUR' $kind $row
        throw 'Expected a mismatched VAT line to be rejected.'
    } catch {
        if ($_.Exception.Message -ne "VAT bases do not match line amounts for $name.") { throw }
    }
}
foreach ($address in @(
    @{ Country = 'NL' },
    @{ Country = 'NL'; Street = ' Main Street '; Postcode = '1234 AB'; City = 'Amsterdam' },
    @{ Country = ''; Street = 'Other Street'; Postcode = '1234 AB'; City = 'Amsterdam' }
)) {
    $result = Get-BilltoboxDeliveryCountry @{
        billingStreet = 'Main Street'; billingPostcode = '1234 AB'; billingCity = 'Amsterdam'; billingCountry = 'nl'
        deliveryStreet = $address.Street; deliveryPostcode = $address.Postcode; deliveryCity = $address.City
    }
    if ($result.Country -cne $address.Country -or $result.Separate -eq [bool]$address.Country) {
        throw "Wrong delivery-country fallback: $($result.Country) $($result.Separate)"
    }
}
Write-Output "PASS: $($fixtures.Count) PASOE-shaped fixtures validate as UBL 2.1; amounts reconcile and a shifted line is rejected."

if ($SchematronDirectory) {
    $evidence = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    $null = New-Item -ItemType Directory -Path $evidence
    try {
        $fixtures['buyer-endpoint-regression'] = $fixtures['normal'].Replace('<cbc:EndpointID schemeID="0208">0765432146</cbc:EndpointID>', '')
        $fixtures['buyer-reference-regression'] = $fixtures['buyer-reference-fallback'].Replace('<cbc:BuyerReference>12345</cbc:BuyerReference>', '')
        $fixtures['unclassified-private'] = $fixtures['private-invoice']
        $fixtures['bookkeeping-en16931-regression'] = $fixtures['private-invoice'].Replace('currencyID="EUR">121.00</cbc:PayableAmount>', 'currencyID="EUR">122.00</cbc:PayableAmount>')
        $bookkeepingReasons['bookkeeping-en16931-regression'] = $bookkeepingReasons['private-invoice']
        foreach ($name in $fixtures.Keys) {
            if ($g3Labels[$name]) {
                Write-Output "${name}: $($g3Labels[$name]). UBL 2.1 OK; EN 16931 / Peppol BIS niet getoetst."
                continue
            }
            $fixturePath = Join-Path $evidence "$name.xml"
            [IO.File]::WriteAllText($fixturePath, $fixtures[$name])
            $reason = $bookkeepingReasons[$name]
            $rules = 'EN 16931 and both Peppol rule sets'
            if ($reason) {
                $rules = 'EN 16931'
                Write-Output "${name}: niet Peppol-geschikt (boekhouding-only) - $reason. Peppol BIS niet getoetst."
            }
            $findings = @(Test-BilltoboxSchematron $fixturePath $evidence $JavaPath $saxon $stylesheets $reason 3>&1)
            $fatal = @($findings | Where-Object { $_ -is [string] })
            $warnings = @($findings | Where-Object { $_ -is [Management.Automation.WarningRecord] })
            $expected = if ($name -eq 'invalid-buyer-kbo') { 'R062' }
            $expectedFatal = if ($name -in 'unclassified-private', 'invalid-buyer-kbo',
                                            'buyer-endpoint-regression') { 'R010', 'R219' }
                             elseif ($name -eq 'invalid-dutch-vat') { 'R010', 'R056-2', 'R219' }
                             elseif ($name -eq 'intra-community-undated') { 'BR-IC-11', 'BR-IC-11', 'BR-IC-12', 'BR-IC-12' }
                             elseif ($name -eq 'intra-community-dated') { 'BR-IC-12', 'BR-IC-12' }
                             elseif ($name -eq 'intra-community-billing-delivery-undated') { 'BR-IC-11', 'BR-IC-11' }
                             elseif ($name -eq 'bookkeeping-en16931-regression') { 'BR-CO-16' }
                             elseif ($name -eq 'buyer-reference-regression') { 'R003' }
            if ($warnings.Count -ne @($expected | Where-Object { $_ }).Count -or
                $fatal.Count -ne @($expectedFatal | Where-Object { $_ }).Count) { throw "Unexpected findings for ${name}: $findings" }
            foreach ($rule in $expected) { if (-not ($warnings -match "$rule ")) { throw "Missing warning $rule." } }
            foreach ($rule in $expectedFatal) { if (-not ($fatal -match "$rule ")) { throw "Missing fatal $rule." } }
            $ids = @($findings | ForEach-Object { [regex]::Match($_.ToString(), 'PEPPOL-(?:EN16931|COMMON)-R[0-9]+(?:-[0-9]+)?|BR-(?:CO|IC)-[0-9]+').Value })
            Write-Output "${name}: $rules ran; $($fatal.Count) fatal, $($warnings.Count) warnings $($ids -join ', ')."
        }
    } finally {
        Remove-Item -LiteralPath $evidence -Recurse -Force
    }
}
