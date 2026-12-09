#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateRange(1, 9999999)][int]$Ordnr,
    [Parameter(Mandatory = $true)][ValidateRange(1, 2147483647)][int]$Lijnnr,
    [Parameter(Mandatory = $true)][decimal]$VerwachtOpen,
    [switch]$RunApprovedWrite,
    [string]$CredentialFile,
    [string]$Approval,
    [switch]$SluitRegel,
    [string]$SluitArtikel,
    [switch]$LockProbe,
    [switch]$OverReceiptProbe
)

$ErrorActionPreference = 'Stop'
$instance = 'C:\OpenEdge\MarcOepas'
$backend = 'C:\LunaWEB - Workspace\luna_backend'
$scripts = Join-Path $PSScriptRoot '..'
$restart = Join-Path $scripts 'RestartMarcDev.ps1'
$loader = Join-Path $scripts 'Load-LunaEnv.ps1'
$envFile = Join-Path $backend 'scripts\luna-env.local'
$properties = Join-Path $instance 'conf\openedge.properties'
$receiptRCode = Join-Path $backend 'build\Luna\BusinessLogic\BestelOntvangstBE.r'
$abl = Join-Path $PSScriptRoot '2b-ontvangst-snapshot.p'
$ablExe = 'C:\Progress\OpenEdge\bin\_progres.exe'
$log = Join-Path $PSScriptRoot ('OntvangstPilot-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.txt')
$base = 'http://127.0.0.1:8080/web'
$receipt = "$base/bestelorder/$Ordnr/lijn/$Lijnnr/ontvangst"
$config = "$base/bestelorder/ontvangst-pick-config"
$culture = [Globalization.CultureInfo]::InvariantCulture
$openText = $VerwachtOpen.ToString('0.##########', $culture)
$receiptQty = if ($OverReceiptProbe) { [decimal]20 } elseif ($SluitRegel) { $VerwachtOpen } else { [decimal]1 }
$qtyText = $receiptQty.ToString('0.##########', $culture)
$payload = '{"aantal":' + $qtyText + ',"verwachtTeLeveren":' + $openText + '}'
$probeLijnnr = 9999999
$expectedApproval = if ($LockProbe) { "APPROVE LOCK $Ordnr/$probeLijnnr NO WRITE" }
    elseif ($OverReceiptProbe) { 'APPROVE OVERRECEIPT 2169084/5000 20 OF 19 NO WRITE' }
    elseif ($SluitRegel) { "APPROVE CLOSE $Ordnr/$Lijnnr [$SluitArtikel] $qtyText OF $openText" }
    else { "APPROVE $Ordnr/$Lijnnr 1 OF $openText" }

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
        $receiptRCode,
        (Join-Path $backend 'build\Luna\BusinessLogic\OntvangstPickBE.r'))
    return ((Get-FileHash -LiteralPath $files -Algorithm SHA256 | ForEach-Object { $_.Hash }) -join ':')
}

function Assert-OverReceiptGuard {
    $message = 'Geleverd aantal is te groot!'
    $bytes = [IO.File]::ReadAllBytes($receiptRCode)
    if ([Text.Encoding]::ASCII.GetString($bytes).IndexOf($message, [StringComparison]::Ordinal) -lt 0 -and
        [Text.Encoding]::Unicode.GetString($bytes).IndexOf($message, [StringComparison]::Ordinal) -lt 0) {
        Stop-Pilot 'Deployed BestelOntvangstBE r-code does not expose the over-receipt guard marker; no restart or probe POST.'
    }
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

function Read-Snapshot([string]$Label) {
    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo.FileName = $ablExe
        $process.StartInfo.Arguments = "-b -p `"$abl`" -param $Ordnr,$Lijnnr,$qtyText -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8"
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
            if ($line -match '^(today|(?:order|ordlijn|artikel|artlog|lever|sys|verzending)\.[A-Za-z0-9]+)=(.*)$') {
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
    $document = $Snapshot['order.doc'] -replace '[., ]'
    if ((Number $Snapshot 'order.ordnr') -ne $Ordnr -or (Number $Snapshot 'ordlijn.lijnnr') -ne $Lijnnr -or
        $Snapshot['ordlijn.artnr'] -in @($null, '', '?') -or ($SluitRegel -and $Snapshot['ordlijn.artnr'] -cne $SluitArtikel) -or
        $document -cnotmatch '^ORD[0-9]{1,7}$' -or [int]$document.Substring(3) -ne $Ordnr -or
        (Number $Snapshot 'ordlijn.teLeveren') -ne $VerwachtOpen -or
        (Number $Snapshot 'ordlijn.aantal') -eq 0 -or $Snapshot['ordlijn.stempel'] -in @($null, '?', 'D') -or
        (Number $Snapshot 'ordlijn.bonnr') -ne 0 -or
        (Number $Snapshot 'order.levnr') -le 0 -or $Snapshot['order.geparkeerd'] -cne 'false' -or
        $Snapshot['order.stempel'] -in @($null, '?', 'O', 'D') -or $Snapshot['artikel.stock'] -cne 'true' -or
        (Number $Snapshot 'verzending.rows') -ne 0 -or (Number $Snapshot 'verzending.wacht') -ne 0) {
        Stop-Pilot 'Order/line/stock/shipment eligibility changed; no receipt POST.'
    }
    if ($Snapshot['order.externAdres'] -cne 'false' -or
        ((Number $Snapshot 'order.levadres') -ne 0 -and $Snapshot['order.levadresGevonden'] -cne 'true') -or
        $Snapshot['artikel.soort'] -cne 'false' -or $Snapshot['sys.swExterneStock'] -cnotin @('true', 'false') -or
        $Snapshot['ordlijn.ledAlu'] -cnotin @('', '?') -or $Snapshot['artikel.ledAlu'] -cnotin @('', '?') -or
        $Snapshot['artikel.effectiveLedAlu'] -cnotin @('', '?')) {
        Stop-Pilot 'Unapproved or unverifiable address, external stock/LED-aluminium or BOM effect; no receipt POST.'
    }
    foreach ($key in @('artikel.aantal','artikel.xAantal','artikel.gereserveerd','artikel.besteldLv','artikel.winkel',
            'lever.besteld','lever.omzhuibj','lever.euroEenheid','lever.euroBoeking','artlog.last')) { $null = Number $Snapshot $key }
    if ($Snapshot['order.andereOpen'] -cnotin @('true', 'false') -or
        ($LockProbe -and $Snapshot['order.probeAbsent'] -cne 'true')) {
        Stop-Pilot 'Order completion or absence of the lock probe line could not be verified.'
    }
    if ($LockProbe) {
        Write-Result "Preflight passed: order $Ordnr; probe line $probeLijnnr absent. No receipt expected."
    } elseif ($OverReceiptProbe) {
        Write-Result "Preflight passed: $Ordnr/$Lijnnr; $openText open; expect HTTP 400 for $qtyText and no receipt."
    } else {
        $orderState = Get-OrderState $Snapshot
        Write-Result "Preflight passed: $openText open; free stock +$qtyText; EUR total=$($Snapshot['lever.euroBoeking']); order status=$orderState."
    }
}

function Get-OrderState($Before) {
    if ($SluitRegel -and $Before['order.andereOpen'] -ceq 'false') { return 'D' }
    return 'B'
}

function Invoke-LockProbe {
    $uri = "$base/bestelorder/$Ordnr/lijn/$probeLijnnr/ontvangst"
    $body = '{"aantal":1,"verwachtTeLeveren":1}'
    $control = Invoke-LocalHttp -Method Post -Uri $uri -Headers $auth -Body $body
    if ($control.Status -ne 404 -or $control.Data.error.message -cne 'Bestelregel niet gevonden.') {
        Stop-Pilot 'Unlocked control did not return the exact missing-line 404.' $control
    }
    Write-Result 'Unlocked control: HTTP 404, Bestelregel niet gevonden.'
    $holder = Join-Path $PSScriptRoot '2b-ontvangst-lock.p'
    if (-not (Test-Path -LiteralPath $holder -PathType Leaf)) { Stop-Pilot 'Lock-holder ABL file is missing.' }
    $ready = [IO.Path]::Combine([IO.Path]::GetTempPath(), ("luna-2b-lock-" + [guid]::NewGuid() + ".txt"))
    $process = [Diagnostics.Process]::new()
    $step = 'start lock holder'
    try {
        $process.StartInfo.FileName = $ablExe
        $process.StartInfo.Arguments = "-b -p `"$holder`" -param `"$Ordnr|$ready`" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8"
        $process.StartInfo.WorkingDirectory = $PSScriptRoot
        $process.StartInfo.EnvironmentVariables['DLC'] = 'C:\Progress\OpenEdge'
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
        $process.StartInfo.StandardErrorEncoding = [Text.Encoding]::UTF8
        if (-not $process.Start()) { Stop-Pilot 'Lock holder could not start.' }
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        $step = 'wait for ready signal'
        $deadline = [DateTime]::UtcNow.AddSeconds(12)
        $signal = ''
        $readyError = ''
        while (-not $process.HasExited -and [DateTime]::UtcNow -lt $deadline) {
            try { $signal = [IO.File]::ReadAllText($ready, [Text.Encoding]::UTF8) } catch [IO.IOException] {
                $signal = ''
                $readyError = Safe-Error $_
            }
            if ($signal.Trim() -ceq "LOCKED $Ordnr") { break }
            Start-Sleep -Milliseconds 100
        }
        if ($process.HasExited) {
            $codes = ''
            if ([Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out, $err), 2000)) {
                $codes = ([regex]::Matches(($out.Result + $err.Result), '\((\d{2,6})\)') | ForEach-Object { $_.Groups[1].Value }) -join ','
            }
            Stop-Pilot "Lock holder exited before a locked POST (exit $($process.ExitCode); ABL codes: $codes)."
        }
        if ($signal.Trim() -cne "LOCKED $Ordnr") { Stop-Pilot "Ready signal timed out; no locked POST. $readyError" }
        $step = 'check locked response'
        $locked = Invoke-LocalHttp -Method Post -Uri $uri -Headers $auth -Body $body
        if ($locked.Status -ne 409 -or $locked.Data.error.message -cne 'Bestelling is in gebruik. Probeer opnieuw.') {
            Stop-Pilot 'Probe did not return the exact order-lock 409.' $locked
        }
        Write-Result 'Locked probe: HTTP 409, Bestelling is in gebruik. Probeer opnieuw.'
        $step = 'wait for lock release'
        if (-not $process.WaitForExit(35000) -or $process.ExitCode -ne 0) { Stop-Pilot 'Lock-holder exit was not verified.' }
    } catch {
        if ($_.Exception.Data['PilotSafe']) { throw }
        Stop-Pilot "Lock holder ($step): $(Safe-Error $_)"
    } finally {
        try {
            if ($process.Id -and -not $process.HasExited) { $process.Kill(); $null = $process.WaitForExit(5000) }
        } catch {} finally { $process.Dispose() }
        Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue
    }
    $released = Invoke-LocalHttp -Method Post -Uri $uri -Headers $auth -Body $body
    if ($released.Status -ne 404 -or $released.Data.error.message -cne 'Bestelregel niet gevonden.') {
        Stop-Pilot 'Post-release control did not return the exact missing-line 404.' $released
    }
    Write-Result 'Released control: HTTP 404, Bestelregel niet gevonden.'
}

function Assert-Saldo([decimal]$Expected) {
    $saldo = Invoke-LocalHttp -Method Get -Uri $receipt -Headers $auth
    if ($saldo.Status -ne 200 -or $null -eq $saldo.Data.wachtOpVerzending -or [decimal]$saldo.Data.teLeveren -ne $Expected -or
        [decimal]$saldo.Data.ontvangbaar -ne $Expected -or $saldo.Data.wachtOpVerzending -ne 0) {
        Stop-Pilot "Receipt saldo GET did not match $Expected with no pending shipment." $saldo
    }
}

function Assert-After($Before, $After) {
    foreach ($key in (@($Before.Keys) + @($After.Keys) | Sort-Object -Unique)) {
        if ($Before[$key] -cne $After[$key]) { Write-Result "DIFF ${key}: $($Before[$key]) -> $($After[$key])" }
    }
    $totalEur = Number $Before 'lever.euroBoeking'
    $expected = @{ 'ordlijn.teLeveren' = -$receiptQty; 'artikel.aantal' = $receiptQty; 'artikel.besteldLv' = -$receiptQty
        'artikel.xAantal' = 0; 'artikel.gereserveerd' = 0; 'artikel.winkel' = 0
        'lever.besteld' = -$totalEur; 'lever.omzhuibj' = $totalEur; 'artlog.last' = 1 }
    foreach ($key in $expected.Keys) {
        $delta = (Number $After $key) - (Number $Before $key)
        if ($delta -ne $expected[$key]) { Stop-Pilot "Wrong delta for ${key}: $delta, expected $($expected[$key])." }
    }
    foreach ($key in @('order.ordnr','ordlijn.lijnnr','ordlijn.artnr','order.levnr','artikel.magazijn','artikel.doos')) {
        if ($After[$key] -cne $Before[$key]) { Stop-Pilot "Unapproved change: $key." }
    }
    $lineState = if ($SluitRegel) { 'D' } else { 'B' }
    if ($After['ordlijn.stempel'] -cne $lineState -or $After['order.stempel'] -cne (Get-OrderState $Before) -or $After['today'] -notmatch '^\d{4}-\d{2}-\d{2}$' -or
        $After['ordlijn.levDat'] -cne $After['today']) {
        Stop-Pilot 'Unexpected purchase line/header status or booking date.'
    }
    $newLogKey = 'artlog.' + (Number $After 'artlog.last')
    $row = ([string]$After[$newLogKey]).Split('|')
    $total = (Number $After 'artikel.aantal') + (Number $After 'artikel.xAantal') +
        (Number $After 'artikel.gereserveerd') + (Number $After 'artikel.winkel')
    if ($row.Count -ne 6 -or $row[0] -cne 'L' -or (Number @{ qty = $row[1] } 'qty') -ne $receiptQty -or
        $row[2] -cnotmatch '^ORD[0-9., ]+$' -or
        ($row[2] -replace '[., ]') -cne ($Before['order.doc'] -replace '[., ]') -or
        (Number @{ supplier = $row[3] } 'supplier') -ne (Number $Before 'order.levnr') -or
        $row[4] -cne $After['today'] -or (Number @{ stock = $row[5] } 'stock') -ne $total) {
        Stop-Pilot 'New artlog row does not match movement L, receipt quantity, purchase document, supplier, date and total stock.'
    }
    Write-Result "Persisted receipt and supplier totals match exactly $qtyText approved unit(s)."
}

$stage = 'read-only environment verification'
$cleanup = $false
$sent = $false
$probeStarted = $false
$failed = $false
try {
    if ($OverReceiptProbe -and ($Ordnr -ne 2169084 -or $Lijnnr -ne 5000 -or $VerwachtOpen -ne 19 -or $SluitRegel -or $LockProbe)) {
        Stop-Pilot 'Over-receipt probe is pinned to 2169084/5000, 20 of 19, in its own mode.'
    }
    if (($SluitRegel -and $LockProbe) -or $VerwachtOpen -le 0 -or
        (-not ($SluitRegel -or $LockProbe) -and $VerwachtOpen -le 1) -or
        [decimal]::Parse($openText, $culture) -ne $VerwachtOpen) {
        Stop-Pilot 'Use a positive open balance (above 1 for a partial receipt), at most 10 decimal places, and only one pilot mode.'
    }
    if ($SluitRegel -and ([string]::IsNullOrWhiteSpace($SluitArtikel) -or $SluitArtikel -eq '?')) {
        Stop-Pilot 'Supply the exact purchase-line article with -SluitArtikel.'
    }
    Write-Result "Receipt pilot: LH-BART / MarcTest / LunaNew test 4500; $Ordnr/$Lijnnr, $qtyText of $openText; lock probe=$LockProbe."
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
    Write-Host 'Continue only for the exact approved test, with competing deployments and data edits paused until writes are off.'
    if (-not $PSBoundParameters.ContainsKey('Approval')) {
        $Approval = Read-Host "Type $expectedApproval to continue"
    }
    if (-not [string]::Equals($Approval, $expectedApproval, [StringComparison]::Ordinal)) {
        Stop-Pilot 'No exact approval entered.'
    }
    if ($OverReceiptProbe) {
        $stage = 'verify deployed over-receipt guard'
        Assert-OverReceiptGuard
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
        if ($login.Status -ne 200 -or $login.Data.token -isnot [string] -or
            [string]::IsNullOrWhiteSpace($login.Data.token)) {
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
    Assert-Saldo $VerwachtOpen
    $before = Read-Snapshot 'BEFORE-ARM'
    Assert-Preflight $before
    if ((Get-DeploymentStamp) -cne $stamp) { Stop-Pilot 'Deployment changed during preflight; no restart or receipt.' }
    Assert-PersistentConfig

    $stage = 'enable in inherited process environment only and restart'
    $cleanup = $true
    $restartFlag = 'true'
    Restart-MarcTest
    Assert-Flag $true
    Assert-Saldo $VerwachtOpen
    if ((Get-DeploymentStamp) -cne $stamp) { Stop-Pilot 'Deployment changed before receipt.' }
    $current = Read-Snapshot 'BEFORE-POST'
    Assert-Preflight $current
    foreach ($key in (@($before.Keys) + @($current.Keys) | Sort-Object -Unique)) {
        if ($before[$key] -cne $current[$key]) { Stop-Pilot "Snapshot changed across restart: $key. No receipt POST." }
    }
    if ($LockProbe) {
        $stage = 'order lock probe'
        $probeStarted = $true
        Invoke-LockProbe
    } elseif ($OverReceiptProbe) {
        $stage = 'over-receipt probe'
        $probeStarted = $true
        $result = Invoke-LocalHttp -Method Post -Uri $receipt -Headers $auth -Body $payload
        if ($result.Status -ne 400 -or $result.Data.error.message -cne 'Geleverd aantal is te groot!') {
            Stop-Pilot 'Over-receipt did not return the exact rejection; it may have booked. Do not rerun.' $result
        }
        Write-Result 'Over-receipt POST returned HTTP 400: Geleverd aantal is te groot!'
    } else {
        $stage = 'one approved receipt'
        $sent = $true
        $result = Invoke-LocalHttp -Method Post -Uri $receipt -Headers $auth -Body $payload
        Write-Result "Receipt POST returned HTTP $($result.Status)."
        $lineState = if ($SluitRegel) { 'D' } else { 'B' }
        $orderState = Get-OrderState $before
        if ($result.Status -ne 200 -or [decimal]$result.Data.teLeveren -ne ($VerwachtOpen - $receiptQty) -or $result.Data.aantal -ne $receiptQty -or
            $result.Data.voorraad -ne $receiptQty -or $result.Data.gereserveerd -ne 0 -or
            $result.Data.lijnStempel -cne $lineState -or $result.Data.orderStempel -cne $orderState) {
            Stop-Pilot 'Receipt did not return the expected booking; do not repeat.' $result
        }
        $stage = 'one identical stale repeat'
        $repeat = Invoke-LocalHttp -Method Post -Uri $receipt -Headers $auth -Body $payload
        Write-Result "Identical receipt POST returned HTTP $($repeat.Status)."
        if ($repeat.Status -ne 409) { Stop-Pilot 'Identical POST did not return 409; do not rerun.' $repeat }
        $duplicateMessage = if ($orderState -ceq 'D') { 'Bestelling staat niet open voor ontvangst.' }
            else { 'Bestelregel is afgesloten of het saldo is gewijzigd. Vernieuw de regel.' }
        if ($repeat.Data -and $repeat.Data.error.message -cne $duplicateMessage) {
            Stop-Pilot 'Identical POST reported a different conflict than the stale balance; do not rerun.' $repeat
        }
    }
} catch {
    $failed = $true
    Write-Result "STOP [$stage]: $(Safe-Error $_)"
    if ($sent) { Write-Result 'Receipt may have committed. Do not rerun; inspect only.' }
} finally {
    if ($cleanup) {
        $restartFlag = 'false'
        $env:ONTVANGST_PICK_WRITES_ENABLED = 'false'
        try {
            Restart-MarcTest
            Assert-Flag $false
            $bad = Invoke-LocalHttp -Method Post -Uri $receipt -Headers $auth -Body '{}'
            Write-Result "Flag-off invalid-body POST returned HTTP $($bad.Status)."
            if ($bad.Status -ne 403) { Stop-Pilot 'Flag-off POST did not return 403.' $bad }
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
    if ($probeStarted) {
        $probeName = if ($OverReceiptProbe) { 'Over-receipt probe' } else { 'Lock probe' }
        try {
            $after = Read-Snapshot 'AFTER'
            foreach ($key in (@($before.Keys) + @($after.Keys) | Sort-Object -Unique)) {
                if ($before.ContainsKey($key) -ne $after.ContainsKey($key) -or $before[$key] -cne $after[$key]) {
                    Stop-Pilot "$probeName changed the snapshot at $key. Do not rerun."
                }
            }
            Write-Result "$probeName left the snapshot unchanged."
        } catch {
            $failed = $true
            Write-Result "STOP [after $probeName]: $(Safe-Error $_)"
        }
    }
    Remove-Variable -Name auth -ErrorAction SilentlyContinue
}
if ($failed) { exit 1 }
Write-Result 'Approved receiving pilot and writes-off verification complete.'
exit 0
