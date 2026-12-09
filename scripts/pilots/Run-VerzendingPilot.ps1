#requires -Version 5.1
[CmdletBinding()]
param(
    [int]$Levnr = 900,
    [string]$Artnr = 'LUX.FUR1.LENS-11',
    [string]$Datum = '2026-08-31',
    [int]$Lijnnr = 1,
    [decimal]$Aantal = 100,
    [switch]$RunApprovedWrite,
    [string]$CredentialFile,
    [string]$Approval
)

$ErrorActionPreference = 'Stop'
$instance = 'C:\OpenEdge\MarcOepas'
$backend = 'C:\LunaWEB - Workspace\luna_backend'
$scripts = Join-Path $PSScriptRoot '..'
$restart = Join-Path $scripts 'RestartMarcDev.ps1'
$loader = Join-Path $scripts 'Load-LunaEnv.ps1'
$envFile = Join-Path $backend 'scripts\luna-env.local'
$properties = Join-Path $instance 'conf\openedge.properties'
$abl = Join-Path $PSScriptRoot '2b-verzending-snapshot.p'
$ablExe = 'C:\Progress\OpenEdge\bin\_progres.exe'
$log = Join-Path $PSScriptRoot ('VerzendingPilot-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.txt')
$base = 'http://127.0.0.1:8080/web'
$shipment = "$base/bestelorder/verzending"
$config = "$base/bestelorder/ontvangst-pick-config"
$culture = [Globalization.CultureInfo]::InvariantCulture
$payload = [ordered]@{ levnr = $Levnr; artnr = $Artnr; datum = $Datum; lijnnr = $Lijnnr } | ConvertTo-Json -Compress

function Write-Result([string]$Message) {
    $line = [DateTime]::UtcNow.ToString('s') + 'Z ' + $Message
    Write-Host $line
    Add-Content -LiteralPath $log -Value $line -Encoding UTF8
}

function Stop-Pilot([string]$Message, [hashtable]$HttpResponse) {
    if ($null -ne $HttpResponse) {
        $detail = $HttpResponse.Data.error.message
        if ($detail -isnot [string] -or [string]::IsNullOrWhiteSpace($detail)) { $detail = '<ontbreekt>' }
        $Message += " (HTTP $($HttpResponse.Status); error.message: $detail)"
    }
    $ex = [InvalidOperationException]::new($Message)
    $ex.Data['PilotSafe'] = $true
    throw $ex
}

function Safe-Error($Record) {
    if ($Record.Exception.Data['PilotSafe']) { return $Record.Exception.Message }
    $errorType = $Record.Exception.GetType().Name
    $cause = $Record.Exception.GetBaseException()
    $reason = if ($cause -is [ComponentModel.Win32Exception]) {
        "Windows process or I/O error (code $($cause.NativeErrorCode))."
    } elseif ($cause -is [UnauthorizedAccessException]) {
        'Access denied.'
    } elseif ($cause -is [IO.FileNotFoundException] -or $cause -is [IO.DirectoryNotFoundException]) {
        'Required file or directory not found.'
    } elseif ($cause -is [IO.IOException]) {
        "I/O error (HRESULT $($cause.HResult))."
    } else {
        "PowerShell operation failed ($($Record.CategoryInfo.Category); cause $($cause.GetType().Name))."
    }
    return "${errorType}: $reason Script line $($Record.InvocationInfo.ScriptLineNumber)."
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
    if (-not (Test-Path -LiteralPath $restart -PathType Leaf) -or -not (Test-Path -LiteralPath $loader -PathType Leaf)) {
        Stop-Pilot 'RestartMarcDev.ps1 and Load-LunaEnv.ps1 must be present in this pilot worktree; no restart.'
    }
    if (Test-Path -LiteralPath (Join-Path $scripts 'luna-env.local')) {
        Stop-Pilot 'The pilot worktree must not contain scripts\luna-env.local; no restart.'
    }
    if (Select-String -LiteralPath $envFile -Pattern '^\s*ONTVANGST_PICK_WRITES_ENABLED\s*=\s*true\s*$' -Quiet) {
        Stop-Pilot 'The normal luna-env.local enables 2B writes; restore it to off before this pilot.'
    }
}

function Get-DeploymentStamp {
    $files = @($properties, $restart, $loader, $envFile,
        (Join-Path $backend 'build\Luna\Web\TestHandler.r'),
        (Join-Path $backend 'build\Luna\Web\BestelorderHandler.r'),
        (Join-Path $backend 'build\Luna\BusinessLogic\ArtikelVerzendingBE.r'),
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
        $status = [int]$r.StatusCode
        $raw = $r.Content
    } catch {
        $response = $_.Exception.Response
        if (-not $response -or -not $response.StatusCode) {
            Stop-Pilot "$Method did not return a usable HTTP response; no retry."
        }
        $status = [int]$response.StatusCode
        $raw = $_.ErrorDetails.Message
        if ($response -is [Net.HttpWebResponse]) {
            try {
                $stream = $response.GetResponseStream()
                if ($stream) {
                    $reader = [IO.StreamReader]::new($stream)
                    try {
                        $content = $reader.ReadToEnd()
                        if ($content) { $raw = $content }
                    } finally { $reader.Dispose() }
                }
            } catch {}
        }
    }
    $data = $null
    if ($raw) {
        try { $data = $raw | ConvertFrom-Json } catch {}
    }
    $detail = $data.error.message
    if ($detail -is [string]) {
        $secrets = @($Headers['X-Auth-Token'], $data.token)
        if ($Uri -ceq "$base/login" -and $Body) {
            $secrets += ($Body | ConvertFrom-Json).password
        }
        foreach ($secret in $secrets) {
            if ($secret -is [string] -and $secret.Length -gt 0) {
                $detail = $detail.Replace($secret, '[REDACTED]')
            }
        }
        $data.error.message = $detail -replace '[\r\n]+', ' '
    }
    return @{ Status = $status; Data = $data }
}

function Assert-Smoke {
    $result = Invoke-LocalHttp -Method Get -Uri "$base/test"
    if ($result.Status -ne 200 -or $result.Data.database -cne 'LunaNew' -or
        $result.Data.databaseConnected -isnot [bool] -or -not $result.Data.databaseConnected) {
        Stop-Pilot '/web/test did not confirm databaseConnected=true for LunaNew.' $result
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
        try { Assert-Smoke; $ready = $true } catch { $lastSmokeError = Safe-Error $_; Start-Sleep -Seconds 2 }
    } until ($ready -or [DateTime]::UtcNow -ge $deadline)
    if (-not $ready) { Stop-Pilot "MarcTest failed to reach databaseConnected=true after restart: $lastSmokeError" }
    Write-Result 'MarcTest restarted; /web/test HTTP 200, LunaNew databaseConnected=true.'
}

function Assert-Flag([bool]$Expected) {
    $result = Invoke-LocalHttp -Method Get -Uri $config -Headers $auth
    if ($result.Status -ne 200 -or $result.Data.writesEnabled -isnot [bool] -or $result.Data.writesEnabled -ne $Expected) {
        Stop-Pilot "2B config did not verify writesEnabled=$Expected." $result
    }
    Write-Result "2B config verified writesEnabled=$Expected."
}

function Read-Snapshot([string]$Label, [int]$Ordnr = 0, [int]$Olijnnr = 0) {
    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo.FileName = $ablExe
        $process.StartInfo.Arguments = "-b -p `"$abl`" -param `"$Levnr|$Datum|$Lijnnr|$Artnr|$Ordnr|$Olijnnr`" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8"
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
            if ($line -match '^((?:verz|order|ordlijn|bron|doel|bronLog|doelLog|gate)\.[A-Za-z0-9.]+)=(.*)$') {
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
    $text = @{
        'verz.found' = 'true'; 'verz.artnr' = $Artnr; 'verz.datum' = $Datum
        'verz.swExtern' = 'true'; 'verz.swSelect' = 'false'; 'gate.swExterneStock' = 'true'
        'order.stempel' = 'V'; 'order.geparkeerd' = 'false'; 'ordlijn.stempel' = 'O'
        'ordlijn.artnr' = 'LUX.FUR1.LENS-11-MAT'; 'ordlijn.ledAlu' = $Artnr
        'bron.artnr' = $Artnr; 'bron.stock' = 'true'; 'bron.soort' = 'false'
        'bron.ledAlu' = ''; 'bron.swExProductie' = 'false'; 'bron.magazijn' = 'stock'
        'doel.artnr' = 'LUX.FUR1.LENS-11-MAT'; 'doel.stock' = 'true'; 'doel.soort' = 'false'
        'doel.ledAlu' = $Artnr; 'doel.swExProductie' = 'false'; 'doel.magazijn' = ''
    }
    $numeric = @{
        'verz.levnr' = $Levnr; 'verz.lijnnr' = $Lijnnr; 'verz.aantal' = $Aantal
        'verz.ordnr' = 2169045; 'verz.olijnnr' = 5000; 'verz.bonnr' = 0; 'verz.blijnnr' = 0
        'order.nr' = 2169045; 'order.levnr' = $Levnr; 'order.levAdres' = 0
        'ordlijn.nr' = 5000; 'ordlijn.bonnr' = 0; 'ordlijn.blijnnr' = 0
        'ordlijn.open' = 100; 'ordlijn.aantal' = 100; 'ordlijn.wachtRows' = 1; 'ordlijn.wachtAantal' = 100
        'bron.xAantal' = 100; 'bron.xGereserveerd' = 0; 'bron.aantal' = 0; 'bron.gereserveerd' = 0
        'doel.xAantal' = 0; 'doel.xGereserveerd' = 0; 'doel.aantal' = 69; 'doel.gereserveerd' = 3
    }
    foreach ($key in $text.Keys) {
        if ($Snapshot[$key] -cne $text[$key]) { Stop-Pilot "Unexpected preflight value at $key." }
    }
    foreach ($key in $numeric.Keys) {
        if ((Number $Snapshot $key) -ne $numeric[$key]) { Stop-Pilot "Unexpected preflight value at $key." }
    }
    foreach ($key in @('bronLog.last','doelLog.last')) { $null = Number $Snapshot $key }
    $factor = Number $Snapshot 'doel.ontvangstFactor'
    Write-Result "A later full receipt at the current factor ($factor) would leave doel.x-gereserveerd at $(100 - 100 * $factor), absent other changes."
    if ($factor -ne 1) {
        if ($RunApprovedWrite) { Stop-Pilot 'Full receipt would not clear the reservation at this factor; no shipment POST.' }
        Write-Result 'Write mode blocked: full receipt would not clear the reservation at this factor.'
    }
    Write-Result 'Preflight matched: one row of 100; source x-aantal 100 -> 0, destination x-gereserveerd 0 -> 100.'
    Write-Result 'Purchase order 2169045/5000: statuses, open quantity and artlog unchanged; shipment row removed.'
}

function Assert-Unchanged($Before, $Now) {
    foreach ($key in (@($Before.Keys) + @($Now.Keys) | Sort-Object -Unique)) {
        if ($Before[$key] -cne $Now[$key]) { Stop-Pilot "Snapshot drift at $key. No new shipment POST." }
    }
}

function Assert-After($Before, $After) {
    $numeric = @{
        'bron.xAantal' = 0
        'doel.xGereserveerd' = 100
        'ordlijn.wachtRows' = 0
        'ordlijn.wachtAantal' = 0
    }
    $keys = @(@($Before.Keys) + @($After.Keys) + @($numeric.Keys) | Sort-Object -Unique)
    foreach ($key in $keys) {
        if ($Before[$key] -cne $After[$key]) { Write-Result "DIFF ${key}: $($Before[$key]) -> $($After[$key])" }
    }
    if ($After['gate.issue'] -or $After['verz.found'] -cne 'false') { Stop-Pilot 'Shipment key not verified absent.' }
    foreach ($key in $keys) {
        if ($key -ceq 'verz.found') { continue }
        if ($key -match '^verz\.') {
            if ($After.ContainsKey($key)) { Stop-Pilot "Unexpected remaining shipment field at $key." }
        } elseif ($numeric.ContainsKey($key)) {
            if ((Number $After $key) -ne $numeric[$key]) { Stop-Pilot "Unexpected numeric result at $key." }
        } elseif ($Before[$key] -cne $After[$key]) {
            Stop-Pilot "Unexpected change at $key."
        }
    }
    Write-Result 'Persisted shipment matches exactly the approved quantity and deletion; order, line and artlog unchanged.'
}

$stage = 'read-only environment verification'
$cleanup = $false
$sent = $false
$failed = $false
try {
    if ($env:COMPUTERNAME -ne 'LH-BART') { Stop-Pilot 'This pilot is restricted to LH-BART.' }
    if ($Levnr -ne 900 -or $Artnr -cne 'LUX.FUR1.LENS-11' -or $Datum -cne '2026-08-31' -or
        $Lijnnr -ne 1 -or $Aantal -ne 100) {
        Stop-Pilot 'This pilot accepts only shipment 900 [LUX.FUR1.LENS-11] 2026-08-31 line 1 quantity 100.'
    }
    Write-Result "Shipment pilot: LH-BART / MarcTest / LunaNew test 4500; $Levnr [$Artnr] $Datum $Lijnnr."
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
    $qtyText = $Aantal.ToString('0.##########', $culture)
    $expectedApproval = "APPROVE $Levnr [$Artnr] $Datum $Lijnnr $qtyText TO 2169045/5000 [LUX.FUR1.LENS-11-MAT]"
    Write-Host 'Proceed only after Marc approves this full shipment row and the effects shown above. Pause competing edits, other 2B use and all deployments until writes are off.'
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
            Stop-Pilot 'MarcTest login failed.' $login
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
    if ((Get-DeploymentStamp) -cne $stamp) { Stop-Pilot 'Deployment changed during preflight; no restart or shipment.' }

    $stage = 'enable in inherited process environment only and restart'
    $cleanup = $true
    $restartFlag = 'true'
    Restart-MarcTest
    Assert-Flag $true
    Assert-Unchanged $before (Read-Snapshot 'BEFORE-POST')
    if ((Get-DeploymentStamp) -cne $stamp) { Stop-Pilot 'Deployment changed before shipment.' }

    $stage = 'one approved shipment'
    $sent = $true
    $result = Invoke-LocalHttp -Method Post -Uri $shipment -Headers $auth -Body $payload
    Write-Result "Shipment POST returned HTTP $($result.Status)."
    if ($result.Status -ne 200 -or [decimal]$result.Data.aantal -ne $Aantal -or
        $result.Data.printVerzending -isnot [bool] -or -not $result.Data.printVerzending) {
        Stop-Pilot 'Shipment did not return the expected quantity and print flag; do not repeat.' $result
    }
    Write-Result "Shipment response: aantal=$qtyText, printVerzending=true."

    $stage = 'one identical repeat'
    $repeat = Invoke-LocalHttp -Method Post -Uri $shipment -Headers $auth -Body $payload
    Write-Result "Identical shipment POST returned HTTP $($repeat.Status)."
    if ($repeat.Status -ne 409 -or ($repeat.Data -and $repeat.Data.error.message -cne 'Verzending bestaat niet meer of hoort bij een andere leverancier.')) {
        Stop-Pilot 'Identical POST did not return the expected missing-shipment conflict; do not rerun.' $repeat
    }
} catch {
    $failed = $true
    Write-Result "STOP [$stage]: $(Safe-Error $_)"
    if ($sent) { Write-Result 'Shipment may have committed. Do not rerun; inspect only.' }
} finally {
    if ($cleanup) {
        $restartFlag = 'false'
        $env:ONTVANGST_PICK_WRITES_ENABLED = 'false'
        try {
            Restart-MarcTest
            Assert-Flag $false
            $bad = Invoke-LocalHttp -Method Post -Uri $shipment -Headers $auth -Body '{}'
            Write-Result "Flag-off invalid-body POST returned HTTP $($bad.Status)."
            if ($bad.Status -ne 403) { Stop-Pilot 'Flag-off POST did not return 403.' $bad }
        } catch {
            $failed = $true
            Write-Result "URGENT: writes-off cleanup not verified. Keep MarcTest reserved and restore writes-disabled before release. $(Safe-Error $_)"
        }
    }
    if ($sent) {
        try {
            $after = Read-Snapshot -Label 'AFTER' -Ordnr (Number $before 'order.nr') -Olijnnr (Number $before 'ordlijn.nr')
            Assert-After $before $after
        } catch {
            $failed = $true
            Write-Result "STOP [after snapshot]: $(Safe-Error $_) Do not rerun."
        }
    }
    Remove-Variable -Name auth -ErrorAction SilentlyContinue
}
if ($failed) { exit 1 }
Write-Result 'Approved shipment pilot and writes-off verification complete.'
exit 0
