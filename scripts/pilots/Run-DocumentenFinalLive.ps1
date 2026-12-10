#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][switch]$ExclusiveMarcTestWindow)

$ErrorActionPreference = 'Stop'
$worktree = 'C:\Users\Marc\docs-wt'
$branch = 'devin/1796832638-documenten-printen'
$root = 'C:\Users\Marc\docs-bewijs'
$run3 = Join-Path $root 'run3'
$run4 = Join-Path $root 'run4'
$credential = 'C:\Users\Marc\.luna-pilot-cred.xml'
$instance = 'C:\OpenEdge\MarcOepas'
$properties = Join-Path $instance 'conf\openedge.properties'
$openEdge = 'C:\Progress\OpenEdge'
$utf8 = [Text.UTF8Encoding]::new($false)

if (-not $ExclusiveMarcTestWindow -or $env:COMPUTERNAME -ine 'LH-BART' -or
    $PSScriptRoot -ine (Join-Path $worktree 'scripts\pilots')) {
    throw 'Run from docs-wt on LH-BART only after MarcTest has been released and the exclusive window agreed.'
}
if (Test-Path -LiteralPath $run4) { throw 'run4 already exists; do not overwrite evidence.' }
$null = Get-Command bru.cmd -CommandType Application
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

$fixtures = @{ CredentialFile = $credential; OutputDirectory = $run4; RunBruno = $true }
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

$bytes = [IO.File]::ReadAllBytes($properties)
$byteEncoding = [Text.Encoding]::GetEncoding(28591)
$source = $byteEncoding.GetString($bytes)
if ($source.Contains([char]0) -or $source -match '(?<!\r)\n|\r(?!\n)') { throw 'Expected byte-oriented CRLF openedge.properties.' }
$bom = $byteEncoding.GetString([byte[]](239, 187, 191))
$headers = [regex]::Matches($source, "(?m)^(?:$bom)?[ \t]*\[MarcTest\.ROOT\.WEB\][ \t]*\r\n")
if ($headers.Count -ne 1) { throw 'Expected one [MarcTest.ROOT.WEB] section.' }
$insert = $headers[0].Index + $headers[0].Length
$web = ($source.Substring($insert) -split '(?m)^[ \t]*\[', 2)[0]
if ($web -match '(?im)^[ \t]*handler0*38[ \t]*=' -or
    $web -match '(?im)^[ \t]*handler[0-9]+[ \t]*=.*(?:DocumentenHandler|/documenten)') {
    throw 'MarcTest handler38 or the /documenten route is already occupied; no changes made.'
}
$updated = $byteEncoding.GetBytes($source.Insert($insert, "handler38=Luna.Web.DocumentenHandler: /documenten`r`n"))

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

$compileLog = Join-Path $root 'run4-compile.log'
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
if ($byteEncoding.GetString($deployedProperties) -cnotmatch '(?m)^handler38=Luna\.Web\.DocumentenHandler: /documenten\r$') {
    throw 'RestartMarcDev would renumber the document handler; no changes made.'
}
$wrapper = Join-Path $root ("run4-pdf-{0}.p" -f [guid]::NewGuid())
try {
    @'
PROPATH = ENTRY(1, SESSION:PARAMETER, "|") + "," + PROPATH.
RUN VALUE(ENTRY(2, SESSION:PARAMETER, "|")).
'@ | Set-Content -LiteralPath $wrapper -Encoding ASCII
    $offlineLog = Join-Path $root 'run4-pdf-test.log'
    & $progress -b -p $wrapper -param "$build|$PSScriptRoot\7-documenten-pdf-test.p" -cpinternal UTF-8 -cpstream UTF-8 *> $offlineLog
    if ($LASTEXITCODE -ne 0 -or -not (Select-String -LiteralPath $offlineLog -Pattern '^\s*DOCUMENTEN_PDF_TEST_OK\s*$' -Quiet)) {
        throw "Offline PDF test failed. See $offlineLog."
    }
    Write-Host 'DOCUMENTEN_PDF_TEST_OK'
} finally {
    if (Test-Path -LiteralPath $wrapper) { Remove-Item -LiteralPath $wrapper }
}

$candidateLog = Join-Path $root 'run4-candidates.log'
& $progress -b -p (Join-Path $PSScriptRoot '7-documenten-kandidaten.p') -param 'factuur-totalen' `
    -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8 *> $candidateLog
if ($LASTEXITCODE -ne 0 -or -not (Select-String -LiteralPath $candidateLog -Pattern '^\s*DOCUMENTEN_TOTALEN_KANDIDATEN_OK\s*$' -Quiet)) {
    throw "Read-only invoice lookup failed (no retry). See $candidateLog."
}
$candidate = Select-String -LiteralPath $candidateLog -Pattern '^\s*DOCUMENTEN_TOTALEN_FACNR=\s*([0-9]+)\s*$'
if ($candidate) { $fixtures.ExtraFacnr = [int]$candidate.Matches[0].Groups[1].Value }
else { Write-Host 'No invoice with discount, Recupel and advance found on 4500; targeted coverage is offline only.' }

$backup = Join-Path $root ("run4-openedge-{0}.bak" -f [guid]::NewGuid())
$pending = "$properties-docs-$([guid]::NewGuid())"
$original = [Convert]::ToBase64String($bytes)
$modified = $false
try {
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($properties)) -cne $original) {
        throw 'openedge.properties changed since preflight; no changes made.'
    }
    [IO.File]::WriteAllBytes($backup, $bytes)
    [IO.File]::WriteAllBytes($pending, $updated)
    [IO.File]::Replace($pending, $properties, [NullString]::Value)
    $modified = $true
    $restartLog = Join-Path $root 'run4-restart.log'
    & (Join-Path $worktree 'scripts\RestartMarcDev.ps1') -BuildPath $build -EnvFile $envFile *> $restartLog
    if (-not (Select-String -LiteralPath $restartLog -Pattern 'databaseConnected=true' -SimpleMatch -Quiet)) {
        throw "MarcTest did not confirm databaseConnected=true. See $restartLog."
    }
    Write-Host "MarcTest serving $branch at $sha; LunaNew 4500 connected."
    try {
        & (Join-Path $PSScriptRoot 'Run-DocumentenReadOnlyPilot.ps1') @fixtures
    } finally {
        $diffPath = Join-Path $run4 'diff.txt'
        if (Test-Path -LiteralPath $diffPath -PathType Leaf) {
            Write-Host "DB diff lines: $(@(Get-Content -LiteralPath $diffPath).Count)"
        }
    }
    [IO.File]::WriteAllText((Join-Path $run4 'deployed-commit.txt'), "$sha`r`n", $utf8)
    Get-Content -LiteralPath (Join-Path $run4 'summary.txt') | Where-Object { $_ -match 'Bruno:|factuur-totalen-|WinAnsi:' }
} finally {
    if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending }
    if ($modified) {
        [IO.File]::Copy($backup, $pending)
        [IO.File]::Replace($pending, $properties, [NullString]::Value)
        if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($properties)) -cne $original) {
            throw "openedge.properties restore verification failed. Backup: $backup"
        }
        Write-Host 'Original openedge.properties restored byte-for-byte. No additional restart.'
    }
}
