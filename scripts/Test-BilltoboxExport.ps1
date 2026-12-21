#requires -Version 5.1
param(
    [Parameter(Mandatory)][string]$UblSchemaRoot,
    [string]$SchematronDirectory,
    [string]$JavaPath = 'java'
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
        $_.Name -in 'Read-Amount', 'Assert-Amounts', 'Test-BilltoboxSchematron', 'Assert-ConflictResponse',
            'ConvertFrom-SnapshotJson', 'Get-VatBaseConflictIds'
}) {
    . ([scriptblock]::Create($function.Extent.Text))
}

$numbers = '2280323', '2280324'
$conflict = '{"error":{"code":409,"message":"BTW-bases stemmen niet overeen: 2280324, 2280323."}}'
Assert-ConflictResponse 409 'application/json' $false $conflict $numbers
foreach ($case in @(
    @{ status = 200; type = 'application/zip'; attachment = $true; content = 'PK'; error = 'Expected a JSON HTTP 409*' },
    @{ status = 409; type = 'application/json'; attachment = $true; content = $conflict; error = 'Expected a JSON HTTP 409*' },
    @{ status = 409; type = 'application/json'; attachment = $false; content = $conflict.Replace('"code":409','"code":400'); error = 'Expected the standard JSON HTTP 409 error.' },
    @{ status = 409; type = 'application/json'; attachment = $false; content = $conflict.Replace('2280324, ',''); error = 'HTTP 409 did not list all affected documents:*' },
    @{ status = 409; type = 'application/json'; attachment = $false; content = $conflict.Replace('2280324, ','2280324, 2280325, '); error = 'HTTP 409 did not list all affected documents:*' }
)) {
    try {
        Assert-ConflictResponse $case.status $case.type $case.attachment $case.content $numbers
        throw 'Expected the invalid conflict response to be rejected.'
    } catch {
        if ($_.Exception.Message -notlike $case.error) { throw }
    }
}
Write-Output 'PASS: HTTP 409 fixture matches both affected document numbers and rejects partial lists, extras, and ZIP responses.'

$mixedDay = '[{"id":120357,"vatBaseConflict":true},{"id":120362,"vatBaseConflict":false},{"id":120361,"vatBaseConflict":true}]'
$mixedResponse = '{"error":{"code":409,"message":"BTW-bases stemmen niet overeen: 120357, 120361."}}'
foreach ($legacyJsonOutput in $false, $true) {
    $mixedRows = @(& {
        if ($legacyJsonOutput) {
            function ConvertFrom-Json([string]$InputObject) {
                $parsed = Microsoft.PowerShell.Utility\ConvertFrom-Json -InputObject $InputObject
                Write-Output -NoEnumerate $parsed
            }
        }
        ConvertFrom-SnapshotJson $mixedDay
    })
    if ($mixedRows.Count -ne 3) { throw 'Expected three individual rows in the mixed snapshot.' }
    Assert-ConflictResponse 409 'application/json' $false $mixedResponse @(Get-VatBaseConflictIds $mixedRows)
}
Write-Output 'PASS: Mixed-day snapshot selects only the affected documents with either JSON array output shape.'

function New-Party([string]$Role, [string]$Name, [string]$Number, [string]$ExtraAddress, [string]$Country = 'BE') {
    $endpoint = if ($Number -and $Country -eq 'BE') { '<cbc:EndpointID schemeID="0208">' + $Number + '</cbc:EndpointID>' }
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
        [switch]$DutchBuyer, [switch]$NoBuyerReference) {
    $id = if ($Kind -eq 'Invoice') { '2280323' } else { '2280324' }
    $type = if ($Kind -eq 'Invoice') { '380' } else { '381' }
    $due = if ($Kind -eq 'Invoice') { '<cbc:DueDate>2026-12-31</cbc:DueDate>' }
    $quantity = if ($Kind -eq 'Invoice') { 'InvoicedQuantity' } else { 'CreditedQuantity' }
    $file = if ($Kind -eq 'Invoice') { "factuur-$id.pdf" } else { "creditnota-$id.pdf" }
    $seller = New-Party 'Supplier' 'Winkel &amp; Co.' '0123456749'
    $number = if (-not $NoBuyerVat) { '0765432146' }
    $buyer = if ($DutchBuyer) { New-Party 'Customer' 'Klant' '123456789B01' $ExtraAddress 'NL' }
             else { New-Party 'Customer' 'Klant' $number $ExtraAddress }
    $buyerReference = if ($NoBuyerReference) { '12345' } else { 'PO-38' }
    $taxCategory = if ($ReverseCharge) { 'AE' } else { 'S' }
    $rate = if ($ReverseCharge) { '0' } else { '21' }
    $tax = if ($ReverseCharge) { '0.00' } else { '21.00' }
    $gross = if ($ReverseCharge) { '100.00' } else { '121.00' }
    $reason = if ($ReverseCharge) { '<cbc:TaxExemptionReasonCode>VATEX-EU-AE</cbc:TaxExemptionReasonCode>' }
    $scheme = '<cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme>'
    @"
<${Kind} xmlns="urn:oasis:names:specification:ubl:schema:xsd:${Kind}-2"
  xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2"
  xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2">
  <cbc:UBLVersionID>2.1</cbc:UBLVersionID>
  <cbc:CustomizationID>urn:cen.eu:en16931:2017#compliant#urn:fdc:peppol.eu:2017:poacc:billing:3.0</cbc:CustomizationID>
  <cbc:ProfileID>urn:fdc:peppol.eu:2017:poacc:billing:01:1.0</cbc:ProfileID>
  <cbc:ID>$id</cbc:ID><cbc:IssueDate>2026-12-01</cbc:IssueDate>$due
  <cbc:${Kind}TypeCode>$type</cbc:${Kind}TypeCode><cbc:DocumentCurrencyCode>EUR</cbc:DocumentCurrencyCode>
  <cbc:BuyerReference>$buyerReference</cbc:BuyerReference>
  <cac:AdditionalDocumentReference><cbc:ID>$file</cbc:ID><cac:Attachment>
    <cbc:EmbeddedDocumentBinaryObject mimeCode="application/pdf" filename="$file">JVBERi0xLjQKJSVFT0YK</cbc:EmbeddedDocumentBinaryObject>
  </cac:Attachment></cac:AdditionalDocumentReference>
  $seller
  $buyer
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

$fixtures = [ordered]@{
    'normal' = (New-Fixture 'Invoice')
    'naam1' = (New-Fixture 'Invoice' -ExtraAddress 'Afdeling &amp; Co.')
    'reverse-charge-invoice' = (New-Fixture 'Invoice' -ReverseCharge)
    'reverse-charge-credit' = (New-Fixture 'CreditNote' -ReverseCharge)
    'private-invoice' = (New-Fixture 'Invoice' -NoBuyerVat)
    'private-credit' = (New-Fixture 'CreditNote' -NoBuyerVat)
    'dutch-buyer' = (New-Fixture 'Invoice' -DutchBuyer)
    'buyer-reference-fallback' = (New-Fixture 'Invoice' -NoBuyerReference)
}
$settings = [Xml.XmlReaderSettings]::new()
$settings.ValidationType = [Xml.ValidationType]::Schema
$settings.Schemas = $schemaSet
foreach ($name in $fixtures.Keys) {
    $reader = [Xml.XmlReader]::Create([IO.StringReader]::new($fixtures[$name]), $settings)
    $doc = [Xml.XmlDocument]::new()
    try { $doc.Load($reader) } finally { $reader.Dispose() }
    $ns = [Xml.XmlNamespaceManager]::new($doc.NameTable)
    $ns.AddNamespace('cac', 'urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2')
    $ns.AddNamespace('cbc', 'urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2')
    $row = @{ id = $name; net = 100; recupel = 0; vat = 21; gross = 121; prepaid = 0; payable = 121 }
    if ($name -like 'reverse-charge-*') { $row.vat = 0; $row.gross = 100; $row.payable = 100 }
    $kind = $doc.DocumentElement.LocalName
    Assert-Amounts $doc $ns 'EUR' $kind $row
    if ($name -eq 'buyer-reference-fallback' -and (
        $doc.SelectSingleNode('/*/cbc:BuyerReference', $ns).InnerText -cne '12345' -or
        $doc.SelectSingleNode('/*/cac:OrderReference', $ns))) {
        throw 'A missing buyer reference must use the customer number without an order reference.'
    }
    if ($name -eq 'dutch-buyer') {
        $party = '/*/cac:AccountingCustomerParty/cac:Party'
        if ($doc.SelectSingleNode("$party/cbc:EndpointID", $ns) -or
            $doc.SelectSingleNode("$party/cac:PartyTaxScheme/cbc:CompanyID", $ns).InnerText -cne 'NL123456789B01') {
            throw 'A Dutch VAT number must be retained as VAT and not used as a Belgian endpoint.'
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
Write-Output "PASS: $($fixtures.Count) PASOE-shaped fixtures validate as UBL 2.1; amounts reconcile and a shifted line is rejected."

if ($SchematronDirectory) {
    $saxon = Join-Path $SchematronDirectory 'Saxon-HE-10.9.jar'
    $stylesheets = @('EN16931-UBL-validation.xslt', 'CEN-EN16931-UBL.xsl', 'PEPPOL-EN16931-UBL.xsl' |
        ForEach-Object { Join-Path $SchematronDirectory $_ })
    $evidence = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    $null = New-Item -ItemType Directory -Path $evidence
    try {
        $fixtures['buyer-endpoint-regression'] = $fixtures['normal'].Replace('<cbc:EndpointID schemeID="0208">0765432146</cbc:EndpointID>', '')
        $fixtures['buyer-reference-regression'] = $fixtures['buyer-reference-fallback'].Replace('<cbc:BuyerReference>12345</cbc:BuyerReference>', '')
        foreach ($name in $fixtures.Keys) {
            $fixturePath = Join-Path $evidence "$name.xml"
            [IO.File]::WriteAllText($fixturePath, $fixtures[$name])
            $findings = @(Test-BilltoboxSchematron $fixturePath $evidence $JavaPath $saxon $stylesheets 3>&1)
            $fatal = @($findings | Where-Object { $_ -is [string] })
            $warnings = @($findings | Where-Object { $_ -is [Management.Automation.WarningRecord] })
            $expected = if ($name -in 'private-invoice', 'dutch-buyer') { 'R010', 'R219' }
                        elseif ($name -eq 'private-credit') { 'R010', 'R150' }
            $expectedFatal = if ($name -eq 'buyer-endpoint-regression') { 'R010', 'R219' }
                             elseif ($name -eq 'buyer-reference-regression') { 'R003' }
            if ($warnings.Count -ne @($expected | Where-Object { $_ }).Count -or
                $fatal.Count -ne @($expectedFatal | Where-Object { $_ }).Count) { throw "Unexpected findings for ${name}: $findings" }
            foreach ($rule in $expected) { if (-not ($warnings -match "$rule ")) { throw "Missing warning $rule." } }
            foreach ($rule in $expectedFatal) { if (-not ($fatal -match "$rule ")) { throw "Missing fatal $rule." } }
            $ids = @($findings | ForEach-Object { [regex]::Match($_.ToString(), 'PEPPOL-EN16931-R[0-9]+').Value })
            Write-Output "${name}: EN 16931 and both Peppol rule sets ran; $($fatal.Count) fatal, $($warnings.Count) warnings $($ids -join ', ')."
        }
    } finally {
        Remove-Item -LiteralPath $evidence -Recurse -Force
    }
}
