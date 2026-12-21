param(
    [string]$BackendBranch = 'devin/1797863786-kantoorplanning-week3',
    [string]$FrontendBranch = 'devin/1797863786-kantoorplanning-week3',
    [string]$DatumVan = (Get-Date).AddDays(-14).ToString('yyyy-MM-dd'),
    [string]$DatumTot = (Get-Date).AddDays(42).ToString('yyyy-MM-dd'),
    [string]$BackendRepo = 'C:\LunaWEB - Workspace\luna_backend',
    [string]$FrontendRepo = 'C:\LunaWEB - Workspace\luna_frontend',
    [string]$CredentialFile = 'C:\Users\Marc\.luna-pilot-cred.xml',
    [string]$OutputDir = "$env:TEMP\kantoorplanning-live-proof",
    [int]$NextPort = 3038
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
$workRoot = Join-Path $env:TEMP "kantoorplanning-wt-$stamp"
$beWorktree = Join-Path $workRoot 'backend'
$feWorktree = Join-Path $workRoot 'frontend'
$oeTemp = Join-Path $workRoot 'oe-temp'
$backupBuild = Join-Path $workRoot 'main-build-backup'
$prodBuild = 'C:\LunaWEB - Workspace\luna_backend\build'
$restartScript = Join-Path $beWorktree 'scripts\RestartMarcDev.ps1'

New-Item -ItemType Directory -Path $workRoot, $oeTemp, $OutputDir -Force | Out-Null

$v12Json = Join-Path $OutputDir 'kantoorplanning-v12-baseline.json'
$apiJson = Join-Path $OutputDir 'kantoorplanning-pasoe-response.json'
$summaryJson = Join-Path $OutputDir 'kantoorplanning-parity-summary.json'
$token = $null
$nextProc = $null
$deployedTemp = $false

function Get-IsoWeekKey([string]$IsoDate) {
    $dt = [datetime]::ParseExact($IsoDate, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
    $dayOfWeek = [int]$dt.DayOfWeek
    if ($dayOfWeek -eq 0) { $dayOfWeek = 7 }
    $thursday = $dt.AddDays(4 - $dayOfWeek)
    $jan1 = New-Object datetime ($thursday.Year, 1, 1)
    $week = [int][math]::Floor(($thursday.DayOfYear - 1) / 7) + 1
    return ('{0}-W{1:D2}' -f $thursday.Year, $week)
}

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
    $pilotFile = Join-Path $beWorktree 'scripts\pilots\3-kantoorplanning-v12.p'
    & $progres -b -T $oeTemp -p $pilotFile -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8 -param "$DatumVan|$DatumTot|$v12Json"
    if ($LASTEXITCODE -ne 0) { throw "V12 pilot failed (exit $LASTEXITCODE)." }
    $v12 = Get-Content -LiteralPath $v12Json -Raw -Encoding UTF8 | ConvertFrom-Json

    Write-Output "5/7 Logging in (read-only) and fetching PASOE /web/rapportage/kantoorplanning..."
    $cred = Import-Clixml -Path $CredentialFile
    $loginBody = @{ kode = $cred.UserName; password = $cred.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    $loginResp = Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8080/web/login' -ContentType 'application/json' -Body $loginBody
    $token = $loginResp.token
    if (-not $token) { throw 'Login returned no token.' }

    $headers = @{ 'X-Auth-Token' = $token }
    $uri = "http://127.0.0.1:8080/web/rapportage/kantoorplanning?datumVan=$DatumVan&datumTot=$DatumTot"
    $apiResp = Invoke-RestMethod -Method Get -Uri $uri -Headers $headers -TimeoutSec 120
    $apiResp | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $apiJson -Encoding UTF8

    $apiKeys = @{
        klantorders = @($apiResp.klantorders | ForEach-Object {
            $g = if ($_.groepnr) { $_.groepnr } else { '' }
            "klantorder|$($_.bonnr)|$g|$($_.datumSoort)|$($_.datum)"
        }) | Sort-Object
        inkoop = @($apiResp.inkoop | ForEach-Object {
            "inkoop|$($_.ordnr)|$($_.lijnnr)|$($_.datum)"
        }) | Sort-Object
        productie = @($apiResp.productie | ForEach-Object {
            "productie|$($_.bonnr)|$($_.lijnnr)|$($_.datum)"
        }) | Sort-Object
        leveringen = @($apiResp.leveringen | ForEach-Object {
            $id = if ($_.subBron -eq 'pakbon') { $_.paknr } else { $_.leveringNr }
            "levering|$($_.subBron)|$id|$($_.datum)"
        }) | Sort-Object
        plaatsingen = @($apiResp.plaatsingen | ForEach-Object {
            $id = if ($_.subBron -eq 'dossier') { $_.planr } else { $_.bonnr }
            "plaatsing|$($_.subBron)|$id|$($_.datum)"
        }) | Sort-Object
    }

    $v12Keys = @{
        klantorders = @($v12.klantorders | ForEach-Object { "$($_.key)|$($_.datum)" }) | Sort-Object
        inkoop      = @($v12.inkoop      | ForEach-Object { "$($_.key)|$($_.datum)" }) | Sort-Object
        productie   = @($v12.productie   | ForEach-Object { "$($_.key)|$($_.datum)" }) | Sort-Object
        leveringen  = @($v12.leveringen  | ForEach-Object { "$($_.key)|$($_.datum)" }) | Sort-Object
        plaatsingen = @($v12.plaatsingen | ForEach-Object { "$($_.key)|$($_.datum)" }) | Sort-Object
    }

    $parityReport = @{}
    foreach ($src in @('klantorders', 'inkoop', 'productie', 'leveringen', 'plaatsingen')) {
        $diff = Compare-Object -ReferenceObject $v12Keys[$src] -DifferenceObject $apiKeys[$src]
        $parityReport[$src] = @{
            v12Count   = $v12Keys[$src].Count
            pasoeCount = $apiKeys[$src].Count
            exactMatch = ($null -eq $diff -or $diff.Count -eq 0)
        }
        if ($diff) {
            throw "Parity mismatch for $src! V12=$($v12Keys[$src].Count), PASOE=$($apiKeys[$src].Count)."
        }
        Write-Output "Parity OK [$src]: $($apiKeys[$src].Count) items (100% key+date match)."
    }

    $weekCounts = @{}
    foreach ($src in @('klantorders', 'inkoop', 'productie', 'leveringen', 'plaatsingen')) {
        foreach ($row in $v12.$src) {
            if ($row.datum) {
                $wk = Get-IsoWeekKey $row.datum
                if (-not $weekCounts.ContainsKey($wk)) { $weekCounts[$wk] = 0 }
                $weekCounts[$wk] = $weekCounts[$wk] + 1
            }
        }
    }
    @{
        datumVan   = $DatumVan
        datumTot   = $DatumTot
        sources    = $parityReport
        weekCounts = $weekCounts
    } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $summaryJson -Encoding UTF8

    Write-Output "6/7 Capturing browser screenshots via Next.js (:$NextPort)..."
    $nodeModulesSrc = Join-Path $FrontendRepo 'node_modules'
    $nodeModulesDst = Join-Path $feWorktree 'node_modules'
    if ((Test-Path $nodeModulesSrc) -and -not (Test-Path $nodeModulesDst)) {
        New-Item -ItemType Junction -Path $nodeModulesDst -Target $nodeModulesSrc | Out-Null
    }
    $env:API_BASE_URL = 'http://127.0.0.1:8080/web'
    $env:LUNA_TEST_TOKEN = $token
    $env:LUNA_TEST_USER_JSON = ($loginResp | ConvertTo-Json -Compress)
    $nextBin = Join-Path $feWorktree 'node_modules\next\dist\bin\next'
    $nextLog = Join-Path $OutputDir 'next-dev.log'
    $nextErr = Join-Path $OutputDir 'next-dev.err.log'
    $nextProc = Start-Process -FilePath 'node.exe' -ArgumentList @($nextBin, 'dev', '--webpack', '-p', "$NextPort") -WorkingDirectory $feWorktree -RedirectStandardOutput $nextLog -RedirectStandardError $nextErr -PassThru -WindowStyle Hidden
    $deadline = (Get-Date).AddSeconds(150)
    $ready = $false
    while ((Get-Date) -lt $deadline) {
        try {
            $probe = Invoke-WebRequest -Uri "http://127.0.0.1:$NextPort/login" -UseBasicParsing -TimeoutSec 10
            if ($probe.StatusCode -eq 200) { $ready = $true; break }
        } catch { }
        Start-Sleep -Milliseconds 750
    }
    if (-not $ready) {
        $tail = if (Test-Path $nextErr) { (Get-Content $nextErr -Tail 20) -join "`n" } else { '' }
        throw "Next.js did not become ready on port $NextPort. $tail"
    }

    $chrome = @('C:\Program Files\Google\Chrome\Application\chrome.exe', 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe') | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $chrome) { throw 'Chrome/Edge not found on LH-BART.' }
    & node (Join-Path $feWorktree 'docs\kantoorplanning-screenshot.mjs') $chrome "http://127.0.0.1:$NextPort" $DatumVan $DatumTot $OutputDir
    if ($LASTEXITCODE -ne 0) { throw "Browser proof failed (exit $LASTEXITCODE)." }
    Write-Output "7/7 Live proof complete! Artifacts in $OutputDir."
} finally {
    $env:LUNA_TEST_TOKEN = ''
    $env:LUNA_TEST_USER_JSON = ''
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
        Write-Output 'Restoring MarcTest main build byte-identical...'
        Remove-Item -LiteralPath $prodBuild -Recurse -Force
        Copy-Item -LiteralPath $backupBuild -Destination $prodBuild -Recurse
        & $restartScript -BuildPath $prodBuild
        $health = Invoke-RestMethod -Method Get -Uri 'http://127.0.0.1:8080/web/test' -TimeoutSec 15
        if (-not $health.databaseConnected) { throw 'MarcTest /web/test did not report databaseConnected=true after restore!' }
        Write-Output 'MarcTest restored and databaseConnected=true verified.'
    }
    try { git -C $BackendRepo worktree remove --force $beWorktree 2>$null } catch { }
    try { git -C $FrontendRepo worktree remove --force $feWorktree 2>$null } catch { }
    if (Test-Path -LiteralPath $workRoot) { Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue }
}
