#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Read')]
param(
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$Klnr,
    [Parameter(Mandatory, ParameterSetName = 'Write')][switch]$RunApprovedWrite,
    [Parameter(Mandatory, ParameterSetName = 'Verify')][switch]$VerifyWritesOff,
    [Parameter(Mandatory, ParameterSetName = 'Write')]
    [Parameter(Mandatory, ParameterSetName = 'Verify')][string]$CredentialFile,
    [Parameter(Mandatory, ParameterSetName = 'Write')][string]$Approval
)

$ErrorActionPreference = 'Stop'
$instance = 'C:\OpenEdge\MarcOepas'
$backend = 'C:\LunaWEB - Workspace\luna_backend'
$properties = Join-Path $instance 'conf\openedge.properties'
$envFile = Join-Path $backend 'scripts\luna-env.local'
$restart = Join-Path $PSScriptRoot '..\RestartMarcDev.ps1'
$loader = Join-Path $PSScriptRoot '..\Load-LunaEnv.ps1'
$abl = Join-Path $PSScriptRoot '4-project-plaatsing-snapshot.p'
$expected = "APPROVE CREATE PROJECT AND PLAATSING FOR $Klnr"
$auth = @{}
$cleanup = $false
$pilotError = $null
$cleanupError = $null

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
    if ($options -cmatch '^-(?:S\d|db\S|pf\S|H\S)' -or $options -contains '3500') { throw 'Unexpected connection options.' }
    $pf = [array]::IndexOf($options, '-pf')
    if ($pf -ge 0) {
        $localPf = Join-Path $instance 'conf\openedge.pf'
        $value = ([string]$options[$pf + 1]).Replace('\', '/')
        $localVariable = '$' + '{catalina.base}/conf/openedge.pf'
        if (@($options -ieq '-pf').Count -ne 1 -or @($localVariable, $localPf.Replace('\', '/')) -notcontains $value) {
            throw 'Unexpected MarcTest parameter file.'
        }
        $parameters = (Get-Content -LiteralPath $localPf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
        if ($parameters -cmatch '(?:^|[\s"])-(?:S|H|db|pf)' -or $parameters -match '(?:^|\s)3500(?:\s|$)') {
            throw 'Unexpected database options in openedge.pf.'
        }
    }
    $first = ($paths[0] -split ',')[0].Trim().Trim('"').Replace('/', '\').TrimEnd('\')
    if ($first -ne (Join-Path $backend 'build')) { throw 'Unexpected deployed build path.' }
}

function Get-Stamp {
    $files = @($properties, $restart, $loader,
        (Join-Path $backend 'build\Luna\Web\ProjectPlaatsingHandler.r'),
        (Join-Path $backend 'build\Luna\Web\PlaatsingHandler.r'),
        (Join-Path $backend 'build\Luna\BusinessLogic\ProjectPlaatsingBE.r'))
    if (Test-Path -LiteralPath $envFile) { $files += $envFile }
    return ((Get-FileHash -LiteralPath $files -Algorithm SHA256 | ForEach-Object { $_.Hash }) -join ':')
}

function Get-Listener {
    $pids = @(Get-NetTCPConnection -LocalPort 8080 -State Listen | Select-Object -ExpandProperty OwningProcess -Unique)
    if ($pids.Count -ne 1) { throw 'Expected exactly one MarcTest listener PID.' }
    return $pids[0]
}

function Invoke-Local([string]$Method, [string]$Path, [int]$ExpectedStatus, [string]$Body) {
    $opts = @{ Method = $Method; Uri = "http://127.0.0.1:8080/web/$Path"; Headers = $auth; UseBasicParsing = $true
        MaximumRedirection = 0; TimeoutSec = 20; DisableKeepAlive = $true }
    if ($PSBoundParameters.ContainsKey('Body')) {
        $opts.ContentType = 'application/json; charset=utf-8'
        $opts.Body = [Text.Encoding]::UTF8.GetBytes($Body)
    }
    try {
        $response = Invoke-WebRequest @opts
        $status = [int]$response.StatusCode
    } catch {
        if (-not $_.Exception.Response -or -not $_.Exception.Response.StatusCode) {
            throw "$Method $Path did not return HTTP; no retry after unknown commit."
        }
        $status = [int]$_.Exception.Response.StatusCode
    }
    if ($status -ne $ExpectedStatus) { throw "$Method $Path returned HTTP $status; expected $ExpectedStatus." }
    if ($status -lt 300) {
        try { return ($response.Content | ConvertFrom-Json) }
        catch { throw "$Method $Path returned invalid JSON." }
    }
}

function Assert-Flag([bool]$Value) {
    foreach ($resource in 'project', 'plaatsing') {
        $config = Invoke-Local Get "$resource/config" 200
        if ($config.writesEnabled -isnot [bool] -or $config.writesEnabled -ne $Value) {
            throw "$resource did not report writesEnabled=$Value."
        }
        if (-not $Value) {
            Invoke-Local Post $resource 403 '{}'
            Invoke-Local Put "$resource/1" 403 '{}'
            Write-Host "POST and PUT /web/$resource returned HTTP 403."
        }
    }
}

function Wait-MarcTestReady {
    $deadline = [DateTime]::UtcNow.AddSeconds(60)
    do {
        try {
            $smoke = Invoke-Local Get 'test' 200
            if ($smoke.database -cne 'LunaNew' -or $smoke.databaseConnected -isnot [bool] -or -not $smoke.databaseConnected) {
                throw '/web/test did not confirm databaseConnected=true for LunaNew.'
            }
            Write-Host 'MarcTest restarted; /web/test HTTP 200, LunaNew databaseConnected=true.'
            return
        } catch { $lastSmokeError = $_.Exception.Message }
        Start-Sleep -Seconds 2
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "MarcTest did not become ready after restart: $lastSmokeError"
}

function Restart-WithFlag([string]$Value) {
    Assert-TestConfig
    if ((Get-Stamp) -cne $stamp) { throw 'Deployment changed; do not restart from this pilot.' }
    & $restart -InstancePath $instance -AblApp MarcTest -HttpPort 8080 -EnvFile $envFile `
        -ProjectPlaatsingWritesEnabled $Value *> $null
    Wait-MarcTestReady
}

function Read-Snapshot([int]$Project, [int]$Plaatsing) {
    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo.FileName = 'C:\Progress\OpenEdge\bin\_progres.exe'
        $process.StartInfo.Arguments = '-b -p "{0}" -param {1},{2},{3} -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8' -f $abl, $Klnr, $Project, $Plaatsing
        $process.StartInfo.EnvironmentVariables['DLC'] = 'C:\Progress\OpenEdge'
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        if (-not $process.Start()) { throw 'Could not start read-only snapshot.' }
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(45000)) {
            if (-not $process.HasExited) { $process.Kill() }
            throw 'Read-only snapshot timed out; no retry.'
        }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out, $err), 2000)) { throw 'Snapshot output did not close.' }
        $rows = @($out.Result -split '\r?\n')
        if ($process.ExitCode -ne 0 -or $err.Result.Trim() -or @($rows -ceq 'SNAPSHOT_OK').Count -ne 1) {
            throw 'Snapshot failed or the selected BE customer is missing, blocked or lacks a valid address.'
        }
        $data = @{}
        foreach ($row in $rows) {
            if ($row -cmatch '^([a-zA-Z0-9.]+)=(.*)$') {
                if ($data.ContainsKey($Matches[1])) { throw 'Duplicate snapshot field.' }
                $data[$Matches[1]] = $Matches[2].Trim()
            }
        }
        return $data
    } finally { $process.Dispose() }
}

try {
    Assert-TestConfig
    $stamp = Get-Stamp
    $listener = Get-Listener
    $smoke = Invoke-Local Get 'test' 200
    if ($smoke.database -cne 'LunaNew' -or $smoke.databaseConnected -ne $true) { throw 'MarcTest did not confirm LunaNew connected.' }
    $before = Read-Snapshot 0 0
    Write-Host "Active BE customer $Klnr verified. Highest project=$($before['project.number']); highest planr=$($before['place.number'])."
    if (-not $RunApprovedWrite -and -not $VerifyWritesOff) {
        Write-Host "Read-only preflight complete. No login, restart or POST. Approval: $expected"
        return
    }
    if ($RunApprovedWrite -and $Approval -cne $expected) { throw 'Exact approval does not match. Nothing was written.' }
    if ((Test-Path -LiteralPath (Join-Path $PSScriptRoot '..\luna-env.local')) -or
        ((Test-Path -LiteralPath $envFile) -and (Select-String -LiteralPath $envFile -Pattern '^\s*PROJECT_PLAATSING_WRITES_ENABLED\s*=\s*true\s*$' -Quiet))) {
        throw 'Use a clean pilot worktree and keep the deployed default off.'
    }
    try { $credential = Import-Clixml -LiteralPath $CredentialFile }
    catch { throw 'Could not import the local DPAPI-encrypted credential file.' }
    if ($credential -isnot [PSCredential]) { throw 'Expected a DPAPI-encrypted PSCredential.' }
    try {
        $loginJson = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
        $login = Invoke-Local Post 'login' 200 $loginJson
        if ([string]::IsNullOrWhiteSpace($login.token)) { throw 'Login did not produce a token.' }
        $auth = @{ 'X-Auth-Token' = $login.token; Accept = 'application/json' }
    } finally { Remove-Variable -Name credential, loginJson, login -ErrorAction SilentlyContinue }
    Assert-Flag $false
    if ((Get-Stamp) -cne $stamp -or (Get-Listener) -ne $listener) { throw 'Deployment or listener changed during preflight.' }
    if ($VerifyWritesOff) { return }

    $cleanup = $true
    Restart-WithFlag 'true'
    $listener = Get-Listener
    Assert-Flag $true
    $now = Read-Snapshot 0 0
    if ($before['project.number'] -cne $now['project.number'] -or $before['place.number'] -cne $now['place.number']) { throw 'Highest dossier numbers changed after preflight.' }

    if ((Get-Stamp) -cne $stamp -or (Get-Listener) -ne $listener) { throw 'Deployment changed; no project write.' }
    $body = @{ kop = @{ klnr = $Klnr; timing = $true; 'u-ref' = 'SWF PIECE4 F01' }
        contacten = @(@{ naam = 'Pilot contact A' }, @{ naam = 'Pilot contact B' })
        uren = @(@{ opm = 'Pilot studie'; aantal_uren = 1 }, @{ opm = 'Pilot projectleiding'; aantal_uren = 2 }) } | ConvertTo-Json -Depth 8 -Compress
    $project = Invoke-Local Post 'project' 201 $body
    $projectnr = [int]$project.kop.projectnr
    if ($projectnr -le 0) { throw 'Project response missing its number; no retry.' }
    Write-Host "Created project $projectnr."

    if ((Get-Stamp) -cne $stamp -or (Get-Listener) -ne $listener) { throw 'Deployment changed; no placement write.' }
    $body = @{ kop = @{ klnr = $Klnr; plaatsing = 'Gratis'; ladres = 'SWF Testwerf 1'; factuur = $true }
        notities = @(@{ opm = 'Pilot notitie A' }, @{ opm = 'Pilot notitie B' }) } | ConvertTo-Json -Depth 8 -Compress
    $plaatsing = Invoke-Local Post 'plaatsing' 201 $body
    $planr = [int]$plaatsing.kop.planr
    if ($planr -le 0) { throw 'Placement response missing its number; no retry.' }
    Write-Host "Created placement $planr."

    $after = Read-Snapshot $projectnr $planr
    $expectedRows = @{ 'project.number' = "$projectnr"; 'project.klnr' = "$Klnr"; 'project.ref' = 'SWF PIECE4 F01'
        'project.stempel' = 'O'; 'project.fase' = 'Ontwerp'
        'project.contact.1' = 'Pilot contact A'; 'project.contact.2' = 'Pilot contact B'
        'project.hours.1' = 'Pilot studie'; 'project.hours.2' = 'Pilot projectleiding'
        'place.number' = "$planr"; 'place.klnr' = "$Klnr"; 'place.order' = '0'; 'place.invoices' = ''
        'place.closed' = '?'; 'place.way' = 'Gratis'; 'place.site' = 'SWF Testwerf 1'
        'place.note.1000' = 'Pilot notitie A'; 'place.note.2000' = 'Pilot notitie B' }
    foreach ($key in $expectedRows.Keys) {
        if ($after[$key] -cne $expectedRows[$key]) { throw "After-snapshot mismatch for $key." }
    }
    Write-Host 'Read-only snapshot verified the target rows and line numbers.'
} catch {
    $pilotError = $_
} finally {
    try {
        if ($cleanup) {
            try { Restart-WithFlag 'false'; Assert-Flag $false }
            catch { $cleanupError = $_ }
        }
    } finally {
        $auth.Clear()
    }
}

if ($cleanupError) {
    if (-not $pilotError) { $pilotError = $cleanupError }
    $details = if ($pilotError.ErrorDetails) { $pilotError.ErrorDetails.Message } else { $pilotError.Exception.Message }
    $pilotError.ErrorDetails = [Management.Automation.ErrorDetails]::new(
        "$details`nURGENT: writes-off was not verified ($($cleanupError.Exception.Message)). Keep MarcTest reserved; restore writes off and verify both 403 checks manually.")
}
if ($pilotError) { $PSCmdlet.ThrowTerminatingError($pilotError) }
