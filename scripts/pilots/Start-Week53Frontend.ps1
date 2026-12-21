#requires -Version 5.1
param(
    [string]$Root = 'C:\Users\Marc\week53',
    [string]$Frontend = 'C:\LunaWEB - Workspace\luna_frontend'
)
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path -LiteralPath $Root).ProviderPath
$Frontend = (Resolve-Path -LiteralPath $Frontend).ProviderPath
$tree = Join-Path $Root 'fe-wt'
$branch = 'devin/1797863731-k1-k5-pricing-forms'
if (Test-Path -LiteralPath $tree) { throw "Fresh frontend worktree required; already exists: $tree" }
if (Get-NetTCPConnection -LocalPort 3117 -State Listen -ErrorAction SilentlyContinue) { throw 'Port 3117 is already occupied.' }
& git.exe -C $Frontend fetch origin "refs/heads/${branch}:refs/remotes/origin/$branch"
if ($LASTEXITCODE -ne 0) { throw 'Frontend fetch failed.' }
& git.exe -C $Frontend worktree add --detach $tree "origin/$branch"
if ($LASTEXITCODE -ne 0) { throw 'Frontend worktree creation failed.' }
Push-Location $tree
try {
    $modules = Join-Path $Frontend 'node_modules'
    $same = $true
    foreach ($name in @('package.json','package-lock.json','.npmrc')) {
        $source = Join-Path $Frontend $name
        $target = Join-Path $tree $name
        if ((Test-Path -LiteralPath $source) -ne (Test-Path -LiteralPath $target) -or
            ((Test-Path -LiteralPath $source) -and (Get-FileHash -LiteralPath $source).Hash -ne (Get-FileHash -LiteralPath $target).Hash)) {
            $same = $false
        }
    }
    if ($same) {
        if (-not (Test-Path -LiteralPath (Join-Path $modules 'next\package.json'))) {
            throw "Workspace dependencies are missing: $modules"
        }
        New-Item -ItemType Junction -Path (Join-Path $tree 'node_modules') -Target $modules | Out-Null
    } else {
        & npm.cmd ci --no-audit --no-fund
        if ($LASTEXITCODE -ne 0) { throw 'npm ci failed in the isolated worktree.' }
    }
    $env:API_BASE_URL = 'http://localhost:8080/web'
    $env:API_BASE_URL_PRODUCTION = ''
    $env:NEXT_TELEMETRY_DISABLED = '1'
    & git.exe rev-parse HEAD
    & npx.cmd next dev --webpack -p 3117 --hostname localhost
    if ($LASTEXITCODE -ne 0) { throw "Next dev exited $LASTEXITCODE." }
} finally { Pop-Location }
