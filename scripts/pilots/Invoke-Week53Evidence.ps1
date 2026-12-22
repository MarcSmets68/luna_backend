#requires -Version 5.1
param(
    [Parameter(Mandatory)][ValidateSet('Shots','Bruno')][string]$Mode,
    [string]$ReferenceDir,
    [string]$Root = 'C:\Users\Marc\week53',
    [string]$CredentialPath = 'C:\Users\Marc\.luna-pilot-cred.xml',
    [string]$Chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe',
    [string]$ActionArticle,
    [decimal]$ActionPrice
)
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path -LiteralPath $Root).ProviderPath
$state = Get-Content -LiteralPath (Join-Path $Root 'window-state.json') -Raw | ConvertFrom-Json
$baseUrl = 'http://localhost:8080'
$test = Invoke-RestMethod "$baseUrl/web/test" -TimeoutSec 10 -MaximumRedirection 0
if ($test.database -cne 'LunaNew' -or $test.databaseConnected -isnot [bool] -or -not $test.databaseConnected) {
    throw 'MarcTest did not confirm LunaNew databaseConnected=true.'
}
$credential = Import-Clixml -LiteralPath $CredentialPath
if ($credential -isnot [pscredential]) { throw 'Expected a pilot PSCredential exported by this Windows user.' }
$login = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
if ($Mode -eq 'Shots') {
    if (-not $ReferenceDir) { throw 'Pass -ReferenceDir pointing at the extracted 2729f1f run directory.' }
    $references = (Resolve-Path -LiteralPath $ReferenceDir).ProviderPath
    $shots = Join-Path $state.Run 'shots'
    $node = (Get-Command node.exe -CommandType Application).Source
    if ([int]((& $node --version).TrimStart('v').Split('.')[0]) -lt 22) { throw 'Node 22+ is required for CDP WebSocket.' }
    if (-not (Test-Path -LiteralPath $Chrome -PathType Leaf)) { throw "Chrome not found: $Chrome" }
    $prior = $OutputEncoding
    try {
        $OutputEncoding = [Text.UTF8Encoding]::new($false)
        $login | & $node (Join-Path $PSScriptRoot 'week53-shots.mjs') $references $shots $Chrome
        $result = $LASTEXITCODE
    } finally {
        $OutputEncoding = $prior
        $login = $null
    }
    if ($result -ne 0) { throw "Browser evidence incomplete or different; see $shots\values.csv." }
    "Browser evidence: $shots"
    return
}

if ([bool]$ActionArticle -ne ($ActionPrice -gt 0)) { throw 'Supply both ActionArticle and a positive ActionPrice for a prepared TEST action.' }
$source = Join-Path $state.Run 'merged\bruno'
$safeCollection = Join-Path $state.Run ("bruno-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $PID)
$safePricing = Join-Path $safeCollection 'Pricing'
New-Item -ItemType Directory -Path $safePricing -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $source 'bruno.json') -Destination $safeCollection
Copy-Item -LiteralPath (Join-Path $source 'Pricing\folder.bru') -Destination $safePricing
$requests = @(Get-ChildItem -LiteralPath (Join-Path $source 'Pricing') -Filter '*.bru' -File)
if (-not $requests -or $requests.Name -notcontains 'FormulierDerdeBtwKode.bru') { throw 'Pricing collection incomplete.' }
foreach ($file in $requests) {
    if ($file.Name -eq 'folder.bru') { continue }
    if ($file.Name -eq 'FormulierActieprijs.bru' -and -not $ActionArticle) {
        'WEEK53_ACTION_GAP: skipped FormulierActieprijs.bru; no active TEST fixture supplied.'
        continue
    }
    $body = Get-Content -LiteralPath $file.FullName -Raw
    if ($body -notmatch '(?m)^\s*url:\s*\{\{baseUrl\}\}/web/pricing/(?:bereken|formulier)\s*$') {
        throw "Unexpected endpoint in Pricing collection: $($file.Name)"
    }
    Copy-Item -LiteralPath $file.FullName -Destination $safePricing
}
$npx = (Get-Command npx.cmd -CommandType Application).Source
$report = Join-Path $safeCollection 'results.json'
$arguments = @('--yes', '@usebruno/cli@4.4.0', 'run', 'Pricing', '--noproxy', '--reporter-json', $report,
    '--reporter-skip-all-headers', '--reporter-skip-body', '--env-var', "baseUrl=$baseUrl",
    '--env-var', 'authToken={{process.env.LUNA_WEEK53_BRUNO_TOKEN}}')
if ($ActionArticle) {
    $arguments += @('--env-var', "actieArtNr=$ActionArticle", '--env-var', ('actiePrijs=' + $ActionPrice.ToString([Globalization.CultureInfo]::InvariantCulture)))
}
$token = $null
$previousToken = $env:LUNA_WEEK53_BRUNO_TOKEN
Push-Location $safeCollection
try {
    try {
        $session = Invoke-RestMethod "$baseUrl/web/login" -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($login)) `
            -ContentType 'application/json; charset=utf-8' -TimeoutSec 15 -MaximumRedirection 0
    } catch { throw 'MarcTest Bruno login failed.' }
    $login = $null
    $token = $session.token
    if (-not $token) { throw 'MarcTest Bruno login returned no token.' }
    $env:LUNA_WEEK53_BRUNO_TOKEN = $token
    & {
        $ErrorActionPreference = 'Continue'
        & $npx @arguments *> $null
    }
    $result = $LASTEXITCODE
    if (-not (Test-Path -LiteralPath $report -PathType Leaf)) { throw "Bruno emitted no report (exit $result)." }
    $raw = Get-Content -LiteralPath $report -Raw -Encoding UTF8
    if ($raw.Contains($token)) {
        Remove-Item -LiteralPath $report
        throw 'Bruno emitted the token; the report was removed.'
    }
    $results = @((ConvertFrom-Json -InputObject $raw) | ForEach-Object { $_.results })
    $third = @($results | Where-Object { $_.test.filename -match '(^|[\\/])FormulierDerdeBtwKode\.bru$' })
    if ($third.Count -ne 1 -or $third[0].response.status -ne 400 -or $third[0].status -ne 'pass') {
        throw "Third VAT request did not pass with HTTP 400; see $report."
    }
    'FormulierDerdeBtwKode: HTTP 400 (expected)'
    if ($result -ne 0) { throw "Pricing Bruno suite exited $result; see $report." }
    "Pricing Bruno report: $report"
} finally {
    $env:LUNA_WEEK53_BRUNO_TOKEN = $previousToken
    Pop-Location
    if ($token) {
        try {
            Invoke-RestMethod "$baseUrl/web/logout" -Method Post -Headers @{ 'X-Auth-Token' = $token } `
                -TimeoutSec 15 -MaximumRedirection 0 | Out-Null
            'MarcTest logout OK'
        } catch { throw 'MarcTest Bruno logout failed.' }
    }
}
