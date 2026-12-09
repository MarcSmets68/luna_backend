#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Preflight')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Preflight')]
    [Parameter(Mandatory, ParameterSetName = 'Write')][ValidateRange(1, 2147483647)][int]$Paknr,
    [Parameter(Mandatory, ParameterSetName = 'Write')][switch]$RunApprovedWrite,
    [Parameter(Mandatory, ParameterSetName = 'CheckDisabled')][switch]$CheckWritesDisabled,
    [Parameter(Mandatory, ParameterSetName = 'Write')]
    [Parameter(Mandatory, ParameterSetName = 'CheckDisabled')][string]$CredentialFile,
    [Parameter(Mandatory, ParameterSetName = 'Write')][string]$Approval
)

$ErrorActionPreference = 'Stop'
$instance = 'C:\OpenEdge\MarcOepas'
$backend = 'C:\LunaWEB - Workspace\luna_backend'
$runnerEnv = 'C:\actions-runner\_work\luna_backend\luna_backend\scripts\luna-env.local'
$properties = Join-Path $instance 'conf\openedge.properties'
$base = 'http://127.0.0.1:8080/web'
$exe = 'C:\Progress\OpenEdge\bin\_progres.exe'
$snapshot = Join-Path $PSScriptRoot '3b-factuur-snapshot.p'

function Get-DeploymentStamp {
    $files = @($properties,
        (Join-Path $backend 'build\Luna\Web\FactuurHandler.r'),
        (Join-Path $backend 'build\Luna\BusinessLogic\PakbonFactuurBE.r'))
    $pids = @(Get-NetTCPConnection -State Listen -LocalPort 8080 | Select-Object -ExpandProperty OwningProcess -Unique)
    if ($pids.Count -ne 1) { throw 'Expected exactly one local MarcTest listener.' }
    return "$($pids[0])/" + ((Get-FileHash -LiteralPath $files -Algorithm SHA256 | ForEach-Object { $_.Hash }) -join ':')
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
    if ($starts.Count -ne 1 -or $starts[0] -match '\\\s*$') { throw 'Expected one uncontinued agentStartupParam.' }
    $options = @([regex]::Matches($starts[0], '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
    foreach ($entry in @(@{ Key = '-db'; Value = 'LunaNew' }, @{ Key = '-H'; Value = 'lhdc01' }, @{ Key = '-S'; Value = '4500' })) {
        $offset = [array]::IndexOf($options, $entry.Key)
        if ($offset -lt 0 -or $offset + 1 -ge $options.Count -or
            @($options -ieq $entry.Key).Count -ne 1 -or $options[$offset + 1] -ne $entry.Value) {
            throw 'MarcTest is not pinned to LunaNew at lhdc01:4500.'
        }
    }
    if ($options -match '^-(?:S\d|db\S|pf\S)' -or $options -contains '3500') { throw 'Unexpected connection option.' }
    $pf = [array]::IndexOf($options, '-pf')
    if ($pf -ge 0) {
        $localPf = Join-Path $instance 'conf\openedge.pf'
        if ($pf + 1 -ge $options.Count -or @($options -ieq '-pf').Count -ne 1 -or
            @('${catalina.base}/conf/openedge.pf', $localPf.Replace('\', '/')) -notcontains $options[$pf + 1].Replace('\', '/')) {
            throw 'Unexpected MarcTest parameter file.'
        }
        $params = (Get-Content -LiteralPath $localPf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
        if ($params -match '(?:^|[\s"])(?:-S(?:[\s"]|\d|$)|-(?:H|db|pf)(?:[\s"]|$))' -or $params -match '(?:^|\s)3500(?:\s|$)') {
            throw 'Unexpected connection option in openedge.pf.'
        }
    }
    if ($propaths.Count -ne 1 -or (($propaths[0] -split ',')[0].Trim().Trim('"').Replace('/', '\').TrimEnd('\')) -ne (Join-Path $backend 'build')) {
        throw 'MarcTest PROPATH does not start with the deployed build.'
    }
}

function Read-Snapshot {
    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo.FileName = $exe
        $process.StartInfo.Arguments = "-b -p `"$snapshot`" -param $Paknr -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8"
        $process.StartInfo.WorkingDirectory = $PSScriptRoot
        $process.StartInfo.EnvironmentVariables['DLC'] = 'C:\Progress\OpenEdge'
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
        $process.StartInfo.StandardErrorEncoding = [Text.Encoding]::UTF8
        if (-not $process.Start()) { throw 'Read-only snapshot could not start.' }
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(45000)) {
            try { if (-not $process.HasExited) { $process.Kill() } } catch {}
            throw 'Read-only snapshot timed out. Do not retry after a POST.'
        }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out, $err), 2000) -or
            $process.ExitCode -ne 0 -or $err.Result.Trim()) { throw 'Snapshot failed. Do not retry after a POST.' }
        $data = @{}
        foreach ($row in ($out.Result -split '\r?\n')) {
            if ($row -match '^([A-Za-z0-9.]+)=(.*)$') {
                if ($data.ContainsKey($Matches[1])) { throw 'Unexpected duplicate snapshot key.' }
                $data[$Matches[1]] = $Matches[2].Trim()
            }
        }
        return $data
    } finally {
        $process.Dispose()
    }
}

function Invoke-PilotHttp([string]$Method, [string]$Path, [hashtable]$Headers, [string]$Body, [int]$ExpectedErrorStatus = 0) {
    $request = @{ Method = $Method; Uri = "$base/$Path"; Headers = $Headers; UseBasicParsing = $true
        MaximumRedirection = 0; TimeoutSec = 20; DisableKeepAlive = $true }
    if ($PSBoundParameters.ContainsKey('Body')) {
        $request.ContentType = 'application/json; charset=utf-8'
        $request.Body = [Text.Encoding]::UTF8.GetBytes($Body)
    }
    try {
        $response = Invoke-WebRequest @request
    } catch {
        if ($ExpectedErrorStatus -and $_.Exception.Response -and
            [int]$_.Exception.Response.StatusCode -eq $ExpectedErrorStatus) { return }
        throw "$Method $Path did not return a usable response. Do not repeat a write."
    }
    if ($ExpectedErrorStatus) {
        throw "$Method $Path returned HTTP $($response.StatusCode); expected HTTP $ExpectedErrorStatus."
    }
    return $response.Content | ConvertFrom-Json
}

Assert-TestConfig
if (-not $CheckWritesDisabled) {
    $before = Read-Snapshot
    if ($before.gate -cne 'F01') { throw 'Pakbon is not the supported F01 fixture. Nothing was written.' }
    $expected = "APPROVE 3B-2 F01 PAKBON $Paknr KLANT $($before.klnr) REGELS $($before['lijn.1'])=$($before['rest.1']),$($before['lijn.2'])=$($before['rest.2'])"
    Write-Host "Preflight passed: $expected"
    if (-not $RunApprovedWrite) { return }
    if ($Approval -cne $expected) { throw 'Exact document approval does not match. Nothing was written.' }
}
if (Test-Path -LiteralPath $runnerEnv) { throw 'Unexpected runner-local environment file. Nothing was written.' }

$stamp = Get-DeploymentStamp
$smoke = Invoke-PilotHttp -Method Get -Path 'test' -Headers @{}
if ($smoke.database -cne 'LunaNew' -or $smoke.databaseConnected -isnot [bool] -or -not $smoke.databaseConnected) {
    throw 'MarcTest did not confirm the LunaNew database connection.'
}
$credential = Import-Clixml -LiteralPath $CredentialFile
if ($credential -isnot [PSCredential] -or $credential.Password.Length -eq 0) { throw 'A non-empty PSCredential is required.' }
$pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($credential.Password)
try {
    $loginBody = @{ kode = $credential.UserName; password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer) } | ConvertTo-Json -Compress
    $login = Invoke-PilotHttp -Method Post -Path 'login' -Headers @{} -Body $loginBody
    if ([string]::IsNullOrWhiteSpace($login.token)) { throw 'MarcTest login returned no token.' }
    $auth = @{ 'X-Auth-Token' = $login.token; Accept = 'application/json' }
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    $credential.Password.Dispose()
    Remove-Variable -Name credential, loginBody, login, pointer -ErrorAction SilentlyContinue
}

$config = Invoke-PilotHttp -Method Get -Path 'factuur/pakbon/config' -Headers $auth
if ($CheckWritesDisabled) {
    if ($config.writesEnabled -isnot [bool] -or $config.writesEnabled) {
        throw '3B must be disabled on the deployed pilot branch before checking HTTP 403.'
    }
    Assert-TestConfig
    if ((Get-DeploymentStamp) -cne $stamp) { throw 'Deployment changed; no probe was sent.' }
    Invoke-PilotHttp -Method Post -Path 'factuur/pakbon/factuur' -Headers $auth -Body '{"regels":[]}' -ExpectedErrorStatus 403
    Write-Host '3B writes disabled: invoice POST without source lines returned HTTP 403.'
    return
}
if ($config.writesEnabled -isnot [bool] -or -not $config.writesEnabled) { throw '3B writes are not enabled; this script never restarts MarcTest.' }
$recheck = Read-Snapshot
foreach ($key in $before.Keys) {
    if ($recheck[$key] -cne $before[$key]) { throw "Snapshot changed at $key; nothing was written." }
}
Assert-TestConfig
if ((Get-DeploymentStamp) -cne $stamp) { throw 'Deployment changed; nothing was written.' }

$lines = @(1..2 | ForEach-Object {
    @{ paknr = $Paknr; lijnnr = [int]$before["lijn.$_"]; restant = [int]$before["rest.$_"]; aantal = [int]$before["rest.$_"] }
})
$payload = @{ klnr = [int]$before.klnr; verwerken = $true; regels = $lines } | ConvertTo-Json -Depth 4 -Compress
$result = Invoke-PilotHttp -Method Post -Path 'factuur/pakbon/factuur' -Headers $auth -Body $payload
Write-Host "POST returned factuurnummer $($result.facnr), status $($result.stempel). Do not repeat."
$after = Read-Snapshot
if ($after.gate -cne 'AFTER' -or $after['pak.status'] -cne 'D' -or [int]$after['pak.facnr'] -ne $result.facnr -or
    $result.stempel -cne 'V' -or $after['fac.status'] -cne 'V' -or $after['bel.klant'] -ne $before.klnr -or
    $after['fac.bedrag'] -cne $after['betaal.saldo']) { throw 'Invoice, packing slip or payment row did not match F01. Do not repeat.' }
foreach ($i in 1..2) {
    if ($after["rest.$i"] -notmatch '^0([,.]0+)?$' -or $after["fac.lijn.$i"] -ne $before["lijn.$i"] -or
        $after["fac.aantal.$i"] -ne $before["rest.$i"] -or [int]$after["order.facnr.$i"] -ne $result.facnr) {
        throw "Source links or remaining quantity differ on line $i. Do not repeat."
    }
}
foreach ($key in $before.Keys | Where-Object { $_ -match '^(order\.(status|open|reserv)\.|artikel\.|klant\.)' }) {
    if ($after[$key] -cne $before[$key]) { throw "Unexpected change at $key. Do not repeat." }
}
Write-Host "F01 verified: factuur $($result.facnr) V, pakbon $Paknr D, two linked P faclijnen with approved quantities, payable balance and customer bellijst; sampled order/stock fields unchanged."
