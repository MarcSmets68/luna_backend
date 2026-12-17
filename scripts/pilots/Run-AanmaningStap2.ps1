[CmdletBinding(DefaultParameterSetName = 'Default')]
param(
    [string]$Workspace = 'C:\LunaWEB - Workspace\luna_backend',
    [string]$CredentialFile = 'C:\Users\Marc\.luna-pilot-cred.xml',
    [ValidateRange(0, 90)][int]$BrowserWindowSeconds = 0,
    [switch]$DispatchBevestigd
)

$ErrorActionPreference = 'Stop'
if (-not $DispatchBevestigd) { throw 'Explicit confirmation of synthetic dispatch is required.' }
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$proof = Join-Path "$root-evidence" 'compiled-and-usage-commit'
$commit = & git -C $root rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $proof)) {
    throw 'Run Stap1 successfully in this worktree before deploying.'
}
$compiled = [IO.File]::ReadAllText($proof)
if ($compiled -cnotmatch '^[0-9a-f]{40}$') { throw 'Invalid Stap1 compile stamp.' }
& git -C $root merge-base --is-ancestor $compiled $commit
if ($LASTEXITCODE -ne 0) { throw 'The compiled commit is not an ancestor of this pilot.' }
& git -C $root diff --quiet $compiled $commit -- src scripts/compile.ps1 scripts/compile.p scripts/pilots/7-aanmaning-gebruik.p
if ($LASTEXITCODE -ne 0) {
    throw 'Deployable sources, compiler or usage check changed since Stap1. Run Stap1 again.'
}
$changes = & git -C $root status --porcelain --untracked-files=normal
if ($LASTEXITCODE -ne 0 -or $changes -or (Test-Path -LiteralPath (Join-Path $root 'scripts\luna-env.local'))) {
    throw 'Expected a clean pilot worktree without luna-env.local.'
}
$worktreeBuild = Join-Path $root 'build'
foreach ($file in @('Luna\Web\DocumentenHandler.r', 'Luna\BusinessLogic\AanmaningBE.r')) {
    if (-not (Test-Path -LiteralPath (Join-Path $worktreeBuild $file) -PathType Leaf)) {
        throw "Missing compiled pilot file: $file"
    }
}
$Workspace = (Resolve-Path -LiteralPath $Workspace).ProviderPath
$liveBuild = Join-Path $Workspace 'build'
$envFile = Join-Path $Workspace 'scripts\luna-env.local'
$properties = 'C:\OpenEdge\MarcOepas\conf\openedge.properties'
$sections = [regex]::Split([IO.File]::ReadAllText($properties), '(?m)^\s*\[([^\]\r\n]+)\][^\S\r\n]*\r?$')
$configBySection = @{}
for ($i = 1; $i -lt $sections.Count; $i += 2) {
    if ($configBySection.ContainsKey($sections[$i])) { throw "Duplicate PASOE section: $($sections[$i])." }
    $configBySection[$sections[$i]] = $sections[$i + 1]
}
$startup = @($configBySection['AppServer.SessMgr.MarcTest'] -split '\r?\n' |
    Where-Object { $_ -match '^\s*agentStartupParam\s*=' })
if ($startup.Count -ne 1 -or $startup[0] -notmatch '(?i)(?:^|\s)-H\s+lhdc01(?:\s|$)' -or
    $startup[0] -notmatch '(?i)(?:^|\s)-db\s+LunaNew(?:\s|$)' -or
    $startup[0] -notmatch '(?:^|\s)-S\s+4500(?:\s|$)' -or
    [regex]::Matches($startup[0], '(?i)(?:^|\s)-H').Count -ne 1) {
    throw 'Expected MarcTest to connect only to LunaNew on lhdc01:4500.'
}
$propath = [regex]::Match($configBySection['AppServer.Agent.MarcTest'], '(?mi)^\s*PROPATH\s*=([^\r\n]+)')
$propathEntries = @($propath.Groups[1].Value.Split(',') | ForEach-Object { $_.Trim().Trim('"').Replace('/', '\').TrimEnd('\') })
if ($propathEntries -inotcontains $liveBuild -or -not (Test-Path -LiteralPath (Join-Path $liveBuild 'Luna\Web\TestHandler.r')) -or
    -not (Test-Path -LiteralPath $envFile -PathType Leaf)) {
    throw 'Cannot identify the deployed workspace build and local environment file.'
}
if ($configBySection['MarcTest.ROOT.WEB'] -notmatch '(?m)^\s*handler\d+\s*=\s*Luna\.Web\.DocumentenHandler\s*:\s*/documenten\s*$') {
    throw 'Expected the existing /documenten mapping; no new route prefix is needed.'
}

$output = [IO.Directory]::CreateDirectory((Join-Path "$root-evidence" ("pilot-" + [guid]::NewGuid()))).FullName
$backup = Join-Path $output 'previous-build'
$propertiesBackup = Join-Path $output 'openedge.properties.before'
$pilot = [IO.Directory]::CreateDirectory((Join-Path $output 'markers')).FullName
$tempDirectory = [IO.Directory]::CreateDirectory((Join-Path $output 'abl-temp')).FullName
$utf8 = [Text.UTF8Encoding]::new($false)
$token = $null
. (Join-Path $PSScriptRoot 'Invoke-HandelsdocumentPilotHttp.ps1')
. (Join-Path $PSScriptRoot 'Invoke-DocumentenAblBatch.ps1')
$restart = Join-Path $root 'scripts\RestartMarcDev.ps1'
$smoke = Join-Path $root 'scripts\SmokeTestMarcDev.ps1'
$abl = 'C:\Progress\OpenEdge\bin\_progres.exe'
$snapshotProcedure = Join-Path $PSScriptRoot '7-aanmaning-snapshot.p'
$credential = Import-Clixml -LiteralPath $CredentialFile
if ($credential -isnot [pscredential]) { throw 'CredentialFile did not contain a PSCredential.' }

function Get-PilotToken {
    $body = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } |
        ConvertTo-Json -Compress
    $response = Invoke-PilotHttp POST 'login' 200 $body ''
    if (-not $response.token) { throw 'Login returned no token.' }
    return $response.token
}

function Assert-WritesOff([string]$Label, [bool]$RequireReminderFlag) {
    $config = Invoke-PilotHttp GET 'documenten/config' 200 '' $Label
    foreach ($name in @('writesEnabled', 'pakbonWritesEnabled', 'factuurWritesEnabled', 'aanmaningWritesEnabled')) {
        $property = $config.PSObject.Properties[$name]
        if (($property -and ($property.Value -isnot [bool] -or $property.Value)) -or
            (-not $property -and ($name -eq 'writesEnabled' -or ($name -eq 'aanmaningWritesEnabled' -and $RequireReminderFlag)))) {
            throw "Expected $name off ($Label)."
        }
        if ($property) { Write-Host "$Label ${name}=false" }
        else { Write-Host "$Label $name not present in this build." }
    }
}

function Get-PilotSource([string]$Mode) {
    $args4500 = "-T `"$tempDirectory`" -p `"$snapshotProcedure`" -param $Mode -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA"
    $lines = @(Invoke-DocumentenAblBatch $abl $args4500 (Join-Path $output "$Mode.log") | Where-Object { $_ })
    if ($lines.Count -ne 1 -or $lines[0] -notmatch '^\{') { throw "Expected one $Mode result." }
    $source = $lines[0] | ConvertFrom-Json
    if ($source.klnr -ne 11790 -or $source.facnr -lt 0 -or $source.fixture -isnot [bool] -or
        ($source.facnr -eq 0 -and $source.niveau -ne 0) -or
        ($source.facnr -gt 0 -and $source.niveau -notin 1, 2)) { throw "Invalid $Mode result." }
    $source
}

$test = Invoke-PilotHttp GET 'test' 200 '' 'original-test'
if ($test.database -ne 'LunaNew' -or $test.databaseConnected -ne $true) { throw 'MarcTest is not ready for the pilot.' }
$token = Get-PilotToken
Assert-WritesOff 'original-writes-off' $false
$source = Get-PilotSource 'kandidaat'
Copy-Item -LiteralPath $liveBuild -Destination $backup -Recurse
[IO.File]::Copy($properties, $propertiesBackup)
Write-Host "MarcTest backup and pilot evidence: $output"

$oldPilot = $env:LUNA_MARCTEST_AANMANING_PILOT
$oldFlag = $env:AANMANING_WRITES_ENABLED
$rows = Join-Path $output 'rows'
$started = $false
try {
    $env:LUNA_MARCTEST_AANMANING_PILOT = $pilot
    $env:AANMANING_WRITES_ENABLED = 'false'
    $started = $true
    & $restart -BuildPath $worktreeBuild -EnvFile $envFile
    $token = $null
    $token = Get-PilotToken
    Assert-WritesOff 'pilot-writes-off-before' $true
    if ($source.facnr -eq 0) {
        $source = Get-PilotSource 'fixture-11790'
        if ($source.fixture) {
            Write-Host "Created three test-only rows for 11790/$($source.facnr): open unposted factuur (no date/currency/lines), EUR 1 unpaid betaal due yesterday, and non-proforma bellijst with AN1 due yesterday. No payment history."
        }
    }
    if ($source.facnr -le 0) { throw 'No bounded pilot source.' }
    Write-Host "Pilot source: 11790/$($source.facnr) AN$($source.niveau)."
    $selection = Invoke-PilotHttp GET "documenten/aanmaning/11790/registratie?facnr=$($source.facnr)&niveau=$($source.niveau)" 200 '' 'approval-selection'
    & (Join-Path $PSScriptRoot 'Run-AanmaningPilot.ps1') -Facnr $source.facnr -Niveau $source.niveau `
        -CredentialFile $CredentialFile -PilotDirectory $pilot -OutputDirectory $rows `
        -AblTempDirectory $tempDirectory -Approval $selection.selectie -DispatchBevestigd
    Assert-WritesOff 'pilot-writes-off-after' $true
    if ($BrowserWindowSeconds) {
        Write-Host "Writes are OFF. Capture the read-only live browser evidence now; restoration starts in $BrowserWindowSeconds seconds."
        Start-Sleep -Seconds $BrowserWindowSeconds
    }
} finally {
    try {
        if ($started) {
            $env:AANMANING_WRITES_ENABLED = 'false'
            $cleanupIssues = @()
            foreach ($marker in @('aanmaning.enabled', 'aanmaning-11790.permit')) {
                $path = Join-Path $pilot $marker
                try { if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path } }
                catch { $cleanupIssues += "Marker cleanup failed: $path" }
            }
            try {
                & $restart -BuildPath $backup -EnvFile $envFile
            } catch {
                $cleanupIssues += "Prior build restart failed: $($_.Exception.Message)"
            } finally {
                try {
                    $original = [Convert]::ToBase64String([IO.File]::ReadAllBytes($propertiesBackup))
                    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($properties)) -cne $original) {
                        $pending = "$properties-aanmaning-$([guid]::NewGuid())"
                        [IO.File]::Copy($propertiesBackup, $pending)
                        [IO.File]::Replace($pending, $properties, $null)
                    }
                    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($properties)) -cne $original) {
                        throw 'Byte comparison failed.'
                    }
                    Write-Host 'openedge.properties matches its original bytes.'
                } catch { $cleanupIssues += "Properties restoration failed: $($_.Exception.Message)" }
            }
            try {
                & $smoke -MaxWaitSeconds 360
                $token = $null
                $token = Get-PilotToken
                Assert-WritesOff 'restored-writes-off' $false
            } catch { $cleanupIssues += "Restored instance check failed: $($_.Exception.Message)" }
            if ($cleanupIssues) { throw "MarcTest recovery requires attention. $($cleanupIssues -join '; '). Backup: $backup" }
        }
    } finally {
        $env:LUNA_MARCTEST_AANMANING_PILOT = $oldPilot
        $env:AANMANING_WRITES_ENABLED = $oldFlag
        foreach ($label in @('before', 'after')) {
            $path = Join-Path $rows "$label.txt"
            if (Test-Path -LiteralPath $path) {
                Get-Content -LiteralPath $path -Encoding UTF8 | Where-Object { $_ -match '^\{' } |
                    ForEach-Object { Write-Output "${label}: $_" }
            }
        }
    }
}
