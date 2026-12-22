<#
.SYNOPSIS
    CLI compile check for the Luna PASOE backend (ABL classes/procedures).
.DESCRIPTION
    Compiles everything under Backend\src into Backend\build using _progres
    in batch mode. Run this after every meaningful backend change - this is
    the project's primary compile workflow (no PDSOE/Eclipse).
#>

param(
    [string]$BackendRoot = (Split-Path -Parent $PSScriptRoot),
    [string]$TempDirectory
)

$ErrorActionPreference = "Stop"

$backendRoot = (Resolve-Path -LiteralPath $BackendRoot).ProviderPath
$srcDir      = Join-Path $backendRoot "src"
$buildDir    = Join-Path $backendRoot "build"
$dlc         = if ($env:DLC) { $env:DLC } else { "C:\Progress\OpenEdge" }

# _progres.exe itself calls OS-GETENV("DLC") during PROPATH setup
# (compile.p) - $dlc above is only a local PowerShell variable, so if the
# calling shell never exported DLC as a real environment variable, ABL's
# OS-GETENV("DLC") comes back unknown (?), string-concatenation propagates
# that unknown value into the PROPATH assignment, and the whole compile
# fails immediately with "Unable to evaluate field for assignment. (143)"
# before a single file compiles. Make sure the child process always has it.
$env:DLC = $dlc

if (-not (Test-Path $buildDir)) {
    New-Item -ItemType Directory -Path $buildDir | Out-Null
}

$compileParam = "$srcDir;$buildDir"
$checkOnly = @(
    '3b-factuur-kandidaten.p'
    '4-project-plaatsing-kandidaten.p'
    '4-project-plaatsing-snapshot.p'
    '6-herstel-readonly.p'
    '2b-documenten-snapshot.p'
    '7-aanmaning-gebruik.p'
    '7-aanmaning-snapshot.p'
    '7-documenten-kandidaten.p'
    '7-documenten-pdf-test.p'
    'bouwbaarheid-sikta-offline.p'
    '7-etiketten-kandidaten.p'
    '7-etiketten-snapshot.p'
    '7-handelsdocument-finalise.p'
    '7-afkeur-boeken.p'
    '7-productie-etiketten-snapshot.p'
    '52-3-vervaldagbalans-check.p'
    '52-9-recupel-aangifte-v12.p'
    '3-kantoorplanning-v12.p'
    '53-prijs-kandidaten.p'
    '53-prijs-pariteit-start.p'
    '53-prijs-pariteit.p'
    '53-prijs-probe.p'
    '53-prijs-profielstats.p'
    '53-prijs-referentie.p'
)
foreach ($name in $checkOnly) {
    $file = Join-Path (Join-Path $backendRoot 'scripts\pilots') $name
    if (Test-Path -LiteralPath $file -PathType Leaf) { $compileParam += ";$file" }
}
$tempArgs = @()
if ($TempDirectory) { $tempArgs = @('-T', (Resolve-Path -LiteralPath $TempDirectory).ProviderPath) }
if ($TempDirectory) {
    $ErrorActionPreference = 'Continue'
}
try {
    $output = & "$dlc\bin\_progres.exe" -b @tempArgs -p "$PSScriptRoot\compile.p" -param $compileParam -db LunaNew -H lhdc01 -S 4500 -N TCP -cpstream UTF-8 -cpinternal UTF-8 2>&1
    $compileExit = $LASTEXITCODE
} finally {
    $ErrorActionPreference = 'Stop'
}
$output | ForEach-Object { $_.ToString() } | Write-Output

if ($output -match "ERROR compiling" -or $compileExit -ne 0) {
    Write-Error "Compile failed - see ERROR lines above."
    exit 1
}
