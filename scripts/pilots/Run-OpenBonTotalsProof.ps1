#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][switch]$ExclusiveMarcTestWindow,
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_-]*$')][string]$RunName = 'open-bon-totalen'
)

$ErrorActionPreference = 'Stop'
if (-not $ExclusiveMarcTestWindow -or $env:COMPUTERNAME -ine 'LH-BART') { throw 'Use an exclusive MarcTest window on LH-BART.' }
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$mainSha = 'c09987ca2365a37490bf0d435eaf00ee6153256c'
$root = 'C:\Users\Marc\docs-bewijs'
$properties = 'C:\OpenEdge\MarcOepas\conf\openedge.properties'
$target = 'C:\LunaWEB - Workspace\luna_backend\build'
$envFile = Join-Path (Split-Path -Parent $target) 'scripts\luna-env.local'
$env:DLC = 'C:\Progress\OpenEdge'
$progress = Join-Path $env:DLC 'bin\_progres.exe'
$dbArgs = '-db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA'
$base = 'http://127.0.0.1:8080/web'
$bonnen = @(2177759, 2177732, 5001024)
$headers = @{ Accept = 'application/json' }
$utf8 = [Text.UTF8Encoding]::new($false)

function Assert-Target {
    $source = [IO.File]::ReadAllText($properties)
    $web = [regex]::Match($source, '(?im)^\[MarcTest\.ROOT\.WEB\][ \t]*\r?\n((?:[^\[\r\n][^\r\n]*\r?\n|\r?\n)*)')
    $mapping = @(($web.Groups[1].Value -split '\r?\n') -match '^\s*handler38\s*=')
    if ($mapping.Count -ne 1 -or $mapping[0] -cnotmatch '^\s*handler38=Luna\.Web\.DocumentenHandler: /documenten\s*$') {
        throw 'Expected permanent handler38 for /documenten.'
    }
    $agent = [regex]::Match($source, '(?im)^\[AppServer\.Agent\.MarcTest\]\r?\n(?:(?!\[)[^\r\n]*\r?\n)*?\s*PROPATH\s*=\s*([^\r\n]+)')
    if (($agent.Groups[1].Value -split ',')[0].Trim().Trim('"') -ine $target) { throw 'Unexpected MarcTest build on PROPATH.' }
    $session = [regex]::Match($source, '(?im)^\[AppServer\.SessMgr\.MarcTest\]\r?\n(?:(?!\[)[^\r\n]*\r?\n)*?\s*agentStartupParam\s*=\s*([^\r\n]+)')
    $options = @([regex]::Matches($session.Groups[1].Value, '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
    foreach ($pair in @(@{ Key = '-db'; Value = 'LunaNew' }, @{ Key = '-H'; Value = 'lhdc01' }, @{ Key = '-S'; Value = '4500' })) {
        $index = [array]::IndexOf($options, $pair.Key)
        if ($index -lt 0 -or $index + 1 -ge $options.Count -or @($options -ieq $pair.Key).Count -ne 1 -or $options[$index + 1] -ine $pair.Value) {
            throw 'MarcTest is not pinned to LunaNew lhdc01:4500.'
        }
    }
    if ($options -cmatch '^-(?:S\d|db\S|pf\S|H\S)' -or $options -contains '3500' -or $session.Groups[1].Value -match '\\\s*$') {
        throw 'Unexpected MarcTest connection options.'
    }
    $pf = [array]::IndexOf($options, '-pf')
    if ($pf -ge 0) {
        $localPf = Join-Path (Split-Path -Parent $properties) 'openedge.pf'
        if ($pf + 1 -ge $options.Count -or @($options -ieq '-pf').Count -ne 1 -or
            @('${catalina.base}/conf/openedge.pf', $localPf.Replace('\', '/')) -notcontains $options[$pf + 1].Replace('\', '/')) {
            throw 'Unexpected MarcTest parameter file.'
        }
        $parameters = (Get-Content -LiteralPath $localPf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
        if ($parameters -cmatch '(?:^|[\s"])-(?:S|H|db|pf)') { throw 'Unexpected database options in openedge.pf.' }
    }
}

function Read-Http([string]$Path) {
    $response = Invoke-WebRequest -Uri "$base/$Path" -Headers $headers -Method Get -UseBasicParsing -TimeoutSec 30 -MaximumRedirection 0
    if ($response.StatusCode -ne 200 -or $response.Headers['Content-Type'] -notmatch 'application/json') {
        throw "Expected HTTP 200 JSON: $Path"
    }
    $response.RawContentStream.ToArray()
}

function Assert-Healthy {
    $body = $utf8.GetString([byte[]](Read-Http 'test')) | ConvertFrom-Json
    if ($body.database -cne 'LunaNew' -or $body.databaseConnected -isnot [bool] -or -not $body.databaseConnected) {
        throw 'MarcTest did not confirm LunaNew connected.'
    }
}

function Assert-WritesOff {
    $body = $utf8.GetString([byte[]](Read-Http 'documenten/config')) | ConvertFrom-Json
    if ($body.writesEnabled -isnot [bool] -or $body.writesEnabled) { throw 'Documenten writes must be off.' }
}

function Save-Documents([string]$Phase) {
    $results = @{}
    foreach ($nr in $bonnen) {
        $path = "documenten/orderbevestiging/$nr"
        $query = '?taal=nl&prijs=met&prijsBasis=netto'
        $raw = [byte[]](Read-Http "$path/preview$query")
        [IO.File]::WriteAllBytes((Join-Path $evidence "$Phase-$nr-preview.json"), $raw)
        $doc = $utf8.GetString($raw) | ConvertFrom-Json
        if ($doc.soort -cne 'orderbevestiging' -or $doc.nummer -ne $nr -or $doc.stempel -cne 'O' -or
            $doc.metPrijs -ne $true -or $doc.bedragen.munt -cne 'EUR') { throw "Unexpected fixture: $nr." }
        $pdf = $utf8.GetString([byte[]](Read-Http "$path/pdf$query")) | ConvertFrom-Json
        $bytes = [Convert]::FromBase64String($pdf.base64)
        if ($pdf.bestandsnaam -cne "orderbevestiging-$nr.pdf" -or $bytes.Length -lt 8 -or
            [Text.Encoding]::ASCII.GetString($bytes, 0, 8) -cne '%PDF-1.4') { throw "Invalid PDF: $nr." }
        [IO.File]::WriteAllBytes((Join-Path $evidence "$Phase-$nr.pdf"), $bytes)
        $results[$nr] = $doc
    }
    $results
}

function Get-FixtureKey([string]$Soort, [switch]$AllowAbsent) {
    $run3 = Join-Path $root 'run3'
    $file = Join-Path $run3 "$Soort-preview.json"
    if ($AllowAbsent -and -not (Test-Path -LiteralPath $file -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $run3 "$Soort-preview-404.json") -PathType Leaf)) { return -999999999 }
    $doc = [IO.File]::ReadAllText($file) | ConvertFrom-Json
    if ($doc.soort -cne $Soort -or $doc.nummer -notmatch '^[1-9][0-9]*$') { throw "Invalid run3 fixture: $Soort." }
    [int]$doc.nummer
}

function Invoke-AblBatch([string]$Arguments, [string]$Log) {
    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo.FileName = $progress
        $process.StartInfo.Arguments = "-b $Arguments -cpinternal UTF-8 -cpstream UTF-8"
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = $utf8
        $process.StartInfo.StandardErrorEncoding = $utf8
        if (-not $process.Start()) { throw "Could not start OpenEdge: $Log." }
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $finished = $process.WaitForExit(90000)
        if (-not $finished -and -not $process.HasExited) { $process.Kill() }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout, $stderr), 2000)) {
            throw "OpenEdge output did not close; no retry: $Log."
        }
        [IO.File]::WriteAllText($Log, $stdout.Result, $utf8)
        [IO.File]::WriteAllText("$Log.err", $stderr.Result, $utf8)
        if (-not $finished) { throw "OpenEdge timed out; no retry: $Log." }
        if ($process.ExitCode -ne 0 -or $stderr.Result.Length -ne 0) {
            throw "OpenEdge failed (exit=$($process.ExitCode), stderr chars=$($stderr.Result.Length)); no retry: $Log."
        }
        $stdout.Result -split '\r?\n' | ForEach-Object { $_.Trim().TrimStart([char]0xFEFF).Trim() }
    } finally { $process.Dispose() }
}

function Read-SnapshotMetrics([string[]]$Lines, [string]$Log) {
    $tables = 'afkeur,artikel,artlijn,artlog,bellijst,betaal,betlijn,bon,bonlijn,faclijn,factuur,klant,lever,levering,leverlijn,off_doc,offerte,offlijn,order,ordlijn,pakbon,paklijn,proflijn,proforma,voorschot' -split ','
    $metrics = @($Lines -cmatch '^[a-z_]+=[0-9]+\|[a-zA-Z0-9+/=]*$')
    $keys = @($metrics | ForEach-Object { ($_ -split '=', 2)[0] })
    $markers = @($Lines -ceq 'DOCUMENTEN_SNAPSHOT_OK').Count
    if ($markers -ne 1 -or $metrics.Count -ne $tables.Count -or
        @(Compare-Object -ReferenceObject $tables -DifferenceObject $keys -CaseSensitive).Count -ne 0) {
        throw "Invalid snapshot (markers=$markers, metrics=$($metrics.Count), expected=$($tables.Count)); no retry: $Log."
    }
    $metrics
}

function Save-Snapshot([string]$Phase) {
    $snapshot = Join-Path $PSScriptRoot '2b-documenten-snapshot.p'
    $quote = [IO.File]::ReadAllText((Join-Path $root 'run3\offerte-preview.json')) | ConvertFrom-Json
    if ($quote.versie -notmatch '^[0-9]+$') { throw 'Invalid run3 quotation version.' }
    $rows = foreach ($nr in $bonnen) {
        $keys = @((Get-FixtureKey 'offerte'), [int]$quote.versie, $nr, (Get-FixtureKey 'verzendnota'),
            (Get-FixtureKey 'proforma' -AllowAbsent), (Get-FixtureKey 'factuur'), (Get-FixtureKey 'leveranciersbestelling'),
            (Get-FixtureKey 'aflevernota' -AllowAbsent), (Get-FixtureKey 'aanmaning'), (Get-FixtureKey 'afkeurrapport')) -join ','
        $log = Join-Path $evidence "$Phase-$nr-snapshot.log"
        $lines = @(Invoke-AblBatch "-p `"$snapshot`" -param $keys $dbArgs" $log)
        foreach ($metric in (Read-SnapshotMetrics $lines $log)) { "$nr $metric" }
    }
    [IO.File]::WriteAllLines((Join-Path $evidence "$Phase-db.txt"), [string[]]$rows, $utf8)
    $rows
}

function Read-VatForSecondFixture {
    $probe = Join-Path $evidence 'vat-regime.p'
    @'
BLOCK-LEVEL ON ERROR UNDO, THROW.
FIND FIRST bon NO-LOCK WHERE bon.bonnr EQ 2177732.
FIND FIRST btw-reg NO-LOCK WHERE btw-reg.kode EQ bon.btw-reg.
IF btw-reg.sw1 EQ TRUE THEN DO:
    FIND FIRST btw-kode NO-LOCK WHERE btw-kode.kode EQ "3":u.
    PUT UNFORMATTED "FIXTURE_VAT=":u ROUND(3184 * btw-kode.btw / 100, 2) SKIP.
END.
ELSE PUT UNFORMATTED "FIXTURE_VAT=0":u SKIP.
'@ | Set-Content -LiteralPath $probe -Encoding ASCII
    $log = Join-Path $evidence 'vat-regime.log'
    $output = @(Invoke-AblBatch "-p `"$probe`" $dbArgs" $log)
    $rows = @($output -cmatch '^FIXTURE_VAT=[0-9]+(?:[.,][0-9]+)?$')
    if ($rows.Count -ne 1) { throw "Could not read fixture VAT regime/rate; no retry: $log." }
    [decimal]::Parse(($rows[0].Substring('FIXTURE_VAT='.Length).Replace(',', '.')), [Globalization.CultureInfo]::InvariantCulture)
}

function Assert-PdfTotals([int]$Nr, $Doc) {
    $pdf = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes((Join-Path $evidence "after-$Nr.pdf")))
    foreach ($field in @('netto', 'recupel', 'btw', 'inclusiefBtw')) {
        if ($field -eq 'recupel' -and $null -eq $Doc.bedragen.recupel) { continue }
        $number = ([decimal]$Doc.bedragen.$field).ToString('0.00', [Globalization.CultureInfo]::InvariantCulture).Replace('.', '[.,]')
        if ($pdf -cnotmatch ('\(' + [regex]::Escape($Doc.labels.$field) + ": $number EUR\)")) {
            throw "Expected $field in PDF $Nr."
        }
    }
}

function Compile-Build([string]$Checkout, [string]$Phase) {
    $log = Join-Path $evidence "$Phase-compile.log"
    & powershell.exe -NoProfile -File (Join-Path $Checkout 'scripts\compile.ps1') *> $log
    if ($LASTEXITCODE -ne 0 -or -not (Select-String -LiteralPath $log -Pattern 'Compiled \d+ file\(s\), 0 error\(s\)\.' -Quiet)) {
        throw "Compile failed: $log."
    }
}

function Deploy-Build([string]$Checkout, [string]$Phase) {
    $log = Join-Path $evidence "$Phase-restart.log"
    & (Join-Path $Checkout 'scripts\RestartMarcDev.ps1') -BuildPath (Join-Path $Checkout 'build') -EnvFile $envFile *> $log
    if (-not (Select-String -LiteralPath $log -SimpleMatch "Deploying compiled backend to $target for MarcTest." -Quiet)) {
        throw "Unexpected deployment target: $log."
    }
    Assert-Target
    Assert-Healthy
    Assert-WritesOff
}

Assert-Target
Assert-Healthy
$evidence = Join-Path $root $RunName
$worktree = Join-Path $root "$RunName-main"
if ((Test-Path -LiteralPath $evidence) -or (Test-Path -LiteralPath $worktree)) {
    $RunName += "-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    $evidence = Join-Path $root $RunName
    $worktree = Join-Path $root "$RunName-main"
}
$flags = @(Get-ChildItem Env: | Where-Object Name -Like '*_WRITES_ENABLED' | ForEach-Object { $_.Value })
if (Test-Path -LiteralPath $envFile -PathType Leaf) {
    foreach ($line in Get-Content -LiteralPath $envFile) {
        if ($line -match '^\s*\w+_WRITES_ENABLED\s*=(.*)$') { $flags += $Matches[1].Trim() }
    }
}
if (@($flags | Where-Object { $_ -notin @('', '0', 'false') }).Count) { throw 'A writes flag is enabled or unrecognized.' }
git -C $repo fetch --no-tags origin refs/heads/main
if ($LASTEXITCODE -ne 0) { throw 'Could not fetch main.' }
$currentMain = git -C $repo rev-parse FETCH_HEAD
if ($LASTEXITCODE -ne 0 -or $currentMain -cne $mainSha) { throw "Main changed from $mainSha; do not deploy." }
$pilotSha = git -C $repo rev-parse HEAD
if ($LASTEXITCODE -ne 0) { throw 'Could not identify candidate.' }
New-Item -ItemType Directory -Path $evidence | Out-Null
Write-Host "Private evidence: $evidence"

try {
    $headers['X-Auth-Token'] = $env:LUNA_CI_AUTH_TOKEN
    if ([string]::IsNullOrWhiteSpace($headers['X-Auth-Token'])) {
        $credential = Import-Clixml -LiteralPath 'C:\Users\Marc\.luna-pilot-cred.xml'
        if ($credential -isnot [PSCredential]) { throw 'Expected a DPAPI-encrypted PSCredential.' }
        $json = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
        $login = Invoke-RestMethod -Uri "$base/login" -Method Post -ContentType 'application/json; charset=utf-8' `
            -Body ($utf8.GetBytes($json)) -UseBasicParsing -TimeoutSec 20 -MaximumRedirection 0
        $headers['X-Auth-Token'] = $login.token
    }
    if ([string]::IsNullOrWhiteSpace($headers['X-Auth-Token'])) { throw 'Expected a pilot token.' }
} catch { throw 'MarcTest baseline login failed; no deployment attempted.' }
finally { Remove-Variable -Name credential, json, login -ErrorAction SilentlyContinue }

Assert-WritesOff
$dbBefore = @(Save-Snapshot 'before')
$before = Save-Documents 'before'
if ($before[2177759].bedragen.netto -ne 0 -or $before[2177759].bedragen.btw -ne 51.24 -or $before[2177759].bedragen.inclusiefBtw -ne 0 -or
    $before[2177732].bedragen.netto -ne 0 -or $before[2177732].bedragen.inclusiefBtw -ne 0) {
    throw 'Baseline no longer reproduces stale totals; no deployment attempted.'
}
$vat2177732 = Read-VatForSecondFixture
[IO.File]::WriteAllLines((Join-Path $evidence 'commits.txt'), [string[]]@("baseline/handback $mainSha", "candidate $pilotSha"), $utf8)

$build = Join-Path $repo 'build'
$marker = "open-bon-$([guid]::NewGuid()).marker"
$activeMarker = Join-Path $target $marker
$candidateMarker = Join-Path $build $marker
$mainAdded = $false
$restored = $false
$deployAttempted = $false
try {
    Compile-Build $repo 'candidate'
    $wrapper = Join-Path $evidence 'offline-wrapper.p'
    @'
PROPATH = ENTRY(1, SESSION:PARAMETER, "|") + "," + PROPATH.
RUN VALUE(ENTRY(2, SESSION:PARAMETER, "|")).
'@ | Set-Content -LiteralPath $wrapper -Encoding ASCII
    $offlineLog = Join-Path $evidence 'offline-pdf.log'
    $offline = @(Invoke-AblBatch "-p `"$wrapper`" -param `"$build|$PSScriptRoot\7-documenten-pdf-test.p`"" $offlineLog)
    if (@($offline -ceq 'DOCUMENTEN_PDF_TEST_OK').Count -ne 1) {
        throw "Offline PDF test failed: $offlineLog."
    }
    git -C $repo worktree add --detach $worktree $mainSha
    if ($LASTEXITCODE -ne 0) { throw 'Could not prepare the main handback worktree.' }
    $mainAdded = $true
    Compile-Build $worktree 'main'
    [IO.File]::WriteAllText($candidateMarker, $pilotSha, $utf8)

    $deployAttempted = $true
    try {
        Deploy-Build $repo 'candidate'
        if (-not (Test-Path -LiteralPath $activeMarker -PathType Leaf)) { throw 'Candidate activation marker missing.' }
        $after = Save-Documents 'after'
        $expected = @{
            2177759 = @(244, 0.01, 51.24, 295.25)
            2177732 = @(3184, 0, $vat2177732, (3184 + $vat2177732))
            5001024 = @(0, 0, 0, 0)
        }
        foreach ($nr in $bonnen) {
            $doc = $after[$nr]
            $amount = $doc.bedragen
            $want = $expected[$nr]
            if ($null -eq $amount.netto -or $null -eq $amount.btw -or $null -eq $amount.inclusiefBtw -or
                [decimal]$amount.netto -ne $want[0] -or [decimal]$amount.recupel -ne $want[1] -or
                [decimal]$amount.btw -ne $want[2] -or [decimal]$amount.inclusiefBtw -ne $want[3]) { throw "Unexpected totals: $nr." }
            if (($doc.regels | ConvertTo-Json -Compress -Depth 10) -cne ($before[$nr].regels | ConvertTo-Json -Compress -Depth 10)) {
                throw "Rendered lines changed: $nr."
            }
            Assert-PdfTotals $nr $doc
            Write-Host "$nr net=$($amount.netto), Recupel=$([decimal]$amount.recupel), VAT=$($amount.btw), gross=$($amount.inclusiefBtw)"
        }
    } finally {
        $dbAfter = @(Save-Snapshot 'after')
        $diff = @(Compare-Object -ReferenceObject $dbBefore -DifferenceObject $dbAfter | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" })
        [IO.File]::WriteAllLines((Join-Path $evidence 'diff.txt'), [string[]]$diff, $utf8)
        if ($diff.Count) { throw "Database diff is not empty. Keep evidence private: $evidence\diff.txt." }
        Write-Host 'Database diff: 0 lines (25 scoped tables per order).'
    }
} finally {
    try {
        if ($deployAttempted) {
            Deploy-Build $worktree 'main'
            if (Test-Path -LiteralPath $activeMarker) { throw 'Candidate marker remains after handback.' }
            $null = Read-Http 'documenten/werklijst?soort=offerte&limit=1'
            $restored = $true
            Write-Host "Restored main $mainSha; handler38 unchanged; LunaNew connected."
        }
    } catch {
        throw "Main handback not verified. Keep MarcTest reserved; staged worktree: $worktree. $($_.Exception.Message)"
    } finally {
        Remove-Variable -Name headers -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $candidateMarker) { Remove-Item -LiteralPath $candidateMarker }
        if ($mainAdded -and (-not $deployAttempted -or $restored)) {
            $mainBuild = Join-Path $worktree 'build'
            if (Test-Path -LiteralPath $mainBuild) { Remove-Item -LiteralPath $mainBuild -Recurse }
            git -C $repo worktree remove $worktree
            if ($LASTEXITCODE -ne 0) { throw "Could not remove the temporary worktree: $worktree." }
        }
    }
}
