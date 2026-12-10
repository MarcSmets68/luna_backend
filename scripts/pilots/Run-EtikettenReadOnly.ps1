#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Read')]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$RecupelArtnr,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$ZonderRecupelArtnr,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$Ordnr,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$Lijnnr,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$CredentialFile,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$EvidenceDirectory
)

$ErrorActionPreference = 'Stop'
if ($env:COMPUTERNAME -ine 'LH-BART') { throw 'Run only on LH-BART.' }
$instance = 'C:\OpenEdge\MarcOepas'
$properties = Join-Path $instance 'conf\openedge.properties'
$abl = Join-Path $PSScriptRoot '7-etiketten-snapshot.p'
$headers = @{ Accept = 'application/json' }
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot '..\luna-env.local')) {
    throw 'Run from a dedicated worktree without scripts\luna-env.local.'
}
$RecupelArtnr = $RecupelArtnr.Trim()
$ZonderRecupelArtnr = $ZonderRecupelArtnr.Trim()
if (-not $RecupelArtnr -or -not $ZonderRecupelArtnr -or $RecupelArtnr -ieq $ZonderRecupelArtnr) {
    throw 'Specify two distinct existing article numbers.'
}
if (Test-Path -LiteralPath $EvidenceDirectory) { throw 'EvidenceDirectory must not already exist.' }
$evidence = (New-Item -ItemType Directory -Path $EvidenceDirectory).FullName
$utf8 = [Text.UTF8Encoding]::new($false)

function Get-TestStamp {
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
    if ($options -match '^-(?:S\d|db\S|pf\S|H\S)' -or $options -contains '3500') { throw 'Unexpected database connection options.' }
    $pf = [array]::IndexOf($options, '-pf')
    if ($pf -ge 0) {
        $localPf = Join-Path $instance 'conf\openedge.pf'
        $localVariable = '$' + '{catalina.base}/conf/openedge.pf'
        if ($pf + 1 -ge $options.Count -or @($options -ieq '-pf').Count -ne 1 -or
            @($localVariable, $localPf.Replace('\', '/')) -notcontains $options[$pf + 1].Replace('\', '/')) {
            throw 'Unexpected MarcTest parameter file.'
        }
        $parameters = (Get-Content -LiteralPath $localPf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
        if ($parameters -match '(?:^|[\s"])-(?:S|H|db|pf)' -or $parameters -match '(?:^|\s)3500(?:\s|$)') {
            throw 'Unexpected database options in openedge.pf.'
        }
    }
    $listener = @(Get-NetTCPConnection -LocalPort 8080 -State Listen | Select-Object -ExpandProperty OwningProcess -Unique)
    if ($listener.Count -ne 1) { throw 'Expected one MarcTest listener on port 8080.' }
    $build = ($paths[0] -split ',')[0].Trim().Trim('"')
    $files = @($properties, (Join-Path $build 'Luna\Web\ArtikelHandler.r'),
        (Join-Path $build 'Luna\Web\BestelorderHandler.r'), (Join-Path $build 'Luna\BusinessLogic\EtiketBE.r'))
    $hashes = (Get-FileHash -LiteralPath $files -Algorithm SHA256 | Select-Object -ExpandProperty Hash) -join ':'
    "$($listener[0]):$hashes"
}

function Read-Local([string]$Path) {
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:8080/web/$Path" -Method Get -Headers $headers `
            -UseBasicParsing -TimeoutSec 20 -MaximumRedirection 0 -DisableKeepAlive
    } catch {
        if ($_.Exception.Response) { throw "GET $Path returned HTTP $([int]$_.Exception.Response.StatusCode)." }
        throw "GET $Path did not return HTTP; no retry."
    }
    if ($response.StatusCode -ne 200) { throw "GET $Path returned HTTP $($response.StatusCode)." }
    return $response.Content
}

function Wait-MarcTestReady {
    $deadline = [DateTime]::UtcNow.AddSeconds(60)
    do {
        $smoke = Read-Local 'test' | ConvertFrom-Json
        if ($smoke.database -ceq 'LunaNew' -and $smoke.databaseConnected -is [bool] -and $smoke.databaseConnected) { return }
        Start-Sleep -Seconds 2
    } while ([DateTime]::UtcNow -lt $deadline)
    throw '/web/test did not confirm LunaNew databaseConnected=true.'
}

function Assert-WritesOff {
    $config = Read-Local 'bestelorder/ontvangst-pick-config' | ConvertFrom-Json
    if ($config.writesEnabled -isnot [bool] -or $config.writesEnabled) { throw 'Expected ontvangst/pick/verzending writesEnabled=false.' }
}

function Save-Evidence([string]$Name, [string]$Text) {
    [IO.File]::WriteAllText((Join-Path $evidence $Name), $Text, $utf8)
}

function Read-Snapshot([string]$Name) {
    $process = [Diagnostics.Process]::new()
    $timer = [Diagnostics.Stopwatch]::StartNew()
    try {
        $process.StartInfo.FileName = 'C:\Progress\OpenEdge\bin\_progres.exe'
        $process.StartInfo.Arguments = '-b -p "{0}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8' -f $abl
        $process.StartInfo.EnvironmentVariables['DLC'] = 'C:\Progress\OpenEdge'
        $process.StartInfo.EnvironmentVariables['LUNA_ETIKET_PILOT_RECUPEL'] = $RecupelArtnr
        $process.StartInfo.EnvironmentVariables['LUNA_ETIKET_PILOT_ZONDER'] = $ZonderRecupelArtnr
        $process.StartInfo.EnvironmentVariables['LUNA_ETIKET_PILOT_ORDNR'] = [string]$Ordnr
        $process.StartInfo.EnvironmentVariables['LUNA_ETIKET_PILOT_LIJNNR'] = [string]$Lijnnr
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
        if (-not $process.Start()) { throw 'Could not start the ABL snapshot.' }
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(30000)) {
            if (-not $process.HasExited) { $process.Kill() }
            throw 'ABL snapshot timed out after 30 seconds; no retry.'
        }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out, $err), 2000)) {
            throw 'ABL snapshot output did not close.'
        }
        $lines = @($out.Result -split '\r?\n')
        if ($process.ExitCode -ne 0 -or $err.Result.Trim() -or @($lines -ceq 'ETIKET_SNAPSHOT_OK').Count -ne 1) {
            throw "ABL snapshot failed; no retry. $($err.Result.Trim()) $($out.Result.Trim())"
        }
        $hashes = @('artikel-met', 'artikel-zonder', 'artikel-doos', 'btw-met', 'btw-zonder', 'btw-doos',
            'barcode-met', 'barcode-zonder', 'barcode-doos', 'syspara', 'ordlijn', 'order', 'bon', 'bonlijn', 'bonlijn-titel', 'klant')
        foreach ($row in $hashes) {
            if (@($lines -cmatch "^$row\.sha1=(?:-|[a-fA-F0-9]{40})$").Count -ne 1) {
                throw "Missing snapshot evidence for $row."
            }
        }
        foreach ($key in @('authenticationToken.count', '_TableStat.rows', '_TableStat.create', '_TableStat.update', '_TableStat.delete',
            '_ActRecord.create', '_ActRecord.update', '_ActRecord.delete')) {
            if (@($lines -cmatch ('^' + [regex]::Escape($key) + '=\d+$')).Count -ne 1) { throw "Missing snapshot evidence for $key." }
        }
        $metrics = @($lines | Where-Object { $_ -cmatch '^(?:[\w-]+\.(?:count|sha1)|_(?:TableStat|ActRecord)\.(?:rows|create|update|delete))=' } | Sort-Object)
        Save-Evidence $Name ($metrics -join "`r`n")
        Write-Host ('Snapshot {0}: {1:F1} s' -f $Name, $timer.Elapsed.TotalSeconds)
        return $metrics
    } finally { $process.Dispose() }
}

$stamp = Get-TestStamp
Wait-MarcTestReady
if ((Get-TestStamp) -cne $stamp) { throw 'MarcTest changed before login.' }
$credential = Import-Clixml -LiteralPath $CredentialFile
if ($credential -isnot [PSCredential]) { throw 'Expected a DPAPI-encrypted PSCredential.' }
try {
    $loginJson = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    $login = Invoke-RestMethod -Uri 'http://127.0.0.1:8080/web/login' -Method Post `
        -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($loginJson)) `
        -UseBasicParsing -TimeoutSec 20 -MaximumRedirection 0
    if ([string]::IsNullOrWhiteSpace($login.token)) { throw 'Login did not yield a token.' }
    $headers['X-Auth-Token'] = $login.token
} catch {
    throw 'MarcTest login failed.'
} finally {
    Remove-Variable credential, loginJson, login -ErrorAction SilentlyContinue
}

Assert-WritesOff
if ((Get-TestStamp) -cne $stamp) { throw 'MarcTest changed before the evidence window.' }
Save-Evidence 'deployment.txt' "LunaNew test lhdc01:4500; MarcTest deployment stamp $stamp`r`nLogin creates a token before the baseline. No logout is sent."
$before = @(Read-Snapshot 'before.txt')
$readError = $null
try {
    if ((Get-TestStamp) -cne $stamp) { throw 'MarcTest changed after the baseline.' }
    foreach ($fixture in @(
        @{ Artnr = $RecupelArtnr; Recupel = $true; File = 'artikel-met-recupel.json' },
        @{ Artnr = $ZonderRecupelArtnr; Recupel = $false; File = 'artikel-zonder-recupel.json' }
    )) {
        $json = Read-Local "artikel?mode=etiket&artnr=$([uri]::EscapeDataString($fixture.Artnr))"
        Save-Evidence $fixture.File $json
        $art = $json | ConvertFrom-Json
        if ($art.artnr -ine $fixture.Artnr -or $null -eq $art.totaalIncl -or $null -eq $art.recupelIncl -or
            ($fixture.Recupel -and $art.recupelIncl -le 0) -or (-not $fixture.Recupel -and $art.recupelIncl -ne 0)) {
            throw "Unexpected article price-label response for $($fixture.File)."
        }
        Write-Host "GET article label: 200; $($fixture.File)."
    }
    $json = Read-Local "bestelorder/$Ordnr/lijn/$Lijnnr/etiket"
    Save-Evidence 'bestelregel-etiket.json' $json
    $box = $json | ConvertFrom-Json
    if ($box.ordnr -ne $Ordnr -or $box.lijnnr -ne $Lijnnr -or $box.bonnr -le 0) {
        throw 'Unexpected order/box label response.'
    }
    Write-Host 'GET bestelline label: 200; bestelregel-etiket.json.'
    Assert-WritesOff
} catch {
    $readError = $_
} finally {
    Remove-Variable headers -ErrorAction SilentlyContinue
}

$after = @(Read-Snapshot 'after.txt')
$diff = @(Compare-Object -ReferenceObject $before -DifferenceObject $after -CaseSensitive)
Save-Evidence 'snapshot-diff.txt' (($diff | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" }) -join "`r`n")
if ($diff.Count -ne 0) { throw "Database snapshots differ; inspect $evidence\snapshot-diff.txt." }
if ((Get-TestStamp) -cne $stamp) { throw 'MarcTest deployment or listener changed during the pilot.' }
if ($readError) { throw $readError }
Write-Host 'PASS: three label GETs; writes disabled; identical fixture hashes, token count and _TableStat/_ActRecord C/U/D totals.'
Write-Host "Evidence: $evidence"
