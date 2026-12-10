#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][switch]$ExclusiveMarcTestWindow,
    [ValidatePattern('^run[0-9]+$')][string]$RunName = 'run5'
)

$ErrorActionPreference = 'Stop'
$worktree = 'C:\Users\Marc\docs-wt'
$branch = 'devin/1796891499-documenten-encoding'
$root = 'C:\Users\Marc\docs-bewijs'
$run3 = Join-Path $root 'run3'
$evidence = Join-Path $root $RunName
$credential = 'C:\Users\Marc\.luna-pilot-cred.xml'
$instance = 'C:\OpenEdge\MarcOepas'
$properties = Join-Path $instance 'conf\openedge.properties'
$openEdge = 'C:\Progress\OpenEdge'
$utf8 = [Text.UTF8Encoding]::new($false)

if (-not $ExclusiveMarcTestWindow -or $env:COMPUTERNAME -ine 'LH-BART' -or
    $PSScriptRoot -ine (Join-Path $worktree 'scripts\pilots')) {
    throw 'Run from docs-wt on LH-BART only after MarcTest has been released and the exclusive window agreed.'
}
$lakBaselinePath = Join-Path $root "$RunName-lakproductie-before.json"
if ((Test-Path -LiteralPath $evidence) -or (Test-Path -LiteralPath $lakBaselinePath)) {
    throw "$RunName already has evidence; choose another run name."
}
$null = Get-Command npx.cmd -CommandType Application
foreach ($file in @($credential, (Join-Path $run3 'deployment.txt'), (Join-Path $run3 'summary.txt'))) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Required file not found: $file" }
}
if (@(git -C $worktree status --porcelain).Count -ne 0 -or $LASTEXITCODE -ne 0 -or
    (Test-Path -LiteralPath (Join-Path $worktree 'scripts\luna-env.local'))) {
    throw 'Expected a clean, dedicated docs-wt without scripts\luna-env.local.'
}
$sha = git -C $worktree rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $sha -cnotmatch '^[0-9a-f]{40}$') { throw 'Cannot identify docs-wt HEAD.' }
$fetched = git -C $worktree rev-parse FETCH_HEAD
$fetchOk = $LASTEXITCODE -eq 0 -and $sha -ceq $fetched
$fetchFile = git -C $worktree rev-parse --path-format=absolute --git-path FETCH_HEAD
if (-not $fetchOk -or $LASTEXITCODE -ne 0 -or
    -not (Select-String -LiteralPath $fetchFile -SimpleMatch "branch '$branch'" -Quiet)) {
    throw 'First fetch the documenten origin branch and check out FETCH_HEAD as shown in the pilot README.'
}

$fixtures = @{ CredentialFile = $credential; OutputDirectory = $evidence; RunBruno = $true }
$parameters = [ordered]@{ offerte = 'Offnr'; orderbevestiging = 'Bonnr'; verzendnota = 'Paknr'; factuur = 'Facnr'
    leveranciersbestelling = 'Ordnr'; aanmaning = 'AanmaningKlnr'; afkeurrapport = 'AfkeurRapnr'
    proforma = 'ProformaNr'; aflevernota = 'AflevernotaNr' }
foreach ($kind in $parameters.Keys) {
    $file = Join-Path $run3 "$kind-preview.json"
    if (-not (Test-Path -LiteralPath $file -PathType Leaf) -and $kind -in @('proforma', 'aflevernota')) {
        if (-not (Test-Path -LiteralPath (Join-Path $run3 "$kind-preview-404.json") -PathType Leaf)) {
            throw "run3 does not establish the fixture or absent probe for $kind."
        }
        continue
    }
    $doc = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file))
    if ($doc.soort -cne $kind -or $doc.nummer -notmatch '^[1-9][0-9]*$') { throw "Invalid run3 fixture: $kind." }
    $fixtures[$parameters[$kind]] = [int]$doc.nummer
    if ($kind -eq 'offerte') {
        if ($doc.versie -notmatch '^[0-9]+$') { throw 'Invalid run3 offerte version.' }
        $fixtures.Versie = [int]$doc.versie
    }
}

$byteEncoding = [Text.Encoding]::GetEncoding(28591)
function Add-DocumentenMapping([string]$Source) {
    if ($Source.Contains([char]0) -or $Source -match '(?<!\r)\n|\r(?!\n)') { throw 'Expected byte-oriented CRLF openedge.properties.' }
    $bom = $byteEncoding.GetString([byte[]](239, 187, 191))
    $headers = [regex]::Matches($Source, "(?im)^(?:$bom)?[ \t]*\[MarcTest\.ROOT\.WEB\][ \t]*\r\n")
    if ($headers.Count -ne 1) { throw 'Expected one [MarcTest.ROOT.WEB] section.' }
    $insert = $headers[0].Index + $headers[0].Length
    $web = ($Source.Substring($insert) -split '(?m)^[ \t]*\[', 2)[0]
    $entries = @([regex]::Matches($web, '(?im)^[ \t]*handler[0-9]+[ \t]*=[^\r\n]*') |
        ForEach-Object { $_.Value })
    $matchesForDocumenten = @($entries -match '^[ \t]*handler0*38[ \t]*=|DocumentenHandler|/documenten')
    if ($matchesForDocumenten.Count -eq 0) {
        return $Source.Insert($insert, "handler38=Luna.Web.DocumentenHandler: /documenten`r`n")
    }
    if ($matchesForDocumenten.Count -eq 1 -and $matchesForDocumenten[0] -cmatch $documentenMapping) { return $Source }
    throw 'MarcTest handler38 or the /documenten route conflicts; no changes made.'
}

$documentenMapping = '^[ \t]*handler38[ \t]*=[ \t]*Luna\.Web\.DocumentenHandler:[ \t]*/documenten[ \t]*\r?$'
$bytes = [IO.File]::ReadAllBytes($properties)
$source = $byteEncoding.GetString($bytes)
$mapped = Add-DocumentenMapping $source
$updated = $byteEncoding.GetBytes($mapped)

$startup = [regex]::Matches($source, '(?m)^\[AppServer\.SessMgr\.MarcTest\]\r\n(?:(?![ \t]*\[)[^\r\n]*\r\n)*?[ \t]*agentStartupParam[ \t]*=[ \t]*([^\r\n]+)')
if ($startup.Count -ne 1) { throw 'Expected one MarcTest agentStartupParam.' }
$options = @([regex]::Matches($startup[0].Groups[1].Value, '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
foreach ($pair in @(@{ Key = '-db'; Value = 'LunaNew' }, @{ Key = '-H'; Value = 'lhdc01' }, @{ Key = '-S'; Value = '4500' })) {
    $i = [array]::IndexOf($options, $pair.Key)
    if ($i -lt 0 -or $i + 1 -ge $options.Count -or @($options -ieq $pair.Key).Count -ne 1 -or $options[$i + 1] -ine $pair.Value) {
        throw 'Expected MarcTest on lhdc01:4500; no changes made.'
    }
}
if ($options -cmatch '^-(?:S\d|db\S|pf\S|H\S)' -or $options -contains '3500' -or $startup[0].Groups[1].Value -match '\\\s*$') {
    throw 'Unexpected MarcTest connection options; no changes made.'
}
$agent = [regex]::Match($source, '(?m)^\[AppServer\.Agent\.MarcTest\]\r\n(?:(?![ \t]*\[)[^\r\n]*\r\n)*?[ \t]*PROPATH[ \t]*=[ \t]*([^,\r\n]+)')
if (-not $agent.Success) { throw 'Expected MarcTest build on PROPATH.' }
$target = $agent.Groups[1].Value.Trim().Trim('"')
if ($target -notmatch '^[a-zA-Z]:[\\/].+[\\/]build[\\/]?$') { throw 'Unexpected MarcTest build path.' }
$envFile = Join-Path (Split-Path -Parent ($target.TrimEnd('\', '/'))) 'scripts\luna-env.local'
$flags = @(Get-ChildItem Env: | Where-Object Name -Like '*_WRITES_ENABLED' | ForEach-Object { $_.Value })
if (Test-Path -LiteralPath $envFile -PathType Leaf) {
    foreach ($line in Get-Content -LiteralPath $envFile) {
        if ($line -match '^\s*\w+_WRITES_ENABLED\s*=(.*)$') { $flags += $Matches[1].Trim() }
    }
}
if (@($flags | Where-Object { $_ -notin @('', '0', 'false') }).Count) { throw 'A write flag is enabled or unrecognized; no changes made.' }

$compileLog = Join-Path $root "$RunName-compile.log"
$env:DLC = $openEdge
& powershell.exe -NoProfile -File (Join-Path $worktree 'scripts\compile.ps1') *> $compileLog
if ($LASTEXITCODE -ne 0) { throw "Compile failed. See $compileLog." }
$compile = Select-String -LiteralPath $compileLog -Pattern 'Compiled \d+ file\(s\), 0 error\(s\)\.' | Select-Object -Last 1
if (-not $compile) { throw "No zero-error compile marker. See $compileLog." }
Write-Host $compile.Line.Trim()

$progress = Join-Path $openEdge 'bin\_progres.exe'
$build = Join-Path $worktree 'build'
. (Join-Path $worktree 'scripts\MarcTestUitvoeringMapping.ps1')
$mapping = @{
    PropertiesPath = $properties
    SourceBytes = $updated
    HasHandler = (Test-Path -LiteralPath (Join-Path $build 'Luna\Web\NPPUitvoeringHandler.r') -PathType Leaf)
}
$change = Get-MarcTestUitvoeringConfig @mapping
if ($null -ne $change) { $mapping.SourceBytes = $change.Updated }
$mapping.HasHandler = Test-Path -LiteralPath (Join-Path $build 'Luna\Web\ProjectPlaatsingHandler.r') -PathType Leaf
$change = Get-MarcTestUitvoeringConfig @mapping -Route '/project' -HandlerClass 'Luna.Web.ProjectPlaatsingHandler' -DetailProbe '/1'
$deployedProperties = if ($null -ne $change) { $change.Updated } else { $mapping.SourceBytes }
if ($byteEncoding.GetString($deployedProperties) -cnotmatch ('(?m)' + $documentenMapping)) {
    throw 'RestartMarcDev would renumber the document handler; no changes made.'
}
$wrapper = Join-Path $root ("$RunName-pdf-{0}.p" -f [guid]::NewGuid())
try {
    @'
PROPATH = ENTRY(1, SESSION:PARAMETER, "|") + "," + PROPATH.
RUN VALUE(ENTRY(2, SESSION:PARAMETER, "|")).
'@ | Set-Content -LiteralPath $wrapper -Encoding ASCII
    $offlineLog = Join-Path $root "$RunName-pdf-test.log"
    & $progress -b -p $wrapper -param "$build|$PSScriptRoot\7-documenten-pdf-test.p" -cpinternal UTF-8 -cpstream UTF-8 *> $offlineLog
    if ($LASTEXITCODE -ne 0 -or -not (Select-String -LiteralPath $offlineLog -Pattern '^\s*DOCUMENTEN_PDF_TEST_OK\s*$' -Quiet)) {
        throw "Offline PDF test failed. See $offlineLog."
    }
    Write-Host 'DOCUMENTEN_PDF_TEST_OK'
} finally {
    if (Test-Path -LiteralPath $wrapper) { Remove-Item -LiteralPath $wrapper }
}

$candidateLog = Join-Path $root "$RunName-candidates.log"
& $progress -b -p (Join-Path $PSScriptRoot '7-documenten-kandidaten.p') -param 'factuur-totalen' `
    -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8 *> $candidateLog
if ($LASTEXITCODE -ne 0 -or -not (Select-String -LiteralPath $candidateLog -Pattern '^\s*DOCUMENTEN_TOTALEN_KANDIDATEN_OK\s*$' -Quiet)) {
    throw "Read-only invoice lookup failed (no retry). See $candidateLog."
}
$candidate = Select-String -LiteralPath $candidateLog -Pattern '^\s*DOCUMENTEN_TOTALEN_FACNR=\s*([0-9]+)\s*$'
if ($candidate) { $fixtures.ExtraFacnr = [int]$candidate.Matches[0].Groups[1].Value }
else { Write-Host 'No invoice with discount, Recupel and advance found on 4500; targeted coverage is offline only.' }

function Save-LakproductieEncoding([hashtable]$Headers, [string]$Path) {
    $response = Invoke-WebRequest -Uri 'http://127.0.0.1:8080/web/lakproduktie' -Headers $Headers `
        -Method Get -UseBasicParsing -TimeoutSec 90 -MaximumRedirection 0
    if ($response.StatusCode -ne 200 -or $response.Headers['Content-Type'] -notmatch '^application/json(?:\s*;|$)') {
        throw 'Expected HTTP 200 JSON from GET /web/lakproduktie.'
    }
    $body = $response.RawContentStream.ToArray()
    [IO.File]::WriteAllBytes($Path, $body)
    $strictUtf8 = [Text.UTF8Encoding]::new($false, $true)
    $raw = $strictUtf8.GetString($body)
    $data = ConvertFrom-Json -InputObject $raw
    if ($null -eq $data.items) { throw 'Expected a Lakproductie items array.' }
    $dot = [string][char]0x00B7
    $brokenDot = [string][char]0x00C2 + $dot
    $labels = @($data.items | ForEach-Object { $_.groepeerKleur })
    [pscustomobject]@{
        HasMiddleDot = @($labels -like "* $dot *").Count -gt 0
        HasMojibake = $raw.Contains([char]0x00C3) -or $raw -match '\\u00c3' -or @($labels -like "*$brokenDot*").Count -gt 0
    }
}

$backup = Join-Path $root ("$RunName-openedge-{0}.bak" -f [guid]::NewGuid())
$pending = "$properties-docs-$([guid]::NewGuid())"
$test = Invoke-RestMethod -Uri 'http://127.0.0.1:8080/web/test' -Method Get -UseBasicParsing -TimeoutSec 10 -MaximumRedirection 0
if ($test.database -cne 'LunaNew' -or $test.databaseConnected -isnot [bool] -or -not $test.databaseConnected) {
    throw 'MarcTest baseline is not connected to LunaNew; no changes made.'
}
$lakCredential = Import-Clixml -LiteralPath $credential
if ($lakCredential -isnot [PSCredential]) { throw 'Expected a DPAPI-encrypted PSCredential.' }
try {
    $loginJson = @{ kode = $lakCredential.UserName; password = $lakCredential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    $login = Invoke-RestMethod -Uri 'http://127.0.0.1:8080/web/login' -Method Post -UseBasicParsing `
        -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($loginJson)) -TimeoutSec 20 -MaximumRedirection 0
    if ([string]::IsNullOrWhiteSpace($login.token)) { throw 'Empty authentication token.' }
    $lakHeaders = @{ Accept = 'application/json'; 'X-Auth-Token' = $login.token }
} catch {
    throw 'MarcTest baseline login failed; no changes made.'
} finally {
    Remove-Variable -Name lakCredential, loginJson, login -ErrorAction SilentlyContinue
}
$lakBefore = Save-LakproductieEncoding -Headers $lakHeaders -Path $lakBaselinePath

$original = [Convert]::ToBase64String($bytes)
try {
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($properties)) -cne $original) {
        throw 'openedge.properties changed since preflight; no changes made.'
    }
    if ($mapped -cne $source) {
        [IO.File]::WriteAllBytes($pending, $updated)
        [IO.File]::Replace($pending, $properties, $backup)
        Write-Host "Installed permanent handler38. Original properties backup: $backup"
    } else {
        Write-Host 'Permanent handler38 already installed; no mapping changes needed.'
    }
    $restartLog = Join-Path $root "$RunName-restart.log"
    & (Join-Path $worktree 'scripts\RestartMarcDev.ps1') -BuildPath $build -EnvFile $envFile *> $restartLog
    if (-not (Select-String -LiteralPath $restartLog -Pattern 'databaseConnected=true' -SimpleMatch -Quiet)) {
        throw "MarcTest did not confirm databaseConnected=true. See $restartLog."
    }
    $deployedSource = $byteEncoding.GetString([IO.File]::ReadAllBytes($properties))
    if ((Add-DocumentenMapping $deployedSource) -cne $deployedSource) { throw 'Permanent handler38 is missing after deploy.' }
    Write-Host "MarcTest serving $branch at $sha; LunaNew 4500 connected."
    try {
        & (Join-Path $PSScriptRoot 'Run-DocumentenReadOnlyPilot.ps1') @fixtures
    } finally {
        $diffPath = Join-Path $evidence 'diff.txt'
        if (Test-Path -LiteralPath $diffPath -PathType Leaf) {
            Write-Host "DB diff lines: $(@(Get-Content -LiteralPath $diffPath).Count)"
        }
    }
    [IO.File]::WriteAllText((Join-Path $evidence 'deployed-commit.txt'), "$sha`r`n", $utf8)
    Get-Content -LiteralPath (Join-Path $evidence 'summary.txt') | Where-Object { $_ -match 'Bruno:|factuur-totalen-|WinAnsi:' }
    Move-Item -LiteralPath $lakBaselinePath -Destination (Join-Path $evidence 'lakproductie-before.json')
    $lakAfter = Save-LakproductieEncoding -Headers $lakHeaders -Path (Join-Path $evidence 'lakproductie-after.json')
    $lakSummary = "Lakproductie GET: middle dot before/after=$($lakBefore.HasMiddleDot)/$($lakAfter.HasMiddleDot); mojibake before/after=$($lakBefore.HasMojibake)/$($lakAfter.HasMojibake)."
    [IO.File]::WriteAllText((Join-Path $evidence 'lakproductie-encoding.txt'), "$lakSummary`r`n", $utf8)
    Write-Host $lakSummary
    if ($lakAfter.HasMojibake) { throw 'Mojibake found in the post-deploy Lakproductie response.' }
    if (-not $lakAfter.HasMiddleDot) { throw 'Lakproductie returned no middle-dot grouping label; the encoding probe is inconclusive.' }
    $strictUtf8 = [Text.UTF8Encoding]::new($false, $true)
    foreach ($file in Get-ChildItem -LiteralPath $evidence -Filter '*-preview.json' -File) {
        $content = [IO.File]::ReadAllText($file.FullName, $strictUtf8)
        if ($content.Contains([char]0x00C3) -or $content -match '\\u00c3') {
            throw "Mojibake remains in $($file.Name). Keep evidence private."
        }
    }
    $quote = [IO.File]::ReadAllText((Join-Path $evidence 'offerte-zonder-prijzen-preview.json'), $strictUtf8) | ConvertFrom-Json
    if ($quote.labels.aantal -cne ('Quantit' + [char]0x00E9) -or
        $quote.labels.vervaldatum -cne ([string][char]0x00C9 + 'ch' + [char]0x00E9 + 'ance')) {
        throw 'The French quote labels do not contain the expected accented characters.'
    }
    Write-Host 'Encoding: no U+00C3 in saved preview JSON; French quote labels retain their accents.'
} finally {
    Remove-Variable -Name lakHeaders -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending }
}
