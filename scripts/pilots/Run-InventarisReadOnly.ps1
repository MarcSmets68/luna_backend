#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$CredentialFile,
    [Parameter(Mandatory)][ValidateLength(1, 100)][string]$Artnr,
    [ValidateLength(1, 100)][string]$Scan,
    [ValidateLength(1, 100)][string]$Groep = 'NOMA'
)

$ErrorActionPreference = 'Stop'
$instance = 'C:\OpenEdge\MarcOepas'
$properties = Join-Path $instance 'conf\openedge.properties'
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
    $files = @($properties, (Join-Path $build 'Luna\Web\InventarisHandler.r'),
        (Join-Path $build 'Luna\BusinessLogic\InventarisBE.r'))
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

$config = Read-Local 'inventaris/config'
if ($config.writesEnabled -isnot [bool] -or $config.writesEnabled) { throw 'Expected writesEnabled=false.' }
$item = Read-Local "inventaris/artikel?artnr=$([uri]::EscapeDataString($Artnr))"
if ($item.artnr -ine $Artnr -or $item.version -notmatch '^[0-9A-Fa-f]{40}$') { throw 'Unexpected article response.' }
if ($Scan) {
    $scanItem = Read-Local "inventaris/artikel?scan=$([uri]::EscapeDataString($Scan))"
    if ($scanItem.artnr -ine $Artnr) { throw 'Scan did not resolve to the selected article.' }
    Write-Host 'GET inventaris/artikel (scan): 200, selected SKU matched.'
}
$group = [uri]::EscapeDataString($Groep)
foreach ($path in @("inventaris/vergelijking?groep=$group&aantalPerc=0&waardePerc=0",
    "inventaris/lijst?groep=$group&mode=stock", "inventaris/lijst?groep=$group&mode=winkel")) {
    $result = Read-Local $path
    if ($result.items -isnot [array] -or $result.nextAfter -isnot [string]) { throw "Unexpected page response for $path." }
    Write-Host "GET ${path}: 200, $($result.items.Count) item(s)."
}
$config = Read-Local 'inventaris/config'
if ($config.writesEnabled -isnot [bool] -or $config.writesEnabled -or (Get-TestStamp) -cne $stamp) {
    throw 'Deployment, listener or write flag changed during preflight.'
}
Write-Host 'MarcTest LunaNew test 4500: connected; GET inventaris/artikel: 200; writesEnabled=false before and after.'
