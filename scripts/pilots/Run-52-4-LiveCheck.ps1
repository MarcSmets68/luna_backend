#requires -Version 5.1
param(
    [Parameter(Mandatory)][string]$BackendWorktree,
    [Parameter(Mandatory)][string]$FrontendWorktree,
    [string]$CredentialFile = 'C:\Users\Marc\.luna-pilot-cred.xml',
    [string]$MainWorktree = 'C:\LunaWEB - Workspace\luna_backend',
    [Parameter(Mandatory)][string]$OutputDir,
    [ValidateRange(1024, 65535)][int]$FrontendPort = 3052
)

$ErrorActionPreference = 'Stop'
$api = 'http://localhost:8080/web'
$origin = "http://127.0.0.1:$FrontendPort"
$conf = 'C:\OpenEdge\MarcOepas\conf'
$dlc = 'C:\Progress\OpenEdge'
$utf8 = [Text.UTF8Encoding]::new($false)

function Assert-NoProductionPort([string]$Text) {
    if ($Text -match '(?<!\d)3500(?!\d)') { throw 'Production port is forbidden in the 52-4 pilot.' }
}

function Assert-MarcTestTarget {
    $config = Get-Content -LiteralPath $properties -Raw
    Assert-NoProductionPort $config
    foreach ($pf in @((Join-Path $conf 'openedge.pf'), (Join-Path $dlc 'startup.pf'))) {
        if (Test-Path -LiteralPath $pf -PathType Leaf) {
            $parameters = (Get-Content -LiteralPath $pf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
            Assert-NoProductionPort $parameters
            if ($parameters -match '(?:^|[\s"])-(?:db|pf)(?:[\s"]|$)|(?:^|[\s"])-S(?:[\s"]|\d|$)') {
                throw 'Unexpected database flags in an OpenEdge parameter file.'
            }
        }
    }
    $sessions = [regex]::Matches($config, '(?mi)^\[AppServer\.SessMgr\.MarcTest\][^\S\r\n]*\r?$([\s\S]*?)(?=^\[|\z)')
    $agent = [regex]::Matches($config, '(?mi)^\[AppServer\.Agent\.MarcTest\][^\S\r\n]*\r?$([\s\S]*?)(?=^\[|\z)')
    if ($sessions.Count -ne 1 -or $agent.Count -ne 1) { throw 'Expected a single MarcTest session and agent.' }
    $startup = [regex]::Matches($sessions[0].Groups[1].Value, '(?mi)^\s*agentStartupParam\s*=[ \t]*([^\r\n]+)')
    if ($startup.Count -ne 1) { throw 'Expected a single MarcTest agentStartupParam.' }
    $options = @([regex]::Matches($startup[0].Groups[1].Value, '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
    $db = [array]::IndexOf($options, '-db')
    $port = [array]::IndexOf($options, '-S')
    if ($db -lt 0 -or $port -lt 0 -or [array]::LastIndexOf($options, '-db') -ne $db -or
        [array]::LastIndexOf($options, '-S') -ne $port -or $options[$db + 1] -ine 'LunaNew' -or
        $options[$port + 1] -cne '4500' -or ($options -cmatch '^-S\d') -or $startup[0].Value -match '\\\s*$') {
        throw 'MarcTest must connect only to LunaNew test on port 4500.'
    }
    $propath = [regex]::Matches($agent[0].Groups[1].Value, '(?mi)^\s*PROPATH\s*=[ \t]*([^\r\n]+)')
    if ($propath.Count -ne 1) { throw 'Expected a single MarcTest PROPATH.' }
    $entries = @($propath[0].Groups[1].Value -split ',' | ForEach-Object { $_.Trim().Trim('"').Replace('/', '\').TrimEnd('\') })
    $normalized = @($entries | ForEach-Object { $_.ToLowerInvariant() })
    $targets = @($entries | Where-Object {
        $_ -match '^[a-zA-Z]:\\.+\\build$' -and
            [array]::IndexOf($normalized, ($_ -replace 'build$', 'src').ToLowerInvariant()) -gt [array]::IndexOf($normalized, $_.ToLowerInvariant())
    })
    if ($targets.Count -ne 1 -or $targets[0] -ine $deployedBuild) { throw 'MarcTest PROPATH does not target the MainWorktree build.' }
}

function Wait-MarcTest {
    $deadline = [DateTime]::UtcNow.AddMinutes(2)
    do {
        $status = Invoke-RestMethod -Uri "$api/test" -TimeoutSec 10 -MaximumRedirection 0 -UseBasicParsing
        if ($status.database -ceq 'LunaNew' -and $status.databaseConnected -is [bool] -and $status.databaseConnected) { return }
        Start-Sleep -Seconds 2
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'MarcTest never confirmed LunaNew databaseConnected=true.'
}

function Get-BuildManifest([string]$Root) {
    Get-ChildItem -LiteralPath $Root -Recurse -Force | Sort-Object FullName | ForEach-Object {
        if ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Found an unexpected link in the MarcTest build.' }
        $relative = $_.FullName.Substring($Root.Length + 1)
        if ($_.PSIsContainer) { "dir:$relative" }
        else { "$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash):$relative" }
    }
}

function Assert-UnchangedMapping([string]$Build) {
    $npp = Test-Path -LiteralPath (Join-Path $Build 'Luna\Web\NPPUitvoeringHandler.r') -PathType Leaf
    $project = Test-Path -LiteralPath (Join-Path $Build 'Luna\Web\ProjectPlaatsingHandler.r') -PathType Leaf
    $projectMapping = @{ Route = '/project'; HandlerClass = 'Luna.Web.ProjectPlaatsingHandler'; DetailProbe = '/1' }
    if ((Get-MarcTestUitvoeringConfig -PropertiesPath $properties -HasHandler $npp) -or
        (Get-MarcTestUitvoeringConfig -PropertiesPath $properties -HasHandler $project @projectMapping)) {
        throw 'RestartMarcDev would change a MarcTest handler mapping; this pilot only swaps r-code.'
    }
}

function Compare-Report($Actual, $Expected, [string[]]$Counts, [string[]]$Totals) {
    $expectedFields = [ordered]@{}
    $actualFields = [ordered]@{}
    $differences = @()
    foreach ($key in $Counts) {
        $expectedFields[$key] = $Expected.$key
        $actualFields[$key] = $Actual.$key
        if ($Expected.$key -isnot [ValueType] -or $Actual.$key -isnot [ValueType] -or $Expected.$key -ne $Actual.$key) {
            $differences += $key
        }
    }
    foreach ($key in $Totals) {
        $reference = $Expected.totalen.PSObject.Properties[$key]
        $result = $Actual.totalen.PSObject.Properties[$key]
        $expectedFields[$key] = $reference.Value
        $actualFields[$key] = $result.Value
        if (-not $reference -or -not $result -or
            ($null -ne $reference.Value -and ($reference.Value -isnot [string] -or $reference.Value -cnotmatch '^-?\d+\.\d{10}$')) -or
            ($null -ne $result.Value -and $result.Value -isnot [string]) -or $reference.Value -cne $result.Value) {
            $differences += $key
        }
    }
    return [ordered]@{ v12 = $expectedFields; api = $actualFields; differences = $differences }
}

Assert-NoProductionPort (@($BackendWorktree, $FrontendWorktree, $CredentialFile, $MainWorktree, $OutputDir, $FrontendPort) -join ' ')
if ($FrontendPort -in @(8080, 4500)) { throw 'Choose a dedicated frontend port.' }
$properties = Join-Path $conf 'openedge.properties'
$backend = (Resolve-Path -LiteralPath $BackendWorktree).ProviderPath
$frontend = (Resolve-Path -LiteralPath $FrontendWorktree).ProviderPath
$main = (Resolve-Path -LiteralPath $MainWorktree).ProviderPath
$deployedBuild = Join-Path $main 'build'
$compile = Join-Path $backend 'scripts\compile.ps1'
$scriptRoot = if (Test-Path -LiteralPath (Join-Path $main 'scripts\MarcTestUitvoeringMapping.ps1') -PathType Leaf) { $main } else { $backend }
$restart = Join-Path $scriptRoot 'scripts\RestartMarcDev.ps1'
$pilot = Join-Path $backend 'scripts\pilots\52-4-reservaties-inventaris-v12.p'
$capture = Join-Path $frontend 'docs\voorraad-overzichten-screenshot.mjs'
$openEdge = Join-Path $dlc 'bin\_progres.exe'
foreach ($file in @($compile, $restart, $pilot, $capture, $openEdge, $CredentialFile, (Join-Path $frontend 'node_modules\next\dist\bin\next'))) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Required file not found: $file" }
}
foreach ($file in @($compile, $restart, $pilot)) { Assert-NoProductionPort (Get-Content -LiteralPath $file -Raw) }
if ($backend -ieq $main) { throw 'BackendWorktree must be separate from the main checkout.' }
$node = (Get-Command node.exe).Source
$null = Get-Command npx.cmd
Assert-MarcTestTarget
if (Get-NetTCPConnection -LocalPort $FrontendPort -State Listen -ErrorAction SilentlyContinue) {
    throw 'The requested frontend port is already in use.'
}
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDir)
if ($output.TrimEnd('\') -ieq $deployedBuild -or $output.StartsWith("$deployedBuild\", [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Evidence cannot be saved inside the deployed build.'
}
if ((Test-Path -LiteralPath $output) -and @(Get-ChildItem -LiteralPath $output -Force).Count -gt 0) {
    throw 'OutputDir must be new or empty.'
}
New-Item -ItemType Directory -Path $output -Force | Out-Null
$tempPath = Join-Path ([IO.Path]::GetTempPath()) ("luna-52-4-" + [guid]::NewGuid())
Assert-NoProductionPort $tempPath
$temp = (New-Item -ItemType Directory -Path $tempPath).FullName
$backup = Join-Path $temp 'marctest-main-build'
$v12 = Join-Path $output 'v12.json'
$summary = [ordered]@{ status = 'failed'; phase = 'compile'; reports = $null; logout = $null; mainRestored = $null }
$cleanupFailures = @()
$token = $null
$devServer = $null
$deployAttempted = $false
$oldDlc = $env:DLC

try {
    $env:DLC = $dlc
    $compileRoot = (New-Item -ItemType Directory -Path (Join-Path $temp 'compile')).FullName
    Copy-Item -LiteralPath (Join-Path $backend 'src') -Destination $compileRoot -Recurse
    $compileScripts = (New-Item -ItemType Directory -Path (Join-Path $compileRoot 'scripts')).FullName
    Copy-Item -LiteralPath @($compile, (Join-Path $backend 'scripts\compile.p')) -Destination $compileScripts
    Copy-Item -LiteralPath (Join-Path $backend 'scripts\pilots') -Destination $compileScripts -Recurse
    $compileLog = Join-Path $output 'compile.log'
    & (Join-Path $compileScripts 'compile.ps1') -BackendRoot $compileRoot -TempDirectory $temp *> $compileLog
    $build = Join-Path $compileRoot 'build'
    foreach ($r in @('Luna\BusinessLogic\ReservatiesBE.r', 'Luna\BusinessLogic\InventarisverschillenBE.r', 'Luna\Web\RapportageHandler.r')) {
        if (-not (Test-Path -LiteralPath (Join-Path $build $r) -PathType Leaf)) { throw 'Compile did not produce the report r-code; see compile.log.' }
    }
    if (Select-String -LiteralPath $compileLog -Pattern 'ERROR compiling|Compile failed' -Quiet) { throw 'See compile.log.' }

    $summary.phase = 'deploy'
    Assert-MarcTestTarget
    Wait-MarcTest
    . (Join-Path $scriptRoot 'scripts\MarcTestUitvoeringMapping.ps1')
    Assert-UnchangedMapping $deployedBuild
    Assert-UnchangedMapping $build
    $manifest = @(Get-BuildManifest $deployedBuild)
    if ($manifest.Count -eq 0) { throw 'The main build is missing or empty.' }
    Copy-Item -LiteralPath $deployedBuild -Destination $backup -Recurse -Force
    if (($manifest -join [char]10) -cne (@(Get-BuildManifest $backup) -join [char]10)) { throw 'Build backup is not byte-identical.' }
    $deployAttempted = $true
    & $restart -BuildPath $build *> (Join-Path $output 'restart-pilot.log')
    Wait-MarcTest

    $summary.phase = 'v12'
    Assert-MarcTestTarget
    & $openEdge -b -T $temp -p $pilot -param $v12 -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8 *> (Join-Path $output 'v12.log')
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $v12 -PathType Leaf)) { throw 'V12 baseline batch failed; see v12.log.' }
    $baseline = Get-Content -LiteralPath $v12 -Raw -Encoding UTF8 | ConvertFrom-Json

    $summary.phase = 'login'
    $credential = Import-Clixml -LiteralPath $CredentialFile
    if ($credential -isnot [PSCredential]) { throw 'Expected a DPAPI-encrypted PSCredential.' }
    try {
        $body = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
        $loginArgs = @{ Uri = "$api/login"; Method = 'Post'; ContentType = 'application/json; charset=utf-8'
            Body = [Text.Encoding]::UTF8.GetBytes($body); TimeoutSec = 20; MaximumRedirection = 0; UseBasicParsing = $true }
        $login = Invoke-RestMethod @loginArgs
        $token = [string]$login.token
        if ([string]::IsNullOrWhiteSpace($token)) { throw 'Expected a login token.' }
    } catch { throw 'MarcTest login failed.' }
    finally { Remove-Variable -Name credential, body, loginArgs -ErrorAction SilentlyContinue }
    $userJson = [ordered]@{ kode = $login.kode; naam = $login.naam; niveau = $login.niveau
        everyoneAdminActive = $login.everyoneAdminActive; expiresAt = $login.expiresAt } | ConvertTo-Json -Compress
    Remove-Variable -Name login

    $summary.phase = 'parity'
    $headers = @{ 'X-Auth-Token' = $token }
    $reservaties = Invoke-RestMethod -Uri "$api/rapportage/reservaties" -Headers $headers -TimeoutSec 120 -MaximumRedirection 0 -UseBasicParsing
    $inventaris = Invoke-RestMethod -Uri "$api/rapportage/inventarisverschillen" -Headers $headers -TimeoutSec 120 -MaximumRedirection 0 -UseBasicParsing
    $summary.reports = [ordered]@{
        reservaties = Compare-Report $reservaties $baseline.reservaties @('aantalArtikels', 'aantalRegels') @('artikelGereserveerd', 'bonlijnGereserveerd', 'verschil')
        inventarisverschillen = Compare-Report $inventaris $baseline.inventarisverschillen @('aantalLijnen') @('voorraad', 'geteld', 'verschil', 'waardeVerschil')
    }
    if ($reservaties.artikels -isnot [array] -or $reservaties.artikels.Count -ne $reservaties.aantalArtikels) {
        $summary.reports.reservaties.differences += 'artikels.length'
    }
    $lineCount = 0
    foreach ($article in $reservaties.artikels) { $lineCount += $article.regels.Count }
    if ($lineCount -ne $reservaties.aantalRegels) { $summary.reports.reservaties.differences += 'artikels.regels.length' }
    if ($inventaris.regels -isnot [array] -or $inventaris.regels.Count -ne $inventaris.aantalLijnen) {
        $summary.reports.inventarisverschillen.differences += 'regels.length'
    }
    if ($summary.reports.reservaties.differences.Count -or $summary.reports.inventarisverschillen.differences.Count) {
        throw 'V12 and PASOE counts or exact totals differ; see summary.json.'
    }

    $summary.phase = 'browser'
    $oldUrl = $env:API_BASE_URL
    $oldProduction = $env:API_BASE_URL_PRODUCTION
    $oldSecure = $env:AUTH_COOKIE_SECURE
    try {
        $env:API_BASE_URL = $api
        $env:API_BASE_URL_PRODUCTION = $api
        $env:AUTH_COOKIE_SECURE = 'false'
        $devArgs = @{ FilePath = $env:ComSpec; ArgumentList = "/d /c npx --no-install next dev --webpack -p $FrontendPort --hostname 127.0.0.1"
            WorkingDirectory = $frontend; WindowStyle = 'Hidden'; PassThru = $true
            RedirectStandardOutput = Join-Path $output 'next.log'; RedirectStandardError = Join-Path $output 'next-error.log' }
        $devServer = Start-Process @devArgs
    } finally {
        $env:API_BASE_URL = $oldUrl
        $env:API_BASE_URL_PRODUCTION = $oldProduction
        $env:AUTH_COOKIE_SECURE = $oldSecure
    }
    $deadline = [DateTime]::UtcNow.AddMinutes(2)
    while (-not (Get-NetTCPConnection -LocalPort $FrontendPort -State Listen -ErrorAction SilentlyContinue)) {
        if ($devServer.HasExited -or [DateTime]::UtcNow -ge $deadline) { throw 'Next.js did not start; see next-error.log.' }
        Start-Sleep -Seconds 1
    }
    $oldToken = $env:LUNA_TEST_TOKEN
    $oldUserJson = $env:LUNA_TEST_USER_JSON
    try {
        $env:LUNA_TEST_TOKEN = $token
        $env:LUNA_TEST_USER_JSON = $userJson
        & $node $capture --base-url $origin --out-dir $output --v12-json $v12 *> (Join-Path $output 'screenshot.log')
        if ($LASTEXITCODE -ne 0) { throw 'Browser proof failed; see screenshot.log.' }
    } finally {
        $env:LUNA_TEST_TOKEN = $oldToken
        $env:LUNA_TEST_USER_JSON = $oldUserJson
    }
    $summary.status = 'passed'
    $summary.phase = 'complete'
} finally {
    if ($token) {
        $summary.logout = $false
        try {
            $logoutArgs = @{ Uri = "$api/logout"; Method = 'Post'; Headers = @{ 'X-Auth-Token' = $token }
                TimeoutSec = 20; MaximumRedirection = 0; UseBasicParsing = $true }
            $null = Invoke-RestMethod @logoutArgs
            $summary.logout = $true
        } catch { $cleanupFailures += 'MarcTest logout failed.' }
    }
    if ($devServer -and -not $devServer.HasExited) {
        try {
            & "$env:SystemRoot\System32\taskkill.exe" /PID $devServer.Id /T /F *> (Join-Path $output 'stop-next.log')
            if ($LASTEXITCODE -ne 0 -or -not $devServer.WaitForExit(5000)) { throw 'Frontend process is still running.' }
        } catch { $cleanupFailures += 'Could not stop the frontend process tree.' }
    }
    if ($deployAttempted) {
        $summary.mainRestored = $false
        try {
            Assert-MarcTestTarget
            Assert-UnchangedMapping $backup
            & $restart -BuildPath $backup *> (Join-Path $output 'restart-main.log')
            Wait-MarcTest
            if (($manifest -join [char]10) -cne (@(Get-BuildManifest $deployedBuild) -join [char]10)) { throw 'Restored build differs from the original.' }
            $summary.mainRestored = $true
        } catch {
            $summary.retainedBackup = $backup
            $cleanupFailures += "Main restore failed; backup retained at $backup. See restart-main.log."
        }
    }
    $env:DLC = $oldDlc
    if (-not $deployAttempted -or $summary.mainRestored) {
        try { Remove-Item -LiteralPath $temp -Recurse -Force }
        catch { $cleanupFailures += "Could not remove scratch directory $temp." }
    }
    if ($cleanupFailures.Count) { $summary.status = 'failed' }
    $summary.cleanupFailures = $cleanupFailures
    [IO.File]::WriteAllText((Join-Path $output 'summary.json'), ($summary | ConvertTo-Json -Depth 8), $utf8)
    if ($cleanupFailures.Count) { throw ($cleanupFailures -join ' ') }
}
Write-Host "MarcTest LunaNew 4500: counts and exact totals matched V12; screenshots saved; logged out; main restored. See $output."
