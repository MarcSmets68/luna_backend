#requires -Version 5.1
param([Parameter(Mandatory)][string]$UblSchemaRoot)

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
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -in 'Read-Amount', 'Assert-Amounts'
}) {
    . ([scriptblock]::Create($function.Extent.Text))
}

$xml = @'
<Invoice xmlns="urn:oasis:names:specification:ubl:schema:xsd:Invoice-2"
         xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2"
         xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2">
  <cbc:UBLVersionID>2.1</cbc:UBLVersionID><cbc:ID>rounding-fixture</cbc:ID><cbc:IssueDate>2026-12-01</cbc:IssueDate>
  <cbc:InvoiceTypeCode>380</cbc:InvoiceTypeCode><cbc:DocumentCurrencyCode>EUR</cbc:DocumentCurrencyCode>
  <cac:AccountingSupplierParty/><cac:AccountingCustomerParty/>
  <cac:AllowanceCharge>
    <cbc:ChargeIndicator>false</cbc:ChargeIndicator><cbc:AllowanceChargeReason>Afronding btw-basis</cbc:AllowanceChargeReason>
    <cbc:Amount currencyID="EUR">0.01</cbc:Amount>
  </cac:AllowanceCharge>
  <cac:TaxTotal>
    <cbc:TaxAmount currencyID="EUR">0.32</cbc:TaxAmount>
    <cac:TaxSubtotal>
      <cbc:TaxableAmount currencyID="EUR">0.92</cbc:TaxableAmount><cbc:TaxAmount currencyID="EUR">0.06</cbc:TaxAmount>
      <cac:TaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>6</cbc:Percent><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:TaxCategory>
    </cac:TaxSubtotal>
    <cac:TaxSubtotal>
      <cbc:TaxableAmount currencyID="EUR">1.22</cbc:TaxableAmount><cbc:TaxAmount currencyID="EUR">0.26</cbc:TaxAmount>
      <cac:TaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>21</cbc:Percent><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:TaxCategory>
    </cac:TaxSubtotal>
  </cac:TaxTotal>
  <cac:LegalMonetaryTotal>
    <cbc:LineExtensionAmount currencyID="EUR">2.14</cbc:LineExtensionAmount><cbc:TaxExclusiveAmount currencyID="EUR">2.13</cbc:TaxExclusiveAmount>
    <cbc:TaxInclusiveAmount currencyID="EUR">2.45</cbc:TaxInclusiveAmount><cbc:AllowanceTotalAmount currencyID="EUR">0.01</cbc:AllowanceTotalAmount>
    <cbc:PayableAmount currencyID="EUR">2.45</cbc:PayableAmount>
  </cac:LegalMonetaryTotal>
  <cac:InvoiceLine>
    <cbc:ID>1</cbc:ID><cbc:LineExtensionAmount currencyID="EUR">0.92</cbc:LineExtensionAmount>
    <cac:Item><cac:ClassifiedTaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>6</cbc:Percent><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:ClassifiedTaxCategory></cac:Item>
  </cac:InvoiceLine>
  <cac:InvoiceLine>
    <cbc:ID>2</cbc:ID><cbc:LineExtensionAmount currencyID="EUR">1.22</cbc:LineExtensionAmount>
    <cac:Item><cac:ClassifiedTaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>21</cbc:Percent><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:ClassifiedTaxCategory></cac:Item>
  </cac:InvoiceLine>
</Invoice>
'@
$row = @{ id = 'rounding-fixture'; net = 2.13d; recupel = 0; vat = 0.32d; gross = 2.45d; prepaid = 0; payable = 2.45d }
$settings = [Xml.XmlReaderSettings]::new()
$settings.ValidationType = [Xml.ValidationType]::Schema
$settings.Schemas = $schemaSet
$reader = [Xml.XmlReader]::Create([IO.StringReader]::new($xml), $settings)
$doc = [Xml.XmlDocument]::new()
try { $doc.Load($reader) } finally { $reader.Dispose() }
$ns = [Xml.XmlNamespaceManager]::new($doc.NameTable)
$ns.AddNamespace('cac', 'urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2')
$ns.AddNamespace('cbc', 'urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2')
Assert-Amounts $doc $ns 'EUR' 'Invoice' $row

$subtotals = '/*/cac:TaxTotal/cac:TaxSubtotal'
if ((Read-Amount $doc $ns "$subtotals[1]/cbc:TaxAmount" 'EUR') -ne 0.06d -or
    (Read-Amount $doc $ns "$subtotals[2]/cbc:TaxAmount" 'EUR') -ne 0.26d -or
    $doc.SelectSingleNode('/*/cac:AllowanceCharge/cac:TaxCategory', $ns)) {
    throw 'Rounding must preserve each stored VAT amount without a VAT category on the allowance.'
}
$doc.SelectSingleNode('/*/cac:InvoiceLine[2]/cbc:LineExtensionAmount', $ns).InnerText = '1.21'
try {
    Assert-Amounts $doc $ns 'EUR' 'Invoice' $row
    throw 'Expected a mismatched VAT line to be rejected.'
} catch {
    if ($_.Exception.Message -ne 'VAT bases do not match line amounts for rounding-fixture.') { throw }
}
Write-Output 'PASS: 15% discount fixture validates as UBL 2.1; VAT bases equal lines, stored VAT and factuur totals reconcile, shifted line rejected.'
