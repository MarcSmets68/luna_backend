[CmdletBinding()]
param(
    [string]$Repository = (Get-Location).Path,
    [string]$OutputRoot = (Join-Path $PSScriptRoot 'week53-output'),
    [switch]$PilotsOnly,
    [switch]$CompileOnly,
    [switch]$Stats,
    [ValidateRange(1, 20000)]
    [int]$CandidateWindow = 2000,
    [ValidateRange(0, 5)]
    [int]$OlderWindows = 0,
    [ValidateRange(15, 3600)]
    [int]$CandidateTimeoutSeconds = 180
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

function Invoke-Pilot([string]$Name, [string]$Output, [int]$TimeoutSeconds, [string]$Fixture, [string]$Reference) {
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $pro
    $start.Arguments = '-b -T "{0}" -p "{1}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8' -f $scratch, (Join-Path $pilots $Name)
    if ($Fixture) { $start.Arguments += ' -param "{0}"' -f $Fixture }
    $start.EnvironmentVariables['DLC'] = $dlc
    $start.EnvironmentVariables['PROPATH'] = "$pilots,$(Join-Path $tree 'src'),$(Join-Path $dlc 'tty')"
    if ($Name -eq '53-prijs-pariteit-start.p') {
        $start.EnvironmentVariables['WEEK53_FORM_BUILD'] = $build
        $start.EnvironmentVariables['WEEK53_PILOTS'] = $pilots
    }
    if ($Reference) { $start.EnvironmentVariables['WEEK53_REFERENCE'] = $Reference }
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
        $timedOut = -not $process.WaitForExit(1000 * $TimeoutSeconds)
        if ($timedOut) { $process.Kill() }
        $process.WaitForExit()
        [IO.File]::WriteAllText($Output, $stdout.Result, [Text.Encoding]::UTF8)
        [IO.File]::WriteAllText("$Output.stderr.txt", $stderr.Result, [Text.Encoding]::UTF8)
        if ($timedOut) {
            $lastProgress = $stdout.Result -split '\r?\n' | Where-Object { $_ -like 'WEEK53 *' } | Select-Object -Last 1
            if (-not $lastProgress) { $lastProgress = 'no progress received' }
            throw "Pilot timed out after ${TimeoutSeconds}s: $Name ($lastProgress); see $Output"
        }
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
    $build = Join-Path $run "$name-build"
    $compileLog = Join-Path $run "$name-compile.txt"
    $created = $false
    try {
        $scratch = (New-Item -ItemType Directory -Path (Join-Path $run "$name-temp")).FullName
        Invoke-Git fetch origin "refs/heads/$branch"
        $revision = (Invoke-Git rev-parse FETCH_HEAD).Trim()
        $revision | Set-Content -LiteralPath (Join-Path $run "$name-revision.txt")
        Invoke-Git worktree add --detach $tree $revision
        $created = $true
        # compile.ps1 may call exit on failure; isolate it from this runner.
        & powershell.exe -NoProfile -File (Join-Path $tree 'scripts\compile.ps1') -BackendRoot $tree -TempDirectory $scratch *> $compileLog
        if ($LASTEXITCODE -ne 0 -or -not (Select-String -LiteralPath $compileLog -Pattern 'Compiled [1-9][0-9]* file\(s\), 0 error\(s\)\.' -Quiet)) {
            throw "Compile failed or did not report zero errors; see $compileLog"
        }
        Move-Item -LiteralPath (Join-Path $tree 'build') -Destination $build
        if ($CompileOnly -or $name -ne 'form') { continue }
        foreach ($class in @('FormPricingBE', 'PricingEngineBE', 'BtwBerekeningBE')) {
            $rcode = Join-Path $build "Luna/BusinessLogic/$class.r"
            if (-not (Test-Path -LiteralPath $rcode -PathType Leaf)) {
                throw "Fetched form revision $revision did not produce $rcode; see $compileLog"
            }
        }
        $pilots = Join-Path $tree 'scripts\pilots'
        $probe = Join-Path $run 'connectivity.txt'
        Invoke-Pilot '53-prijs-probe.p' $probe 15
        if (-not (Select-String -LiteralPath $probe -Pattern '^WEEK53_4500_OK$' -Quiet)) {
            throw "LunaNew TEST 4500 probe did not succeed; see $probe"
        }
        $window = ",$CandidateWindow"
        if ($Stats) {
            $statsOutput = Join-Path $run 'profile-stats.csv'
            Invoke-Pilot '53-prijs-profielstats.p' $statsOutput $CandidateTimeoutSeconds $window
            if (-not (Select-String -LiteralPath $statsOutput -Pattern '^WEEK53_STATS_OK$' -Quiet)) {
                throw "Profile statistics did not finish; see $statsOutput"
            }
        }
        $candidates = Join-Path $run 'candidates.csv'
        $candidateArgs = if ($OlderWindows) { "$window,$OlderWindows" } else { $window }
        Invoke-Pilot '53-prijs-kandidaten.p' $candidates $CandidateTimeoutSeconds $candidateArgs
        if ($Stats) {
            $reasonRows = @(Get-Content -LiteralPath $candidates | Where-Object { $_ -like 'PROFILE_REASON;*' })
            Add-Content -LiteralPath $statsOutput -Encoding UTF8 -Value (@('PROFILE_REASON;profile;condition;count') + $reasonRows)
        }
        if (-not (Select-String -LiteralPath $candidates -Pattern '^WEEK53_CANDIDATES_OK$' -Quiet)) {
            throw "Candidate selection did not finish; see $candidates"
        }
        $rows = @(Get-Content -LiteralPath $candidates | Where-Object { $_ -match '^\s*\d+;(?:\d+;){2}\d+\s*$' })
        if (-not $rows.Count) { throw "No fixture rows found; see $candidates" }
        foreach ($row in $rows) {
            $profile, $offnr, $versie, $bonnr = $row.Trim().Split(';')
            $reference = Join-Path $run "reference-$profile.csv"
            try {
                Invoke-Pilot '53-prijs-referentie.p' $reference 60 "$offnr,$versie,$bonnr"
                if (-not (Select-String -LiteralPath $reference -Pattern '^WEEK53_REFERENCE_OK$' -Quiet)) {
                    throw "Reference did not finish for profile $profile"
                }
            } catch { $failures += $_.Exception.Message; continue }
            try {
                $parity = Join-Path $run "parity-$profile.csv"
                Invoke-Pilot '53-prijs-pariteit-start.p' $parity 60 "$profile,$offnr,$versie,$bonnr" $reference
                $summary = Select-String -LiteralPath $parity -Pattern "^PARITY $profile (OK 0|DIFF [1-9][0-9]*)$"
                if (-not $summary) { throw "Parity did not finish for profile $profile; see $parity" }
                Write-Host $summary.Line
                if ($summary.Line -like '* DIFF *') { $failures += "$($summary.Line); see $parity" }
            } catch { $failures += $_.Exception.Message }
            if ($profile -eq '7' -and $offnr -ne '0') {
                try {
                    $tierReference = Join-Path $run 'net-tier-reference-7.csv'
                    Invoke-Pilot '53-prijs-referentie.p' $tierReference 60 "$offnr,$versie,0,herprijs"
                    if (-not (Select-String -LiteralPath $tierReference -Pattern '^WEEK53_REFERENCE_OK$' -Quiet)) {
                        throw "Net-tier reprice reference did not finish; see $tierReference"
                    }
                    $tierParity = Join-Path $run 'net-tier-parity-7.csv'
                    Invoke-Pilot '53-prijs-pariteit-start.p' $tierParity 60 "$profile,$offnr,$versie,0,herprijs" $tierReference
                    $summary = Select-String -LiteralPath $tierParity -Pattern '^PARITY 7 (OK 0|DIFF [1-9][0-9]*)$'
                    if (-not $summary) { throw "Net-tier reprice parity did not finish; see $tierParity" }
                    Write-Host "Explicit net-tier reprice: $($summary.Line)"
                    if ($summary.Line -like '* DIFF *') { $failures += "Explicit net-tier reprice: $($summary.Line); see $tierParity" }
                } catch { $failures += $_.Exception.Message }
            }
        }
        try {
            $action = Join-Path $run 'parity-11.csv'
            Invoke-Pilot '53-prijs-pariteit-start.p' $action 60 '11,0,0,0'
            $summary = Select-String -LiteralPath $action -Pattern '^(PARITY 11 (OK 0|DIFF [1-9][0-9]*)|WEEK53_ACTION_GAP)$'
            if (-not $summary) { throw "Action check did not finish; see $action" }
            Write-Host $summary.Line
            if ($summary.Line -eq 'WEEK53_ACTION_GAP') {
                $failures += 'No active action in TEST; use bruno/Pricing/FormulierActieprijs.bru with a seeded action fixture.'
            } elseif ($summary.Line -like '* DIFF *') { $failures += "$($summary.Line); see $action" }
        } catch { $failures += $_.Exception.Message }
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
