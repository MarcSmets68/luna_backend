#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$CredentialFile = 'C:\Users\Marc\.luna-pilot-cred.xml',
    [string]$OutDir = 'C:\Users\Marc\prod-etiketten-bewijs',
    [switch]$SkipDeploy
)

$ErrorActionPreference = 'Stop'
$worktree = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$instance = 'C:\OpenEdge\MarcOepas'
$properties = Join-Path $instance 'conf\openedge.properties'
$abl = Join-Path $PSScriptRoot '7-productie-etiketten-snapshot.p'

if ($env:COMPUTERNAME -ine 'LH-BART') { throw 'Run only on LH-BART.' }
if (Test-Path -LiteralPath (Join-Path $worktree 'scripts\luna-env.local')) {
    throw 'Run from a dedicated worktree without scripts\luna-env.local.'
}
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir | Out-Null }

$headers = @{ Accept = 'application/json' }

function Assert-MarcTestPinned4500 {
    $section = ''
    $starts = @()
    $propath = ''
    foreach ($line in Get-Content -LiteralPath $properties) {
        if ($line -match '^\s*\[([^\]]+)\]\s*$') { $section = $Matches[1] }
        elseif ($section -eq 'AppServer.SessMgr.MarcTest' -and $line -match '^\s*agentStartupParam\s*=\s*(.*)$') { $starts += $Matches[1] }
        elseif ($section -eq 'AppServer.Agent.MarcTest' -and $line -match '^\s*PROPATH\s*=\s*(.*)$') { $propath = $Matches[1] }
    }
    if ($starts.Count -ne 1 -or $starts[0] -match '\\\s*$') { throw 'Unexpected MarcTest configuration.' }
    $options = @([regex]::Matches($starts[0], '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
    foreach ($pair in @(@{ Key = '-db'; Value = 'LunaNew' }, @{ Key = '-H'; Value = 'lhdc01' }, @{ Key = '-S'; Value = '4500' })) {
        $i = [array]::IndexOf($options, $pair.Key)
        if ($i -lt 0 -or $i + 1 -ge $options.Count -or @($options -ieq $pair.Key).Count -ne 1 -or $options[$i + 1] -ne $pair.Value) {
            throw 'MarcTest is not pinned to LunaNew test 4500.'
        }
    }
    if ($options -contains '3500') { throw 'Refusing to run: port 3500 detected.' }
    $entries = @($propath -split ',' | ForEach-Object { $_.Trim().Trim('"').Replace('/', '\').TrimEnd('\') })
    $targets = @($entries | Where-Object { $_ -match '^[a-zA-Z]:\\.+\\build$' })
    if ($targets.Count -lt 1) { throw 'Could not find MarcTest build directory on PROPATH.' }
    return $targets[0]
}

function Invoke-Snapshot([string]$Param) {
    $process = [Diagnostics.Process]::new()
    try {
        $args = '-b -p "{0}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8' -f $abl
        if ($Param) { $args += ' -param "{0}"' -f $Param }
        $process.StartInfo.FileName = 'C:\Progress\OpenEdge\bin\_progres.exe'
        $process.StartInfo.Arguments = $args
        $process.StartInfo.EnvironmentVariables['DLC'] = 'C:\Progress\OpenEdge'
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
        if (-not $process.Start()) { throw 'Could not start snapshot ABL process.' }
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(60000)) {
            if (-not $process.HasExited) { $process.Kill() }
            throw 'Snapshot ABL timed out.'
        }
        [void][Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out, $err), 2000)
        $lines = @($out.Result -split '\r?\n' | Where-Object { $_ -ne '' })
        if ($process.ExitCode -ne 0 -or $err.Result.Trim() -or @($lines -ceq 'PRODUCTIE_ETIKETTEN_SNAPSHOT_OK').Count -ne 1) {
            throw "Snapshot ABL failed: $($err.Result.Trim())"
        }
        return $lines
    } finally { $process.Dispose() }
}

function Get-LocalJson([string]$Path, [string]$SaveAs) {
    $opts = @{ Uri = "http://127.0.0.1:8080/web/$Path"; Method = 'Get'; Headers = $headers
        UseBasicParsing = $true; TimeoutSec = 30; MaximumRedirection = 0 }
    $response = Invoke-WebRequest @opts
    if ($response.StatusCode -ne 200) { throw "GET $Path returned $($response.StatusCode)." }
    $raw = [Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray())
    if ($SaveAs) { [IO.File]::WriteAllText((Join-Path $OutDir $SaveAs), $raw, [Text.UTF8Encoding]::new($false)) }
    return ($raw | ConvertFrom-Json)
}

$targetBuild = Assert-MarcTestPinned4500
$envFile = Join-Path (Split-Path -Parent $targetBuild) 'scripts\luna-env.local'

# 0. Compile and deploy branch to MarcTest
if (-not $SkipDeploy) {
    $compileLog = Join-Path $OutDir 'compile.log'
    $env:DLC = 'C:\Progress\OpenEdge'
    & powershell.exe -NoProfile -File (Join-Path $worktree 'scripts\compile.ps1') *> $compileLog
    if ($LASTEXITCODE -ne 0) {
        Get-Content -LiteralPath $compileLog | Select-Object -Last 40 | Write-Host
        throw "Compile failed. See $compileLog."
    }
    $compileLine = Select-String -LiteralPath $compileLog -Pattern 'Compiled \d+ file\(s\), 0 error\(s\)\.' | Select-Object -Last 1
    if (-not $compileLine) { throw "No zero-error compile marker. See $compileLog." }
    Write-Host $compileLine.Line.Trim()

    $restartLog = Join-Path $OutDir 'restart.log'
    $buildDir = Join-Path $worktree 'build'
    $restartArgs = @{ BuildPath = $buildDir }
    if (Test-Path -LiteralPath $envFile -PathType Leaf) { $restartArgs.EnvFile = $envFile }
    & (Join-Path $worktree 'scripts\RestartMarcDev.ps1') @restartArgs *> $restartLog
    if (-not (Select-String -LiteralPath $restartLog -Pattern 'databaseConnected=true' -SimpleMatch -Quiet)) {
        Get-Content -LiteralPath $restartLog | Select-Object -Last 40 | Write-Host
        throw "MarcTest restart did not confirm databaseConnected=true. See $restartLog."
    }
    Write-Host "MarcTest deployed from $buildDir (databaseConnected=true)."
}

$smoke = Get-LocalJson 'test' $null
if ($smoke.database -cne 'LunaNew' -or -not $smoke.databaseConnected) {
    throw 'MarcTest did not confirm LunaNew connected.'
}

$credential = Import-Clixml -LiteralPath $CredentialFile
if ($credential -isnot [PSCredential]) { throw 'Expected DPAPI-encrypted PSCredential.' }
try {
    $loginJson = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    $login = Invoke-RestMethod -Uri 'http://127.0.0.1:8080/web/login' -Method Post -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($loginJson)) -UseBasicParsing -TimeoutSec 20
    if ([string]::IsNullOrWhiteSpace($login.token)) { throw 'Login did not produce a token.' }
    $headers['X-Auth-Token'] = $login.token
} finally {
    Remove-Variable -Name credential, loginJson, login -ErrorAction SilentlyContinue
}

# 1. BEFORE snapshot
$before = Invoke-Snapshot ''
$ledFixture = ($before | Where-Object { $_ -like 'FIXTURE.LED=*' }) -replace '^FIXTURE\.LED=', ''
$siktaFixture = ($before | Where-Object { $_ -like 'FIXTURE.SIKTA=*' }) -replace '^FIXTURE\.SIKTA=', ''
$ledParts = $ledFixture -split ','
$siktaParts = $siktaFixture -split ','
$ledBon = [int]$ledParts[0]; $ledGroep = [int]$ledParts[1]
$siktaBon = [int]$siktaParts[0]; $siktaGroep = [int]$siktaParts[1]; $siktaLijn = [int]$siktaParts[2]
if ($ledBon -le 0) { throw 'No LED fixture found on LunaNew test 4500.' }
Write-Host ("Fixtures: LED bon={0} groep={1} | SIKTA bon={2} groep={3} lijn={4}" -f $ledBon, $ledGroep, $siktaBon, $siktaGroep, $siktaLijn)

# 2. Call all read-only production label endpoints
$ledKinds = @('led', 'ce', 'qc', 'box', 'tekening', 'preproductie', 'zaagbon', 'montagebon')
foreach ($kind in $ledKinds) {
    $data = Get-LocalJson "npp/taken/etiket/$kind/$ledBon/$ledGroep" "$kind.json"
    if (-not $data.alleenLezen) { throw "Expected alleenLezen=true for $kind." }
    if ($data.PSObject.Properties['bonGroepWeergave'] -and $data.bonGroepWeergave -notmatch '^\d{7}-\d{3}$') {
        throw "Expected bon7-groep3 without comma for $kind, got '$($data.bonGroepWeergave)'."
    }
    if ($kind -eq 'montagebon' -and -not $data.serienummersAlleenLezen) {
        throw 'Expected serienummersAlleenLezen=true on montagebon.'
    }
    Write-Host ("GET npp/taken/etiket/{0}/{1}/{2}: 200 OK (formaat={3})" -f $kind, $ledBon, $ledGroep, $data.formaat)
}

if ($siktaBon -gt 0 -and $siktaLijn -gt 0) {
    foreach ($kind in @('spot-ce', 'sikta', 'spot-box')) {
        $data = Get-LocalJson "npp/taken/etiket/$kind/$siktaBon/$siktaGroep/$siktaLijn" "$kind.json"
        if (-not $data.alleenLezen) { throw "Expected alleenLezen=true for $kind." }
        if ($data.PSObject.Properties['bonGroepWeergave'] -and $data.bonGroepWeergave -notmatch '^\d{7}-\d{3}$') {
            throw "Expected bon7-groep3 without comma for $kind, got '$($data.bonGroepWeergave)'."
        }
        if ($kind -eq 'spot-ce' -and [string]::IsNullOrWhiteSpace($data.vermogen)) {
            throw "Expected non-empty vermogen on spot-ce (spotType=$($data.spotType), artnr=$($data.artnr))."
        }
        # Also verify group-only call (no lijnnr) picks the same spot item
        $grpData = Get-LocalJson "npp/taken/etiket/$kind/$siktaBon/$siktaGroep" "$kind-groep.json"
        if ($grpData.spotType -ne $data.spotType) {
            throw "Group-only $kind spotType mismatch: '$($grpData.spotType)' vs '$($data.spotType)'."
        }
        Write-Host ("GET npp/taken/etiket/{0}/{1}/{2}/{3}: 200 OK (formaat={4}, spotType={5}, vermogen={6})" -f $kind, $siktaBon, $siktaGroep, $siktaLijn, $data.formaat, $data.spotType, $data.vermogen)
    }
    # Verify explicit lijnnr from wrong group returns 404
    $wrongGroep = $siktaGroep + 99
    try {
        Invoke-WebRequest -Uri "http://127.0.0.1:8080/web/npp/taken/etiket/spot-ce/$siktaBon/$wrongGroep/$siktaLijn" -Method Get -Headers $headers -UseBasicParsing -TimeoutSec 20 | Out-Null
        throw 'Expected HTTP 404 for spot lijnnr outside requested group.'
    } catch {
        $code = [int]$_.Exception.Response.StatusCode
        if ($code -ne 404) { throw "Expected HTTP 404 for wrong group, got $code." }
        Write-Host "GET npp/taken/etiket/spot-ce/$siktaBon/$wrongGroep/${siktaLijn}: 404 OK (wrong group rejected)"
    }
}

# 3. Validate 400 on unknown kind
try {
    Invoke-WebRequest -Uri "http://127.0.0.1:8080/web/npp/taken/etiket/onbekend/$ledBon/$ledGroep" -Method Get -Headers $headers -UseBasicParsing -TimeoutSec 20 | Out-Null
    throw 'Expected HTTP 400 for unknown kind.'
} catch {
    $code = [int]$_.Exception.Response.StatusCode
    if ($code -ne 400) { throw "Expected HTTP 400, got $code." }
    Write-Host 'GET npp/taken/etiket/onbekend: 400 OK'
}

# 4. AFTER snapshot & diff
$param = "{0},{1},{2},{3},{4}" -f $ledBon, $ledGroep, $siktaBon, $siktaGroep, $siktaLijn
$after = Invoke-Snapshot $param
[IO.File]::WriteAllLines((Join-Path $OutDir 'snapshot-before.txt'), $before, [Text.Encoding]::UTF8)
[IO.File]::WriteAllLines((Join-Path $OutDir 'snapshot-after.txt'), $after, [Text.Encoding]::UTF8)

$diff = Compare-Object -ReferenceObject $before -DifferenceObject $after
if ($diff) {
    $diff | Out-String | Write-Host
    throw 'DB DIFF NOT EMPTY! Read-only contract violated.'
}
Write-Host 'DB DIFF BEFORE vs AFTER: EMPTY (0 changes) — READ-ONLY VERIFIED'
