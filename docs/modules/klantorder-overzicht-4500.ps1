param(
    [Parameter(Mandatory)][string]$Reference,
    [int]$Klnr = 0,
    [string]$DatumVan,
    [string]$DatumTot,
    [string]$PlaatsingWijze,
    [string]$Voorzetsel,
    [switch]$Gevalideerd
)

$ErrorActionPreference = 'Stop'
$base = 'http://localhost:8080/web'
if (-not $env:LUNA_READ_TOKEN) { throw 'Set LUNA_READ_TOKEN to an existing MarcTest session token.' }
$headers = @{ 'X-Auth-Token' = $env:LUNA_READ_TOKEN }
$ping = Invoke-RestMethod -Method Get -Uri "$base/test" -Headers $headers
if ($ping.databaseConnected -ne $true) { throw 'MarcTest is not connected.' }
$config = Invoke-RestMethod -Method Get -Uri "$base/documenten/config" -Headers $headers
foreach ($flag in @('writesEnabled', 'pakbonWritesEnabled', 'factuurWritesEnabled',
                   'aanmaningWritesEnabled', 'afkeurWritesEnabled')) {
    if ($config.$flag -ne $false) { throw "Expected writes off: $flag" }
}

$rows = Get-Content -LiteralPath $Reference -Encoding UTF8 -Raw |
    ConvertFrom-Csv -Delimiter ([char]9) -Header lijst, groep, bonnr, paknr, lijnnr, bedrag, levDatum, ordnr
$culture = [Globalization.CultureInfo]::InvariantCulture
function Get-Amount($value) {
    if ($null -eq $value -or $value -eq '?') { return $null }
    if ($value -is [string]) { return [decimal]::Parse($value, $culture) }
    return [decimal]$value
}
function Format-Amount($amount) {
    if ($null -ne $amount) { return $amount.ToString('G29', $culture) }
}
function Row-Key($row) {
    $date = if ($row.levDatum -ne '?') { $row.levDatum }
    $ordnr = if ($row.ordnr -and $row.ordnr -ne '?') { [int]$row.ordnr } else { 0 }
    $key = @([string]$row.groep, [int]$row.bonnr, [int]$row.paknr, [int]$row.lijnnr, (Format-Amount (Get-Amount $row.bedrag)))
    if ($lijst -eq 'levertijden') { $key += @($date, $ordnr) }
    return ConvertTo-Json -InputObject $key -Compress
}
function Canonical-Key([string]$groep, $amount) {
    return ConvertTo-Json -InputObject @($groep, (Format-Amount $amount)) -Compress
}
function Assert-Same($what, $expected, $actual) {
    if (@($expected).Count -ne @($actual).Count) { throw "$what count differs" }
    if (@($expected).Count -and (Compare-Object -CaseSensitive $expected $actual)) { throw "$what differs" }
}

foreach ($lijst in @('open', 'levertijden', 'nog-af-te-halen', 'te-factureren')) {
    $params = @{}
    if ($Klnr) { $params.klnr = [string]$Klnr }
    if ($lijst -in @('open', 'levertijden') -and $PlaatsingWijze) { $params.plaatsingWijze = $PlaatsingWijze }
    if ($lijst -eq 'open' -and $Voorzetsel) { $params.voorzetsel = $Voorzetsel }
    if ($lijst -in @('nog-af-te-halen', 'te-factureren') -and $DatumVan) { $params.datumVan = $DatumVan }
    if ($lijst -ne 'open' -and $DatumTot) { $params.datumTot = $DatumTot }
    if ($lijst -eq 'te-factureren' -and $Gevalideerd) { $params.gevalideerd = 'true' }
    $query = ($params.GetEnumerator() | ForEach-Object { "$($_.Key)=$([uri]::EscapeDataString($_.Value))" }) -join '&'
    $url = "$base/rapportage/klantorders/${lijst}"
    if ($query) { $query = "&$query" }
    $full = Invoke-RestMethod -Method Get -Uri "${url}?alles=true$query" -Headers $headers
    $page = Invoke-RestMethod -Method Get -Uri "${url}?pageSize=1$query" -Headers $headers
    $expected = @($rows | Where-Object lijst -eq $lijst)
    if ($full.aantal -ne $expected.Count -or $full.hasMore -ne $false -or
        $page.aantal -ne $full.aantal -or $page.totaal -ne $full.totaal -or
        $page.hasMore -ne ($full.aantal -gt 1)) { throw "$lijst count or paging differs" }

    $expectedKeys = @($expected | ForEach-Object { Row-Key $_ })
    $actualKeys = @($full.items | ForEach-Object { Row-Key $_ })
    Assert-Same "$lijst rows" $expectedKeys $actualKeys

    if ($lijst -eq 'levertijden') {
        if ($null -ne $full.totaal -or @($full.groepen).Count) { throw 'Unexpected levertijden amounts' }
    } else {
        $totals = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        $grand = [decimal]0
        $groupRows = if ($lijst -eq 'te-factureren') { @($rows | Where-Object lijst -eq 'factureergroep') + $expected } else { $expected }
        foreach ($row in $groupRows) {
            $groep = [string]$row.groep
            if (-not $totals.ContainsKey($groep)) { $totals[$groep] = [decimal]0 }
            $amount = Get-Amount $row.bedrag
            $totals[$groep] = if ($null -ne $totals[$groep] -and $null -ne $amount) { $totals[$groep] + $amount }
            $grand = if ($null -ne $grand -and $null -ne $amount) { $grand + $amount }
        }
        if ($grand -ne (Get-Amount $full.totaal)) { throw "$lijst overall total differs" }
        $expectedGroups = @($totals.GetEnumerator() | ForEach-Object { Canonical-Key $_.Key $_.Value })
        foreach ($response in @($full, $page)) {
            $actualGroups = @($response.groepen | ForEach-Object { Canonical-Key $_.groep (Get-Amount $_.totaal) })
            Assert-Same "$lijst group totals" $expectedGroups $actualGroups
        }
    }
    Write-Output "$lijst - $($full.aantal) rows; total $($full.totaal); parity OK"
}
