#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateRange(1, 9999999)][int]$Paknr,
    [switch]$RunApprovedWrite,
    [string]$CredentialFile,
    [string]$Approval
)

$ErrorActionPreference = 'Stop'
$instance = 'C:\OpenEdge\MarcOepas'
$backend = 'C:\LunaWEB - Workspace\luna_backend'
$scripts = 'C:\actions-runner\_work\luna_backend\luna_backend\scripts'
$restart = Join-Path $scripts 'RestartMarcDev.ps1'
$loader = Join-Path $scripts 'Load-LunaEnv.ps1'
$envFile = Join-Path $backend 'scripts\luna-env.local'
$properties = Join-Path $instance 'conf\openedge.properties'
$abl = Join-Path $PSScriptRoot '2b-pick-snapshot.p'
$ablExe = 'C:\Progress\OpenEdge\bin\_progres.exe'
$log = Join-Path $PSScriptRoot ('PickPilot-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.txt')
$base = 'http://127.0.0.1:8080/web'
$pick = "$base/pakbon/$Paknr/validatie"
$config = "$base/bestelorder/ontvangst-pick-config"
$culture = [Globalization.CultureInfo]::InvariantCulture
$payload = '{}'
$expectedApproval = "APPROVE $Paknr/1000 TRI.89800255 1 OVERDELIVERY"

function Write-Result([string]$Message) {
    $line = [DateTime]::UtcNow.ToString('s') + 'Z ' + $Message
    Write-Host $line
    Add-Content -LiteralPath $log -Value $line -Encoding UTF8
}

function Stop-Pilot([string]$Message) {
    $ex = [InvalidOperationException]::new($Message)
    $ex.Data['PilotSafe'] = $true
    throw $ex
}

function Safe-Error($Record) {
    if ($Record.Exception.Data['PilotSafe']) { return $Record.Exception.Message }
    return ('Unexpected ' + $Record.Exception.GetType().Name + '; raw message withheld.')
}

function Assert-TestConfig {
    $section = ''
    $starts = @()
    $propaths = @()
    foreach ($line in Get-Content -LiteralPath $properties) {
        if ($line -match '^\s*\[([^\]]+)\]\s*$') {
            $section = $Matches[1]
        } elseif ($section -eq 'AppServer.SessMgr.MarcTest' -and $line -match '^\s*agentStartupParam\s*=\s*(.*)$') {
            $starts += $Matches[1]
        } elseif ($section -eq 'AppServer.Agent.MarcTest' -and $line -match '^\s*PROPATH\s*=\s*(.*)$') {
            $propaths += $Matches[1]
        }
    }
    if ($starts.Count -ne 1 -or $starts[0] -match '\\\s*$') {
        Stop-Pilot 'Expected one uncontinued MarcTest agentStartupParam.'
    }
    $options = @([regex]::Matches($starts[0], '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
    foreach ($entry in @(@{ Key = '-db'; Value = 'LunaNew' }, @{ Key = '-H'; Value = 'lhdc01' }, @{ Key = '-S'; Value = '4500' })) {
        $position = [array]::IndexOf($options, $entry.Key)
        if ($position -lt 0 -or ($position + 1) -ge $options.Count -or
            @($options -ceq $entry.Key).Count -ne 1 -or $options[$position + 1] -ne $entry.Value) {
            Stop-Pilot 'MarcTest agentStartupParam is not pinned to exactly LunaNew at lhdc01:4500.'
        }
    }
    if ($options -cmatch '^-(?:S\d|db\S|pf\S)' -or $options -contains '3500') {
        Stop-Pilot 'MarcTest startup has an unexpected connection option.'
    }
    $pf = [array]::IndexOf($options, '-pf')
    if ($pf -ge 0) {
        $localPf = Join-Path $instance 'conf\openedge.pf'
        $value = ([string]$options[$pf + 1]).Replace('\', '/')
        if (@($options -ieq '-pf').Count -ne 1 -or
            @('${catalina.base}/conf/openedge.pf', $localPf.Replace('\', '/')) -notcontains $value) {
            Stop-Pilot 'Unexpected MarcTest parameter file.'
        }
        $params = (Get-Content -LiteralPath $localPf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
        if ($params -cmatch '(?:^|[\s"])(?:-S(?:[\s"]|\d|$)|-(?:H|db|pf)(?:[\s"]|$))' -or
            $params -match '(?:^|\s)3500(?:\s|$)') {
            Stop-Pilot 'Unexpected connection options in openedge.pf.'
        }
    }
    $paths = @($propaths[0] -split ',' | ForEach-Object { $_.Trim().Trim('"').Replace('/', '\').TrimEnd('\') })
    if ($propaths.Count -ne 1 -or $paths[0] -ne (Join-Path $backend 'build')) {
        Stop-Pilot 'MarcTest PROPATH does not start with the expected deployed build.'
    }
}

function Assert-PersistentConfig {
    if (Test-Path -LiteralPath (Join-Path $scripts 'luna-env.local')) {
        Stop-Pilot 'Unexpected luna-env.local in the runner checkout; do not restart.'
    }
    if (Select-String -LiteralPath $envFile -Pattern '^\s*ONTVANGST_PICK_WRITES_ENABLED\s*=\s*true\s*$' -Quiet) {
        Stop-Pilot 'The normal luna-env.local enables 2B writes; restore it to off before this pilot.'
    }
}

function Get-DeploymentStamp {
    $files = @($properties, $restart, $loader, $envFile,
        (Join-Path $backend 'build\Luna\Web\TestHandler.r'),
        (Join-Path $backend 'build\Luna\Web\BestelorderHandler.r'),
        (Join-Path $backend 'build\Luna\Web\PakbonHandler.r'),
        (Join-Path $backend 'build\Luna\BusinessLogic\PakbonPickBE.r'),
        (Join-Path $backend 'build\Luna\BusinessLogic\OntvangstPickBE.r'))
    return ((Get-FileHash -LiteralPath $files -Algorithm SHA256 | ForEach-Object { $_.Hash }) -join ':')
}

function Invoke-LocalHttp([string]$Method, [string]$Uri, [hashtable]$Headers = @{}, [string]$Body) {
    $request = @{ Method = $Method; Uri = $Uri; Headers = $Headers; UseBasicParsing = $true
        MaximumRedirection = 0; TimeoutSec = 20; DisableKeepAlive = $true }
    if ($PSBoundParameters.ContainsKey('Body')) {
        $request.ContentType = 'application/json; charset=utf-8'
        $request.Body = [Text.Encoding]::UTF8.GetBytes($Body)
    }
    try {
        $r = Invoke-WebRequest @request
        return @{ Status = [int]$r.StatusCode; Data = ($r.Content | ConvertFrom-Json) }
    } catch {
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
            $status = [int]$_.Exception.Response.StatusCode
            $data = $null
            if ($_.ErrorDetails.Message) {
                try { $data = $_.ErrorDetails.Message | ConvertFrom-Json } catch {}
            }
            return @{ Status = $status; Data = $data }
        }
        Stop-Pilot "$Method did not return a usable HTTP response; no retry."
    }
}

function Assert-Smoke {
    $result = Invoke-LocalHttp -Method Get -Uri "$base/test"
    if ($result.Status -ne 200 -or $result.Data.database -cne 'LunaNew' -or
        $result.Data.databaseConnected -isnot [bool] -or -not $result.Data.databaseConnected) {
        Stop-Pilot "/web/test did not confirm databaseConnected=true for LunaNew (HTTP $($result.Status))."
    }
}

function Restart-MarcTest {
    Assert-TestConfig
    Assert-PersistentConfig
    & { . $loader -EnvFile $envFile } *> $null
    $env:ONTVANGST_PICK_WRITES_ENABLED = $restartFlag
    & $restart -InstancePath $instance -AblApp MarcTest -HttpPort 8080 *> $null
    $ready = $false
    $deadline = [DateTime]::UtcNow.AddSeconds(60)
    do {
        try { Assert-Smoke; $ready = $true } catch { Start-Sleep -Seconds 2 }
    } until ($ready -or [DateTime]::UtcNow -ge $deadline)
    if (-not $ready) { Stop-Pilot 'MarcTest failed to reach databaseConnected=true after restart.' }
    Write-Result 'MarcTest restarted; /web/test HTTP 200, LunaNew databaseConnected=true.'
}

function Assert-Flag([bool]$Expected) {
    $result = Invoke-LocalHttp -Method Get -Uri $config -Headers $auth
    if ($result.Status -ne 200 -or $result.Data.writesEnabled -isnot [bool] -or $result.Data.writesEnabled -ne $Expected) {
        Stop-Pilot "2B config did not verify writesEnabled=$Expected (HTTP $($result.Status))."
    }
    Write-Result "2B config verified writesEnabled=$Expected."
}

function Read-Snapshot([string]$Label) {
    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo.FileName = $ablExe
        $process.StartInfo.Arguments = "-b -p `"$abl`" -param ${Paknr} -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8"
        $process.StartInfo.WorkingDirectory = $PSScriptRoot
        $process.StartInfo.EnvironmentVariables['DLC'] = 'C:\Progress\OpenEdge'
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
        $process.StartInfo.StandardErrorEncoding = [Text.Encoding]::UTF8
        if (-not $process.Start()) { Stop-Pilot 'ABL snapshot could not start.' }
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(45000)) {
            try { if (-not $process.HasExited) { $process.Kill() } } catch {}
            Stop-Pilot 'Read-only ABL snapshot timed out; no retry.'
        }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out, $err), 2000)) {
            Stop-Pilot 'Read-only ABL snapshot output did not close.'
        }
        $lines = @($out.Result -split '\r?\n')
        if ($process.ExitCode -ne 0 -or $err.Result.Trim() -or @($lines -ceq 'SNAPSHOT_OK').Count -ne 1) {
            $codes = ([regex]::Matches(($out.Result + $err.Result), '\((\d{2,6})\)') | ForEach-Object { $_.Groups[1].Value }) -join ','
            Stop-Pilot "ABL snapshot $Label failed (exit $($process.ExitCode); ABL codes: $codes). No retry."
        }
        $data = @{}
        foreach ($line in $lines) {
            if ($line -match '^((?:pak|paklijn|line|bon|bonlijn|target|artikel|artlog|klant|sys|gate)\.[A-Za-z0-9.]+)=(.*)$') {
                if ($data.ContainsKey($Matches[1])) { Stop-Pilot 'ABL snapshot returned a duplicate key.' }
                $data[$Matches[1]] = $Matches[2].TrimEnd()
                Write-Result "$Label $line"
            }
        }
        return $data
    } finally { $process.Dispose() }
}

function Number($Snapshot, [string]$Key) {
    $parsed = [decimal]0
    if (-not [decimal]::TryParse(([string]$Snapshot[$Key]).Trim(), [Globalization.NumberStyles]::AllowLeadingSign -bor
        [Globalization.NumberStyles]::AllowDecimalPoint, $culture, [ref]$parsed)) {
        Stop-Pilot "Invalid or missing numeric snapshot field: $Key."
    }
    return $parsed
}

function Assert-Preflight($Snapshot) {
    if ($Snapshot['gate.issue']) { Stop-Pilot $Snapshot['gate.issue'] }
    if ($Paknr -ne 2164277 -or (Number $Snapshot 'pak.nr') -ne $Paknr -or
        (Number $Snapshot 'pak.klnr') -ne 10289 -or (Number $Snapshot 'bon.klnr') -ne 10289 -or
        (Number $Snapshot 'klant.nr') -ne 10289 -or $Snapshot['pak.validatie'] -cne 'false' -or
        (Number $Snapshot 'pak.facnr') -ne 0 -or (Number $Snapshot 'gate.bookable') -ne 1 -or
        $Snapshot['gate.probeAbsent'] -cne 'true' -or
        (Number $Snapshot 'line.paklijnnr') -ne 1000 -or (Number $Snapshot 'line.bonnr') -ne 2163219 -or
        (Number $Snapshot 'bon.nr') -ne 2163219 -or (Number $Snapshot 'line.bonlijnnr') -ne 1000 -or
        $Snapshot['line.artnr'] -cne 'TRI.89800255' -or $Snapshot['target.artnr'] -cne 'TRI.89800255' -or
        $Snapshot['artikel.nr'] -cne 'TRI.89800255' -or (Number $Snapshot 'line.aantal') -ne 1 -or
        (Number $Snapshot 'target.open') -ne 0 -or (Number $Snapshot 'target.gereserv') -ne 0 -or
        $Snapshot['target.kolomtitel'] -cne 'false' -or $Snapshot['target.infolijn'] -cne 'false' -or
        $Snapshot['target.subtotaal'] -cne 'false') {
        Stop-Pilot 'Expected unvalidated, uninvoiced pakbon 2164277, with only 2163219/1000 TRI.89800255: one unit, zero open and zero reserved.'
    }
    if ($Snapshot['artikel.stock'] -cne 'true' -or $Snapshot['artikel.soort'] -cne 'false' -or
        $Snapshot['artikel.ledAlu'] -cnotin @('', '?') -or (Number $Snapshot 'artikel.aantal') -lt 1 -or
        (Number $Snapshot 'target.effectief') -ne 0 -or (Number $Snapshot 'gate.structureClosures') -ne 0 -or
        (Number $Snapshot 'gate.klantDeltaBasis') -ne 0 -or
        $Snapshot['gate.expectedComplete'] -cnotin @('true', 'false') -or
        $Snapshot['sys.bijlage'] -cnotin @('true', 'false')) {
        Stop-Pilot 'No POST: insufficient free stock, LED/BOM, effective reservation, order-text closure, customer delta or an unverifiable effect.'
    }
    foreach ($key in @('target.afgehaald','bonlijn.1000.afgehaald','artikel.gereserveerd','artikel.winkel',
            'artikel.xAantal','artikel.xGereserveerd','artikel.besteldKl','artikel.pbesteldKl','klant.besteld','artlog.last')) {
        $null = Number $Snapshot $key
    }
    if (-not $Snapshot.ContainsKey('bonlijn.1000.status') -or
        @($Snapshot.Keys | Where-Object { $_ -match '^paklijn\.\d+$' -and $Snapshot[$_] -cnotmatch '\|(true|false)$' }).Count) {
        Stop-Pilot 'An unverifiable pakbon or order line was found.'
    }
    $complete = $Snapshot['gate.expectedComplete'] -ceq 'true'
    $state = if ($complete) { 'D' } else { 'B' }
    $print = $complete -and $Snapshot['sys.bijlage'] -ceq 'true'
    Write-Result "Preflight passed: one unit overdelivery, free stock -1, no artlog or customer delta, order status=$state, compleet=$complete, printBijlage=$print."
}

function Assert-Unchanged($Before, $Now) {
    foreach ($key in (@($Before.Keys) + @($Now.Keys) | Sort-Object -Unique)) {
        if ($Before[$key] -cne $Now[$key]) { Stop-Pilot "Snapshot drift at $key. No new pick POST." }
    }
}

function Assert-After($Before, $After) {
    $complete = $Before['gate.expectedComplete']
    $state = if ($complete -ceq 'true') { 'D' } else { 'B' }
    $expected = @{
        'pak.validatie' = 'true'; 'pak.afgedrukt' = 'true'; 'pak.compleet' = $complete;
        'bon.status' = $state; 'bon.verzonden' = 'true'; 'target.status' = 'D'; 'bonlijn.1000.status' = 'D'
    }
    $numeric = @{
        'artikel.aantal' = (Number $Before 'artikel.aantal') - 1;
        'target.afgehaald' = 0; 'bonlijn.1000.afgehaald' = 0
    }
    $keys = @(@($Before.Keys) + @($After.Keys) + @($expected.Keys) + @($numeric.Keys) | Sort-Object -Unique)
    foreach ($key in $keys) {
        if ($Before[$key] -cne $After[$key]) { Write-Result "DIFF ${key}: $($Before[$key]) -> $($After[$key])" }
    }
    foreach ($key in $keys) {
        if ($numeric.ContainsKey($key)) {
            if ((Number $After $key) -ne $numeric[$key]) { Stop-Pilot "Unexpected numeric result at $key." }
        } elseif ($expected.ContainsKey($key)) {
            if ($After[$key] -cne $expected[$key]) { Stop-Pilot "Unexpected status at $key." }
        } elseif ($Before[$key] -cne $After[$key]) {
            Stop-Pilot "Unexpected change at $key."
        }
    }
    Write-Result 'Persisted validation matches one approved overdelivery: free stock -1, artlog and customer unchanged.'
}

$stage = 'read-only environment verification'
$cleanup = $false
$sent = $false
$failed = $false
try {
    Write-Result "Pick pilot: LH-BART / MarcTest / LunaNew test 4500; pakbon $Paknr."
    if ($env:COMPUTERNAME -ne 'LH-BART') { Stop-Pilot 'This pilot is restricted to LH-BART.' }
    Assert-TestConfig
    Assert-PersistentConfig
    $stamp = Get-DeploymentStamp
    Assert-Smoke
    $stage = 'read-only ABL preflight'
    $before = Read-Snapshot 'BEFORE'
    Assert-Preflight $before
    if (-not $RunApprovedWrite) {
        Write-Result 'Read-only preflight complete. No login, restart or POST.'
        exit 0
    }

    $stage = 'Marc approval and shared-runner hold'
    Write-Host 'Proceed only after Marc approves the whole pakbon and one-unit overdelivery. Pause all other edits to the pakbon, order, stock and customer and all competing deployments.'
    if (-not $PSBoundParameters.ContainsKey('Approval')) {
        $Approval = Read-Host "Type $expectedApproval to continue"
    }
    if (-not [string]::Equals($Approval, $expectedApproval, [StringComparison]::Ordinal)) {
        Stop-Pilot 'No exact approval entered.'
    }

    $stage = 'local Luna login'
    if ($PSBoundParameters.ContainsKey('CredentialFile')) {
        try {
            $credential = Import-Clixml -LiteralPath $CredentialFile -ErrorAction Stop
        } catch {
            Stop-Pilot 'Could not import the MarcTest credential file.'
        }
        if ($credential -isnot [PSCredential] -or [string]::IsNullOrWhiteSpace($credential.UserName) -or
            $null -eq $credential.Password -or $credential.Password.Length -eq 0) {
            Stop-Pilot 'Credential file must contain a PSCredential with a non-empty username and password.'
        }
        $kode = $credential.UserName
        $secure = $credential.Password
    } else {
        $kode = Read-Host 'MarcTest test account kode'
        $secure = Read-Host 'MarcTest test account password' -AsSecureString
    }
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try {
        $body = @{ kode = $kode; password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) } | ConvertTo-Json -Compress
        $login = Invoke-LocalHttp -Method Post -Uri "$base/login" -Body $body
        if ($login.Status -ne 200 -or $login.Data.token -isnot [string] -or [string]::IsNullOrWhiteSpace($login.Data.token)) {
            Stop-Pilot "MarcTest login failed (HTTP $($login.Status))."
        }
        $auth = @{ 'X-Auth-Token' = $login.Data.token; Accept = 'application/json' }
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
        $secure.Dispose()
        Remove-Variable -Name credential, kode, secure, ptr, body, login -ErrorAction SilentlyContinue
    }

    $stage = 'recheck while writes are disabled'
    Assert-Flag $false
    Assert-Unchanged $before (Read-Snapshot 'BEFORE-ARM')
    if ((Get-DeploymentStamp) -cne $stamp) { Stop-Pilot 'Deployment changed during preflight; no restart or pick.' }

    $stage = 'enable in inherited process environment only and restart'
    $cleanup = $true
    $restartFlag = 'true'
    Restart-MarcTest
    Assert-Flag $true
    Assert-Unchanged $before (Read-Snapshot 'BEFORE-POST')
    if ((Get-DeploymentStamp) -cne $stamp) { Stop-Pilot 'Deployment changed before pick.' }

    $stage = 'one approved validation'
    $sent = $true
    $result = Invoke-LocalHttp -Method Post -Uri $pick -Headers $auth -Body $payload
    Write-Result "Pick POST returned HTTP $($result.Status)."
    $complete = $before['gate.expectedComplete'] -ceq 'true'
    $print = $complete -and $before['sys.bijlage'] -ceq 'true'
    if ($result.Status -ne 200 -or $result.Data.paknr -ne $Paknr -or
        $result.Data.validatie -isnot [bool] -or -not $result.Data.validatie -or
        $result.Data.afgedrukt -isnot [bool] -or -not $result.Data.afgedrukt -or
        $result.Data.compleet -isnot [bool] -or $result.Data.compleet -ne $complete -or
        $result.Data.printBijlage -isnot [bool] -or $result.Data.printBijlage -ne $print) {
        Stop-Pilot 'Validation did not return the expected flags; do not repeat.'
    }
    Write-Result "Pick response: validatie=true, afgedrukt=true, compleet=$complete, printBijlage=$print."

    $stage = 'one identical repeat'
    $repeat = Invoke-LocalHttp -Method Post -Uri $pick -Headers $auth -Body $payload
    Write-Result "Identical pick POST returned HTTP $($repeat.Status)."
    if ($repeat.Status -ne 409 -or ($repeat.Data -and $repeat.Data.error.message -cne 'Deze pakbon is al gevalideerd.')) {
        Stop-Pilot 'Identical POST did not return the expected validation conflict; do not rerun.'
    }
} catch {
    $failed = $true
    Write-Result "STOP [$stage]: $(Safe-Error $_)"
    if ($sent) { Write-Result 'Validation may have committed. Do not rerun; inspect only.' }
} finally {
    if ($cleanup) {
        $restartFlag = 'false'
        $env:ONTVANGST_PICK_WRITES_ENABLED = 'false'
        try {
            Restart-MarcTest
            Assert-Flag $false
            $bad = Invoke-LocalHttp -Method Post -Uri "$base/pakbon/2147483647/validatie" -Headers $auth -Body $payload
            Write-Result "Flag-off nonexistent-pakbon POST returned HTTP $($bad.Status)."
            if ($bad.Status -ne 403) { Stop-Pilot 'Flag-off POST did not return 403.' }
        } catch {
            $failed = $true
            Write-Result "URGENT: writes-off cleanup not verified. Keep MarcTest reserved and restore writes-disabled before release. $(Safe-Error $_)"
        }
    }
    if ($sent) {
        try {
            $after = Read-Snapshot 'AFTER'
            Assert-After $before $after
        } catch {
            $failed = $true
            Write-Result "STOP [after snapshot]: $(Safe-Error $_) Do not rerun."
        }
    }
    Remove-Variable -Name auth -ErrorAction SilentlyContinue
}
if ($failed) { exit 1 }
Write-Result 'Approved pick pilot and writes-off verification complete.'
exit 0
