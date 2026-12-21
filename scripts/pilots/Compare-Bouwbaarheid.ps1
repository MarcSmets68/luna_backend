param(
    [Parameter(Mandatory)][string]$FixtureJson,
    [Parameter(Mandatory)][string]$ReportPath,
    [string]$CredentialFile = 'C:\Users\Marc\.luna-pilot-cred.xml'
)

$ErrorActionPreference = 'Stop'
$baseUrl = 'http://127.0.0.1:8080/web'
$cases = @((Get-Content -LiteralPath $FixtureJson -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })
$cases = @($cases | Where-Object { $null -ne $_ })
$requiredKinds = @('ordinary', 'empty', 'unused', 'sikta', 'fur')
$missing = @($requiredKinds | Where-Object { $_ -notin $cases.kind })
if ($missing.Count) { Write-Warning "Missing required fixture kinds: $($missing -join ', ')" }
if (-not $cases.Count) { throw 'No fixtures to compare.' }

$health = Invoke-RestMethod -Uri "$baseUrl/test" -MaximumRedirection 0 -TimeoutSec 20
if ($health.databaseConnected -ne $true) { throw 'MarcTest is not connected.' }

$headers = @{ Accept = 'application/json' }
$credential = Import-Clixml -LiteralPath $CredentialFile
$evidence = @()
try {
    $body = @{ kode = $credential.UserName; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    try {
        $login = Invoke-RestMethod -Uri "$baseUrl/login" -Method Post -MaximumRedirection 0 -TimeoutSec 20 `
            -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body))
    } catch {
        throw 'MarcTest login failed.'
    } finally {
        Remove-Variable credential, body -ErrorAction SilentlyContinue
    }
    if ([string]::IsNullOrWhiteSpace($login.token)) { throw 'MarcTest login did not yield a token.' }
    $headers['X-Auth-Token'] = $login.token
    Remove-Variable login

    foreach ($case in $cases) {
        $encoded = [Uri]::EscapeDataString($case.artnr)
        $response = Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/artikel?mode=beschikbaarheid&artnr=$encoded" -Headers $headers `
            -MaximumRedirection 0 -TimeoutSec 20
        $actual = [Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray()) | ConvertFrom-Json
        $ratios = @($case.lines | Where-Object { $null -ne $_.ratio })
        $expectedParts = @($ratios | ForEach-Object {
            "$($_.artnr)|$($_.norm)|$($_.vrij)|$($_.ratio)|$($_.ratio -eq $case.rawMinimum -and $null -ne $case.expectedWeb -and ($case.siktaUitzonderingToegepast -or $case.rawMinimum -lt 99999999))"
        } | Sort-Object)
        $actualParts = @($actual.componenten | ForEach-Object {
            "$($_.componentArtnr)|$($_.benodigdPerEenheid)|$($_.componentVoorraad)|$($_.bouwbaarUitDitComponent)|$($_.isBottleneck)"
        } | Sort-Object)
        $quantityCheck = if ($case.v12Status -eq 'skipped-zero-norm' -and $case.kind -eq 'zeroNorm') {
            if ($case.expectedWeb -eq $actual.bouwbareEenheden) { 'zero-norm-safety' } else { 'mismatch' }
        } elseif ($case.v12Status -ne 'ran' -or $null -eq $case.v12Actual -or
            (-not $case.orderContext -and [decimal]$case.v12Contract -ne [decimal]$case.v12Actual)) {
            'reference-mismatch'
        } elseif (-not $case.isSamengesteld -and $null -eq $actual.bouwbareEenheden -and $case.v12Actual -eq 0) {
            'not-applicable-null'
        } elseif ($null -ne $actual.bouwbareEenheden -and [decimal]$actual.bouwbareEenheden -eq [decimal]$case.v12Actual) {
            'literal-match'
        } else {
            'mismatch'
        }
        $pass = $case.artnr -ceq $actual.artnr -and $actual.isSamengesteld -eq $case.isSamengesteld `
            -and $actual.siktaUitzonderingToegepast -eq $case.siktaUitzonderingToegepast `
            -and $actual.PSObject.Properties.Name -contains 'bouwbareEenheden' `
            -and $quantityCheck -in @('literal-match', 'not-applicable-null', 'zero-norm-safety') `
            -and ($case.orderContext -or ($expectedParts -join "`n") -ceq ($actualParts -join "`n"))
        $evidence += [pscustomobject]@{ fixture = $case; endpoint = $actual; quantityCheck = $quantityCheck; pass = $pass }
        Write-Host "$($case.kind) $($case.artnr) quantity=$quantityCheck pass=$pass"
    }
} finally {
    if ($headers.ContainsKey('X-Auth-Token')) {
        try {
            Invoke-RestMethod -Uri "$baseUrl/logout" -Method Post -Headers $headers -MaximumRedirection 0 -TimeoutSec 20 | Out-Null
        } finally {
            $headers.Remove('X-Auth-Token')
        }
    }
    ConvertTo-Json -InputObject $evidence -Depth 12 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
}
if ($missing.Count -or ($evidence | Where-Object { -not $_.pass })) {
    throw 'Buildability fixture check incomplete or mismatched.'
}
