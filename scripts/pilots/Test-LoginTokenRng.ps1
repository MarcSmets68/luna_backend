#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Test')]
param([switch]$Legacy)

$ErrorActionPreference = 'Stop'
if ($env:COMPUTERNAME -ine 'LH-BART') { throw 'Run on LH-BART against LunaNew/4500.' }

$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$build = Join-Path $repo 'build'
$program = Join-Path $PSScriptRoot 'login-token-rng.p'
$dlc = if ($env:DLC) { $env:DLC } else { 'C:\Progress\OpenEdge' }
$progress = Join-Path $dlc 'bin\_progres.exe'
$mode = if ($Legacy) { 'legacy' } else { 'current' }
$runs = @()

if (-not $Legacy -and -not (Test-Path -LiteralPath (Join-Path $build 'Luna\BusinessLogic\SessionTokenGenerator.r') -PathType Leaf)) {
    throw 'Compile the candidate build before testing current mode.'
}
foreach ($session in 1..2) {
    $output = & $progress -b -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -rand 1 `
        -cpinternal UTF-8 -cpstream UTF-8 -p $program -param "$mode;$build"
    if ($LASTEXITCODE -ne 0) { throw "OpenEdge batch session $session failed (exit $LASTEXITCODE)." }
    $fingerprints = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($line in $output) {
        if ($line -match '^\s*sha256=([0-9a-f]{64})\s*$') {
            if (-not $fingerprints.Add($Matches[1])) { throw "OpenEdge batch session $session repeated a candidate." }
        }
    }
    if ($fingerprints.Count -ne 5) { throw "OpenEdge batch session $session did not emit five fingerprints." }
    $runs += ,$fingerprints
}

$runs[0].IntersectWith($runs[1])
if ($runs[0].Count -ne 0) {
    throw "$mode RNG: $($runs[0].Count) of 5 candidates collided with the first ABL session."
}
Write-Output "$mode RNG: 10 unique 44-character lowercase hex candidates across two fresh ABL sessions."
