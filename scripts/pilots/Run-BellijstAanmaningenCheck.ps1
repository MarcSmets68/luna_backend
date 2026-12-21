#requires -Version 5.1
param([string]$Workspace = 'C:\LunaWEB - Workspace\luna_backend')

$ErrorActionPreference = 'Stop'
if ($env:COMPUTERNAME -ine 'LH-BART') { throw 'Run this read-only check on LH-BART.' }
$branch = 'devin/1797867404-bellijst-aanmaningen'
$baseline = '37607ca'
$dlc = 'C:\Progress\OpenEdge'
$utf8 = [Text.UTF8Encoding]::new($false)
$evidenceRoot = 'C:\Users\Marc\pilots-wt-aanmaning-evidence'
$output = [IO.Directory]::CreateDirectory((Join-Path $evidenceRoot ("bellijst-" + [guid]::NewGuid()))).FullName
$ablTemp = [IO.Directory]::CreateDirectory((Join-Path $output 'abl-temp')).FullName
$startup = Join-Path $dlc 'startup.pf'
if (Test-Path -LiteralPath $startup) {
    $parameters = (Get-Content -LiteralPath $startup | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
    if ($parameters -match '(?:^|[\s"])-(?:S|H|db|pf)|(?<!\d)3500(?!\d)') {
        throw 'Unexpected database options in startup.pf; no connection attempted.'
    }
}

function Invoke-Git([string[]]$GitArgs) {
    $lines = & git -C $Workspace @GitArgs
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs[0]) failed (exit $LASTEXITCODE)." }
    $lines
}

function Save-Source([string]$Ref, [string]$Path, [string]$Destination) {
    $lines = @(Invoke-Git @('show', "${Ref}:$Path"))
    [IO.File]::WriteAllText($Destination, ($lines -join [Environment]::NewLine) + [Environment]::NewLine, $utf8)
}

Invoke-Git @('fetch', '--no-tags', 'origin', "refs/heads/$branch")
$candidate = Invoke-Git @('rev-parse', '--verify', 'FETCH_HEAD^{commit}')
$baseline = Invoke-Git @('rev-parse', '--verify', "$baseline^{commit}")
$helper = Join-Path $output 'Invoke-DocumentenAblBatch.ps1'
$probe = Join-Path $output '7-bellijst-aanmaningen-check.p'
$launcher = Join-Path $output 'launch.p'
Save-Source $candidate 'scripts/pilots/Invoke-DocumentenAblBatch.ps1' $helper
Save-Source $candidate 'scripts/pilots/7-bellijst-aanmaningen-check.p' $probe
. $helper
[IO.File]::WriteAllText($launcher, @'
BLOCK-LEVEL ON ERROR UNDO, THROW.
PROPATH = ENTRY(1, SESSION:PARAMETER, ";":u) + ",":u + PROPATH.
RUN VALUE(ENTRY(2, SESSION:PARAMETER, ";":u)).
'@, $utf8)

$oldDlc = $env:DLC
$firstPages = @{}
try {
    $env:DLC = $dlc
    foreach ($mode in @('before', 'after')) {
        $ref = if ($mode -eq 'before') { $baseline } else { $candidate }
        $sourceRoot = Join-Path $output $mode
        $classes = [IO.Directory]::CreateDirectory((Join-Path $sourceRoot 'Luna\BusinessLogic')).FullName
        Save-Source $ref 'src/Luna/BusinessLogic/OpvolglijstBE.cls' (Join-Path $classes 'OpvolglijstBE.cls')
        $log = Join-Path $output "$mode.log"
        $args4500 = "-T `"$ablTemp`" -p `"$launcher`" -param `"$sourceRoot;$probe;$mode`" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA"
        Write-Host "$mode commit=$ref"
        try {
            $lines = @(Invoke-DocumentenAblBatch (Join-Path $dlc 'bin\_progres.exe') $args4500 $log | Where-Object { $_ })
            $lines | Write-Output
            if ($lines[-1] -cne 'bellijst-probe-complete' -or @($lines -match '^fase=').Count -lt 2) {
                throw "Missing probe results: $log."
            }
            foreach ($line in @($lines -match '^fase=.* cursor=0 ' | Select-Object -First 2)) {
                if ($line -notmatch '^fase=([45]) .* cursor=0 rows=(\d+) zeroSaldo=\d+ ineligible=(\d+) .* elapsedMs=(\d+)$') {
                    throw "Unexpected first-page output: $log."
                }
                $firstPages["$mode-$($Matches[1])"] = @{
                    Rows = [int]$Matches[2]; Ineligible = [int]$Matches[3]; Elapsed = [int]$Matches[4]
                }
            }
        } catch {
            foreach ($path in @($log, "$log.err")) {
                if (Test-Path -LiteralPath $path) { Get-Content -LiteralPath $path | Write-Host }
            }
            throw
        }
    }
    foreach ($phase in 4, 5) {
        $before = $firstPages["before-$phase"]
        $after = $firstPages["after-$phase"]
        if ($after.Rows -lt ($before.Rows - $before.Ineligible)) {
            throw "Phase $phase returned fewer rows than the known eligible baseline rows; inspect the logs."
        }
        Write-Host "Phase ${phase}: $($before.Elapsed) ms before, $($after.Elapsed) ms after (first page)."
    }
} finally {
    $env:DLC = $oldDlc
    Write-Host "Evidence: $output. No MarcTest restart, HTTP login, or business writes."
}
