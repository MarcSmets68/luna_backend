[CmdletBinding()]
param(
    [string]$Repository = (Get-Location).Path,
    [string]$OutputRoot = (Join-Path $PSScriptRoot 'week53-output'),
    [switch]$PilotsOnly,
    [switch]$CompileOnly
)

$ErrorActionPreference = 'Stop'
if ($PilotsOnly -and $CompileOnly) { throw 'Use either -PilotsOnly or -CompileOnly, not both.' }
if ($env:COMPUTERNAME -ine 'LH-BART') { throw 'Run only on LH-BART.' }
$repo = (Resolve-Path -LiteralPath $Repository).ProviderPath
$dlc = if ($env:DLC) { $env:DLC } else { 'C:\Progress\OpenEdge' }
$pro = Join-Path $dlc 'bin\_progres.exe'
if (-not (Test-Path -LiteralPath $pro -PathType Leaf)) { throw "OpenEdge was not found at $pro." }
$stamp = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$run = (New-Item -ItemType Directory -Path (Join-Path $OutputRoot $stamp) -Force).FullName
$branches = [ordered]@{
    article = 'devin/1797863534-k1-k5-article-pricing'
    form = 'devin/1797863629-k1-k5-form-calculation'
}

function Invoke-Git {
    & git -C $repo @args
    if ($LASTEXITCODE -ne 0) { throw "Git failed with exit $LASTEXITCODE." }
}

function Invoke-Pilot([string]$Name, [string]$Output, [string]$Fixture) {
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $pro
    $start.Arguments = '-b -T "{0}" -p "{1}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8' -f $scratch, (Join-Path $pilots $Name)
    if ($Fixture) { $start.Arguments += ' -param "{0}"' -f $Fixture }
    $start.EnvironmentVariables['DLC'] = $dlc
    $start.EnvironmentVariables['PROPATH'] = $pilots
    $start.WorkingDirectory = $pilots
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $start.StandardErrorEncoding = [Text.Encoding]::UTF8
    $process = [Diagnostics.Process]::Start($start)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $timedOut = -not $process.WaitForExit(300000)
        if ($timedOut) { $process.Kill() }
        $process.WaitForExit()
        [IO.File]::WriteAllText($Output, $stdout.Result, [Text.Encoding]::UTF8)
        [IO.File]::WriteAllText("$Output.stderr.txt", $stderr.Result, [Text.Encoding]::UTF8)
        if ($timedOut) { throw "Pilot timed out: $Name $Fixture; see $Output" }
        if ($process.ExitCode -ne 0 -or $stderr.Result.Trim()) {
            throw "Pilot failed: $Name $Fixture (exit $($process.ExitCode)); see $Output"
        }
    } finally {
        $process.Dispose()
    }
}

$failures = @()
$branchNames = if ($PilotsOnly -or $CompileOnly) { 'form' } else { $branches.Keys }
foreach ($name in $branchNames) {
    $branch = $branches[$name]
    $tree = Join-Path $run $name
    $compileLog = Join-Path $run "$name-compile.txt"
    $created = $false
    try {
        $scratch = (New-Item -ItemType Directory -Path (Join-Path $run "$name-temp")).FullName
        Invoke-Git fetch origin "refs/heads/$branch"
        $revision = (Invoke-Git rev-parse FETCH_HEAD).Trim()
        $revision | Set-Content -LiteralPath (Join-Path $run "$name-revision.txt")
        Invoke-Git worktree add --detach $tree $revision
        $created = $true
        if (-not $PilotsOnly) {
            # compile.ps1 may call exit on failure; isolate it from this runner.
            & powershell.exe -NoProfile -File (Join-Path $tree 'scripts\compile.ps1') -BackendRoot $tree -TempDirectory $scratch *> $compileLog
            if ($LASTEXITCODE -ne 0 -or -not (Select-String -LiteralPath $compileLog -Pattern 'Compiled [1-9][0-9]* file\(s\), 0 error\(s\)\.' -Quiet)) {
                throw "Compile failed or did not report zero errors; see $compileLog"
            }
            Move-Item -LiteralPath (Join-Path $tree 'build') -Destination (Join-Path $run "$name-build")
        }
        if ($CompileOnly -or $name -ne 'form') { continue }
        $pilots = Join-Path $tree 'scripts\pilots'
        $candidates = Join-Path $run 'candidates.csv'
        Invoke-Pilot '53-prijs-kandidaten.p' $candidates
        if (-not (Select-String -LiteralPath $candidates -Pattern '^WEEK53_CANDIDATES_OK$' -Quiet)) {
            throw "Candidate selection did not finish; see $candidates"
        }
        $rows = @(Get-Content -LiteralPath $candidates | Where-Object { $_ -match '^\s*\d+;(?:\d+;){2}\d+\s*$' })
        if (-not $rows.Count) { throw "No fixture rows found; see $candidates" }
        foreach ($row in $rows) {
            $profile, $offnr, $versie, $bonnr = $row.Trim().Split(';')
            try {
                Invoke-Pilot '53-prijs-referentie.p' (Join-Path $run "reference-$profile.csv") "$offnr,$versie,$bonnr,herprijs"
                if (-not (Select-String -LiteralPath (Join-Path $run "reference-$profile.csv") -Pattern '^WEEK53_REFERENCE_OK$' -Quiet)) {
                    throw "Reference did not finish for profile $profile"
                }
            } catch { $failures += $_.Exception.Message }
        }
        $missing = @(1..10 | Where-Object { $_ -notin ($rows | ForEach-Object { [int]($_.Trim().Split(';')[0]) }) })
        if ($missing.Count) { $failures += "Missing fixture profiles $($missing -join ', '); see $candidates" }
    } catch { $failures += "$($name): $($_.Exception.Message)" }
    finally {
        if ($created) {
            try { Invoke-Git worktree remove $tree }
            catch { $failures += "Worktree retained at ${tree}: $($_.Exception.Message)" }
        }
    }
}
if ($failures.Count) {
    $failures | Set-Content -LiteralPath (Join-Path $run 'failures.txt')
    throw "Week 53 incomplete. See $run."
}
$runDescription = if ($PilotsOnly) { 'read-only pilot' } elseif ($CompileOnly) { 'form compile' } else { 'compile and read-only pilot' }
Write-Host "Week 53 $runDescription output: $run"
