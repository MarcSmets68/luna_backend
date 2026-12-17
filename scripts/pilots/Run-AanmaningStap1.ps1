[CmdletBinding(DefaultParameterSetName = 'Default')]
param(
    [string]$Workspace = 'C:\LunaWEB - Workspace\luna_backend',
    [string]$Worktree = 'C:\Users\Marc\pilots-wt-aanmaning'
)

$ErrorActionPreference = 'Stop'
$branch = 'devin/1797435460-aanmaning-registreren'
$ref = "refs/remotes/origin/$branch"

function Invoke-Git([string]$Directory, [string[]]$GitArgs) {
    $result = & git -C $Directory @GitArgs
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs[0]) failed (exit $LASTEXITCODE)." }
    $result
}

$Workspace = (Resolve-Path -LiteralPath $Workspace).ProviderPath
$Worktree = [IO.Path]::GetFullPath($Worktree).TrimEnd('\')
if ($Worktree.Equals($Workspace, [StringComparison]::OrdinalIgnoreCase) -or
    $Worktree.StartsWith("$Workspace\", [StringComparison]::OrdinalIgnoreCase) -or
    $Workspace.StartsWith("$Worktree\", [StringComparison]::OrdinalIgnoreCase) -or
    $Worktree -match '(?i)(^|\\)actions-runner[^\\]*(\\|$)') {
    throw 'Use a separate worktree outside the workspace and runner.'
}

Invoke-Git $Workspace @('fetch', 'origin', "refs/heads/${branch}:$ref")
$commit = Invoke-Git $Workspace @('rev-parse', '--verify', "$ref^{commit}")
$gitWorktrees = Invoke-Git $Workspace @('worktree', 'list', '--porcelain')
if (Test-Path -LiteralPath $Worktree) {
    $registered = $gitWorktrees -icontains ("worktree " + $Worktree.Replace('\', '/'))
    if (-not $registered -or -not (Test-Path -LiteralPath (Join-Path $Worktree '.git') -PathType Leaf) -or
        (Invoke-Git $Worktree @('rev-parse', '--abbrev-ref', 'HEAD')) -ne 'HEAD' -or
        (Invoke-Git $Worktree @('status', '--porcelain', '--untracked-files=normal'))) {
        throw 'Existing path is not a clean detached worktree of this backend.'
    }
    if (Test-Path -LiteralPath (Join-Path $Worktree 'scripts\luna-env.local')) {
        throw 'Pilot worktrees must not contain luna-env.local.'
    }
    Invoke-Git $Worktree @('checkout', '--detach', $commit)
} else {
    Invoke-Git $Workspace @('worktree', 'add', '--detach', $Worktree, $commit)
}

$evidence = [IO.Directory]::CreateDirectory("$Worktree-evidence").FullName
$stamp = Join-Path $evidence 'compiled-and-usage-commit'
if (Test-Path -LiteralPath $stamp) { Remove-Item -LiteralPath $stamp }
$build = Join-Path $Worktree 'build'
if (Test-Path -LiteralPath $build) {
    Move-Item -LiteralPath $build -Destination (Join-Path $evidence ("build-" + [guid]::NewGuid()))
}
$powershell = Join-Path $PSHOME 'powershell.exe'
$compile = Join-Path $Worktree 'scripts\compile.ps1'
$tempDirectory = [IO.Directory]::CreateDirectory((Join-Path $evidence 'abl-temp')).FullName
$compileLog = Join-Path $evidence 'compile.log'
Write-Host "Compiling from $Worktree with OpenEdge temporary directory $tempDirectory"
Push-Location -LiteralPath $Worktree
try {
    $ErrorActionPreference = 'Continue'
    & $powershell -NoProfile -ExecutionPolicy Bypass -File $compile -BackendRoot $Worktree -TempDirectory $tempDirectory 2>&1 |
        ForEach-Object { $_.ToString() } | Tee-Object -FilePath $compileLog
    $compileExit = $LASTEXITCODE
} finally {
    $ErrorActionPreference = 'Stop'
    Pop-Location
}
$compiled = $compileExit -eq 0 -and (Test-Path -LiteralPath (Join-Path $build 'Luna\Web\DocumentenHandler.r'))
if ($compiled) {
    Write-Host "ABL compile OK: $commit"
} else {
    Write-Warning "Backend compile failed (exit $compileExit); full output: $compileLog. No restart attempted."
    if (Select-String -LiteralPath $compileLog -Pattern 'connection refused|server has no more connections|there is no server for database|unable to connect to database|could not connect to server' -Quiet) {
        throw '4500 connection failed during compilation; no further connection attempted.'
    }
}

$pilots = Join-Path $Worktree 'scripts\pilots'
. (Join-Path $pilots 'Invoke-DocumentenAblBatch.ps1')
$dlc = if ($env:DLC) { $env:DLC } else { 'C:\Progress\OpenEdge' }
$usage = Join-Path $pilots '7-aanmaning-gebruik.p'
$arguments = "-T `"$tempDirectory`" -p `"$usage`" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA"
$counts = @(Invoke-DocumentenAblBatch (Join-Path $dlc 'bin\_progres.exe') $arguments (Join-Path $evidence 'usage.log') |
    Where-Object { $_ })
$expected = @(
    '^4500 excluding 11790$',
    '^an1Date=\d+ an2Date=\d+ recentAn1=\d+ recentAn2=\d+$',
    '^eligibleAn1=\d+ eligibleAn2=\d+ markedStars=\d+ markedHashes=\d+ customerCode=\d+ openPickupRows=\d+$',
    '^synthetic 11790$'
)
if ($counts.Count -ne 6 -or $counts[0] -notmatch $expected[0] -or $counts[3] -notmatch $expected[3] -or
    $counts[1] -notmatch $expected[1] -or $counts[4] -notmatch $expected[1] -or
    $counts[2] -notmatch $expected[2] -or $counts[5] -notmatch $expected[2]) {
    throw "Unexpected usage output; see $evidence\usage.log. No restart attempted."
}
$counts | Write-Output
if (-not $compiled) { throw 'Read-only usage check completed, but compile failed; deployment not authorized.' }
[IO.File]::WriteAllText($stamp, $commit)
Write-Host "Compile and read-only usage check complete. No MarcTest restart. Evidence: $evidence"
