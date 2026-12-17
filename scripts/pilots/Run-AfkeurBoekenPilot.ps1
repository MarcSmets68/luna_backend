#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Marc-11790-123.206227-1')][string]$Approval,
    [Parameter(Mandatory)][string]$CredentialFile,
    [Parameter(Mandatory)][string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$worktree = 'C:\Users\Marc\pilots-wt'
$workspace = 'C:\LunaWEB - Workspace\luna_backend'
$instance = 'C:\OpenEdge\MarcOepas'
$pilotDir = Join-Path $instance 'conf\handelsdocument-pilot'
$build = Join-Path $worktree 'build'
$output = [IO.Path]::GetFullPath($OutputDirectory)
$utf8 = [Text.UTF8Encoding]::new($false)
$token = $null
if ($env:COMPUTERNAME -ine 'LH-BART' -or $PSScriptRoot -ine (Join-Path $worktree 'scripts\pilots')) {
    throw 'Run only from the dedicated pilots worktree on LH-BART during the exclusive MarcTest slot.'
}
if ($output -notlike 'C:\Users\Marc\*' -or $output -eq $worktree -or $output -like "$worktree\*" -or
    (Test-Path -LiteralPath $output)) { throw 'Use a new evidence folder under C:\Users\Marc outside the worktree.' }
$envFile = Join-Path $workspace 'scripts\luna-env.local'
$previousBuild = Join-Path $workspace 'build'
if (-not (Test-Path -LiteralPath $envFile -PathType Leaf) -or
    -not (Test-Path -LiteralPath (Join-Path $previousBuild 'Luna\Web\TestHandler.r') -PathType Leaf)) {
    throw 'MarcTest environment or build is missing.'
}
. (Join-Path $PSScriptRoot 'Invoke-DocumentenAblBatch.ps1')
. (Join-Path $PSScriptRoot 'Invoke-HandelsdocumentPilotHttp.ps1')

$properties = Get-Content -LiteralPath (Join-Path $instance 'conf\openedge.properties') -Raw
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
$propath = [regex]::Matches($agent.Groups['text'].Value, '(?m)^\s*PROPATH\s*=\s*([^\r\n]+)')
if ($propath.Count -ne 1 -or ($propath[0].Groups[1].Value.Split(',')[0]).Trim().Trim('"').TrimEnd('\').Replace('/', '\') -ine $previousBuild) {
    throw 'MarcTest does not load the expected workspace build.'
}

$null = New-Item -ItemType Directory -Path $output
$credential = Import-Clixml -LiteralPath $CredentialFile
if ($credential -isnot [pscredential]) { throw 'CredentialFile did not contain a PSCredential.' }
$credentialUser = $credential.UserName
$null = New-Item -ItemType Directory -Force -Path $pilotDir
$lock = [IO.File]::Open((Join-Path $pilotDir 'operator.lock'), [IO.FileMode]::OpenOrCreate,
    [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$markers = [Collections.Generic.List[string]]::new()
$wrapper = Join-Path $output 'run-pilot-batch.p'
$procedure = Join-Path $PSScriptRoot '7-afkeur-boeken.p'
@"
BLOCK-LEVEL ON ERROR UNDO, THROW.
DEFINE VARIABLE iMessage AS INTEGER NO-UNDO.
RUN "$procedure".
CATCH oError AS Progress.Lang.Error:
    DO iMessage = 1 TO oError:NumMessages:
        PUT UNFORMATTED "(" oError:GetMessageNum(iMessage) ") " oError:GetMessage(iMessage) SKIP.
    END.
    RETURN ERROR "Afkeur pilot failed; see details above.".
END CATCH.
"@ | Set-Content -LiteralPath $wrapper -Encoding ASCII

function Snapshot([string]$Arguments, [string]$Name) {
    $log = Join-Path $output "$Name.txt"
    $options = '-p "{0}" -param "{1}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA' -f $wrapper, $Arguments
    $lines = @(Invoke-DocumentenAblBatch 'C:\Progress\OpenEdge\bin\_progres.exe' $options $log)
    $meta = @($lines | Where-Object { $_ -cmatch '^META=' })
    if ($meta.Count -ne 1 -or $lines -cnotcontains 'SNAPSHOT_OK' -or
        ($Arguments.StartsWith('create|') -and $lines -cnotcontains 'FIXTURE_COMMITTED')) {
        throw "Incomplete ABL output. Inspect $log before any further write."
    }
    return ($meta[0].Substring(5) | ConvertFrom-Json)
}
function Assert-Config([bool]$Enabled, [string]$Name, [string]$Query = '') {
    $config = Invoke-PilotHttp GET "documenten/config$Query" 200 '' $Name
    if ($config.afkeurWritesEnabled -isnot [bool] -or $config.afkeurWritesEnabled -ne $Enabled) {
        throw "Unexpected afkeur write flag: $Name."
    }
}
function Assert-Same([string]$Left, [string]$Right) {
    if ((Get-FileHash -LiteralPath (Join-Path $output "$Left.txt")).Hash -cne
        (Get-FileHash -LiteralPath (Join-Path $output "$Right.txt")).Hash) {
        throw "Snapshots $Left and $Right differ. Inspect evidence before any further write."
    }
}

$priorGate = $env:LUNA_MARCTEST_HANDELSDOCUMENT_PILOT
$priorFlag = $env:AFKEUR_BOEKEN_WRITES_ENABLED
$route = $null
$submitted = $false
try {
    if (@(Get-ChildItem -LiteralPath $pilotDir -File | Where-Object { $_.Extension -in '.permit', '.enabled' }).Count) {
        throw 'Permit folder is not clean; no writes attempted.'
    }
    & powershell.exe -NoProfile -File "$worktree\scripts\compile.ps1" -BackendRoot $worktree |
        Tee-Object -FilePath (Join-Path $output 'compile.txt')
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $build 'Luna\BusinessLogic\AfkeurBE.r'))) {
        throw 'Compile failed; no writes attempted.'
    }
    Copy-Item -LiteralPath $previousBuild -Destination (Join-Path $output 'previous-build') -Recurse
    $env:LUNA_MARCTEST_HANDELSDOCUMENT_PILOT = $pilotDir
    $env:AFKEUR_BOEKEN_WRITES_ENABLED = 'false'
    & "$worktree\scripts\RestartMarcDev.ps1" -BuildPath $build -EnvFile $envFile
    $ready = Invoke-PilotHttp GET test 200 '' web-test
    if ($ready.database -ne 'LunaNew' -or $ready.databaseConnected -isnot [bool] -or -not $ready.databaseConnected) {
        throw 'MarcTest is not ready on LunaNew.'
    }
    $loginBody = @{kode=$credential.UserName; password=$credential.GetNetworkCredential().Password} | ConvertTo-Json -Compress
    try {
        $login = Invoke-PilotHttp POST login 200 $loginBody
        $token = $login.token
        if ([string]::IsNullOrWhiteSpace($token)) { throw 'Login returned no token.' }
    } finally { Remove-Variable credential, loginBody, login -ErrorAction SilentlyContinue }
    Assert-Config $false preflight-config

    $created = Snapshot "create|$Approval" created
    $rapnr = [int]$created.rapnr
    if ($rapnr -lt 1) { throw 'Missing pilot report number.' }
    $route = "documenten/afkeurrapport/$rapnr"
    $before = Snapshot "snapshot|$rapnr" before
    if ($before.stempel -cne 'O' -or $before.logCount -ne 0 -or $before.stock -lt 1) { throw 'Invalid pilot baseline.' }
    $null = Invoke-PilotHttp POST "$route/boeken" 403 '' preflight-write-off
    $preview = Invoke-PilotHttp GET "$route/preview" 200 '' preview-before
    $pdf = Invoke-PilotHttp GET "$route/pdf" 200 '' pdf-before
    if ($preview.stempel -cne 'O' -or $pdf.mediaType -cne 'application/pdf') { throw 'Unexpected preview or PDF response.' }
    $rappelRoute = "documenten/afkeurrapport/rappel?dagen=0&naNummer=$($rapnr - 1)&limit=1"
    $rappelBefore = Invoke-PilotHttp GET $rappelRoute 200 '' rappel-before
    if (@($rappelBefore.items | Where-Object { $_.rapnr -eq $rapnr }).Count) { throw 'Open afkeur appeared in the rappel.' }
    $null = Snapshot "snapshot|$rapnr" after-reads
    Assert-Same before after-reads

    foreach ($name in @("afkeurrapport-$rapnr.permit", 'afkeurrapport.enabled')) {
        $path = Join-Path $pilotDir $name
        $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew)
        try { $markers.Add($path) } finally { $stream.Dispose() }
    }
    Assert-Config $true enabled-config "?afkeurNummer=$rapnr"
    $other = if ($rapnr -eq 1) { 2 } else { 1 }
    Assert-Config $false unpermitted-config "?afkeurNummer=$other"
    $submitted = $true
    $booked = Invoke-PilotHttp POST "$route/boeken" 200 '' booked
    if ($booked.rapnr -ne $rapnr -or $booked.stempel -cne 'V' -or $booked.stockGeboekt -ne $true) {
        throw 'Unexpected booking response. Do not retry.'
    }
    $after = Snapshot "snapshot|$rapnr" after
    if ($after.stempel -cne 'V' -or $after.stock -ne ($before.stock - 1) -or $after.logCount -ne 1 -or
        $after.logAantal -ne -1 -or $after.logLijnnr -ne ($before.lastLijnnr + 1) -or
        $after.logStock -ne ($after.stock + $after.gereserveerd + $after.winkel) -or
        $after.logBeweging -cne 'V' -or $after.logLeverancier -ne $before.levnr -or
        $after.logId -ine $credentialUser -or
        $after.gereserveerd -ne $before.gereserveerd -or $after.winkel -ne $before.winkel -or
        $after.besteldKl -ne $before.besteldKl) { throw 'Unexpected stock or artlog delta. Do not retry.' }
    $null = Invoke-PilotHttp POST "$route/boeken" 409 '' duplicate
    $rappelAfter = Invoke-PilotHttp GET $rappelRoute 200 '' rappel-after
    if (@($rappelAfter.items | Where-Object { $_.rapnr -eq $rapnr }).Count -ne 1) { throw 'Processed afkeur missing from the rappel.' }
    $reminder = Invoke-PilotHttp GET "$route/preview?rappelDagen=0" 200 '' rappel-preview
    $reminderPdf = Invoke-PilotHttp GET "$route/pdf?rappelDagen=0" 200 '' rappel-pdf
    if ($reminder.rappel -ne $true -or $reminder.stempel -cne 'V' -or $reminderPdf.mediaType -cne 'application/pdf') {
        throw 'Unexpected read-only rappel result.'
    }
    $null = Snapshot "snapshot|$rapnr" replay
    Assert-Same after replay
} finally {
    try {
        $failedRemoval = @()
        foreach ($path in $markers) {
            try { [IO.File]::Delete($path) } catch { $failedRemoval += $path }
        }
        if ($failedRemoval.Count) { throw "Could not remove permits: $failedRemoval. They expire in 180 seconds." }
        if ($token) {
            Assert-Config $false off-config
            if ($route) { $null = Invoke-PilotHttp POST "$route/boeken" 403 '' off-write }
        }
        if ($submitted -and -not (Test-Path -LiteralPath (Join-Path $output 'after.txt'))) {
            $null = Snapshot "snapshot|$rapnr" interrupted
        }
    } finally {
        $env:LUNA_MARCTEST_HANDELSDOCUMENT_PILOT = $priorGate
        $env:AFKEUR_BOEKEN_WRITES_ENABLED = $priorFlag
        $lock.Dispose()
    }
}
Write-Output "AFKEUR_PILOT_OK rapport=$rapnr; writes off; evidence=$output"
