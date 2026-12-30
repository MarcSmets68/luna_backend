param(
    [string]$InstancePath = 'C:\OpenEdge\MarcOepas',
    [string]$AblApp = 'MarcTest',
    [ValidateRange(1, 65535)][int]$HttpPort = 8080,
    [string]$BuildPath,
    [string]$EnvFile,
    [ValidateSet('true', 'false')][string]$ProjectPlaatsingWritesEnabled
)

$ErrorActionPreference = 'Stop'

$propertiesPath = Join-Path $InstancePath 'conf\openedge.properties'
$sections = @{}
$section = $null
foreach ($line in Get-Content -LiteralPath $propertiesPath) {
    if ($line -match '^\s*\[([^\]]+)\]\s*$') {
        $section = $Matches[1]
        if (-not $sections.ContainsKey($section)) { $sections[$section] = @{} }
    } elseif ($section -and $line -match '^\s*(agentStartupParam|PROPATH)\s*=\s*(.*)$') {
        $key = $Matches[1]
        if ($sections[$section].ContainsKey($key)) {
            throw "Duplicate $key in [$section]."
        }
        $sections[$section][$key] = $Matches[2]
    }
}

$sessionManager = $sections["AppServer.SessMgr.$AblApp"]
$startup = if ($sessionManager) { $sessionManager['agentStartupParam'] }
$options = @([regex]::Matches([string]$startup, '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
$dbIndex = [array]::IndexOf($options, '-db')
$serviceIndex = [array]::IndexOf($options, '-S')
if ($dbIndex -lt 0 -or [array]::LastIndexOf($options, '-db') -ne $dbIndex -or $options[$dbIndex + 1] -ne 'LunaNew' -or
    $serviceIndex -lt 0 -or [array]::LastIndexOf($options, '-S') -ne $serviceIndex -or $options[$serviceIndex + 1] -ne '4500' -or
    ($options -cmatch '^-S\d') -or $startup -match '\\\s*$') {
    throw "Refusing to restart ${AblApp}: agentStartupParam must explicitly connect only to LunaNew on test port 4500."
}

$parameterFile = [array]::IndexOf($options, '-pf')
if ($parameterFile -ge 0) {
    $name = ([string]$options[$parameterFile + 1]).Replace('\', '/')
    $localPath = Join-Path $InstancePath 'conf\openedge.pf'
    if ([array]::LastIndexOf($options, '-pf') -ne $parameterFile -or
        ($name -ne '${catalina.base}/conf/openedge.pf' -and
         $name -ne '${CATALINA_BASE}/conf/openedge.pf' -and $name -ne $localPath.Replace('\', '/'))) {
        throw 'Refusing to restart PASOE with an unverified ABL parameter file.'
    }
    $parameters = (Get-Content -LiteralPath $localPath | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
    if ($parameters -cmatch '(?:^|[\s"])(?:-S(?:[\s"]|\d|$)|-(?:db|pf)(?:[\s"]|$))') {
        throw 'Refusing to restart PASOE with additional database or parameter-file options in openedge.pf.'
    }
}

$tcman = Join-Path $InstancePath 'bin\tcman.bat'
if (-not (Test-Path -LiteralPath $tcman -PathType Leaf)) {
    throw "PASOE control script not found: $tcman"
}

function Stop-Pasoe {
    param([switch]$AfterStartAttempt)

    $wasListening = Get-NetTCPConnection -LocalPort $HttpPort -State Listen -ErrorAction SilentlyContinue
    if (-not $wasListening -and -not $AfterStartAttempt) { return }

    & $tcman stop
    if ($LASTEXITCODE -ne 0 -and ($wasListening -or
            (Get-NetTCPConnection -LocalPort $HttpPort -State Listen -ErrorAction SilentlyContinue))) {
        throw "tcman stop failed (exit $LASTEXITCODE)."
    }
    $deadline = (Get-Date).AddSeconds(30)
    while (Get-NetTCPConnection -LocalPort $HttpPort -State Listen -ErrorAction SilentlyContinue) {
        if ((Get-Date) -ge $deadline) { throw "PASOE is still listening on port $HttpPort after stop." }
        Start-Sleep -Seconds 1
    }
}

function Start-Pasoe {
    # Leave the test instance running after the GitHub Actions job finishes.
    $runnerTrackingId = $env:RUNNER_TRACKING_ID
    try {
        Remove-Item Env:RUNNER_TRACKING_ID -ErrorAction SilentlyContinue
        & $tcman start
        if ($LASTEXITCODE -ne 0) { throw "tcman start failed (exit $LASTEXITCODE)." }
    } finally {
        $env:RUNNER_TRACKING_ID = $runnerTrackingId
    }
}

$hasProjectOverride = $PSBoundParameters.ContainsKey('ProjectPlaatsingWritesEnabled')
$priorProjectFlag = $env:PROJECT_PLAATSING_WRITES_ENABLED
if (-not $EnvFile) { $EnvFile = Join-Path $PSScriptRoot 'luna-env.local' }
if ($BuildPath) {
    if (-not (Test-Path -LiteralPath (Join-Path $BuildPath 'Luna\Web\TestHandler.r') -PathType Leaf)) {
        throw "Compiled backend not found at $BuildPath."
    }
    $agent = $sections["AppServer.Agent.$AblApp"]
    $propath = if ($agent) { $agent['PROPATH'] }
    # Select the documented backend build directory, with its sibling src entry.
    $entries = @($propath -split ',' | ForEach-Object { $_.Trim().Trim('"').Replace('/', '\').TrimEnd('\') })
    $normalizedEntries = @($entries | ForEach-Object { $_.ToLowerInvariant() })
    $targets = @($entries | Where-Object {
        $source = if ($_ -match '^[a-zA-Z]:\\.+\\build$') { $_ -replace 'build$', 'src' }
        $_ -match '^[a-zA-Z]:\\.+\\build$' -and
        [array]::IndexOf($normalizedEntries, $source.ToLowerInvariant()) -gt [array]::IndexOf($normalizedEntries, $_.ToLowerInvariant())
    })
    if ($targets.Count -ne 1) {
        throw "Expected one absolute build directory with a sibling src entry on [$AblApp] PROPATH."
    }
    $target = $targets[0]
    $backend = Split-Path -Parent $target
    if ($env:GITHUB_WORKSPACE -and [IO.Path]::GetFullPath($target).StartsWith(
            ([IO.Path]::GetFullPath($env:GITHUB_WORKSPACE).TrimEnd('\') + '\'), [StringComparison]::OrdinalIgnoreCase)) {
        throw 'The deployed build directory must be outside the runner checkout.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $backend 'src\Luna\Web\TestHandler.cls') -PathType Leaf)) {
        throw "Configured PASOE build directory is not in a Luna backend checkout: $target"
    }
    if (-not $PSBoundParameters.ContainsKey('EnvFile')) { $EnvFile = Join-Path $backend 'scripts\luna-env.local' }
    $staged = "$target-ci-$([guid]::NewGuid())"
    $previous = "$staged-previous"
    $propertiesUpdate = $null
    if ($AblApp -eq 'MarcTest') {
        . "$PSScriptRoot\MarcTestUitvoeringMapping.ps1"
        $hasUitvoeringHandler = Test-Path -LiteralPath (Join-Path $BuildPath 'Luna\Web\NPPUitvoeringHandler.r') -PathType Leaf
        $propertiesUpdate = Get-MarcTestUitvoeringConfig -PropertiesPath $propertiesPath -HasHandler $hasUitvoeringHandler
        $hasProjectHandler = Test-Path -LiteralPath (Join-Path $BuildPath 'Luna\Web\ProjectPlaatsingHandler.r') -PathType Leaf
        $sourceBytes = if ($null -ne $propertiesUpdate) { $propertiesUpdate.Updated }
        $projectUpdate = Get-MarcTestUitvoeringConfig -PropertiesPath $propertiesPath -HasHandler $hasProjectHandler `
            -Route '/project' -HandlerClass 'Luna.Web.ProjectPlaatsingHandler' -DetailProbe '/1' -SourceBytes $sourceBytes
        if ($null -ne $projectUpdate) {
            if ($null -ne $propertiesUpdate) { $projectUpdate.Original = $propertiesUpdate.Original }
            $propertiesUpdate = $projectUpdate
        }
        $hasCodeLijstHandler = Test-Path -LiteralPath (Join-Path $BuildPath 'Luna\Web\CodeLijstHandler.r') -PathType Leaf
        $sourceBytes = if ($null -ne $propertiesUpdate) { $propertiesUpdate.Updated }
        $codesUpdate = Get-MarcTestUitvoeringConfig -PropertiesPath $propertiesPath -HasHandler $hasCodeLijstHandler `
            -Route '/codes' -HandlerClass 'Luna.Web.CodeLijstHandler' -DetailProbe '/groep/TEST' -SourceBytes $sourceBytes
        if ($null -ne $codesUpdate) {
            if ($null -ne $propertiesUpdate) { $codesUpdate.Original = $propertiesUpdate.Original }
            $propertiesUpdate = $codesUpdate
        }
        $hasKortingBeheerHandler = Test-Path -LiteralPath (Join-Path $BuildPath 'Luna\Web\KortingBeheerHandler.r') -PathType Leaf
        foreach ($mapping in @(@{ Route = '/korting'; DetailProbe = '/basis/TEST' }, @{ Route = '/actie'; DetailProbe = '/TEST' })) {
            $sourceBytes = if ($null -ne $propertiesUpdate) { $propertiesUpdate.Updated }
            $kortingUpdate = Get-MarcTestUitvoeringConfig -PropertiesPath $propertiesPath -HasHandler $hasKortingBeheerHandler `
                -Route $mapping.Route -HandlerClass 'Luna.Web.KortingBeheerHandler' -DetailProbe $mapping.DetailProbe -SourceBytes $sourceBytes
            if ($null -ne $kortingUpdate) {
                if ($null -ne $propertiesUpdate) { $kortingUpdate.Original = $propertiesUpdate.Original }
                $propertiesUpdate = $kortingUpdate
            }
        }
        $hasKleurLakBeheerHandler = Test-Path -LiteralPath (Join-Path $BuildPath 'Luna\Web\KleurLakBeheerHandler.r') -PathType Leaf
        $sourceBytes = if ($null -ne $propertiesUpdate) { $propertiesUpdate.Updated }
        $kleurLakUpdate = Get-MarcTestUitvoeringConfig -PropertiesPath $propertiesPath -HasHandler $hasKleurLakBeheerHandler `
            -Route '/kleur-lak' -HandlerClass 'Luna.Web.KleurLakBeheerHandler' -DetailProbe '/afwerkingen' -SourceBytes $sourceBytes
        if ($null -ne $kleurLakUpdate) {
            if ($null -ne $propertiesUpdate) { $kleurLakUpdate.Original = $propertiesUpdate.Original }
            $propertiesUpdate = $kleurLakUpdate
        }
        $hasSysteemParametersHandler = Test-Path -LiteralPath (Join-Path $BuildPath 'Luna\Web\SysteemParametersHandler.r') -PathType Leaf
        $sourceBytes = if ($null -ne $propertiesUpdate) { $propertiesUpdate.Updated }
        $systeemParametersUpdate = Get-MarcTestUitvoeringConfig -PropertiesPath $propertiesPath -HasHandler $hasSysteemParametersHandler `
            -Route '/systeem/parameters' -HandlerClass 'Luna.Web.SysteemParametersHandler' -DetailProbe '' -SourceBytes $sourceBytes
        if ($null -ne $systeemParametersUpdate) {
            if ($null -ne $propertiesUpdate) { $systeemParametersUpdate.Original = $propertiesUpdate.Original }
            $propertiesUpdate = $systeemParametersUpdate
        }
    }
}

try {
    if ($BuildPath) { Copy-Item -LiteralPath $BuildPath -Destination $staged -Recurse }
    $env:DLC = 'C:\Progress\OpenEdge'
    . "$PSScriptRoot\Load-LunaEnv.ps1" -EnvFile $EnvFile
    if ($hasProjectOverride) {
        $env:PROJECT_PLAATSING_WRITES_ENABLED = $ProjectPlaatsingWritesEnabled
    }
    Stop-Pasoe -AfterStartAttempt:$hasProjectOverride

    if (-not $BuildPath) {
        Start-Pasoe
        return
    }

    Write-Output "Deploying compiled backend to $target for $AblApp."
    $hadPrevious = Test-Path -LiteralPath $target
    $deployed = $false
    $propertiesBackup = $null
    $pendingProperties = $null
    try {
        if ($hadPrevious) { Move-Item -LiteralPath $target -Destination $previous }
        Move-Item -LiteralPath $staged -Destination $target
        $deployed = $true
        if ($null -ne $propertiesUpdate) {
            if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($propertiesPath)) -cne
                    [Convert]::ToBase64String($propertiesUpdate.Original)) {
                throw 'openedge.properties changed during deploy; refusing to overwrite it.'
            }
            $pendingProperties = "$propertiesPath-luna-$([guid]::NewGuid())"
            [IO.File]::WriteAllBytes($pendingProperties, $propertiesUpdate.Updated)
            [IO.File]::Replace($pendingProperties, $propertiesPath, "$pendingProperties.bak")
            $propertiesBackup = "$pendingProperties.bak"
            Write-Output "Updated MarcTest web-handler mappings; backup: $propertiesBackup."
        }
        Start-Pasoe
        & "$PSScriptRoot\SmokeTestMarcDev.ps1" -HttpPort $HttpPort
    } catch {
        try {
            if ($deployed) {
                Stop-Pasoe -AfterStartAttempt
                if ($propertiesBackup) { [IO.File]::Copy($propertiesBackup, $propertiesPath, $true) }
                Remove-Item -LiteralPath $target -Recurse -Force
            }
            if (Test-Path -LiteralPath $previous) {
                Move-Item -LiteralPath $previous -Destination $target
            }
            if ($hadPrevious) {
                Start-Pasoe
                Write-Output "Restarted $AblApp with the previous build."
            }
        } catch {
            Write-Warning "Could not roll back the PASOE deployment: $_. Backup (if present): $previous"
        }
        throw
    } finally {
        if ($pendingProperties -and (Test-Path -LiteralPath $pendingProperties)) {
            Remove-Item -LiteralPath $pendingProperties -Force
        }
    }
    if (Test-Path -LiteralPath $previous) {
        Remove-Item -LiteralPath $previous -Recurse -Force
    }
} finally {
    if ($hasProjectOverride) {
        $env:PROJECT_PLAATSING_WRITES_ENABLED = $priorProjectFlag
    }
    if ($BuildPath -and (Test-Path -LiteralPath $staged)) {
        Remove-Item -LiteralPath $staged -Recurse -Force
    }
}
