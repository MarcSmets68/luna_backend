#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][switch]$MarcTestSlotGranted,
    [Parameter(Mandatory)][string]$EvidenceDirectory,
    [Parameter(Mandatory)][string]$MainWorktree,
    [switch]$CompileMain,
    [string]$CredentialFile = 'C:\Users\Marc\.luna-pilot-cred.xml',
    [string]$UblSchemaZip,
    [string]$SchematronDirectory,
    [string]$JavaPath
)

$ErrorActionPreference = 'Stop'
if (-not $MarcTestSlotGranted -or $env:COMPUTERNAME -ine 'LH-BART') {
    throw 'Run only on LH-BART after being granted the exclusive MarcTest restart slot.'
}
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$MainWorktree = (Resolve-Path -LiteralPath $MainWorktree).Path
$buildRoot = if ($CompileMain) { $MainWorktree } else { $root }
$workspace = 'C:\LunaWEB - Workspace\luna_backend'
$instance = 'C:\OpenEdge\MarcOepas'
$properties = Join-Path $instance 'conf\openedge.properties'
$liveBuild = Join-Path $workspace 'build'
$nextBuild = Join-Path $buildRoot 'build'
$restart = Join-Path $MainWorktree 'scripts\RestartMarcDev.ps1'
$envFile = Join-Path $workspace 'scripts\luna-env.local'
$output = [IO.Path]::GetFullPath($EvidenceDirectory)
$baseUri = 'http://127.0.0.1:8080/web'
$culture = [Globalization.CultureInfo]::InvariantCulture
if ($buildRoot -eq $workspace -or (Test-Path -LiteralPath $nextBuild) -or
    (Test-Path -LiteralPath (Join-Path $buildRoot 'scripts\luna-env.local'))) {
    throw 'Compile from a fresh worktree without build or scripts\luna-env.local.'
}
if ($output -notlike 'C:\Users\Marc\*' -or $output -like "$root\*" -or
    $output -like "$buildRoot\*" -or (Test-Path -LiteralPath $output)) {
    throw 'Choose a new evidence folder under C:\Users\Marc outside the worktree.'
}
if (-not (Test-Path -LiteralPath (Join-Path $liveBuild 'Luna\Web\TestHandler.r') -PathType Leaf) -or
    -not (Test-Path -LiteralPath $envFile -PathType Leaf)) { throw 'MarcTest build or environment file not found.' }
$mainHead = & git -C $MainWorktree rev-parse HEAD
$originMain = & git -C $MainWorktree rev-parse origin/main
if ($LASTEXITCODE -ne 0 -or $mainHead -cne $originMain -or (& git -C $MainWorktree status --porcelain)) {
    throw 'RestartMarcDev.ps1 must come from a clean worktree at origin/main.'
}

function Read-IniValue([string]$Content, [string]$Section, [string]$Key) {
    $sectionText = [regex]::Match($Content, '(?ms)^\[' + [regex]::Escape($Section) + '\]\r?$\n(.*?)(?=^\[|\z)')
    $settings = [regex]::Matches($sectionText.Groups[1].Value, '(?m)^\s*' + [regex]::Escape($Key) + '\s*=\s*([^\r\n]+)')
    if ($settings.Count -ne 1) { throw "Unexpected $Key in [$Section]." }
    return $settings[0].Groups[1].Value
}

$ini = Get-Content -LiteralPath $properties -Raw
$startup = Read-IniValue $ini 'AppServer.SessMgr.MarcTest' 'agentStartupParam'
$opts = @([regex]::Matches($startup, '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
foreach ($pair in @(@{Key='-db'; Value='LunaNew'}, @{Key='-H'; Value='lhdc01'}, @{Key='-S'; Value='4500'})) {
    $index = [Array]::IndexOf($opts, $pair.Key)
    if ($index -lt 0 -or $index + 1 -ge $opts.Count -or @($opts -ieq $pair.Key).Count -ne 1 -or
        $opts[$index + 1] -ine $pair.Value) { throw 'MarcTest must use only LunaNew on lhdc01:4500.' }
}
if ($opts -match '^-(?:S\d|db\S|pf\S|H\S)' -or $startup -match '\\\s*$') {
    throw 'Unexpected MarcTest connection arguments.'
}
$pf = [Array]::IndexOf($opts, '-pf')
if ($pf -ge 0) {
    $localPf = Join-Path $instance 'conf\openedge.pf'
    if ($pf + 1 -ge $opts.Count -or @($opts -ieq '-pf').Count -ne 1 -or
        @('${catalina.base}/conf/openedge.pf', $localPf.Replace('\', '/')) -inotcontains $opts[$pf + 1].Replace('\', '/')) {
        throw 'Unexpected MarcTest parameter file.'
    }
    $parameters = (Get-Content -LiteralPath $localPf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
    if ($parameters -match '(?:^|[\s"])-(?:S|H|db|pf)') { throw 'Unexpected database parameters in openedge.pf.' }
}
$propath = (Read-IniValue $ini 'AppServer.Agent.MarcTest' 'PROPATH').Split(',')[0].Trim().Trim('"').TrimEnd('\')
if ($propath.Replace('/', '\') -ine $liveBuild) { throw "Unexpected MarcTest build path: $propath." }

$null = New-Item -ItemType Directory -Path $output
$env:DLC = 'C:\Progress\OpenEdge'
$progres = Join-Path $env:DLC 'bin\_progres.exe'
. (Join-Path $PSScriptRoot 'Invoke-DocumentenAblBatch.ps1')
$credential = Import-Clixml -LiteralPath $CredentialFile
if ($credential -isnot [pscredential]) { throw 'CredentialFile must contain a PSCredential.' }

Add-Type -AssemblyName System.IO.Compression.FileSystem
if (-not $UblSchemaZip) {
    $UblSchemaZip = Join-Path $output 'UBL-2.1.zip'
    $download = @{ Uri = 'https://docs.oasis-open.org/ubl/os-UBL-2.1/UBL-2.1.zip'; OutFile = $UblSchemaZip; TimeoutSec = 120; MaximumRedirection = 0 }
    Invoke-WebRequest -UseBasicParsing @download
}
$schemaRoot = Join-Path $output 'ubl-schema'
[IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path -LiteralPath $UblSchemaZip).Path, $schemaRoot)
$schemaSet = [Xml.Schema.XmlSchemaSet]::new()
$schemaSet.XmlResolver = [Xml.XmlUrlResolver]::new()
$signatureSettings = [Xml.XmlReaderSettings]::new()
$signatureSettings.DtdProcessing = [Xml.DtdProcessing]::Parse
$signatureSettings.XmlResolver = $null
$signatureSettings.MaxCharactersFromEntities = 4096
$signatureReader = [Xml.XmlReader]::Create(
    (Join-Path $schemaRoot 'xsd\common\UBL-xmldsig-core-schema-2.1.xsd'), $signatureSettings)
try {
    $null = $schemaSet.Add('http://www.w3.org/2000/09/xmldsig#', $signatureReader)
} finally {
    $signatureReader.Dispose()
}
foreach ($kind in 'Invoice', 'CreditNote') {
    $null = $schemaSet.Add("urn:oasis:names:specification:ubl:schema:xsd:$kind-2",
        (Join-Path $schemaRoot "xsd\maindoc\UBL-$kind-2.1.xsd"))
}
$schemaSet.Compile()

$readProc = Join-Path $output 'read-billtobox-source.p'
@'
USING Progress.Json.ObjectModel.JsonObject.
USING Progress.Json.ObjectModel.JsonArray.
BLOCK-LEVEL ON ERROR UNDO, THROW.
DEFINE VARIABLE oRows AS JsonArray NO-UNDO.
DEFINE VARIABLE oRow AS JsonObject NO-UNDO.
DEFINE VARIABLE dFrom AS DATE NO-UNDO.
DEFINE VARIABLE dTo AS DATE NO-UNDO.
DEFINE VARIABLE cMode AS CHARACTER NO-UNDO.
DEFINE BUFFER bKlant FOR klant.

FUNCTION VatBaseConflict RETURNS LOGICAL (INPUT piRegime AS INTEGER, INPUT pdNet AS DECIMAL,
    INPUT pdRecupel AS DECIMAL, INPUT pcCode1 AS CHARACTER, INPUT pdBase1 AS DECIMAL,
    INPUT pcCode2 AS CHARACTER, INPUT pdBase2 AS DECIMAL):
    DEFINE BUFFER bRegime FOR btw-regime.
    DEFINE VARIABLE dNet AS DECIMAL NO-UNDO.
    DEFINE VARIABLE dBases AS DECIMAL NO-UNDO.
    FIND FIRST bRegime NO-LOCK WHERE bRegime.kode EQ piRegime NO-ERROR.
    IF NOT AVAILABLE bRegime OR NOT bRegime.sw1 THEN RETURN FALSE.
    ASSIGN dNet = ROUND(pdNet + (IF pdRecupel EQ ? THEN 0 ELSE pdRecupel), 2)
           dBases = (IF pcCode1 EQ "" OR pcCode1 EQ ? THEN 0 ELSE pdBase1)
                  + (IF pcCode2 EQ "" OR pcCode2 EQ ? THEN 0 ELSE pdBase2).
    RETURN dNet NE ? AND dBases NE ? AND dNet NE dBases.
END FUNCTION.

cMode = ENTRY(2, SESSION:PARAMETER, "|").
IF cMode EQ "find-conflict" THEN DO:
    FOR EACH factuur NO-LOCK WHERE factuur.datum NE ?
        AND factuur.stempel NE "O" AND factuur.stempel NE ? AND factuur.TYPE NE ?
        BY factuur.datum DESCENDING:
        IF VatBaseConflict(factuur.btw-reg, factuur.n-bedrag, factuur.recupel-bedrag,
            factuur.btwkode[1], factuur.btwbasis[1], factuur.btwkode[2], factuur.btwbasis[2]) THEN DO:
            ASSIGN dFrom = factuur.datum dTo = dFrom.
            LEAVE.
        END.
    END.
    IF dFrom EQ ? THEN DO:
        PUT UNFORMATTED "NONE_FOUND" SKIP.
        RETURN.
    END.
END.
ELSE IF cMode EQ "invoice-period" OR cMode EQ "invoice-day" THEN DO:
    FIND FIRST factuur NO-LOCK WHERE factuur.facnr EQ 2280323 AND factuur.TYPE EQ TRUE
        AND factuur.stempel NE "O" AND factuur.stempel NE ? AND factuur.datum NE ? NO-ERROR.
    IF NOT AVAILABLE factuur THEN RETURN ERROR "Issued invoice 2280323 was not found.".
    IF cMode EQ "invoice-day" THEN ASSIGN dFrom = factuur.datum dTo = dFrom.
    ELSE ASSIGN dFrom = DATE(MONTH(factuur.datum), 1, YEAR(factuur.datum))
                dTo = ADD-INTERVAL(dFrom, 1, "months") - 1.
END.
ELSE
    ASSIGN dFrom = DATE(INTEGER(SUBSTRING(cMode, 6, 2)), INTEGER(SUBSTRING(cMode, 9, 2)), INTEGER(SUBSTRING(cMode, 1, 4)))
           dTo = dFrom.
PUT UNFORMATTED "PERIOD=" ISO-DATE(dFrom) " " ISO-DATE(dTo) SKIP.
oRows = NEW JsonArray().
FOR EACH factuur NO-LOCK WHERE factuur.datum GE dFrom AND factuur.datum LE dTo
    AND factuur.stempel NE "O" AND factuur.stempel NE ? AND factuur.TYPE NE ?
    BY factuur.datum BY factuur.facnr:
    FIND FIRST bKlant NO-LOCK WHERE bKlant.klnr EQ factuur.klnr NO-ERROR.
    oRow = NEW JsonObject().
    oRow:Add("id", factuur.facnr).
    oRow:Add("invoice", factuur.TYPE).
    oRow:Add("date", ISO-DATE(factuur.datum)).
    oRow:Add("currency", factuur.munt).
    oRow:Add("net", factuur.n-bedrag).
    oRow:Add("recupel", factuur.recupel-bedrag).
    oRow:Add("vat", factuur.tot-btw).
    oRow:Add("gross", factuur.b-bedrag).
    oRow:Add("prepaid", factuur.voorschot).
    oRow:Add("payable", factuur.totaal).
    oRow:Add("vatBaseConflict", VatBaseConflict(factuur.btw-reg, factuur.n-bedrag, factuur.recupel-bedrag,
        factuur.btwkode[1], factuur.btwbasis[1], factuur.btwkode[2], factuur.btwbasis[2])).
    oRow:Add("invoiceAccounting", factuur.boekhouding).
    oRow:Add("customerAccounting", IF AVAILABLE bKlant THEN bKlant.boekhouding ELSE ?).
    oRows:Add(oRow).
END.
IF NOT oRows:WriteFile(ENTRY(1, SESSION:PARAMETER, "|"), FALSE) THEN RETURN ERROR "Could not write source snapshot.".
PUT UNFORMATTED "READ_OK" SKIP.
'@ | Set-Content -LiteralPath $readProc -Encoding ASCII

function Read-Snapshot([string]$Name, [string]$Mode = 'invoice-period') {
    $params = '-T "{0}" -p "{1}" -param "{2}|{3}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA' -f
        $output, $readProc, (Join-Path $output "$Name.json"), $Mode
    $lines = @(Invoke-DocumentenAblBatch $progres $params (Join-Path $output "$Name.log"))
    $period = @($lines | Where-Object { $_ -cmatch '^PERIOD=\d{4}-\d\d-\d\d \d{4}-\d\d-\d\d$' })
    if ($Mode -ceq 'find-conflict' -and $period.Count -eq 0 -and $lines -ccontains 'NONE_FOUND') { return }
    if ($period.Count -ne 1 -or $lines -cnotcontains 'READ_OK') {
        throw "Could not read factuur records, see $Name.log. No retry."
    }
    return $period[0].Substring(7).Split(' ')
}

function ConvertFrom-SnapshotJson([string]$Json) {
    $rows = ConvertFrom-Json -InputObject $Json
    foreach ($row in $rows) { $row }
}

function Get-VatBaseConflictIds($Rows) {
    foreach ($row in $Rows) {
        if ($row.vatBaseConflict -is [bool] -and $row.vatBaseConflict) { [string]$row.id }
    }
}

function Assert-ConflictResponse([int]$Status, [string]$MediaType, [bool]$HasDisposition,
        [string]$Content, [string[]]$ExpectedNumbers) {
    if ($Status -ne 409 -or $MediaType -ine 'application/json' -or $HasDisposition) {
        throw "Expected a JSON HTTP 409 with no attachment; got status $Status, media type '$MediaType', attachment=$HasDisposition."
    }
    $body = $Content | ConvertFrom-Json
    if ($body.error.code -ne 409 -or $body.error.message -isnot [string]) {
        throw 'Expected the standard JSON HTTP 409 error.'
    }
    $actual = @([regex]::Matches($body.error.message, '\b\d+\b') | ForEach-Object { $_.Value } | Sort-Object)
    $expected = @($ExpectedNumbers | Sort-Object)
    if (($actual -join ',') -cne ($expected -join ',')) {
        throw "HTTP 409 did not list all affected documents: expected [$($expected -join ', ')], got [$($actual -join ', ')]."
    }
}

function Test-ConflictExport([string]$Date, [string[]]$ExpectedNumbers, [string]$Token) {
    Add-Type -AssemblyName System.Net.Http
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $client = [Net.Http.HttpClient]::new($handler)
    try {
        $client.Timeout = [TimeSpan]::FromSeconds(120)
        $client.DefaultRequestHeaders.Add('X-Auth-Token', $Token)
        $client.DefaultRequestHeaders.Accept.ParseAdd('application/json')
        $response = $client.GetAsync("$baseUri/factuur/boekhoudexport?van=$Date&tot=$Date").GetAwaiter().GetResult()
        try {
            $mediaType = $response.Content.Headers.ContentType.MediaType
            $hasDisposition = $response.Content.Headers.Contains('Content-Disposition')
            $content = if ($mediaType -ieq 'application/json' -and -not $hasDisposition) {
                $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
            }
            if ($content) { [IO.File]::WriteAllText((Join-Path $output 'conflict-response.json'), $content) }
            Assert-ConflictResponse ([int]$response.StatusCode) $mediaType $hasDisposition $content $ExpectedNumbers
        } finally { $response.Dispose() }
    } finally { $client.Dispose() }
}

function Wait-Ready {
    $deadline = [DateTime]::UtcNow.AddSeconds(60)
    do {
        $test = Invoke-RestMethod -Uri "$baseUri/test" -TimeoutSec 10 -MaximumRedirection 0
        if ($test.database -ceq 'LunaNew' -and $test.databaseConnected -is [bool] -and $test.databaseConnected) { return }
        Start-Sleep -Seconds 2
    } while ([DateTime]::UtcNow -lt $deadline)
    throw '/web/test did not confirm LunaNew databaseConnected=true.'
}

function Manifest([string]$Path) {
    $base = $Path.TrimEnd('\') + '\'
    Get-ChildItem -File -Force -Recurse -LiteralPath $Path | Sort-Object FullName | ForEach-Object {
        '{0} {1}' -f $_.FullName.Substring($base.Length), (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
    }
}

function Write-PilotFailure([Management.Automation.ErrorRecord]$Failure) {
    $details = $Failure.ErrorDetails.Message
    $response = $Failure.Exception.Response
    if ([string]::IsNullOrWhiteSpace($details) -and $response -is [Net.HttpWebResponse]) {
        try {
            $stream = $response.GetResponseStream()
            if ($stream) {
                $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8)
                try { $details = $reader.ReadToEnd() } finally { $reader.Dispose() }
            }
        } catch {
            $details = 'The HTTP response body could not be read.'
        }
    }
    $message = "MarcTest Billtobox check failed: $($Failure.Exception.Message)"
    if (-not [string]::IsNullOrWhiteSpace($details)) { $message += "`r`n$details" }
    $message | Tee-Object -FilePath (Join-Path $output 'pilot-error.log')
}

function Read-Amount($Doc, $Namespaces, [string]$XPath, [string]$Currency, [switch]$Optional) {
    $node = $Doc.SelectSingleNode($XPath, $Namespaces)
    if (-not $node -and $Optional) { return [decimal]0 }
    if (-not $node -or $node.currencyID -cne $Currency) { throw "Missing or invalid amount at $XPath." }
    return [decimal]::Parse($node.InnerText, $culture)
}

function Find-SchematronJava {
    $onPath = Get-Command java.exe -CommandType Application -ErrorAction SilentlyContinue
    if ($onPath) { return $onPath[0].Source }
    if ($env:JAVA_HOME) {
        $javaHomeExe = Join-Path $env:JAVA_HOME 'bin\java.exe'
        if (Test-Path -LiteralPath $javaHomeExe -PathType Leaf) { return $javaHomeExe }
    }
    foreach ($folder in 'C:\Progress', 'C:\OpenEdge') {
        if (Test-Path -LiteralPath $folder -PathType Container) {
            $installed = Get-ChildItem -LiteralPath $folder -Filter 'java.exe' -File -Recurse -ErrorAction SilentlyContinue |
                Where-Object { $_.Directory.Name -ieq 'bin' } | Select-Object -First 1
            if ($installed) { return $installed.FullName }
        }
    }
}

function Test-BilltoboxSchematron([string]$InputPath, [string]$ReportDirectory, [string]$JavaExe,
        [string]$SaxonJar, [string[]]$Stylesheets) {
    $settings = [Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $reader = [Xml.XmlReader]::Create($InputPath, $settings)
    try {
        $ubl = [Xml.XmlDocument]::new()
        $ubl.Load($reader)
    } finally { $reader.Dispose() }
    $ublNs = [Xml.XmlNamespaceManager]::new($ubl.NameTable)
    $ublNs.AddNamespace('cac', 'urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2')
    $ublNs.AddNamespace('cbc', 'urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2')
    $buyer = '/*/cac:AccountingCustomerParty/cac:Party'
    $buyerVat = $ubl.SelectSingleNode("$buyer/cac:PartyTaxScheme[normalize-space(cac:TaxScheme/cbc:ID) = 'VAT']/cbc:CompanyID", $ublNs)
    $vatNumber = ([string]$buyerVat.InnerText).Trim()
    $noSupportedBuyerVat = -not $vatNumber -or $vatNumber -match '^(?!BE)[A-Z]{2}[A-Z0-9-]*[0-9][A-Z0-9-]*$'
    $missingBuyerAddress = $noSupportedBuyerVat -and -not $ubl.SelectSingleNode("$buyer/cbc:EndpointID", $ublNs)
    $buyerAddressRules = 'PEPPOL-EN16931-R010', 'PEPPOL-EN16931-R219', 'PEPPOL-EN16931-R150'
    foreach ($stylesheet in $Stylesheets) {
        $ruleSet = [IO.Path]::GetFileNameWithoutExtension($stylesheet)
        $document = [IO.Path]::GetFileNameWithoutExtension($InputPath)
        $svrlPath = Join-Path $ReportDirectory "$document.$ruleSet.svrl.xml"
        & $JavaExe -jar $SaxonJar "-s:$InputPath" "-xsl:$stylesheet" "-o:$svrlPath" | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "Saxon failed for $document ($ruleSet), exit $LASTEXITCODE." }
        $svrl = [Xml.XmlDocument]::new()
        $svrl.XmlResolver = $null
        $svrl.Load($svrlPath)
        $ns = [Xml.XmlNamespaceManager]::new($svrl.NameTable)
        $ns.AddNamespace('svrl', 'http://purl.oclc.org/dsdl/svrl')
        if (-not $svrl.SelectSingleNode('/svrl:schematron-output/svrl:active-pattern', $ns)) {
            throw "No active Schematron patterns for $document ($ruleSet)."
        }
        foreach ($finding in $svrl.SelectNodes('/svrl:schematron-output/svrl:failed-assert', $ns)) {
            $id = $finding.GetAttribute('id')
            $detail = "$document ($ruleSet): $id $($finding.InnerText.Trim())"
            if ($missingBuyerAddress -and $ruleSet -ceq 'PEPPOL-EN16931-UBL' -and $id -cin $buyerAddressRules) {
                Write-Warning "Buyer has no VAT number supported for EndpointID; $detail"
            } elseif ($finding.GetAttribute('flag') -ieq 'warning') {
                Write-Warning $detail
            } else { $detail }
        }
    }
}

function Assert-Amounts($Doc, $Namespaces, [string]$Currency, [string]$Kind, $Row) {
    $lines = @{}
    $lineTotal = $vatTotal = [decimal]0
    foreach ($line in $Doc.SelectNodes("/*/cac:${Kind}Line", $Namespaces)) {
        $category = $line.SelectSingleNode('cac:Item/cac:ClassifiedTaxCategory', $Namespaces)
        $key = "$($category.ID):$([decimal]::Parse($category.Percent, $culture).ToString('G29', $culture))"
        $amount = Read-Amount $line $Namespaces 'cbc:LineExtensionAmount' $Currency
        $lines[$key] += $amount
        $lineTotal += $amount
    }
    foreach ($subtotal in $Doc.SelectNodes('/*/cac:TaxTotal/cac:TaxSubtotal', $Namespaces)) {
        $category = $subtotal.SelectSingleNode('cac:TaxCategory', $Namespaces)
        $key = "$($category.ID):$([decimal]::Parse($category.Percent, $culture).ToString('G29', $culture))"
        $lines[$key] -= Read-Amount $subtotal $Namespaces 'cbc:TaxableAmount' $Currency
        $vatTotal += Read-Amount $subtotal $Namespaces 'cbc:TaxAmount' $Currency
    }
    if ($lines.Values | Where-Object { $_ -ne 0 }) {
        throw "VAT bases do not match line amounts for $($Row.id)."
    }
    $totals = '/*/cac:LegalMonetaryTotal'
    $net = [decimal]$Row.net + [decimal]$Row.recupel
    if ($lineTotal -ne $net -or $vatTotal -ne [decimal]$Row.vat -or
        (Read-Amount $Doc $Namespaces "$totals/cbc:TaxExclusiveAmount" $Currency) -ne $net -or
        (Read-Amount $Doc $Namespaces "$totals/cbc:LineExtensionAmount" $Currency) -ne $lineTotal -or
        $Doc.SelectSingleNode('/*/cac:AllowanceCharge', $Namespaces) -or
        (Read-Amount $Doc $Namespaces '/*/cac:TaxTotal/cbc:TaxAmount' $Currency) -ne [decimal]$Row.vat -or
        (Read-Amount $Doc $Namespaces "$totals/cbc:TaxInclusiveAmount" $Currency) -ne [decimal]$Row.gross -or
        (Read-Amount $Doc $Namespaces "$totals/cbc:PrepaidAmount" $Currency -Optional) -ne [decimal]$Row.prepaid -or
        (Read-Amount $Doc $Namespaces "$totals/cbc:PayableAmount" $Currency) -ne [decimal]$Row.payable) {
        throw "Amounts do not match the factuur record for $($Row.id)."
    }
}

function Assert-Export([string]$ZipPath, $Rows) {
    $reference = @{}
    foreach ($row in $Rows) { $reference[[string]$row.id] = $row }
    if (-not $reference.ContainsKey('2280323')) { throw 'Invoice 2280323 is missing from the factuur snapshot.' }
    $archive = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    $invoiceCount = 0
    $creditCount = 0
    $businessRuleFailures = @()
    try {
        foreach ($entry in $archive.Entries) {
            if ($entry.FullName -cnotmatch '^(factuur|creditnota)-([0-9]+)\.xml$') { throw 'Unexpected ZIP entry.' }
            $id = $Matches[2]
            $row = $reference[$id]
            if (-not $row) { throw "ZIP contains unexpected or duplicate document $id." }
            $reference.Remove($id)
            $settings = [Xml.XmlReaderSettings]::new()
            $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
            $settings.ValidationType = [Xml.ValidationType]::Schema
            $settings.Schemas = $schemaSet
            $stream = $entry.Open()
            try {
                $reader = [Xml.XmlReader]::Create($stream, $settings)
                try {
                    $doc = [Xml.XmlDocument]::new()
                    $doc.XmlResolver = $null
                    $doc.Load($reader)
                } finally { $reader.Dispose() }
            } finally { $stream.Dispose() }
            $kind = if ($row.invoice) { 'Invoice' } else { 'CreditNote' }
            $prefix = if ($row.invoice) { 'factuur' } else { 'creditnota' }
            if ($doc.DocumentElement.LocalName -cne $kind -or
                $doc.DocumentElement.NamespaceURI -cne "urn:oasis:names:specification:ubl:schema:xsd:$kind-2" -or
                $entry.Name -cne "$prefix-$id.xml") { throw "Wrong document type for $id." }
            $ns = [Xml.XmlNamespaceManager]::new($doc.NameTable)
            $ns.AddNamespace('cbc', 'urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2')
            $ns.AddNamespace('cac', 'urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2')
            $currency = $doc.SelectSingleNode('/*/cbc:DocumentCurrencyCode', $ns).InnerText
            $typeCode = if ($row.invoice) { '380' } else { '381' }
            if ($doc.SelectSingleNode('/*/cbc:ID', $ns).InnerText -cne $id -or
                $doc.SelectSingleNode('/*/cbc:IssueDate', $ns).InnerText -cne $row.date -or
                $doc.SelectSingleNode("/*/cbc:${kind}TypeCode", $ns).InnerText -cne $typeCode -or
                $doc.SelectSingleNode('/*/cbc:UBLVersionID', $ns).InnerText -cne '2.1' -or
                $currency -cne $row.currency.Trim().ToUpperInvariant()) { throw "Wrong document identifiers for $id." }
            Assert-Amounts $doc $ns $currency $kind $row
            $pdf = $doc.SelectSingleNode('/*/cac:AdditionalDocumentReference/cac:Attachment/cbc:EmbeddedDocumentBinaryObject', $ns)
            if (-not $pdf -or $pdf.mimeCode -cne 'application/pdf' -or
                [Text.Encoding]::ASCII.GetString([Convert]::FromBase64String($pdf.InnerText), 0, 5) -cne '%PDF-') {
                throw "No usable embedded PDF for $id."
            }
            if ($JavaPath) {
                $xmlPath = Join-Path $schematronEvidence $entry.Name
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $xmlPath)
                $businessRuleFailures += @(Test-BilltoboxSchematron $xmlPath $schematronEvidence $JavaPath $saxonJar $stylesheets)
            }
            if ($row.invoice) { $invoiceCount++ } else { $creditCount++ }
        }
    } finally { $archive.Dispose() }
    if ($reference.Count -gt 0) { throw "ZIP is missing $($reference.Count) documents." }
    Write-Host "UBL 2.1 schema, PDF and factuur totals OK: $invoiceCount invoices, $creditCount credit notes (includes 2280323)."
    return $businessRuleFailures
}

if (-not $JavaPath) { $JavaPath = Find-SchematronJava }
if ($JavaPath) {
    $JavaPath = (Resolve-Path -LiteralPath $JavaPath).Path
    if (-not $SchematronDirectory) { throw 'Provide -SchematronDirectory with Saxon-HE and the three compiled stylesheets.' }
    $saxonJar = (Resolve-Path -LiteralPath (Join-Path $SchematronDirectory 'Saxon-HE-10.9.jar')).Path
    $stylesheets = @('EN16931-UBL-validation.xslt', 'CEN-EN16931-UBL.xsl', 'PEPPOL-EN16931-UBL.xsl' | ForEach-Object {
        (Resolve-Path -LiteralPath (Join-Path $SchematronDirectory $_)).Path
    })
    $schematronEvidence = Join-Path $output 'schematron'
    $null = New-Item -ItemType Directory -Path $schematronEvidence
} else {
    if ($CompileMain) { throw 'The main rerun requires Java and all three Schematron stylesheets; MarcTest was not changed.' }
    Write-Warning 'EN 16931 / Peppol BIS Schematron validation skipped: no Java runtime found. This is not a Schematron pass.'
}

$successMode = 'invoice-period'
$successSnapshot = 'before'
$period = Read-Snapshot $successSnapshot $successMode
$rows = @(ConvertFrom-SnapshotJson (Get-Content -LiteralPath (Join-Path $output "$successSnapshot.json") -Raw))
if (Get-VatBaseConflictIds $rows) {
    Write-Host "Invoice 2280323's month contains VAT-base conflicts; trying its issue date for the successful export."
    $successMode = 'invoice-day'
    $successSnapshot = 'before-invoice-day'
    $period = Read-Snapshot $successSnapshot $successMode
    $rows = @(ConvertFrom-SnapshotJson (Get-Content -LiteralPath (Join-Path $output "$successSnapshot.json") -Raw))
}
$conflictPeriod = @(Read-Snapshot 'conflict-before' 'find-conflict')
if ($conflictPeriod.Count) {
    $conflictDate = $conflictPeriod[0]
    $conflictRows = @(ConvertFrom-SnapshotJson (Get-Content -LiteralPath (Join-Path $output 'conflict-before.json') -Raw))
    $conflictIds = @(Get-VatBaseConflictIds $conflictRows)
    if ($conflictPeriod.Count -ne 2 -or $conflictDate -cne $conflictPeriod[1] -or
        -not $conflictIds.Count -or $conflictRows.Count -gt 1000) {
        throw 'Discovered conflict date does not have a stable, exportable cohort. MarcTest was not changed.'
    }
}
$backup = Join-Path $output 'original-build'
$originalManifest = @(Manifest $liveBuild)
Copy-Item -LiteralPath $liveBuild -Destination $backup -Recurse
if (Compare-Object $originalManifest @(Manifest $backup)) { throw 'The build backup differs from the running build.' }

$compiler = Join-Path $buildRoot 'scripts\compile.ps1'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $compiler -BackendRoot $buildRoot -TempDirectory $output |
    Tee-Object -FilePath (Join-Path $output 'compile.log')
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $nextBuild 'Luna\BusinessLogic\BoekhoudExportBE.r'))) {
    throw 'Pilot compile failed; MarcTest was not changed.'
}
if (Compare-Object $originalManifest @(Manifest $liveBuild)) { throw 'MarcTest build changed before deploy.' }

$token = $null
try {
    & $restart -BuildPath $nextBuild -EnvFile $envFile
    Wait-Ready
    $login = @{ Uri = "$baseUri/login"; Method = 'Post'; ContentType = 'application/json; charset=utf-8'; TimeoutSec = 20; MaximumRedirection = 0 }
    try {
        $payload = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
        $token = (Invoke-RestMethod @login -Body ([Text.Encoding]::UTF8.GetBytes($payload))).token
    } catch {
        throw 'MarcTest login failed.'
    } finally {
        Remove-Variable credential, payload -ErrorAction SilentlyContinue
    }
    if ([string]::IsNullOrWhiteSpace($token)) { throw 'MarcTest login did not return a token.' }
    if ($conflictPeriod.Count) {
        try {
            Test-ConflictExport $conflictDate $conflictIds $token
        } finally {
            $null = Read-Snapshot 'conflict-after' $conflictDate
            if ((Get-FileHash -LiteralPath (Join-Path $output 'conflict-before.json')).Hash -cne
                (Get-FileHash -LiteralPath (Join-Path $output 'conflict-after.json')).Hash) {
                throw 'The source records or accounting flags changed during the 409 check.'
            }
        }
        Write-Host "HTTP 409 on ${conflictDate}: all affected numbers ($($conflictIds -join ', ')), no ZIP; source and accounting flags unchanged."
    } else {
        Write-Host 'VAT-base conflicts: none found; HTTP 409 check skipped.'
    }
    if (Get-VatBaseConflictIds $rows) {
        throw "Invoice 2280323's issue date also contains VAT-base conflicts; cannot validate a successful export containing it."
    }
    $zipPath = Join-Path $output "billtobox-$($period[0])-$($period[1]).zip"
    $request = @{ Uri = "$baseUri/factuur/boekhoudexport?van=$($period[0])&tot=$($period[1])"; OutFile = $zipPath; TimeoutSec = 120; MaximumRedirection = 0 }
    $null = Invoke-WebRequest -UseBasicParsing @request -Headers @{ 'X-Auth-Token' = $token; Accept = 'application/zip' }
    $businessRuleFailures = @(Assert-Export $zipPath $rows)
    $null = Read-Snapshot 'after' $successMode
    if ((Get-FileHash -LiteralPath (Join-Path $output "$successSnapshot.json")).Hash -cne
        (Get-FileHash -LiteralPath (Join-Path $output 'after.json')).Hash) {
        throw 'The source records or accounting flags changed during the check.'
    }
    Write-Host 'Source totals and factuur/klant accounting markers unchanged.'
    if ($businessRuleFailures.Count) {
        throw ("EN 16931 / Peppol BIS Schematron failures:`n" + ($businessRuleFailures -join "`n"))
    }
    if ($JavaPath) { Write-Host "EN 16931 / Peppol BIS Schematron: no fatal assertions (SVRL: $schematronEvidence)." }
} catch {
    Write-PilotFailure $_
    throw
} finally {
    try {
        if ($token) {
            $logout = @{ Uri = "$baseUri/logout"; Method = 'Post'; Headers = @{ 'X-Auth-Token' = $token }; TimeoutSec = 20; MaximumRedirection = 0 }
            $null = Invoke-RestMethod @logout
            Write-Host 'MarcTest logout OK.'
        }
    } finally {
        & $restart -BuildPath $backup -EnvFile $envFile
        if (Compare-Object $originalManifest @(Manifest $liveBuild)) { throw "Restore differs from original build; backup: $backup." }
        Wait-Ready
        Write-Host 'Original MarcTest build restored byte-identical; /web/test databaseConnected=true.'
    }
}
