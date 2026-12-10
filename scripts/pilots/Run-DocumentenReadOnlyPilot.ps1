#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Read')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Read')][string]$CredentialFile,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$Offnr,
    [Parameter(Mandatory)][ValidateRange(0, 2147483647)][int]$Versie,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$Bonnr,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$Paknr,
    [ValidateRange(1, 2147483647)][int]$ProformaNr,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$Facnr,
    [ValidateRange(1, 2147483647)][int]$ExtraFacnr,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$Ordnr,
    [ValidateRange(1, 2147483647)][int]$AflevernotaNr,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$AanmaningKlnr,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$AfkeurRapnr,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [switch]$RunBruno
)
$ErrorActionPreference = 'Stop'
$instance = 'C:\OpenEdge\MarcOepas'
$properties = Join-Path $instance 'conf\openedge.properties'
$abl = Join-Path $PSScriptRoot '2b-documenten-snapshot.p'
if ($env:COMPUTERNAME -ine 'LH-BART') { throw 'Run only on LH-BART.' }
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot '..\luna-env.local')) {
    throw 'Run from a dedicated worktree without scripts\luna-env.local.'
}
if (Test-Path -LiteralPath $OutputDirectory) { throw 'Choose a new local evidence directory outside git.' }
$headers = @{ Accept = 'application/json' }
$absentKey = 999999999

function Get-TestStamp {
    $section = ''
    $starts = @()
    $paths = @()
    $mappings = @()
    foreach ($line in Get-Content -LiteralPath $properties) {
        if ($line -match '^\s*\[([^\]]+)\]\s*$') { $section = $Matches[1] }
        elseif ($section -eq 'AppServer.SessMgr.MarcTest' -and $line -match '^\s*agentStartupParam\s*=\s*(.*)$') { $starts += $Matches[1] }
        elseif ($section -eq 'AppServer.Agent.MarcTest' -and $line -match '^\s*PROPATH\s*=\s*(.*)$') { $paths += $Matches[1] }
        elseif ($section -eq 'MarcTest.ROOT.WEB' -and $line -match '^\s*handler\d+\s*=\s*Luna\.Web\.DocumentenHandler:\s*/documenten\s*$') { $mappings += $line }
    }
    if ($mappings.Count -ne 1) { throw 'Expected one DocumentenHandler mapping in MarcTest.' }
    if ($starts.Count -ne 1 -or $paths.Count -ne 1 -or $starts[0] -match '\\\s*$') { throw 'Unexpected MarcTest configuration.' }
    $options = @([regex]::Matches($starts[0], '"[^"]*"|[^\s"]+') | ForEach-Object { $_.Value.Trim('"') })
    foreach ($pair in @(@{ Key = '-db'; Value = 'LunaNew' }, @{ Key = '-H'; Value = 'lhdc01' }, @{ Key = '-S'; Value = '4500' })) {
        $i = [array]::IndexOf($options, $pair.Key)
        if ($i -lt 0 -or $i + 1 -ge $options.Count -or @($options -ieq $pair.Key).Count -ne 1 -or $options[$i + 1] -ne $pair.Value) {
            throw 'MarcTest is not pinned to LunaNew test 4500.'
        }
    }
    if ($options -cmatch '^-(?:S\d|db\S|pf\S|H\S)' -or $options -contains '3500') { throw 'Unexpected connection options.' }
    $pf = [array]::IndexOf($options, '-pf')
    if ($pf -ge 0) {
        $localPf = Join-Path $instance 'conf\openedge.pf'
        $localVariable = '$' + '{catalina.base}/conf/openedge.pf'
        if ($pf + 1 -ge $options.Count -or @($options -ieq '-pf').Count -ne 1 -or
            @($localVariable, $localPf.Replace('\', '/')) -notcontains $options[$pf + 1].Replace('\', '/')) {
            throw 'Unexpected MarcTest parameter file.'
        }
        $parameters = (Get-Content -LiteralPath $localPf | Where-Object { $_ -notmatch '^\s*#' }) -join ' '
        if ($parameters -cmatch '(?:^|[\s"])-(?:S|H|db|pf)' -or $parameters -match '(?:^|\s)3500(?:\s|$)') {
            throw 'Unexpected database options in openedge.pf.'
        }
    }
    $listener = @(Get-NetTCPConnection -LocalPort 8080 -State Listen | Select-Object -ExpandProperty OwningProcess -Unique)
    if ($listener.Count -ne 1) { throw 'Expected one MarcTest listener.' }
    $build = ($paths[0] -split ',')[0].Trim().Trim('"')
    $files = @($properties, (Join-Path $build 'Luna\Web\DocumentenHandler.r'),
        (Join-Path $build 'Luna\BusinessLogic\DocumentenBE.r'),
        (Join-Path $build 'Luna\BusinessLogic\DocumentenPdf.r'),
        (Join-Path $build 'Luna\BusinessLogic\AuthGuard.r'),
        (Join-Path $build 'Luna\BusinessLogic\AuthBE.r'))
    $hashes = (Get-FileHash -LiteralPath $files -Algorithm SHA256 | Select-Object -ExpandProperty Hash) -join ':'
    "$($listener[0]):$hashes"
}

function Read-Local([string]$Path, [int]$ExpectedStatus = 200) {
    $opts = @{ Uri = "http://127.0.0.1:8080/web/$Path"; Method = 'Get'; Headers = $headers
        UseBasicParsing = $true; TimeoutSec = 30; MaximumRedirection = 0 }
    try {
        $response = Invoke-WebRequest @opts
    } catch {
        $response = $_.Exception.Response
        if ($ExpectedStatus -ne 404 -or $response -isnot [Net.HttpWebResponse] -or [int]$response.StatusCode -ne 404) {
            throw
        }
        if ($response.ContentType -notmatch '^application/json(?:\s*;|$)') {
            throw "GET $Path did not produce a JSON HTTP 404."
        }
        $raw = $_.ErrorDetails.Message
        if ([string]::IsNullOrWhiteSpace($raw)) {
            $stream = $response.GetResponseStream()
            if ($stream) {
                $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8)
                try { $raw = $reader.ReadToEnd() } finally { $reader.Dispose() }
            }
        }
        $errorBody = ConvertFrom-Json -InputObject $raw
        if ([string]$errorBody.error.code -cne '404' -or $errorBody.error.message -isnot [string] -or
            [string]::IsNullOrWhiteSpace($errorBody.error.message)) {
            throw "GET $Path did not produce the expected JSON error object."
        }
        return $raw
    }
    if ($response.StatusCode -ne $ExpectedStatus -or $response.Headers['Content-Type'] -notmatch 'application/json') {
        throw "GET $Path did not produce JSON HTTP $ExpectedStatus."
    }
    [Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray())
}

function Read-Snapshot {
    $process = [Diagnostics.Process]::new()
    $proformaKey = if ($ProformaNr) { $ProformaNr } else { -$absentKey }
    $aflevernotaKey = if ($AflevernotaNr) { $AflevernotaNr } else { -$absentKey }
    $fixtureKeys = @($Offnr, $Versie, $Bonnr, $Paknr, $proformaKey, $Facnr, $Ordnr, $aflevernotaKey, $AanmaningKlnr, $AfkeurRapnr)
    if ($ExtraFacnr) { $fixtureKeys += $ExtraFacnr }
    $fixtureKeys = $fixtureKeys -join ','
    try {
        $process.StartInfo.FileName = 'C:\Progress\OpenEdge\bin\_progres.exe'
        $process.StartInfo.Arguments = '-b -p "{0}" -param {1} -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8' -f $abl, $fixtureKeys
        $process.StartInfo.EnvironmentVariables['DLC'] = 'C:\Progress\OpenEdge'
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
        if (-not $process.Start()) { throw 'Could not start the read-only ABL check.' }
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(90000)) {
            if (-not $process.HasExited) { $process.Kill() }
            throw 'Read-only ABL check timed out; no retry.'
        }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out, $err), 2000)) {
            throw 'Read-only ABL check output did not close.'
        }
        $lines = @($out.Result -split '\r?\n')
        $metrics = @($lines -cmatch '^[a-z_]+=\d+\|[a-zA-Z0-9+/=]*$')
        if ($process.ExitCode -ne 0 -or $err.Result.Trim() -or @($lines -ceq 'DOCUMENTEN_SNAPSHOT_OK').Count -ne 1 -or
            $metrics.Count -ne 25 -or @($metrics | ForEach-Object { ($_ -split '=')[0] } | Sort-Object -Unique).Count -ne 25) {
            throw "Read-only ABL snapshot failed; no retry. $($err.Result.Trim()) $($lines -join ' ')"
        }
        $metrics
    } finally {
        $process.Dispose()
    }
}

$stamp = Get-TestStamp
$ready = $false
for ($i = 0; $i -lt 20; $i++) {
    $smoke = Read-Local 'test' | ConvertFrom-Json
    if ($smoke.database -cne 'LunaNew' -or $smoke.databaseConnected -isnot [bool]) { throw 'Unexpected /web/test response.' }
    if ($smoke.databaseConnected) { $ready = $true; break }
    Start-Sleep -Seconds 2
}
if (-not $ready) { throw 'MarcTest did not confirm LunaNew connected.' }
$credential = Import-Clixml -LiteralPath $CredentialFile
if ($credential -isnot [PSCredential]) { throw 'Expected a DPAPI-encrypted PSCredential.' }
try {
    $loginJson = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    $opts = @{ Uri = 'http://127.0.0.1:8080/web/login'; Method = 'Post'; ContentType = 'application/json; charset=utf-8'
        Body = [Text.Encoding]::UTF8.GetBytes($loginJson); UseBasicParsing = $true; TimeoutSec = 20; MaximumRedirection = 0 }
    $login = Invoke-RestMethod @opts
    if ([string]::IsNullOrWhiteSpace($login.token)) { throw 'Login did not produce a token.' }
    $headers['X-Auth-Token'] = $login.token
} catch {
    throw 'MarcTest login failed.'
} finally {
    Remove-Variable -Name credential, loginJson, login, opts -ErrorAction SilentlyContinue
}

$encoding = [Text.UTF8Encoding]::new($false)
$outDir = (New-Item -Path $OutputDirectory -ItemType Directory).FullName
$docs = [ordered]@{ offerte = $Offnr; orderbevestiging = $Bonnr; verzendnota = $Paknr; proforma = $ProformaNr
    factuur = $Facnr; leveranciersbestelling = $Ordnr; aflevernota = $AflevernotaNr
    aanmaning = $AanmaningKlnr; afkeurrapport = $AfkeurRapnr }
$summary = @()
$rendered = 0
$before = @(Read-Snapshot)
[IO.File]::WriteAllLines((Join-Path $outDir 'before.txt'), [string[]]$before, $encoding)
if ((Get-TestStamp) -cne $stamp) { throw 'Deployment changed before the HTTP probes.' }
try {
    foreach ($soort in @('offerte', 'orderbevestiging', 'verzendnota', 'factuur', 'leveranciersbestelling')) {
        $list = Read-Local "documenten/werklijst?soort=$soort"
        foreach ($item in ($list | ConvertFrom-Json).items) {
            if ($item.stempel -cne 'O' -or $item.soort -cne $soort) { throw 'Invalid worklist item.' }
        }
        [IO.File]::WriteAllText((Join-Path $outDir "werklijst-$soort.json"), $list, $encoding)
    }

    foreach ($soort in $docs.Keys) {
        $nummer = $docs[$soort]
        if (-not $nummer) {
            $path = "documenten/$soort/$absentKey"
            foreach ($actie in @('preview', 'pdf')) {
                $body = Read-Local "$path/$actie" -ExpectedStatus 404
                [IO.File]::WriteAllText((Join-Path $outDir "$soort-$actie-404.json"), $body, $encoding)
            }
            $result = "${soort}: geen fixture op 4500; preview and PDF returned JSON 404 (key $absentKey confirmed absent)."
            $summary += $result
            Write-Host $result
            continue
        }
        $query = if ($soort -eq 'offerte') { "?versie=$Versie" } else { '' }
        $path = "documenten/$soort/$nummer"
        $preview = Read-Local "$path/preview$query"
        $data = $preview | ConvertFrom-Json
        if ($data.soort -cne $soort -or $data.nummer -ne $nummer -or
            ($soort -eq 'offerte' -and $data.versie -ne $Versie) -or
            [string]::IsNullOrWhiteSpace($data.titel) -or @($data.regels).Count -eq 0) {
            throw "$soort did not return the selected, non-empty document."
        }
        [IO.File]::WriteAllText((Join-Path $outDir "$soort-preview.json"), $preview, $encoding)
        $pdf = Read-Local "$path/pdf$query" | ConvertFrom-Json
        $reprint = Read-Local "$path/herdruk$query" | ConvertFrom-Json
        if ($pdf.mediaType -cne 'application/pdf' -or $pdf.base64 -cne $reprint.base64 -or
            $pdf.bestandsnaam -cne $reprint.bestandsnaam -or (Read-Local "$path/preview$query") -cne $preview) {
            throw "$soort output is not stable for the same input."
        }
        $bytes = [Convert]::FromBase64String($pdf.base64)
        $pdfText = [Text.Encoding]::ASCII.GetString($bytes)
        if (-not $pdfText.StartsWith('%PDF-1.4') -or $pdfText -notmatch 'startxref\n(\d+)\n%%EOF\n$' -or
            $pdfText.Substring([int]$Matches[1], 4) -cne 'xref') {
            throw "$soort PDF failed its header, trailer or byte-offset check."
        }
        [IO.File]::WriteAllBytes((Join-Path $outDir "$soort.pdf"), $bytes)
        $rendered++
        $result = "${soort}: preview/PDF/herdruk 200; $($bytes.Length) bytes; idempotent."
        $summary += $result
        Write-Host $result
    }
    $hiddenJson = Read-Local "documenten/offerte/$Offnr/preview?versie=$Versie&merk=nomaled&taal=fr&prijs=zonder"
    $hidden = $hiddenJson | ConvertFrom-Json
    if ($hidden.metPrijs -ne $false -or $hidden.taal -cne 'fr' -or $hidden.merk -cne 'nomaled' -or
        $hidden.PSObject.Properties['bedragen'] -or @($hidden.regels | Where-Object { $_.PSObject.Properties['prijs'] -or $_.PSObject.Properties['bedrag'] }).Count) {
        throw 'Price-hidden layout leaked structured pricing or did not apply requested options.'
    }
    [IO.File]::WriteAllText((Join-Path $outDir 'offerte-zonder-prijzen-preview.json'), $hiddenJson, $encoding)
    if ($RunBruno) {
        $quoteJson = [IO.File]::ReadAllText((Join-Path $outDir 'offerte-preview.json')) | ConvertFrom-Json
        $quotePdf = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes((Join-Path $outDir 'offerte.pdf')))
        if ($quoteJson.stempel -ceq 'O') {
            $openPrefix = ($quoteJson.labels.open -split [char]0x2013, 2)[0]
            if (-not $quotePdf.Contains("($openPrefix\226 ")) { throw 'The open quotation PDF did not encode its en dash as WinAnsi.' }
            $summary += 'offerte WinAnsi: open document en dash encoded as octal 226.'
        } else {
            $summary += 'offerte WinAnsi: open-document text not exercised by this fixture.'
        }
    }
    if ($ExtraFacnr) {
        foreach ($basis in @('netto', 'inclusief-btw')) {
            $path = "documenten/factuur/$ExtraFacnr"
            $query = "?prijs=met&taal=nl&prijsBasis=$basis"
            $raw = Read-Local "$path/preview$query"
            $data = $raw | ConvertFrom-Json
            $amounts = $data.bedragen
            if ($data.soort -cne 'factuur' -or $data.nummer -ne $ExtraFacnr -or $data.prijsBasis -cne $basis -or
                $data.metPrijs -ne $true -or @($data.regels).Count -eq 0 -or -not $amounts.recupel -or -not $amounts.voorschot -or
                [decimal]$amounts.netto + [decimal]$amounts.recupel + [decimal]$amounts.btw -ne [decimal]$amounts.inclusiefBtw -or
                [decimal]$amounts.inclusiefBtw - [decimal]$amounts.voorschot -ne [decimal]$amounts.teBetalen) {
                throw "Invoice totals do not reconcile for the $basis layout."
            }
            $pdf = Read-Local "$path/pdf$query" | ConvertFrom-Json
            $reprint = Read-Local "$path/herdruk$query" | ConvertFrom-Json
            if ($pdf.mediaType -cne 'application/pdf' -or $pdf.base64 -cne $reprint.base64 -or
                $pdf.bestandsnaam -cne $reprint.bestandsnaam -or (Read-Local "$path/preview$query") -cne $raw) {
                throw "Invoice totals output is not stable for the $basis layout."
            }
            $bytes = [Convert]::FromBase64String($pdf.base64)
            $pdfText = [Text.Encoding]::ASCII.GetString($bytes)
            if ([regex]::Matches($pdfText, '\(Totaal incl\. btw: ').Count -ne 1 -or
                $pdfText -cnotmatch '\(Voorschot: ' -or $pdfText -cnotmatch '\(Te betalen: ' -or
                ($basis -eq 'netto' -and ($pdfText -cnotmatch '\(Netto: ' -or $pdfText -cnotmatch '\(Recupel: ' -or $pdfText -cnotmatch '\(BTW: ')) -or
                ($basis -eq 'inclusief-btw' -and $pdfText -cmatch '\((?:Netto|Recupel|BTW): ')) {
                throw "Invoice PDF totals rows are incorrect for the $basis layout."
            }
            [IO.File]::WriteAllText((Join-Path $outDir "factuur-totalen-$basis-preview.json"), $raw, $encoding)
            [IO.File]::WriteAllBytes((Join-Path $outDir "factuur-totalen-$basis.pdf"), $bytes)
            $rendered++
            $summary += "factuur-totalen-${basis}: preview/PDF/herdruk 200; $($bytes.Length) bytes; idempotent."
        }
    }
    if ($RunBruno) {
        $vars = @{ baseUrl = 'http://127.0.0.1:8080'; offerteNummer = $Offnr; offerteVersie = $Versie
            orderbevestigingNummer = $Bonnr; verzendnotaNummer = $Paknr; factuurNummer = $Facnr
            leveranciersbestellingNummer = $Ordnr; aanmaningNummer = $AanmaningKlnr; afkeurrapportNummer = $AfkeurRapnr
            proformaNummer = $(if ($ProformaNr) { $ProformaNr } else { $absentKey })
            aflevernotaNummer = $(if ($AflevernotaNr) { $AflevernotaNr } else { $absentKey }) }
        $summary += & "$PSScriptRoot\Run-DocumentenBruno.ps1" -Variables $vars -Token $headers['X-Auth-Token'] -OutputDirectory (Join-Path $outDir 'bruno') -AbsentProforma:(-not $ProformaNr) -AbsentAflevernota:(-not $AflevernotaNr)
    }
} finally {
    $after = @(Read-Snapshot)
    [IO.File]::WriteAllLines((Join-Path $outDir 'after.txt'), [string[]]$after, $encoding)
    $diff = @(Compare-Object -ReferenceObject $before -DifferenceObject $after -CaseSensitive)
    [IO.File]::WriteAllLines((Join-Path $outDir 'diff.txt'), [string[]]@($diff | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" }), $encoding)
    if ($diff.Count -ne 0) { throw "DB snapshots differ; inspect diff.txt in the evidence directory." }
    if ((Get-TestStamp) -cne $stamp) { throw 'Deployment or listener changed during the pilot.' }
}
[IO.File]::WriteAllText((Join-Path $outDir 'deployment.txt'), $stamp, $encoding)
$result = "MarcTest/LunaNew 4500: $rendered generated PDFs; zero changes across 25 scoped table snapshots."
[IO.File]::WriteAllLines((Join-Path $outDir 'summary.txt'), [string[]]($summary + $result), $encoding)
Write-Host $result
