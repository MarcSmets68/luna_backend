#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Read')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Read')][string]$CredentialFile
)

$ErrorActionPreference = 'Stop'
$instance = 'C:\OpenEdge\MarcOepas'
$properties = Join-Path $instance 'conf\openedge.properties'
$abl = Join-Path $PSScriptRoot '6-herstel-readonly.p'
if ($env:COMPUTERNAME -ine 'LH-BART') { throw 'Run only on LH-BART.' }
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot '..\luna-env.local')) {
    throw 'Run from a dedicated worktree without scripts\luna-env.local.'
}
$headers = @{ Accept = 'application/json' }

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
            throw 'MarcTest is not pinned to LunaNew test 4500.'
        }
    }
    if ($options -cmatch '^-(?:S\d|db\S|pf\S|H\S)' -or $options -contains '3500') { throw 'Unexpected connection options.' }
    $pf = [array]::IndexOf($options, '-pf')
    if ($pf -ge 0) {
        $localPf = Join-Path $instance 'conf\openedge.pf'
        $localVariable = '$' + '{catalina.base}/conf/openedge.pf'
        if ($pf + 1 -ge $options.Count -or @($options -ieq '-pf').Count -ne 1 -or
            @($localVariable, $localPf.Replace('\', '/')) -notcontains $options[$pf + 1].Replace('\', '/')) {
            throw 'Unexpected MarcTest parameter file.'
        }
        $parameters = (Get-Content -LiteralPath $localPf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
        if ($parameters -cmatch '(?:^|[\s"])-(?:S|H|db|pf)' -or $parameters -match '(?:^|\s)3500(?:\s|$)') {
            throw 'Unexpected database options in openedge.pf.'
        }
    }
    $listener = @(Get-NetTCPConnection -LocalPort 8080 -State Listen | Select-Object -ExpandProperty OwningProcess -Unique)
    if ($listener.Count -ne 1) { throw 'Expected one MarcTest listener.' }
    $build = ($paths[0] -split ',')[0].Trim().Trim('"')
    $files = @($properties, (Join-Path $build 'Luna\Web\HerstelHandler.r'),
        (Join-Path $build 'Luna\BusinessLogic\HerstelBE.r'), (Join-Path $build 'Luna\Web\BonHandler.r'),
        (Join-Path $build 'Luna\BusinessLogic\BonHerstelBE.r'))
    $hashes = (Get-FileHash -LiteralPath $files -Algorithm SHA256 | Select-Object -ExpandProperty Hash) -join ':'
    "$($listener[0]):$hashes"
}

function Read-Local([string]$Path) {
    $opts = @{ Uri = "http://127.0.0.1:8080/web/$Path"; Method = 'Get'; Headers = $headers
        UseBasicParsing = $true; TimeoutSec = 30; MaximumRedirection = 0 }
    $response = Invoke-WebRequest @opts
    if ($response.StatusCode -ne 200) { throw "GET $Path returned $($response.StatusCode)." }
    return ($response.Content | ConvertFrom-Json)
}

$stamp = Get-TestStamp
$smoke = Read-Local 'test'
if ($smoke.database -cne 'LunaNew' -or $smoke.databaseConnected -isnot [bool] -or -not $smoke.databaseConnected) {
    throw 'MarcTest did not confirm LunaNew connected.'
}
$credential = Import-Clixml -LiteralPath $CredentialFile
if ($credential -isnot [PSCredential]) { throw 'Expected a DPAPI-encrypted PSCredential.' }
try {
    $loginJson = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    $opts = @{ Uri = 'http://127.0.0.1:8080/web/login'; Method = 'Post'; ContentType = 'application/json; charset=utf-8'
        Body = [Text.Encoding]::UTF8.GetBytes($loginJson); UseBasicParsing = $true; TimeoutSec = 20; MaximumRedirection = 0 }
    $login = Invoke-RestMethod @opts
    if ([string]::IsNullOrWhiteSpace($login.token)) { throw 'Login did not produce a token.' }
    $headers['X-Auth-Token'] = $login.token
} catch {
    throw 'MarcTest login failed.'
} finally {
    Remove-Variable -Name credential, loginJson, login, opts -ErrorAction SilentlyContinue
}
function Assert-WritesOff {
    $config = Read-Local 'herstel/config'
    if ($config.writesEnabled -isnot [bool] -or $config.writesEnabled) { throw 'Expected writesEnabled=false.' }
    foreach ($capability in @('herstelRapportWrite', 'herstelRapportStockWrite', 'herstelBonWrite', 'herstelRmaWrite')) {
        if ($config.capabilities.$capability -isnot [bool] -or $config.capabilities.$capability) {
            throw "Expected capability $capability=false."
        }
    }
}

function Read-Metrics {
    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo.FileName = 'C:\Progress\OpenEdge\bin\_progres.exe'
        $process.StartInfo.Arguments = '-b -p "{0}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8' -f $abl
        $process.StartInfo.EnvironmentVariables['DLC'] = 'C:\Progress\OpenEdge'
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
        if (-not $process.Start()) { throw 'Could not start the read-only ABL check.' }
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(60000)) {
            if (-not $process.HasExited) { $process.Kill() }
            throw 'Read-only ABL check timed out; no retry.'
        }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out, $err), 2000)) {
            throw 'Read-only ABL check output did not close.'
        }
        $rows = @($out.Result -split '\r?\n')
        if ($process.ExitCode -ne 0 -or $err.Result.Trim() -or @($rows -ceq 'HERSTEL_READONLY_OK').Count -ne 1) {
            throw "Read-only ABL check failed; no retry. $($err.Result.Trim())"
        }
        $data = @{}
        foreach ($row in $rows) {
            if ($row -cmatch '^(peildatum|F0[23]\.[^=]+)=(.*)$') {
                if ($data.ContainsKey($Matches[1])) { throw 'Duplicate read-only metric.' }
                $data[$Matches[1]] = $Matches[2].Trim()
            }
        }
        return $data
    } finally { $process.Dispose() }
}

Assert-WritesOff
foreach ($path in @('herstel/statussen', 'herstel/bonnen?limit=5', 'herstel/rapporten?limit=5')) {
    $page = Read-Local $path
    if ($page.items -isnot [array]) { throw "Unexpected items for $path." }
    if ($path -like 'herstel/bonnen*' -and @($page.items | Where-Object { $_.stempel -eq 'HERSTELD' }).Count -ne 0) {
        throw 'Default worklist returned a repaired bon.'
    }
    Write-Host ("GET {0}: 200, {1} item(s)." -f $path, $page.items.Count)
}

if ((Get-TestStamp) -cne $stamp) { throw 'Deployment or listener changed before the ABL check.' }
$metrics = Read-Metrics
foreach ($key in @('peildatum', 'F02.totaal', 'F02.Rapnr', 'F03.totaalGeldig', 'F03.Bonnr', 'F03.AfkeurBonnr')) {
    if (-not $metrics.ContainsKey($key)) { throw "Missing metric $key." }
}
$metrics.GetEnumerator() | Sort-Object Name | ForEach-Object { Write-Host "$($_.Key)=$($_.Value)" }
$rapnr = [int]$metrics['F02.Rapnr']
if ($rapnr -gt 0) {
    $before = Read-Local "herstel/rapporten/$rapnr"
    $preview = Read-Local "herstel/rapporten/$rapnr/preview"
    $after = Read-Local "herstel/rapporten/$rapnr"
    if ($preview.rapnr -ne $rapnr -or $before.stempel -cne $after.stempel -or $preview.stempel -cne $before.stempel) {
        throw 'Preview did not match the selected report or the report changed during the check.'
    }
    Write-Host 'GET herstel report and preview: 200, exact report and unchanged status.'
}
$bonnr = [int]$metrics['F03.Bonnr']
if ($bonnr -gt 0) {
    $bon = Read-Local "bon/$bonnr/herstel"
    if ($bon.bonnr -ne $bonnr) { throw 'Unexpected repair order.' }
    Write-Host 'GET bon/herstel: 200, selected bon matched.'
}
$afkeurBonnr = [int]$metrics['F03.AfkeurBonnr']
if ($afkeurBonnr -gt 0) {
    $bon = Read-Local "bon/$afkeurBonnr/herstel"
    $afkeur = Read-Local "bon/$afkeurBonnr/herstel/afkeur"
    if ($afkeur.bonnr -ne $afkeurBonnr -or $afkeur.rapnr -ne $bon.rapnr) { throw 'Afkeur link did not match.' }
    Write-Host 'GET bon/herstel/afkeur: 200, linked afkeur matched.'
}

Assert-WritesOff
Remove-Variable -Name headers -ErrorAction SilentlyContinue
if ((Get-TestStamp) -cne $stamp) { throw 'Deployment or listener changed during the preflight.' }
Write-Host 'MarcTest LunaNew test 4500 preflight completed; writesEnabled=false before and after.'
