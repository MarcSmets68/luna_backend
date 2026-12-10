#requires -Version 5.1
param(
    [Parameter(Mandatory)][hashtable]$Variables,
    [Parameter(Mandatory)][string]$Token,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [switch]$AbsentProforma,
    [switch]$AbsentAflevernota
)
$ErrorActionPreference = 'Stop'
$npx = Get-Command npx.cmd -CommandType Application
New-Item -ItemType Directory -Path $OutputDirectory | Out-Null
$reportPath = Join-Path $OutputDirectory 'results.json'
$arguments = @('--yes', '@usebruno/cli@4.4.0', 'run', 'Documenten', '--noproxy', '--reporter-json', $reportPath,
    '--reporter-skip-all-headers', '--reporter-skip-body',
    '--env-var', 'authToken={{process.env.LUNA_DOCUMENTEN_BRUNO_TOKEN}}')
foreach ($entry in $Variables.GetEnumerator()) { $arguments += @('--env-var', "$($entry.Key)=$($entry.Value)") }

$previous = $env:LUNA_DOCUMENTEN_BRUNO_TOKEN
Push-Location (Join-Path $PSScriptRoot '..\..\bruno')
try {
    $env:LUNA_DOCUMENTEN_BRUNO_TOKEN = $Token
    & {
        $ErrorActionPreference = 'Continue'
        & $npx.Source @arguments *> $null
    }
    $bruExit = $LASTEXITCODE
} finally {
    $env:LUNA_DOCUMENTEN_BRUNO_TOKEN = $previous
    Pop-Location
}

if (-not (Test-Path -LiteralPath $reportPath -PathType Leaf)) { throw "Bruno did not produce a report (exit $bruExit)." }
$raw = [IO.File]::ReadAllText($reportPath)
if ($raw.Contains($Token)) {
    Remove-Item -LiteralPath $reportPath
    throw 'Bruno emitted the authentication token; the report was removed.'
}
$allResults = @((ConvertFrom-Json -InputObject $raw) | ForEach-Object { $_.results })
$results = @($allResults | Where-Object { $_.test.filename -match '^Documenten[\\/]' })
if (@($allResults | Where-Object { $_.test.filename -notmatch '^Documenten[\\/]' -and $_.status -ne 'skipped' }).Count) {
    throw 'Bruno ran a request outside the Documenten folder.'
}
$passed = 0
$absent = 0
$unexpected = 0
$names = @{}
foreach ($result in $results) {
    $name = Split-Path -Leaf $result.test.filename
    if ($names.ContainsKey($name)) { throw "Duplicate Bruno result: $name" }
    $names[$name] = $true
    $expectsMissing = ($AbsentProforma -and $name -like 'proforma *.bru') -or
        ($AbsentAflevernota -and $name -like 'aflevernota *.bru')
    $failedAssertions = @($result.assertionResults | Where-Object { $_.status -ne 'pass' })
    $failedTests = @($result.testResults | Where-Object { $_.status -ne 'pass' })
    if ($expectsMissing -and $result.response.status -eq 404 -and $failedAssertions.Count -gt 0) { $absent++ }
    elseif (-not $expectsMissing -and $result.status -eq 'pass' -and $result.response.status -eq 200 -and
        $failedAssertions.Count -eq 0 -and $failedTests.Count -eq 0) { $passed++ }
    else { $unexpected++ }
}
$expectedAbsent = 3 * ([int]$AbsentProforma.IsPresent + [int]$AbsentAflevernota.IsPresent)
if ($results.Count -ne 28 -or $absent -ne $expectedAbsent -or $unexpected -ne 0 -or
    ($expectedAbsent -eq 0 -and $bruExit -ne 0)) {
    throw "Bruno: $passed passed, $absent expected HTTP 404s, $unexpected unexpected; see results.json."
}
"Bruno: $passed passed, $absent expected HTTP 404s, $unexpected unexpected."
