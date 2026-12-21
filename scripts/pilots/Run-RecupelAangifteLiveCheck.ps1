param(
    [string]$BackendBranch = 'devin/1797861540-recupel-aangifte',
    [string]$FrontendBranch = 'devin/1797861540-recupel-aangifte',
    [string]$DatumVan = (Get-Date).AddDays(-14).ToString('yyyy-MM-dd'),
    [string]$DatumTot = (Get-Date).ToString('yyyy-MM-dd'),
    [string]$BackendRepo = 'C:\LunaWEB - Workspace\luna_backend',
    [string]$FrontendRepo = 'C:\LunaWEB - Workspace\luna_frontend',
    [string]$CredentialFile = 'C:\Users\Marc\.luna-pilot-cred.xml',
    [string]$OutputDir = "$env:TEMP\recupel-live-proof",
    [int]$NextPort = 3037
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $FrontendRepo)) {
    $candidates = @(
        'C:\LunaWEB - Workspace\luna_frontend',
        'C:\LunaWEB - Workspace\luna-frontend',
        'C:\Users\Marc\luna_frontend',
        'C:\Users\Marc\luna-frontend'
    )
    $found = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($found) { $FrontendRepo = $found }
}
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$workRoot = Join-Path $env:TEMP "recupel-wt-$stamp"
$beWorktree = Join-Path $workRoot 'backend'
$feWorktree = Join-Path $workRoot 'frontend'
$oeTemp = Join-Path $workRoot 'oe-temp'
$backupBuild = Join-Path $workRoot 'main-build-backup'
$prodBuild = Join-Path $BackendRepo 'build'
$restartScript = Join-Path $beWorktree 'scripts\RestartMarcDev.ps1'

New-Item -ItemType Directory -Path $workRoot, $oeTemp, $OutputDir -Force | Out-Null

$v12Json = Join-Path $OutputDir 'recupel-v12-baseline.json'
$apiJson = Join-Path $OutputDir 'recupel-pasoe-response.json'
$screenshotPng = Join-Path $OutputDir 'recupel-aangifte-live.png'
$token = $null
$nextProc = $null
$deployedTemp = $false

try {
    Write-Output "1/7 Preparing worktrees for $BackendBranch and $FrontendBranch..."
    git -C $BackendRepo fetch origin $BackendBranch
    git -C $BackendRepo worktree add --detach $beWorktree "origin/$BackendBranch"
    git -C $FrontendRepo fetch origin $FrontendBranch
    git -C $FrontendRepo worktree add --detach $feWorktree "origin/$FrontendBranch"

    Write-Output "2/7 Compiling backend in worktree (LunaNew test port 4500)..."
    & (Join-Path $beWorktree 'scripts\compile.ps1') -TempDirectory $oeTemp

    Write-Output "3/7 Backing up main build and deploying temporary branch build to MarcTest (:8080)..."
    Copy-Item -LiteralPath $prodBuild -Destination $backupBuild -Recurse
    & $restartScript -BuildPath (Join-Path $beWorktree 'build')
    $deployedTemp = $true

    Write-Output "4/7 Running V12 comparison script for $DatumVan .. $DatumTot (LunaNew -S 4500)..."
    $progres = 'C:\Progress\OpenEdge\bin\_progres.exe'
    $pilotFile = Join-Path $beWorktree 'scripts\pilots\52-9-recupel-aangifte-v12.p'
    & $progres -b -T $oeTemp -p $pilotFile -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8 -param "$DatumVan|$DatumTot|$v12Json"
    if ($LASTEXITCODE -ne 0) { throw "V12 pilot failed (exit $LASTEXITCODE)." }
    $v12 = Get-Content -LiteralPath $v12Json -Raw -Encoding UTF8 | ConvertFrom-Json

    Write-Output "5/7 Logging in (read-only) and fetching PASOE /web/rapportage/recupel-aangifte..."
    $cred = Import-Clixml -Path $CredentialFile
    $loginBody = @{ kode = $cred.UserName; password = $cred.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    $loginResp = Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8080/web/login' -ContentType 'application/json' -Body $loginBody
    $token = $loginResp.token
    if (-not $token) { throw 'Login returned no token.' }

    $headers = @{ 'X-Auth-Token' = $token }
    $uri = "http://127.0.0.1:8080/web/rapportage/recupel-aangifte?datumVan=$DatumVan&datumTot=$DatumTot"
    $apiResp = Invoke-RestMethod -Method Get -Uri $uri -Headers $headers
    $apiResp | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $apiJson -Encoding UTF8

    if ($apiResp.exactTotaal) {
        if ($apiResp.storten.totaal.regels -ne $v12.storten.regels -or
            $apiResp.storten.totaal.recupel -ne $v12.storten.recupel -or
            $apiResp.vorderen.totaal.regels -ne $v12.vorderen.regels -or
            $apiResp.vorderen.totaal.recupel -ne $v12.vorderen.recupel -or
            $apiResp.nettoTeStorten -ne $v12.nettoTeStorten) {
            throw "Mismatch between PASOE and V12 totals! See $v12Json and $apiJson."
        }
        Write-Output "Exact parity OK: storten=$($apiResp.storten.totaal.regels) ($($apiResp.storten.totaal.recupel)), vorderen=$($apiResp.vorderen.totaal.regels) ($($apiResp.vorderen.totaal.recupel)), netto=$($apiResp.nettoTeStorten)."
    } else {
        Write-Output "Blocking response verified ($($apiResp.waarschuwingen.Count) warning(s)): $($apiResp.waarschuwingen[0])"
        Write-Output "V12 diagnostics: missingVoorzetsel=$($v12.missingVoorzetsel), missingArtikel=$($v12.missingArtikel), creditnotaRegels=$($v12.creditnotaRegels)."
    }

    Write-Output "6/7 Capturing browser screenshot via Next.js (: $NextPort)..."
    $nodeModulesSrc = Join-Path $FrontendRepo 'node_modules'
    $nodeModulesDst = Join-Path $feWorktree 'node_modules'
    if ((Test-Path $nodeModulesSrc) -and -not (Test-Path $nodeModulesDst)) {
        New-Item -ItemType Junction -Path $nodeModulesDst -Target $nodeModulesSrc | Out-Null
    }
    $env:API_BASE_URL = 'http://127.0.0.1:8080/web'
    $env:LUNA_TEST_TOKEN = $token
    $nextProc = Start-Process -FilePath 'cmd.exe' -ArgumentList "/c npx next dev --webpack -p $NextPort" -WorkingDirectory $feWorktree -PassThru -WindowStyle Hidden
    $deadline = (Get-Date).AddSeconds(60)
    $ready = $false
    while ((Get-Date) -lt $deadline) {
        try {
            $probe = Invoke-WebRequest -Uri "http://127.0.0.1:$NextPort/rapportage/recupel-aangifte" -UseBasicParsing -TimeoutSec 5
            if ($probe.StatusCode -eq 200) { $ready = $true; break }
        } catch { }
        Start-Sleep -Milliseconds 500
    }
    if (-not $ready) { throw "Next.js did not become ready on port $NextPort." }

    $chrome = @('C:\Program Files\Google\Chrome\Application\chrome.exe', 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe') | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $chrome) { throw 'Chrome/Edge not found on LH-BART.' }
    & node (Join-Path $feWorktree 'docs\recupel-aangifte-screenshot.mjs') $chrome "http://127.0.0.1:$NextPort" $v12Json $screenshotPng
    if ($LASTEXITCODE -ne 0) { throw "Browser proof failed (exit $LASTEXITCODE)." }
    Write-Output "7/7 Browser proof saved to $screenshotPng."
} finally {
    $env:LUNA_TEST_TOKEN = ''
    if ($nextProc -and -not $nextProc.HasExited) {
        taskkill /PID $nextProc.Id /T /F | Out-Null
    }
    if ($token) {
        try {
            Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8080/web/logout' -Headers @{ 'X-Auth-Token' = $token } | Out-Null
            Write-Output 'Logged out cleanly.'
        } catch {
            Write-Warning "Logout failed: $_"
        }
    }
    if ($deployedTemp -and (Test-Path -LiteralPath $backupBuild)) {
        Write-Output 'Restoring original main build to MarcTest (:8080)...'
        & $restartScript -BuildPath $backupBuild
        $testResp = Invoke-RestMethod -Method Get -Uri 'http://127.0.0.1:8080/web/test'
        if (-not $testResp.databaseConnected) { throw 'Restored MarcTest /web/test did not report databaseConnected=true.' }
        Write-Output 'MarcTest restored to main and verified databaseConnected=true.'
    }
    git -C $BackendRepo worktree remove --force $beWorktree 2>$null
    git -C $FrontendRepo worktree remove --force $feWorktree 2>$null
    Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue
}
