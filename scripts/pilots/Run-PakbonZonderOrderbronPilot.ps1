#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'FixturePlan')]
param(
    [Parameter(Mandatory, ParameterSetName = 'FixturePlan')][switch]$PlanFixture,
    [Parameter(Mandatory, ParameterSetName = 'FixtureCreate')][switch]$CreateFixture,
    [Parameter(Mandatory, ParameterSetName = 'Prepare')][switch]$Prepare,
    [Parameter(Mandatory, ParameterSetName = 'Run')][switch]$RunApprovedWrite,
    [Parameter(Mandatory, ParameterSetName = 'Prepare')]
    [Parameter(Mandatory, ParameterSetName = 'Run')]
    [ValidateRange(1, 9999999)][int]$Paknr,
    [Parameter(Mandatory, ParameterSetName = 'Run')][string]$CredentialFile,
    [Parameter(Mandatory, ParameterSetName = 'Run')]
    [Parameter(Mandatory, ParameterSetName = 'FixtureCreate')]
    [ValidatePattern('^(?:[0-9a-fA-F]{40}|[0-9a-fA-F]{64})$')][string]$Approval,
    [Parameter(Mandatory)][string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$worktree = 'C:\Users\Marc\pilots-wt'
$instance = 'C:\OpenEdge\MarcOepas'
$pilotDir = Join-Path $instance 'conf\handelsdocument-pilot'
$output = [IO.Path]::GetFullPath($OutputDirectory)
$utf8 = [Text.UTF8Encoding]::new($false)
$token = $null
if ($env:COMPUTERNAME -ine 'LH-BART' -or $PSScriptRoot -ine (Join-Path $worktree 'scripts\pilots')) {
    throw 'Run only from C:\Users\Marc\pilots-wt on LH-BART.'
}
if ($output -notlike 'C:\Users\Marc\*' -or $output -eq $worktree -or $output -like "$worktree\*" -or
    (Test-Path -LiteralPath $output)) { throw 'Choose a new evidence folder under C:\Users\Marc outside the worktree.' }
$build = Join-Path $worktree 'build'
$artifacts = @('Luna\BusinessLogic\PakbonFactuurBE.r', 'Luna\BusinessLogic\PakbonPickBE.r',
    'Luna\BusinessLogic\HandelsdocumentFinalisatieGate.r', 'Luna\Web\DocumentenHandler.r', 'Luna\Web\FactuurHandler.r')
foreach ($file in $artifacts) {
    if (-not (Test-Path -LiteralPath (Join-Path $build $file) -PathType Leaf)) { throw 'Compile the pilot worktree first.' }
}
. (Join-Path $PSScriptRoot 'Invoke-DocumentenAblBatch.ps1')
. (Join-Path $PSScriptRoot 'Invoke-HandelsdocumentPilotHttp.ps1')
$null = New-Item -ItemType Directory -Path $output
$wrapper = Join-Path $output 'run-pilot-batch.p'
$procedure = Join-Path $PSScriptRoot '7-handelsdocument-finalise.p'
@"
BLOCK-LEVEL ON ERROR UNDO, THROW.
DEFINE VARIABLE iMessage AS INTEGER NO-UNDO.
PROPATH = "$build," + PROPATH.
RUN "$procedure".
CATCH oError AS Progress.Lang.Error:
    DO iMessage = 1 TO oError:NumMessages:
        PUT UNFORMATTED "(" oError:GetMessageNum(iMessage) ") " oError:GetMessage(iMessage) SKIP.
    END.
    IF TYPE-OF(oError, Progress.Lang.AppError) THEN
        PUT UNFORMATTED "AppError ReturnValue: " CAST(oError, Progress.Lang.AppError):ReturnValue SKIP.
    RETURN ERROR "Unlinked shipment pilot failed; see details above.".
END CATCH.
"@ | Set-Content -LiteralPath $wrapper -Encoding ASCII

function Run-PilotBatch([string]$Arguments, [string]$Name) {
    $log = Join-Path $output "$Name.txt"
    $options = '-p "{0}" -param "{1}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA' -f $wrapper, $Arguments
    $lines = @(Invoke-DocumentenAblBatch 'C:\Progress\OpenEdge\bin\_progres.exe' $options $log)
    if ($lines -cnotcontains 'SNAPSHOT_OK') { throw "Incomplete OpenEdge output; inspect $log before any repeat." }
    return $lines
}

function Get-Snapshot([string]$Arguments, [string]$Name) {
    $meta = @(Run-PilotBatch $Arguments $Name | Where-Object { $_ -cmatch '^META=' })
    if ($meta.Count -ne 1) { throw "Missing or ambiguous snapshot metadata: $Name." }
    return ($meta[0].Substring(5) | ConvertFrom-Json)
}

function Write-CleanupNotes {
    @'
No automatic rollback, delete or retry. Keep plan, created, before, intermediate, after and replay evidence.
Fixture setup creates only the keyed pakbon and paklijn; before finalisation, remove only those two verified rows
in an approved cleanup. After finalisation, reconcile the one -1 stock movement and PAK artlog entry first.
If invoiced, also reconcile the keyed factuur, faclijn, betaal, bellijst and customer accounting flag.
Do not use generic DELETE to reverse accounting or overwrite changed shared counters. Never touch invoice anchors.
If a response is missing or unexpected, inspect the database using the evidence before any further write.
'@ | Set-Content -LiteralPath (Join-Path $output 'cleanup.txt') -Encoding UTF8
}

if ($PlanFixture) {
    Run-PilotBatch unlinked-plan fixture-plan | Where-Object { $_ -match '^\{|^FIXTURE_APPROVAL=' }
    return
}
if ($CreateFixture) {
    if ($Approval.Length -ne 40) { throw 'Use the SHA-1 from -PlanFixture.' }
    Write-CleanupNotes
    $created = @(Run-PilotBatch "unlinked-create|$Approval" created)
    if ($created -cnotcontains 'FIXTURE_COMMITTED') { throw 'No commit marker; inspect created.txt and the database before any repeat.' }
    $created | Where-Object { $_ -cmatch '^FIXTURE_PAK=' }
    return
}

function Get-EvidenceHash([string]$Name) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $output "$Name.txt")).Hash
}

$before = Get-Snapshot "unlinked-before|$Paknr" before
if ($Prepare) {
    Write-Output "Review $output\before.txt. Approval=$(Get-EvidenceHash before)"
    return
}
if (-not $RunApprovedWrite -or $Approval -ine (Get-EvidenceHash before)) {
    throw 'Baseline changed or run approval is missing; no writes attempted.'
}
Write-CleanupNotes

function Assert-Deployment {
    $propertiesPath = Join-Path $instance 'conf\openedge.properties'
    $properties = Get-Content -LiteralPath $propertiesPath -Raw
    $session = [regex]::Match($properties, '(?ms)^\[AppServer\.SessMgr\.MarcTest\]\r?$\n(?<text>.*?)(?=^\[|\z)')
    $settings = [regex]::Matches($session.Groups['text'].Value, '(?m)^\s*agentStartupParam\s*=\s*([^\r\n]+)')
    if ($settings.Count -ne 1 -or $settings[0].Groups[1].Value -match '\\\s*$') { throw 'Unverified agentStartupParam.' }
    $opts = @([regex]::Matches($settings[0].Groups[1].Value, '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
    foreach ($pair in @(@{Key='-db'; Value='LunaNew'}, @{Key='-H'; Value='lhdc01'}, @{Key='-S'; Value='4500'})) {
        $i = [Array]::IndexOf($opts, $pair.Key)
        if ($i -lt 0 -or $i + 1 -ge $opts.Count -or @($opts -ieq $pair.Key).Count -ne 1 -or $opts[$i + 1] -ine $pair.Value) {
            throw 'Expected only LunaNew/lhdc01/4500 in MarcTest startup.'
        }
    }
    if ('3500' -in $opts -or $opts -cmatch '^-(?:S\d|db\S|pf\S|H\S)') { throw 'Unexpected MarcTest connection options.' }
    $pf = [Array]::IndexOf($opts, '-pf')
    if ($pf -ge 0) {
        $localPf = Join-Path $instance 'conf\openedge.pf'
        if ($pf + 1 -ge $opts.Count -or @($opts -ieq '-pf').Count -ne 1 -or
            @('${catalina.base}/conf/openedge.pf', '${CATALINA_BASE}/conf/openedge.pf', $localPf.Replace('\', '/')) -notcontains $opts[$pf + 1].Replace('\', '/')) {
            throw 'Unexpected MarcTest parameter file.'
        }
        $parameters = (Get-Content -LiteralPath $localPf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
        if ($parameters -match '(?:^|[\s"])(?:-S(?:[\s"]|\d|$)|-(?:H|db|pf)(?:[\s"]|$))|3500') {
            throw 'Unexpected database parameters in openedge.pf.'
        }
    }
    $agent = [regex]::Match($properties, '(?ms)^\[AppServer\.Agent\.MarcTest\]\r?$\n(?<text>.*?)(?=^\[|\z)')
    $paths = [regex]::Matches($agent.Groups['text'].Value, '(?m)^\s*PROPATH\s*=\s*([^\r\n]+)')
    if ($paths.Count -ne 1) { throw 'Unverified MarcTest PROPATH.' }
    $deployed = ($paths[0].Groups[1].Value -split ',')[0].Trim().Trim('"').Replace('/', '\')
    if ($deployed -notmatch '^[A-Za-z]:\\.+\\build\\?$') { throw 'MarcTest PROPATH must start with an absolute build path.' }
    foreach ($file in $artifacts) {
        if ((Get-FileHash -LiteralPath (Join-Path $build $file)).Hash -cne
            (Get-FileHash -LiteralPath (Join-Path $deployed $file)).Hash) { throw "MarcTest is not running the pilot build: $file." }
    }
}

function Assert-Config([bool]$PakEnabled, [bool]$InvoiceEnabled, [string]$Name) {
    $documents = Invoke-PilotHttp GET 'documenten/config' 200 '' "$Name-documenten"
    $invoicing = Invoke-PilotHttp GET 'factuur/pakbon/config' 200 '' "$Name-facturatie"
    if ($documents.pakbonWritesEnabled -isnot [bool] -or $documents.pakbonWritesEnabled -ne $PakEnabled -or
        $documents.writesEnabled -isnot [bool] -or $documents.writesEnabled -or
        $documents.factuurWritesEnabled -isnot [bool] -or $documents.factuurWritesEnabled -or
        $invoicing.writesEnabled -isnot [bool] -or $invoicing.writesEnabled -ne $InvoiceEnabled) {
        throw "Unexpected write flags: $Name."
    }
}

function Enable-Permit([string]$Kind) {
    foreach ($name in @("$Kind-$Paknr.permit", "$Kind.enabled")) {
        $path = Join-Path $pilotDir $name
        $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew)
        try { $markers.Add($path) } finally { $stream.Dispose() }
    }
}

function Disable-Permits {
    $failures = @()
    foreach ($path in $markers) {
        try { [IO.File]::Delete($path) } catch { $failures += $path }
    }
    if ($failures.Count) { throw "Could not delete permits: $failures. They expire in 180 seconds." }
    $markers.Clear()
}

function Assert-Stock([object]$From, [object]$To, [int]$Delta) {
    if ($To.stock -ne ($From.stock + $Delta) -or $To.logCount -ne ($From.logCount - $Delta)) {
        throw 'Unexpected stock or artlog change; inspect the snapshots, do not retry.'
    }
    foreach ($field in @('reserved', 'ordered', 'shop', 'xStock', 'clearance')) {
        if ($From.$field -cne $To.$field) { throw "Unexpected article change: $field." }
    }
}

Assert-Deployment
if (-not (Test-Path -LiteralPath $pilotDir -PathType Container)) { throw "Missing dedicated permit folder: $pilotDir." }
$ready = Invoke-PilotHttp GET test 200 '' web-test
if ($ready.database -ne 'LunaNew' -or $ready.databaseConnected -isnot [bool] -or -not $ready.databaseConnected) {
    throw 'MarcTest did not report LunaNew with databaseConnected=true.'
}
try {
    $credential = Import-Clixml -LiteralPath $CredentialFile
    if ($credential -isnot [pscredential]) { throw 'CredentialFile did not contain a PSCredential.' }
    $loginBody = @{kode=$credential.UserName; password=$credential.GetNetworkCredential().Password} | ConvertTo-Json -Compress
    $login = Invoke-PilotHttp POST login 200 $loginBody
    $token = $login.token
    if ([string]::IsNullOrWhiteSpace($token)) { throw 'Login returned no token.' }
} finally { Remove-Variable credential, loginBody, login -ErrorAction SilentlyContinue }

$pakRoute = "documenten/verzendnota/$Paknr/definitief"
$invoiceRoute = 'factuur/pakbon/factuur'
$payload = @{klnr=11790; verwerken=$true; referte='ZTEST zonder orderbron'; pilotFacnr=[int]$before.nextFac; regels=@(
    @{paknr=$Paknr; lijnnr=[int]$before.lijnnr; restant=1; aantal=1}
)} | ConvertTo-Json -Compress -Depth 4
[IO.File]::WriteAllText((Join-Path $output 'invoice-request.json'), $payload, $utf8)
$lock = [IO.File]::Open((Join-Path $pilotDir 'operator.lock'), [IO.FileMode]::OpenOrCreate,
    [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$markers = [Collections.Generic.List[string]]::new()
$completed = $false
try {
    if (@(Get-ChildItem -LiteralPath $pilotDir -File | Where-Object { $_.Extension -in '.permit', '.enabled' }).Count) {
        throw 'Dedicated permit folder is not clean; no writes attempted.'
    }
    Assert-Config $false $false preflight
    Invoke-PilotHttp POST 'documenten/verzendnota/2147483647/definitief' 403 '' preflight-pakbon
    Invoke-PilotHttp POST $invoiceRoute 403 '{"regels":[]}' preflight-factuur
    $null = Get-Snapshot "unlinked-before|$Paknr" ready
    if ((Get-EvidenceHash ready) -ine $Approval) { throw 'Rows changed since approval; no writes attempted.' }
    Assert-Deployment
    Enable-Permit verzendnota
    Assert-Config $true $false pakbon-enabled
    $ship = Invoke-PilotHttp POST $pakRoute 200 '' write-pakbon
    Disable-Permits
    if ($ship.paknr -ne $Paknr -or $ship.stempel -cne 'V' -or $ship.validatie -ne $true -or $ship.afgedrukt -ne $true) {
        throw 'Unexpected pakbon finalisation response; do not retry.'
    }
    $middle = Get-Snapshot "unlinked-middle|$Paknr" intermediate
    Assert-Stock $before $middle -1
    if ($middle.nextFac -ne $before.nextFac) { throw 'Next invoice number changed since approval; no invoice submitted.' }
    $sources = Invoke-PilotHttp GET 'factuur/pakbon/bronnen?klnr=11790' 200 '' bronnen
    $source = @($sources.items | Where-Object { $_.paknr -eq $Paknr -and $_.stempel -ceq 'V' })
    $lines = @($source | ForEach-Object { $_.regels })
    if ($source.Count -ne 1 -or $lines.Count -ne 1 -or $lines[0].lijnnr -ne $middle.lijnnr -or
        $lines[0].bonnr -ne 0 -or $lines[0].blijnnr -ne 0 -or $lines[0].restant -ne 1) {
        throw 'The invoice picker did not expose the approved unlinked line.'
    }
    Assert-Deployment
    Enable-Permit pakbon-factuur
    Assert-Config $false $true factuur-enabled
    $invoice = Invoke-PilotHttp POST $invoiceRoute 201 $payload write-factuur
    if ($invoice.facnr -ne $middle.nextFac -or $invoice.stempel -cne 'V' -or $invoice.proforma -ne $false) {
        throw 'Unexpected invoice response; inspect evidence, do not retry.'
    }
    $fac = [int]$invoice.facnr
    $after = Get-Snapshot "unlinked-after|$Paknr|$fac" after
    Assert-Stock $middle $after 0
    Invoke-PilotHttp POST $invoiceRoute 409 $payload replay-factuur
    Disable-Permits
    $null = Get-Snapshot "unlinked-after|$Paknr|$fac" replay
    if ((Get-EvidenceHash after) -cne (Get-EvidenceHash replay)) { throw 'Replay changed keyed rows.' }
    $completed = $true
} catch {
    [IO.File]::WriteAllText((Join-Path $output 'run-error.txt'), $_.Exception.Message, $utf8)
    throw
} finally {
    try {
        Disable-Permits
        if ($completed) {
            Assert-Config $false $false writes-off
            Invoke-PilotHttp POST $pakRoute 403 '' off-pakbon
            Invoke-PilotHttp POST $invoiceRoute 403 '{"regels":[]}' off-factuur
        }
    } finally { $lock.Dispose() }
}
Write-Output "UNLINKED_PILOT_OK PAK=$Paknr FAC=$fac EVIDENCE=$output"
