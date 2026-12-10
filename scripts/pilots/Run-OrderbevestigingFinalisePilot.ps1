#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Read')]
param(
    [Parameter(ParameterSetName = 'Read')][switch]$FindCandidate,
    [Parameter(Mandatory, ParameterSetName = 'Cutover')][switch]$ListCutover,
    [Parameter(Mandatory, ParameterSetName = 'DryRun')][switch]$DryRun,
    [Parameter(ParameterSetName = 'Read')]
    [Parameter(Mandatory, ParameterSetName = 'DryRun')]
    [Parameter(Mandatory, ParameterSetName = 'Write')]
    [ValidateRange(1, 2147483647)][int]$Bonnr,
    [Parameter(Mandatory, ParameterSetName = 'Write')][switch]$RunApprovedWrite,
    [Parameter(Mandatory, ParameterSetName = 'Write')][string]$CredentialFile,
    [Parameter(Mandatory, ParameterSetName = 'DryRun')]
    [Parameter(Mandatory, ParameterSetName = 'Write')][ValidatePattern('^[0-9A-Fa-f]{40}$')][string]$Approval,
    [Parameter(Mandatory)][string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$instance = 'C:\OpenEdge\MarcOepas'
$backend = 'C:\LunaWEB - Workspace\luna_backend'
$dlc = 'C:\Progress\OpenEdge'
$properties = Join-Path $instance 'conf\openedge.properties'
$envFile = Join-Path $backend 'scripts\luna-env.local'
$src = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if ($env:COMPUTERNAME -ine 'LH-BART') { throw 'Run only on LH-BART.' }
if ($PSCmdlet.ParameterSetName -eq 'Write' -and -not $RunApprovedWrite) { throw 'Explicit -RunApprovedWrite is required.' }
if ($PSCmdlet.ParameterSetName -eq 'DryRun' -and -not $DryRun) { throw 'Explicit -DryRun is required.' }
if (Test-Path -LiteralPath $OutputDirectory) { throw 'Choose a new evidence directory outside git.' }
$output = [IO.Path]::GetFullPath($OutputDirectory)
if ($output -match '[|",]' -or $output.StartsWith($src.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) -or
    $output -like 'C:\actions-runner\*' -or $output -like 'C:\LunaWEB - Workspace\*') {
    throw 'Choose a dedicated local evidence directory outside the workspace and runner.'
}
if (Test-Path -LiteralPath (Join-Path $src 'scripts\luna-env.local')) {
    throw 'Start from a dedicated checkout without a local env file.'
}
New-Item -ItemType Directory -Path $output | Out-Null
$report = Join-Path $output 'report.txt'
$pilot = Join-Path $output 'pilot-wt'
$main = Join-Path $output 'main-wt'
$auth = @{ Accept = 'application/json' }
$originalFlag = $env:DOCUMENTEN_WRITES_ENABLED
$originalDlc = $env:DLC
$backup = Join-Path $output 'original-openedge.properties.bak'
$route = "documenten/orderbevestiging/$Bonnr/definitief"

function Report([string]$Line) {
    Add-Content -LiteralPath $report -Encoding UTF8 -Value $Line
    Write-Host $Line
}

function Invoke-Git([string[]]$Arguments) {
    & git -C $src @Arguments
    if ($LASTEXITCODE -ne 0) { throw 'Git checkout/fetch failed; see git output.' }
}

function Compile-Luna([string]$Worktree, [string]$Name) {
    $compileLog = Join-Path $output "$Name-compile.txt"
    & powershell.exe -NoProfile -File (Join-Path $Worktree 'scripts\compile.ps1') *> $compileLog
    if ($LASTEXITCODE -ne 0) { throw "Compile failed; see $compileLog." }
}

function Assert-TestConfig {
    $section = ''
    $starts = @()
    $paths = @()
    foreach ($line in Get-Content -LiteralPath $properties) {
        if ($line -match '^\s*\[([^\]]+)\]\s*$') { $section = $Matches[1] }
        elseif ($section -eq 'AppServer.SessMgr.MarcTest' -and $line -match '^\s*agentStartupParam\s*=\s*(.*)$') { $starts += $Matches[1] }
        elseif ($section -eq 'AppServer.Agent.MarcTest' -and $line -match '^\s*PROPATH\s*=\s*(.*)$') { $paths += $Matches[1] }
    }
    if ($starts.Count -ne 1 -or $paths.Count -ne 1 -or $starts[0] -match '\\\s*$') { throw 'Unexpected MarcTest configuration.' }
    $options = @([regex]::Matches($starts[0], '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
    foreach ($pair in @(@{ Key = '-db'; Value = 'LunaNew' }, @{ Key = '-H'; Value = 'lhdc01' }, @{ Key = '-S'; Value = '4500' })) {
        $i = [array]::IndexOf($options, $pair.Key)
        if ($i -lt 0 -or $i + 1 -ge $options.Count -or @($options -ieq $pair.Key).Count -ne 1 -or $options[$i + 1] -ne $pair.Value) {
            throw 'MarcTest is not pinned to LunaNew at lhdc01:4500.'
        }
    }
    if ($options -cmatch '^-(?:S\d|db\S|pf\S|H\S)' -or $options -contains '3500') { throw 'Unexpected database options.' }
    $pf = [array]::IndexOf($options, '-pf')
    if ($pf -ge 0) {
        $file = Join-Path $instance 'conf\openedge.pf'
        if (@($options -ieq '-pf').Count -ne 1 -or
            @(('${catalina.base}/conf/openedge.pf'), $file.Replace('\', '/')) -notcontains ([string]$options[$pf + 1]).Replace('\', '/')) {
            throw 'Unexpected MarcTest parameter file.'
        }
        $parameters = (Get-Content -LiteralPath $file | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
        if ($parameters -cmatch '(?:^|[\s"])-(?:S|H|db|pf)' -or $parameters -match '(?:^|\s)3500(?:\s|$)') {
            throw 'Unexpected database options in openedge.pf.'
        }
    }
    $first = ($paths[0] -split ',')[0].Trim().Trim('"').Replace('/', '\').TrimEnd('\')
    if ($first -ne (Join-Path $backend 'build')) { throw 'Unexpected deployed build path.' }
}

function Get-Listener {
    $ids = @(Get-NetTCPConnection -LocalPort 8080 -State Listen | Select-Object -ExpandProperty OwningProcess -Unique)
    if ($ids.Count -ne 1) { throw 'Expected one MarcTest listener.' }
    return $ids[0]
}

function Get-DeployStamp {
    $files = @($properties, (Join-Path $backend 'build\Luna\Web\DocumentenHandler.r'),
        (Join-Path $backend 'build\Luna\BusinessLogic\OrderbevestigingBE.r'))
    return ((Get-FileHash -LiteralPath $files | Select-Object -ExpandProperty Hash) -join ':')
}

$script:httpSequence = 0

function Save-HttpResponse([string]$Method, [string]$Path, [string]$Status, [string]$Content) {
    if ($Path -ieq 'login') { $Content = '[Login response redacted: may contain an authentication token.]' }
    $script:httpSequence++
    $name = 'http-{0:D3}.txt' -f $script:httpSequence
    [IO.File]::WriteAllText((Join-Path $output $name), $Content, [Text.Encoding]::UTF8)
    Report "$Method /web/${Path}: $Status (response: $name)."
    Add-Content -LiteralPath $report -Encoding UTF8 -Value $Content
}

function Invoke-Local([string]$Method, [string]$Path, [int]$ExpectedStatus, [string]$Body, [string]$Plan) {
    $request = New-LocalHttpRequest $Path
    $request.Method = $Method.ToUpperInvariant()
    $request.Accept = $auth.Accept
    $request.AllowAutoRedirect = $false
    $request.KeepAlive = $false
    $request.Proxy = $null
    $request.Timeout = 10000
    $request.ReadWriteTimeout = 10000
    if ($auth['X-Auth-Token']) { $request.Headers['X-Auth-Token'] = $auth['X-Auth-Token'] }
    if ($Plan) { $request.Headers['X-Luna-Pilot-Approval'] = $Plan }
    try {
        if ($Body) {
            $bytes = [Text.Encoding]::UTF8.GetBytes($Body)
            $request.ContentType = 'application/json; charset=utf-8'
            $request.ContentLength = $bytes.Length
            $stream = $request.GetRequestStream()
            try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
        } elseif ($request.Method -in 'POST', 'PUT') { $request.ContentLength = 0 }
        $response = $request.GetResponse()
    } catch {
        $response = $_.Exception.GetBaseException().Response
        if (-not $response) {
            Save-HttpResponse $Method $Path 'No HTTP response' '[No response body.]'
            throw "$Method $Path did not return HTTP; never retry a POST with unknown outcome."
        }
    }
    try {
        $status = [int]$response.StatusCode
        $stream = $response.GetResponseStream()
        try {
            $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8)
            try { $content = $reader.ReadToEnd() } finally { $reader.Dispose() }
        } catch {
            Save-HttpResponse $Method $Path "HTTP $status" '[Response body unavailable.]'
            throw "$Method $Path returned HTTP $status but reading the body failed."
        }
    } finally { $response.Dispose() }
    Save-HttpResponse $Method $Path "HTTP $status" $content
    if ($status -ne $ExpectedStatus) { throw "$Method $Path returned HTTP $status; expected $ExpectedStatus." }
    if ($status -lt 300) {
        try { return ($content | ConvertFrom-Json) }
        catch { throw "$Method $Path returned invalid JSON." }
    }
}

function New-LocalHttpRequest([string]$Path) {
    return [Net.HttpWebRequest][Net.WebRequest]::Create("http://127.0.0.1:8080/web/$Path")
}

function Wait-Database {
    $deadline = [DateTime]::UtcNow.AddSeconds(75)
    do {
        try {
            $smoke = Invoke-Local Get test 200
            if ($smoke.database -ceq 'LunaNew' -and $smoke.databaseConnected -is [bool] -and $smoke.databaseConnected) { return }
        } catch { $last = $_.Exception.Message }
        Start-Sleep -Seconds 2
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "MarcTest did not become ready on test 4500. $last"
}

function Restart-Pilot([string]$Worktree, [bool]$Enable, [bool]$Deploy, [string]$LogName) {
    Assert-TestConfig
    $env:DOCUMENTEN_WRITES_ENABLED = if ($Enable) { 'true' } else { 'false' }
    $arguments = @{ InstancePath = $instance; AblApp = 'MarcTest'; HttpPort = 8080; EnvFile = $envFile }
    if ($Deploy) { $arguments.BuildPath = (Join-Path $Worktree 'build') }
    $log = Join-Path $output "$LogName.txt"
    & (Join-Path $Worktree 'scripts\RestartMarcDev.ps1') @arguments *> $log
    Wait-Database
    Report "MarcTest /web/test: database=LunaNew, databaseConnected=true ($LogName)."
}

function Assert-Writes([bool]$Enabled, [switch]$Probe) {
    $config = Invoke-Local Get 'documenten/config' 200
    if ($config.writesEnabled -isnot [bool] -or $config.writesEnabled -ne $Enabled) {
        throw "Documenten config did not report writesEnabled=$Enabled."
    }
    Report "GET /web/documenten/config writesEnabled=$Enabled."
    if ($Probe) {
        Invoke-Local Post $route 403
        Invoke-Local Put $route 403
        Report "POST and PUT /web/$route returned HTTP 403."
    }
}

function Invoke-PilotBatch([int]$Number, [string]$Name, [string]$Payload, [switch]$Rollback) {
    $procedure = if ($Rollback) { 'dryrun' } else { 'snapshot' }
    $abl = Join-Path $pilot "scripts\pilots\7-orderbevestiging-finalise-$procedure.p"
    $param = "$(Join-Path $pilot 'build')|$abl|$Number|$Payload"
    if ($Rollback) { $param += '|compile' }
    $log = Join-Path $output "$Name-abl.txt"
    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo.FileName = Join-Path $dlc 'bin\_progres.exe'
        $process.StartInfo.Arguments = '-b -p "{0}" -param "{1}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8' -f $wrapper, $param
        $process.StartInfo.EnvironmentVariables['DLC'] = $dlc
        $process.StartInfo.EnvironmentVariables['DOCUMENTEN_WRITES_ENABLED'] = if ($Rollback) { 'true' } else { 'false' }
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        if (-not $process.Start()) { throw "Could not start batch $Name." }
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $timedOut = -not $process.WaitForExit(60000)
        if ($timedOut) {
            if (-not $process.HasExited) { $process.Kill() }
        }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout, $stderr), 2000)) { throw "Batch output did not close: $Name." }
        ($stdout.Result, $stderr.Result) | Set-Content -LiteralPath $log -Encoding UTF8
        if ($timedOut) { throw "Batch $Name timed out; no retry. See $log." }
        $marker = if ($Rollback) { 'DRYRUN_ROLLED_BACK' } else { 'SNAPSHOT_OK' }
        if ($process.ExitCode -ne 0 -or $stderr.Result.Trim() -or $stdout.Result -notmatch "(?m)^${marker}\s*$") {
            throw "Batch $Name failed; see $log."
        }
    } finally { $process.Dispose() }
}

function Read-Snapshot([int]$Number, [string]$Name) {
    $snapshot = Join-Path $output "$Name.json"
    Invoke-PilotBatch $Number $Name $snapshot
    return (Get-Content -LiteralPath $snapshot -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Replace-Properties([byte[]]$Bytes) {
    $next = "$properties.pilot-$([guid]::NewGuid())"
    try {
        [IO.File]::WriteAllBytes($next, $Bytes)
        [IO.File]::Replace($next, $properties, "$next.bak")
    } finally {
        if (Test-Path -LiteralPath $next) { Remove-Item -LiteralPath $next }
        if (Test-Path -LiteralPath "$next.bak") { Remove-Item -LiteralPath "$next.bak" }
    }
}

$deployed = $false
$mappingChanged = $false
$stamp = ''
$listener = $null
$cleanupErrors = @()
try {
    $sha = (Invoke-Git @('rev-parse', 'HEAD')).Trim()
    Invoke-Git @('worktree', 'add', '--detach', $pilot, $sha) | Out-Null
    Report "Pilot commit: $sha; LunaNew test 4500 only."
    Compile-Luna $pilot 'pilot'
    $wrapper = Join-Path $output 'run-pilot-batch.p'
    @'
BLOCK-LEVEL ON ERROR UNDO, THROW.

PROPATH = ENTRY(1, SESSION:PARAMETER, "|") + "," + PROPATH.
IF NUM-ENTRIES(SESSION:PARAMETER, "|") EQ 5 THEN
    COMPILE VALUE(ENTRY(2, SESSION:PARAMETER, "|")) SAVE = FALSE.
RUN VALUE(ENTRY(2, SESSION:PARAMETER, "|"))
    (INPUT INTEGER(ENTRY(3, SESSION:PARAMETER, "|")), INPUT ENTRY(4, SESSION:PARAMETER, "|")).
'@ | Set-Content -LiteralPath $wrapper -Encoding ASCII

    if ($DryRun) {
        Assert-TestConfig
        $beforeDryRun = Read-Snapshot $Bonnr 'dryrun-before'
        if ($beforeDryRun.approval -ine $Approval) { throw 'Approval does not match the dry-run snapshot; no finalisation attempted.' }
        Report "Dry run for bon ${Bonnr}: batch-only finalisation, always rolled back; no MarcTest deploy or write flag change."
        Invoke-PilotBatch $Bonnr 'dryrun' $Approval -Rollback
        $afterDryRun = Read-Snapshot $Bonnr 'dryrun-after'
        if ($afterDryRun.approval -ine $beforeDryRun.approval) {
            throw 'Dry-run snapshots differ; inspect dryrun-before.json and dryrun-after.json before proceeding.'
        }
        Report 'Dry run rolled back; exact snapshots match. See dryrun-abl.txt for the result.'
        return
    }

    if (-not $RunApprovedWrite) {
        $cutover = Read-Snapshot -Number -1 -Name 'cutover-reconciliation'
        Report "Cutover: $(@($cutover.rows).Count) reservation signals in cutover-reconciliation.json (read-only; web origin and counter ownership unverified)."
        if ($ListCutover) { return }

        $candidate = Read-Snapshot $Bonnr 'candidate'
        if (-not $candidate.approval) { throw 'The chosen bon is not open.' }
        $number = $candidate.before.bon[0].bonnr
        Report "Read-only candidate bon $number; see candidate.json for exact before and expected rows."
        Report "Stempel: $($candidate.before.bon[0].stempel) -> $($candidate.expected.bon[0].stempel)."
        Report "Nettofac: $($candidate.nettofac)."
        Report "klant.besteld: $($candidate.before.'klant.besteld') -> $($candidate.expected.'klant.besteld')."
        for ($i = 0; $i -lt $candidate.expected.artikel.Count; $i++) {
            $old = $candidate.before.artikel[$i]
            $new = $candidate.expected.artikel[$i]
            Report "$($new.artnr): besteld-kl $($old.'besteld-kl') -> $($new.'besteld-kl'); pbesteld-kl $($old.'pbesteld-kl') -> $($new.'pbesteld-kl')."
        }
        Report "Approval for bon ${number}: $($candidate.approval)"
        return
    }

    $approved = Read-Snapshot $Bonnr 'approved-preflight'
    if ($approved.approval -ine $Approval) { throw 'Approval does not match this exact before/expected snapshot. No deploy or POST.' }
    Assert-TestConfig
    if (-not (Test-Path -LiteralPath $envFile -PathType Leaf)) { throw 'Expected the workspace local env file.' }
    $credential = Import-Clixml -LiteralPath $CredentialFile
    if ($credential -isnot [PSCredential]) { throw 'Expected a DPAPI-encrypted PSCredential.' }
    Invoke-Git @('fetch', 'origin', 'main') | Out-Null
    $mainSha = (Invoke-Git @('rev-parse', 'refs/remotes/origin/main')).Trim()
    Invoke-Git @('worktree', 'add', '--detach', $main, $mainSha) | Out-Null
    Compile-Luna $main 'main'
    Assert-TestConfig
    $originalListener = Get-Listener
    $original = [IO.File]::ReadAllBytes($properties)
    $encoding = [Text.Encoding]::GetEncoding(28591)
    if ($encoding.GetString($original) -match '(?<!\r)\n|\r(?!\n)') { throw 'Expected CRLF openedge.properties.' }
    [IO.File]::WriteAllBytes($backup, $original)
    . (Join-Path $pilot 'scripts\MarcTestUitvoeringMapping.ps1')
    $mainHasDocumenten = Test-Path -LiteralPath (Join-Path $main 'build\Luna\Web\DocumentenHandler.r')
    $mappingArgs = @{ PropertiesPath = $properties; Route = '/documenten';
        HandlerClass = 'Luna.Web.DocumentenHandler'; DetailProbe = '/config'; SourceBytes = $original }
    $mapping = Get-MarcTestUitvoeringConfig @mappingArgs -HasHandler $true
    $restoredMapping = Get-MarcTestUitvoeringConfig @mappingArgs -HasHandler $mainHasDocumenten
    if ($restoredMapping) { throw 'The original Documenten mapping does not match main. Ask the MarcTest operator to restore main before the pilot.' }
    if ((Get-Listener) -ne $originalListener -or [Convert]::ToBase64String([IO.File]::ReadAllBytes($properties)) -cne
        [Convert]::ToBase64String($original)) { throw 'MarcTest changed during preflight. No deploy.' }
    if ($mapping) {
        Replace-Properties $mapping.Updated
        $mappingChanged = $true
    }
    $deployed = $true
    Restart-Pilot $pilot $false $true 'deploy-pilot'
    $listener = Get-Listener
    $stamp = Get-DeployStamp
    foreach ($relative in 'Luna\Web\DocumentenHandler.r', 'Luna\BusinessLogic\OrderbevestigingBE.r') {
        $expectedHash = (Get-FileHash -LiteralPath (Join-Path $pilot "build\$relative")).Hash
        $deployedHash = (Get-FileHash -LiteralPath (Join-Path $backend "build\$relative")).Hash
        if ($deployedHash -cne $expectedHash) { throw "Deployed r-code differs: $relative." }
    }

    try {
        $loginBody = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
        $login = Invoke-Local Post login 200 $loginBody
        if ([string]::IsNullOrWhiteSpace($login.token)) { throw 'Login did not return a token.' }
        $auth['X-Auth-Token'] = $login.token
    } finally { Remove-Variable credential, loginBody, login -ErrorAction SilentlyContinue }
    Assert-Writes $false
    if ((Get-DeployStamp) -cne $stamp -or (Get-Listener) -ne $listener) { throw 'MarcTest changed after deployment.' }
    $listener = $null
    Restart-Pilot $pilot $true $false 'writes-on'
    $listener = Get-Listener
    Assert-Writes $true
    $before = Read-Snapshot $Bonnr 'before'
    if ($before.approval -ine $Approval) { throw 'Before rows changed. No POST.' }
    if ((Get-DeployStamp) -cne $stamp -or (Get-Listener) -ne $listener) { throw 'MarcTest changed before POST.' }
    $commit = Invoke-Local Post $route 200 -Plan $Approval
    Report "POST /web/$route returned HTTP 200: bon $($commit.bonnr), stempel $($commit.stempel)."
    $after = Read-Snapshot $Bonnr 'after'
    if ($commit.bonnr -ne $Bonnr -or $commit.stempel -cne $before.expected.bon[0].stempel -or
        ($after.before | ConvertTo-Json -Compress -Depth 50) -cne ($before.expected | ConvertTo-Json -Compress -Depth 50)) {
        throw 'After rows differ from the approved expected state. See before.json and after.json; do not retry.'
    }
    Report 'Exact after rows match expected: bon, all bonlijn, klant.besteld and touched artikel counters.'
    if ((Get-DeployStamp) -cne $stamp -or (Get-Listener) -ne $listener) { throw 'MarcTest changed before duplicate probe.' }
    Invoke-Local Post $route 409
    Report "Duplicate POST /web/$route returned HTTP 409."
    $duplicate = Read-Snapshot $Bonnr 'after-duplicate'
    if (($duplicate.before | ConvertTo-Json -Compress -Depth 50) -cne ($after.before | ConvertTo-Json -Compress -Depth 50)) {
        throw 'Exact rows changed after the duplicate probe.'
    }
    Report 'All tracked rows unchanged after duplicate.'
} catch {
    Report "FAILED: $($_.Exception.Message)"
    throw
} finally {
    if ($deployed -or $mappingChanged) {
        $ownsDeployment = $true
        if ($stamp) {
            try {
                if ((Get-DeployStamp) -cne $stamp -or ($null -ne $listener -and (Get-Listener) -ne $listener)) {
                    throw 'MarcTest was replaced by another deploy.'
                }
            } catch { $ownsDeployment = $false; $cleanupErrors += $_.Exception.Message }
        }
        if ($ownsDeployment) {
            if ($stamp) {
                try {
                    Restart-Pilot $pilot $false $false 'writes-off'
                    Assert-Writes $false -Probe
                } catch { $cleanupErrors += "Could not verify writes off: $($_.Exception.Message)" }
            }
            try {
                if ((Test-Path -LiteralPath $backup) -and
                    [Convert]::ToBase64String([IO.File]::ReadAllBytes($properties)) -cne [Convert]::ToBase64String($original)) {
                    Replace-Properties $original
                }
                Restart-Pilot $main $false $true 'restore-main'
                Report "Restored main commit $mainSha with documenten writes disabled."
            } catch { $cleanupErrors += "Could not restore main: $($_.Exception.Message)" }
        }
    }
    $env:DOCUMENTEN_WRITES_ENABLED = $originalFlag
    $env:DLC = $originalDlc
    if ($cleanupErrors.Count) {
        Report "URGENT: $($cleanupErrors -join '; ') Keep MarcTest reserved; check writes off and restore main."
        throw "MarcTest cleanup verification failed. See $report."
    }
}
Report 'Approved finalisation pilot complete.'
