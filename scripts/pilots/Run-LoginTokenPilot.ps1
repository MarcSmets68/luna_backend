#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Live')]
param(
    [Parameter(Mandatory)][string]$CredentialFile,
    [ValidateRange(1, 250)][int]$SequentialCount = 50,
    [ValidateRange(2, 32)][int]$ConcurrentCount = 10
)

$ErrorActionPreference = 'Stop'
if ($env:COMPUTERNAME -ine 'LH-BART') { throw 'Run on LH-BART against MarcTest/4500.' }

$base = 'http://127.0.0.1:8080/web'
$conf = 'C:\OpenEdge\MarcOepas\conf'
$properties = [IO.File]::ReadAllText((Join-Path $conf 'openedge.properties'))
$session = [regex]::Matches($properties, '(?im)^\[AppServer\.SessMgr\.MarcTest\][ \t]*\r?\n(?:(?!\[)[^\r\n]*\r?\n)*?^[ \t]*agentStartupParam[ \t]*=[ \t]*([^\r\n]+)')
if ($session.Count -ne 1 -or $session[0].Groups[1].Value -match '\\\s*$') {
    throw 'Expected one uncontinued MarcTest agentStartupParam.'
}
$options = @([regex]::Matches($session[0].Groups[1].Value, '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
foreach ($option in @(@{ Key = '-db'; Value = 'LunaNew' }, @{ Key = '-H'; Value = 'lhdc01' }, @{ Key = '-S'; Value = '4500' })) {
    $index = [array]::IndexOf($options, $option.Key)
    if ($index -lt 0 -or $index + 1 -ge $options.Count -or @($options -ieq $option.Key).Count -ne 1 -or
        $options[$index + 1] -ine $option.Value) {
        throw 'MarcTest must explicitly connect to LunaNew at lhdc01:4500.'
    }
}
if ($options -cmatch '^-(?:S\S|db\S|pf\S|H\S)' -or $options -contains '3500') {
    throw 'Unexpected MarcTest connection options.'
}
$pfIndex = [array]::IndexOf($options, '-pf')
if ($pfIndex -ge 0) {
    $pf = Join-Path $conf 'openedge.pf'
    $expectedPf = '$' + '{catalina.base}/conf/openedge.pf'
    if ($pfIndex + 1 -ge $options.Count -or @($options -ieq '-pf').Count -ne 1 -or
        @($expectedPf, $pf.Replace('\', '/')) -notcontains $options[$pfIndex + 1].Replace('\', '/')) {
        throw 'Unexpected MarcTest parameter file.'
    }
    $parameters = (Get-Content -LiteralPath $pf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
    if ($parameters -cmatch '(?:^|[\s"])-(?:S|H|db|pf)' -or $parameters -match '(?:^|\s)3500(?:\s|$)') {
        throw 'Unexpected database options in openedge.pf.'
    }
}

$deadline = [DateTime]::UtcNow.AddSeconds(60)
do {
    $ready = $false
    try {
        $health = Invoke-RestMethod -Uri "$base/test" -TimeoutSec 5 -MaximumRedirection 0
        $ready = $health.database -ceq 'LunaNew' -and $health.databaseConnected -is [bool] -and $health.databaseConnected
    } catch {}
    if (-not $ready) { Start-Sleep -Seconds 2 }
} until ($ready -or [DateTime]::UtcNow -ge $deadline)
if (-not $ready) { throw 'GET /web/test did not confirm LunaNew databaseConnected=true.' }
Write-Output 'MarcTest/4500 ready: LunaNew databaseConnected=true.'

try { $credential = Import-Clixml -LiteralPath $CredentialFile }
catch { throw 'Could not import the DPAPI-encrypted pilot credential.' }
if ($credential -isnot [PSCredential]) { throw 'CredentialFile must contain a PSCredential.' }

Add-Type -AssemblyName System.Net.Http
$handler = [Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $false
$handler.UseProxy = $false
$handler.UseCookies = $false
$handler.MaxConnectionsPerServer = $ConcurrentCount
$client = [Net.Http.HttpClient]::new($handler)
$client.Timeout = [TimeSpan]::FromSeconds(30)
$tokens = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$failures = [Collections.Generic.List[string]]::new()

function Start-Login([int]$Number) {
    $content = [Net.Http.StringContent]::new($body, [Text.Encoding]::UTF8, 'application/json')
    try { @{ Number = $Number; Content = $content; Pending = $client.PostAsync("$base/login", $content) } }
    catch {
        $content.Dispose()
        $failures.Add("Login $($Number): request could not start.")
    }
}

function Receive-Login($Request) {
    if ($null -eq $Request) { return }
    $response = $null
    $number = $Request.Number
    try {
        $response = $Request.Pending.GetAwaiter().GetResult()
        $json = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        if ([int]$response.StatusCode -ne 200) {
            $status = "Login $($number): HTTP $([int]$response.StatusCode)."
            if ([int]$response.StatusCode -eq 500 -and $json.Contains('Kon geen unieke sessietoken genereren')) {
                $status += ' Kon geen unieke sessietoken genereren.'
            }
            $failures.Add($status)
            return
        }
        $login = $json | ConvertFrom-Json
        $token = $login.token
        if ($token -isnot [string] -or [string]::IsNullOrWhiteSpace($token)) {
            $failures.Add("Login $($number): missing token.")
            return
        }
        if (-not $tokens.Add($token)) { $failures.Add("Login $($number): duplicate token.") }
        if ($token -cnotmatch '\A[0-9a-f]{44}\z') { $failures.Add("Login $($number): invalid token format.") }
        if ($login.kode -ine $credential.UserName) { $failures.Add("Login $($number): unexpected account.") }
    } catch {
        $failures.Add("Login $($number): request or JSON response failed.")
    } finally {
        if ($null -ne $response) { $response.Dispose() }
        $Request.Content.Dispose()
    }
}

$loggedOut = 0
try {
    $body = @{
        kode = $credential.UserName
        password = $credential.GetNetworkCredential().Password
    } | ConvertTo-Json -Compress
    for ($i = 1; $i -le $SequentialCount; $i++) { Receive-Login (Start-Login $i) }
    $requests = @(
        for ($i = 1; $i -le $ConcurrentCount; $i++) { Start-Login ($SequentialCount + $i) }
    )
    foreach ($request in $requests) { Receive-Login $request }
} finally {
    foreach ($token in $tokens) {
        $response = $null
        $logout = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Post, "$base/logout")
        try {
            $logout.Headers.Add('X-Auth-Token', $token)
            $response = $client.SendAsync($logout).GetAwaiter().GetResult()
            if ([int]$response.StatusCode -eq 200) { $loggedOut++ }
            else { $failures.Add("Logout: HTTP $([int]$response.StatusCode).") }
        } catch {
            $failures.Add('Logout: request failed.')
        } finally {
            if ($null -ne $response) { $response.Dispose() }
            $logout.Dispose()
        }
    }
    $client.Dispose()
}

Write-Output "MarcTest: $($tokens.Count) distinct tokens; $loggedOut logouts returned HTTP 200."
if ($failures.Count -ne 0) { throw ($failures -join ' ') }
Write-Output "PASS: $SequentialCount sequential and $ConcurrentCount concurrent logins all returned HTTP 200 with distinct 44-character lowercase hex tokens."
