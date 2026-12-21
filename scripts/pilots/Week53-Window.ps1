#requires -Version 5.1
param(
    [Parameter(Mandatory)][ValidateSet('Precheck','Deploy','Restore')][string]$Phase,
    [string]$Root = 'C:\Users\Marc\week53',
    [string]$Backend = 'C:\LunaWEB - Workspace\luna_backend',
    [switch]$ConfirmMainAndIdle,
    [switch]$ConfirmRestoreIdle,
    [ValidateScript({ $_ -ceq 'DEPLOY' })][string]$Confirm
)
$ErrorActionPreference = 'Stop'
$Root = [IO.Path]::GetFullPath($Root)
$Backend = (Resolve-Path -LiteralPath $Backend).ProviderPath
$live = Join-Path $Backend 'build'
$properties = 'C:\OpenEdge\MarcOepas\conf\openedge.properties'
$state = Join-Path $Root 'window-state.json'
$article = 'devin/1797863534-k1-k5-article-pricing'
$form = 'devin/1797863629-k1-k5-form-calculation'

function Git([string]$Repo, [string[]]$Arguments) {
    & git.exe -C $Repo @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Git failed: $($Arguments[0]) (exit $LASTEXITCODE)." }
}

function Manifest([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "Build not found: $Path" }
    $items = @(Get-ChildItem -LiteralPath $Path -Recurse -Force | Sort-Object FullName)
    if (-not $items -or ($items | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint })) {
        throw "Build is empty or contains a reparse point: $Path"
    }
    foreach ($item in $items) {
        $relative = $item.FullName.Substring($Path.Length + 1)
        if ($item.PSIsContainer) { "DIR $relative" }
        else { "$((Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash) $relative" }
    }
}

function RequireManifest([string]$Path, [string[]]$Expected) {
    if ((@(Manifest $Path) -join "`n") -cne ($Expected -join "`n")) { throw "Build manifest mismatch: $Path" }
}

function ShowActivity {
    $processes = @(Get-CimInstance Win32_Process)
    $byId = @{}
    $byParent = @{}
    foreach ($process in $processes) {
        $byId[[int]$process.ProcessId] = $process
        $parent = [int]$process.ParentProcessId
        if (-not $byParent.ContainsKey($parent)) { $byParent[$parent] = [Collections.Generic.List[int]]::new() }
        $byParent[$parent].Add([int]$process.ProcessId)
    }
    $own = [Collections.Generic.HashSet[int]]::new()
    $queue = [Collections.Generic.Queue[int]]::new()
    $queue.Enqueue($PID)
    while ($queue.Count) {
        $id = $queue.Dequeue()
        if ($own.Add($id) -and $byParent.ContainsKey($id)) {
            foreach ($child in $byParent[$id]) { $queue.Enqueue($child) }
        }
    }
    $id = $PID
    while ($byId.ContainsKey($id)) {
        $id = [int]$byId[$id].ParentProcessId
        if ($id -eq 0 -or -not $own.Add($id)) { break }
    }

    $busy = @()
    $frontend = @()
    foreach ($process in $processes) {
        if ($own.Contains([int]$process.ProcessId)) { continue }
        $command = $process.CommandLine
        if ($process.Name -ieq '_progres.exe' -or
            $command -match 'RestartMarc|tcman(?:\.bat)?["'']?\s+(?:start|stop)\b|compile\.ps1|Week53-Window\.ps1') {
            $busy += $process
        } elseif ($command -match '(?:^|[\\/\s"''])fe-dev\.ps1(?:$|[\s"''])|(?:^|[\\/\s"''])next(?:\.cmd|\.exe)?["'']?\s+dev\b') {
            $frontend += $process
        } elseif ($command -match '(?:lakexport|sikta|peppol).*(?:pilot|live|proof|\.ps1|\.mjs)') {
            $busy += $process
        }
    }
    if ($frontend) {
        'Frontend dev servers (informational, not blocking):'
        $frontend | Select-Object ProcessId, Name | Format-Table | Out-Host
    }
    # Command lines can contain credentials. Only print PID and image name.
    if ($busy) { $busy | Select-Object ProcessId, Name | Format-Table | Out-Host }
    else { 'No matching restart, compile or other-session processes found.' }
    if ($busy -and $Phase -ne 'Precheck') { throw 'Other activity detected; release the restart slot and retry when idle.' }
}

function TestDatabase {
    $deadline = (Get-Date).AddMinutes(6)
    do {
        try {
            $r = Invoke-RestMethod 'http://localhost:8080/web/test' -TimeoutSec 5 -MaximumRedirection 0
            if ($r.database -ceq 'LunaNew' -and $r.databaseConnected -is [bool] -and $r.databaseConnected) {
                'GET /web/test: LunaNew databaseConnected=true'
                return
            }
        } catch {}
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)
    throw 'MarcTest did not confirm LunaNew databaseConnected=true.'
}

function AssertConfig([string]$MainTree, [string]$Build) {
    $section = ''
    $pricing = 0
    $propath = 0
    foreach ($line in Get-Content -LiteralPath $properties) {
        if ($line -match '^\s*\[([^\]]+)\]') { $section = $Matches[1]; continue }
        if ($section -eq 'AppServer.Agent.MarcTest' -and $line -match '^\s*PROPATH\s*=\s*(.*)$') {
            $entries = @($Matches[1] -split ',' | ForEach-Object { $_.Trim().Trim('"').Replace('/', '\').TrimEnd('\').ToLowerInvariant() })
            $index = [array]::IndexOf($entries, $live.ToLowerInvariant())
            if ($index -lt 0 -or [array]::IndexOf($entries, (Join-Path $Backend 'src').ToLowerInvariant()) -le $index) {
                throw 'MarcTest PROPATH does not identify the configured workspace build and src.'
            }
            $propath++
        }
        if ($section -ne 'MarcTest.ROOT.WEB' -or $line -notmatch '^\s*handler\d+\s*=\s*(Luna\.Web\.\w+)\s*:\s*(.+)$') { continue }
        $class = $Matches[1]
        if ($class -eq 'Luna.Web.PricingHandler' -and $Matches[2].Trim() -eq '/pricing') { $pricing++ }
        if (-not (Test-Path -LiteralPath (Join-Path $Build ($class.Replace('.', '\') + '.r')) -PathType Leaf)) {
            throw "Configured handler missing from candidate build: $class"
        }
    }
    if ($pricing -ne 1) { throw 'Expected one MarcTest Luna.Web.PricingHandler: /pricing mapping; no config was changed.' }
    if ($propath -ne 1) { throw 'Expected exactly one MarcTest agent PROPATH.' }
    . (Join-Path $MainTree 'scripts\MarcTestUitvoeringMapping.ps1')
    foreach ($handler in @(
        @{ Class = 'NPPUitvoeringHandler'; Route = '/npp/taken'; Probe = '/zagen/1/0/1' },
        @{ Class = 'ProjectPlaatsingHandler'; Route = '/project'; Probe = '/1' }
    )) {
        $update = Get-MarcTestUitvoeringConfig -PropertiesPath $properties -Route $handler.Route `
            -HandlerClass "Luna.Web.$($handler.Class)" -DetailProbe $handler.Probe `
            -HasHandler (Test-Path -LiteralPath (Join-Path $Build "Luna\Web\$($handler.Class).r"))
        if ($null -ne $update) { throw "Restart would modify mapping $($handler.Route); refusing to change configuration." }
    }
}

function RestartWith([string]$Tree, [string]$Build) {
    ShowActivity
    & (Join-Path $Tree 'scripts\RestartMarcDev.ps1') -BuildPath $Build
    TestDatabase
}

if ($Phase -eq 'Precheck') {
    Git $Backend @('fetch','origin','main')
    "origin/main: $(Git $Backend @('rev-parse','FETCH_HEAD'))"
    "Workspace HEAD: $(Git $Backend @('rev-parse','HEAD'))"
    Git $Backend @('status','--short','--branch')
    Get-NetTCPConnection -LocalPort 8080 -State Listen | Select-Object LocalPort, OwningProcess | Format-Table | Out-Host
    Get-Item -LiteralPath (Join-Path $live 'Luna\Web\TestHandler.r') | Select-Object LastWriteTimeUtc, Length | Format-Table | Out-Host
    Get-FileHash -LiteralPath (Join-Path $live 'Luna\Web\TestHandler.r') | Format-Table | Out-Host
    'CI does not embed a Git revision in deployed r-code. Verify the last successful MarcTest deployment in CI was for the printed origin/main SHA; workspace HEAD alone is not proof.'
    if (Test-Path -LiteralPath $state) { "Unclosed Week 53 window: $state" }
    ShowActivity
    TestDatabase
    return
}

if ($Phase -eq 'Restore') {
    if (-not $ConfirmRestoreIdle) { throw 'Confirm nobody else is using or restarting MarcTest; then pass -ConfirmRestoreIdle.' }
    $s = Get-Content -LiteralPath $state -Raw | ConvertFrom-Json
    $original = Get-Content -LiteralPath (Join-Path $s.Run 'original-sha256.txt')
    RequireManifest $s.Original $original
    if ((Get-FileHash -LiteralPath $properties).Hash -cne $s.PropertiesSha256) { throw 'MarcTest configuration changed; stop and coordinate before restoring.' }
    $current = @(Manifest $live) -join "`n"
    if ($current -ceq ($original -join "`n")) { TestDatabase }
    else {
        $candidate = Get-Content -LiteralPath (Join-Path $s.Run 'candidate-sha256.txt')
        if ($current -cne ($candidate -join "`n")) { throw 'MarcTest no longer has this window build; do not overwrite another deployment.' }
        Git $Backend @('fetch','origin','main')
        $restoreSha = Git $Backend @('rev-parse','FETCH_HEAD')
        $restoreTree = $s.MainTree
        if ((Git $restoreTree @('rev-parse','HEAD')) -cne $restoreSha) {
            $restoreTree = Join-Path $s.Run "restore-main-$($restoreSha.Substring(0,12))"
            if (-not (Test-Path -LiteralPath $restoreTree)) {
                Git $Backend @('worktree','add','--detach',$restoreTree,$restoreSha)
            }
        }
        if ((Git $restoreTree @('rev-parse','HEAD')) -cne $restoreSha -or (Git $restoreTree @('status','--porcelain'))) {
            throw 'Restore requires a clean current-main worktree.'
        }
        AssertConfig $restoreTree $s.Original
        RestartWith $restoreTree $s.Original
    }
    RequireManifest $live $original
    if ((Get-FileHash -LiteralPath $properties).Hash -cne $s.PropertiesSha256) { throw 'MarcTest configuration hash changed during restore.' }
    Move-Item -LiteralPath $state -Destination (Join-Path $s.Run 'restored-window.json')
    "Original MarcTest build restored byte-identical (SHA-256 manifest: $($s.Run)\original-sha256.txt)."
    return
}

if (-not $ConfirmMainAndIdle) { throw 'Run Precheck, verify the main deployment and confirm the slot is free; then pass -ConfirmMainAndIdle.' }
if (Test-Path -LiteralPath $state) { throw "Restore the existing window first: $state" }
ShowActivity
$initial = @(Manifest $live)
$configHash = (Get-FileHash -LiteralPath $properties).Hash
Git $Backend @('fetch','origin','main')
$mainSha = Git $Backend @('rev-parse','FETCH_HEAD')
Git $Backend @('fetch','origin',"refs/heads/${article}:refs/remotes/origin/$article","refs/heads/${form}:refs/remotes/origin/$form")
$articleSha = Git $Backend @('rev-parse',"origin/$article")
$formSha = Git $Backend @('rev-parse',"origin/$form")
$run = Join-Path $Root ("backend-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $PID)
$main = Join-Path $run 'main'
$tree = Join-Path $run 'merged'
$scratch = Join-Path $run 'compile-temp'
New-Item -ItemType Directory -Path $scratch -Force | Out-Null
Git $Backend @('worktree','add','--detach',$main,$mainSha)
Git $Backend @('worktree','add','--detach',$tree,$formSha)
Git $tree @('merge','--no-edit',$articleSha)
Git $tree @('merge-base','--is-ancestor',$formSha,'HEAD')
"main=$mainSha`narticle=$articleSha`nform=$formSha`nbuild=$(Git $tree @('rev-parse','HEAD'))" |
    Set-Content -LiteralPath (Join-Path $run 'revisions.txt') -Encoding UTF8
$log = Join-Path $run 'compile.log'
& powershell.exe -NoProfile -File (Join-Path $tree 'scripts\compile.ps1') -BackendRoot $tree -TempDirectory $scratch *> $log
if ($LASTEXITCODE -ne 0 -or -not (Select-String -LiteralPath $log -Pattern 'Compiled [1-9][0-9]* file\(s\), 0 error\(s\)\.' -Quiet)) {
    throw "Compile failed or did not report zero errors: $log"
}
$build = Join-Path $tree 'build'
AssertConfig $main $build
RequireManifest $live $initial
if ((Get-FileHash -LiteralPath $properties).Hash -cne $configHash) { throw 'MarcTest configuration changed during compile.' }
$originalPath = Join-Path $run 'original-build'
Copy-Item -LiteralPath $live -Destination $originalPath -Recurse -Force
RequireManifest $originalPath $initial
$initial | Set-Content -LiteralPath (Join-Path $run 'original-sha256.txt') -Encoding UTF8
$candidate = @(Manifest $build)
$candidate | Set-Content -LiteralPath (Join-Path $run 'candidate-sha256.txt') -Encoding UTF8
Git $Backend @('fetch','origin','main')
if ((Git $Backend @('rev-parse','FETCH_HEAD')) -cne $mainSha) { throw 'origin/main moved during preparation; repeat Precheck.' }
ShowActivity
'Before restart: confirm MarcTest still runs the checked main build and no other session is using the slot (lakexport, Sikta, Peppol).'
if (-not $Confirm -and (Read-Host 'Type DEPLOY to proceed') -cne 'DEPLOY') {
    throw 'Deployment cancelled; MarcTest was not restarted.'
}
RequireManifest $live $initial
if ((Get-FileHash -LiteralPath $properties).Hash -cne $configHash) { throw 'MarcTest configuration changed before restart.' }
@{ Run = $run; MainTree = $main; Original = $originalPath; PropertiesSha256 = $configHash } |
    ConvertTo-Json | Set-Content -LiteralPath $state -Encoding UTF8
"Backup saved. If deployment fails, do not kill a restart in progress; use Restore once it finishes."
RestartWith $main $build
RequireManifest $live $candidate
"Week 53 deployed; restore state: $state"
