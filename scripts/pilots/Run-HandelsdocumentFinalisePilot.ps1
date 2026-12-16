#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Find')]
param(
    [Parameter(ParameterSetName = 'Find')][switch]$FindCandidate,
    [Parameter(Mandatory, ParameterSetName = 'Prepare')][switch]$Prepare,
    [Parameter(Mandatory, ParameterSetName = 'Run')][switch]$RunApprovedWrite,
    [Parameter(Mandatory, ParameterSetName = 'Prepare')]
    [Parameter(Mandatory, ParameterSetName = 'Run')]
    [ValidateRange(1, 9999999)][int]$Paknr,
    [Parameter(Mandatory, ParameterSetName = 'Prepare')]
    [Parameter(Mandatory, ParameterSetName = 'Run')]
    [ValidateRange(1, 9999999)][int]$Facnr,
    [Parameter(Mandatory, ParameterSetName = 'Run')][string]$CredentialFile,
    [Parameter(Mandatory, ParameterSetName = 'Run')][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$Approval,
    [Parameter(Mandatory)][string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$worktree = 'C:\Users\Marc\pilots-wt'
$envFile = 'C:\LunaWEB - Workspace\luna_backend\scripts\luna-env.local'
$pilotDir = 'C:\OpenEdge\MarcOepas\conf\handelsdocument-pilot'
$output = [IO.Path]::GetFullPath($OutputDirectory)
$utf8 = [Text.UTF8Encoding]::new($false)
$token = $null
if ($env:COMPUTERNAME -ine 'LH-BART' -or $PSScriptRoot -ine (Join-Path $worktree 'scripts\pilots')) {
    throw 'Run only from C:\Users\Marc\pilots-wt on LH-BART.'
}
if ($output -notlike 'C:\Users\Marc\*' -or $output -eq $worktree -or $output -like "$worktree\*" -or
    (Test-Path -LiteralPath $output)) { throw 'Choose a new evidence folder under C:\Users\Marc outside the worktree.' }
if (-not (Test-Path -LiteralPath $envFile -PathType Leaf)) { throw 'MarcTest env file missing.' }
. (Join-Path $worktree 'scripts\Load-LunaEnv.ps1') -EnvFile $envFile
. (Join-Path $PSScriptRoot 'Invoke-DocumentenAblBatch.ps1')
. (Join-Path $PSScriptRoot 'Invoke-HandelsdocumentPilotHttp.ps1')
$null = New-Item -ItemType Directory -Path $output

function Snapshot([string]$Mode, [string]$Name) {
    $p = Join-Path $PSScriptRoot '7-handelsdocument-finalise.p'
    $arg = if ($Mode -eq 'find') { 'find' } else { "$Mode|$Paknr|$Facnr" }
    $log = Join-Path $output "$Name.txt"
    $options = '-p "{0}" -param "{1}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA' -f $p, $arg
    $lines = @(Invoke-DocumentenAblBatch 'C:\Progress\OpenEdge\bin\_progres.exe' $options $log)
    if ($lines -cnotcontains 'SNAPSHOT_OK') { throw "OpenEdge did not complete $Name. See $log." }
    return $lines
}

if ($PSCmdlet.ParameterSetName -eq 'Find') {
    Snapshot find candidates | Where-Object { $_ -match '^CANDIDATE_(PAK|FAC)=' }
    return
}

$null = Snapshot baseline before
$before = Join-Path $output 'before.txt'
$actual = (Get-FileHash -LiteralPath $before -Algorithm SHA256).Hash
if ($PSCmdlet.ParameterSetName -eq 'Prepare') {
    if (-not $Prepare) { throw 'Use -Prepare.' }
    Write-Output "Review $before. Approval=$actual"
    return
}
if (-not $RunApprovedWrite -or $actual -ine $Approval) { throw 'Baseline changed or approval is missing. No writes attempted.' }

$properties = Get-Content -LiteralPath 'C:\OpenEdge\MarcOepas\conf\openedge.properties' -Raw
$section = [regex]::Match($properties, '(?ms)^\[AppServer\.SessMgr\.MarcTest\]\r?$\n(?<text>.*?)(?=^\[|\z)')
$startup = [regex]::Matches($section.Groups['text'].Value, '(?m)^\s*agentStartupParam\s*=\s*([^\r\n]+)')
if ($startup.Count -ne 1) { throw 'Could not establish MarcTest connection configuration.' }
$opts = @([regex]::Matches($startup[0].Groups[1].Value, '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
foreach ($pair in @(@{Key='-db'; Value='LunaNew'}, @{Key='-H'; Value='lhdc01'}, @{Key='-S'; Value='4500'})) {
    $i = [Array]::IndexOf($opts, $pair.Key)
    if ($i -lt 0 -or $i + 1 -ge $opts.Count -or @($opts -ieq $pair.Key).Count -ne 1 -or $opts[$i + 1] -ine $pair.Value) {
        throw 'Expected only LunaNew/lhdc01/4500 in MarcTest startup.'
    }
}
if ('3500' -in $opts -or '-pf' -in $opts -or $opts -cmatch '^-(?:S\d|db\S|pf\S|H\S)' -or
    $startup[0].Groups[1].Value.TrimEnd().EndsWith('\')) { throw 'Unexpected MarcTest connection options.' }
if (-not (Test-Path -LiteralPath $pilotDir -PathType Container)) { throw "Missing dedicated permit folder: $pilotDir." }

$deadline = [DateTime]::UtcNow.AddSeconds(70)
do {
    try { $ready = Invoke-PilotHttp GET test 200 } catch {
        if ($_.Exception.Message -match 'no HTTP response') { throw }
        $ready = $null
    }
    if ($ready.database -eq 'LunaNew' -and $ready.databaseConnected -is [bool] -and $ready.databaseConnected) { break }
    Start-Sleep -Seconds 2
} while ([DateTime]::UtcNow -lt $deadline)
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

$pak = "documenten/verzendnota/$Paknr/definitief"
$fac = "documenten/factuur/$Facnr/definitief"
$lock = [IO.File]::Open((Join-Path $pilotDir 'operator.lock'), [IO.FileMode]::OpenOrCreate,
    [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$created = [Collections.Generic.List[string]]::new()
$submitted = $false
$checkOff = $false
try {
    if (@(Get-ChildItem -LiteralPath $pilotDir -File | Where-Object { $_.Extension -in '.permit', '.enabled' }).Count) {
        throw 'Dedicated permit folder is not clean; no writes attempted.'
    }
    Assert-PilotConfig $false preflight-config
    $checkOff = $true
    Assert-PilotRejection $pak 403 preflight-pakbon
    Assert-PilotRejection $fac 403 preflight-factuur
    $null = Snapshot baseline ready
    if ((Get-FileHash -LiteralPath (Join-Path $output 'ready.txt')).Hash -ine $Approval) {
        throw 'Rows changed since approval. No writes attempted.'
    }
    foreach ($marker in @("verzendnota-$Paknr.permit", "factuur-$Facnr.permit", 'verzendnota.enabled', 'factuur.enabled')) {
        $path = Join-Path $pilotDir $marker
        $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew)
        $created.Add($path)
        $stream.Dispose()
    }
    Assert-PilotConfig $true enabled-config
    $submitted = $true
    $ship = Invoke-PilotHttp POST $pak 200 '' write-pakbon
    if ($ship.paknr -ne $Paknr -or $ship.stempel -cne 'V' -or $ship.validatie -ne $true -or $ship.afgedrukt -ne $true) {
        throw 'Unexpected pakbon finalisation response.'
    }
    $invoice = Invoke-PilotHttp POST $fac 200 '' write-factuur
    if ($invoice.facnr -ne $Facnr -or $invoice.stempel -cne 'V') { throw 'Unexpected factuur finalisation response.' }
    $after = @(Snapshot snapshot after)
    if (@($after -ceq '[artlog]').Count -ne 2 -or @($after -ceq '[betaal]').Count -ne 1 -or
        @($after -ceq '[reservatie]').Count -ne 0 -or @($after -ceq '[betlijn]').Count -ne 0) {
        throw 'Unexpected keyed artlog, reservation or payment rows. Review after.txt.'
    }
    Assert-PilotRejection $pak 409 duplicate-pakbon
    Assert-PilotRejection $fac 409 duplicate-factuur
    $null = Snapshot snapshot replay
    if ((Get-FileHash -LiteralPath (Join-Path $output 'after.txt')).Hash -cne
        (Get-FileHash -LiteralPath (Join-Path $output 'replay.txt')).Hash) { throw 'Rows changed after the duplicate probes.' }
} finally {
    try {
        $cleanupFailures = @()
        foreach ($path in $created) {
            try { [IO.File]::Delete($path) } catch { $cleanupFailures += $path }
        }
        if ($cleanupFailures.Count) { throw "Could not delete permits: $cleanupFailures. They expire in 180 seconds." }
        if ($checkOff) {
            Assert-PilotConfig $false off-config
            Assert-PilotRejection $pak 403 off-pakbon
            Assert-PilotRejection $fac 403 off-factuur
        }
        if ($submitted -and -not (Test-Path -LiteralPath (Join-Path $output 'after.txt'))) {
            $null = Snapshot snapshot interrupted
        }
    } finally { $lock.Dispose() }
}
Write-Output "FINALISATIE_PILOT_OK: $output"
