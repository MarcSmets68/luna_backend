[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$Facnr,
    [Parameter(Mandatory)][ValidateSet(1, 2)][int]$Niveau,
    [Parameter(Mandatory)][string]$CredentialFile,
    [Parameter(Mandatory)][string]$PilotDirectory,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [string]$AblTempDirectory,
    [ValidatePattern('^[a-fA-F0-9]{40}$')][string]$Approval,
    [switch]$DispatchBevestigd
)

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
$token = $null
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$output = [IO.Directory]::CreateDirectory($OutputDirectory).FullName
$pilot = (Resolve-Path -LiteralPath $PilotDirectory).Path
$enabled = Join-Path $pilot 'aanmaning.enabled'
$permit = Join-Path $pilot 'aanmaning-11790.permit'
if (Get-ChildItem -LiteralPath $pilot -Filter 'aanmaning*' -File) { throw 'Existing reminder pilot files; do not start.' }

. (Join-Path $PSScriptRoot 'Invoke-HandelsdocumentPilotHttp.ps1')
. (Join-Path $PSScriptRoot 'Invoke-DocumentenAblBatch.ps1')
$properties = 'C:\OpenEdge\MarcOepas\conf\openedge.properties'
$startup = @(Get-Content -LiteralPath $properties | Where-Object { $_ -match '^\s*agentStartupParam\s*=.*\bLunaNew\b' })
if ($startup.Count -ne 1 -or $startup[0] -notmatch '-db\s+LunaNew\b' -or
    $startup[0] -notmatch '-H\s+lhdc01\b' -or $startup[0] -notmatch '-S\s+4500\b' -or
    $startup[0] -match '-S\s+(?!4500\b)\S+') { throw 'Expected a single MarcTest LunaNew test-4500 configuration.' }
$test = Invoke-PilotHttp GET 'test' 200 '' 'preflight'
if ($test.database -ne 'LunaNew' -or $test.databaseConnected -ne $true) { throw 'MarcTest is not connected to LunaNew.' }
$credential = Import-Clixml -LiteralPath $CredentialFile
if ($credential -isnot [pscredential]) { throw 'CredentialFile did not contain a PSCredential.' }
$loginBody = @{
    kode = $credential.UserName
    password = $credential.GetNetworkCredential().Password
} | ConvertTo-Json -Compress
$login = Invoke-PilotHttp POST 'login' 200 $loginBody ''
$loginBody = $null
$token = $login.token
if (-not $token) { throw 'Login returned no token.' }

function Assert-AanmaningFlag([bool]$Want, [string]$Evidence) {
    $config = Invoke-PilotHttp GET 'documenten/config' 200 '' $Evidence
    if ($config.aanmaningWritesEnabled -isnot [bool] -or $config.aanmaningWritesEnabled -ne $Want) {
        throw "Unexpected reminder write flag; expected $Want."
    }
}

function Snapshot([string]$Label) {
    $dlc = if ($env:DLC) { $env:DLC } else { 'C:\Progress\OpenEdge' }
    $compiled = Join-Path $root 'build\7-aanmaning-snapshot.r'
    if (-not (Test-Path -LiteralPath $compiled)) {
        $compiled = Join-Path $PSScriptRoot '7-aanmaning-snapshot.p'
    }
    $arguments = "-p `"$compiled`" -param $Facnr -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA"
    if ($AblTempDirectory) { $arguments = "-T `"$AblTempDirectory`" $arguments" }
    $lines = @(Invoke-DocumentenAblBatch (Join-Path $dlc 'bin\_progres.exe') $arguments (Join-Path $output "$Label.txt"))
    $json = @($lines | Where-Object { $_ -match '^\{' })
    if ($json.Count -ne 1) { throw "No unique $Label JSON snapshot." }
    return $json[0]
}

Assert-AanmaningFlag $false 'writes-off-before'
$prepare = "documenten/aanmaning/11790/registratie?facnr=$Facnr&niveau=$Niveau"
$register = 'documenten/aanmaning/11790/registreren'
$selection = Invoke-PilotHttp GET $prepare 200 '' 'selection'
$before = Snapshot 'before'
if (-not $Approval) {
    Write-Output "Review selection and exact before fields in $output. Approval=$($selection.selectie)"
    return
}
if (-not $DispatchBevestigd -or $Approval -ine $selection.selectie) {
    throw 'An unchanged approved selection and confirmed synthetic dispatch are required.'
}
$expected = $before | ConvertFrom-Json
$expected.aanmaning = "AN$Niveau"
$today = [datetime]::ParseExact($expected.datum, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
$dateNext = $today.AddDays(14).ToString('yyyy-MM-dd')
$expectedCount = 0
foreach ($row in $expected.regels) {
    if ($row.PSObject.Properties['belKlnr'] -and $row.belKlnr -ne 11790) { throw 'Non-pilot follow-up row.' }
    $row.markering = ''
    if ($row.aanmDatum1 -and -not $row.afgehandeldDatum) {
        if ($Niveau -eq 1 -and $row.aanmDatum1 -le $expected.datum -and -not $row.aanmDatum2) {
            $row.aanmDatum2 = $dateNext
            $expectedCount++
        }
        if ($Niveau -eq 2 -and $row.aanmDatum2 -and -not $row.aanmDatum3) {
            if ($row.aanmDatum2 -le $expected.datum) { $row.aanmDatum3 = $dateNext; $expectedCount++ }
            else { $row.markering = '###' }
        }
    }
    if ($row.vervaldat -and $row.vervaldat -lt $expected.datum -and $row.markering -ne '###') { $row.markering = '***' }
}
if ($expectedCount -lt 1) { throw 'No eligible fixture in exact before snapshot.' }
$body = @{ facnr = $Facnr; niveau = $Niveau; selectie = $selection.selectie; dispatchBevestigd = $true } | ConvertTo-Json -Compress
$owned = @()
try {
    foreach ($path in @($permit, $enabled)) {
        $file = [IO.File]::Open($path, [IO.FileMode]::CreateNew)
        $owned += $path
        $file.Dispose()
    }
    Assert-AanmaningFlag $true 'writes-on'
    $result = Invoke-PilotHttp POST $register 200 $body 'registered'
    if ($result.klnr -ne 11790 -or $result.niveau -ne $Niveau -or $result.bijgewerkt -ne $expectedCount) {
        throw 'Registration response did not match the expected count.'
    }
    Invoke-PilotHttp POST $register 409 $body 'duplicate' | Out-Null
} finally {
    foreach ($path in $owned) { Remove-Item -LiteralPath $path -ErrorAction Continue }
    Assert-AanmaningFlag $false 'writes-off-after'
    $after = Snapshot 'after'
}
$actual = $after | ConvertFrom-Json
if (($actual | ConvertTo-Json -Depth 8 -Compress) -cne ($expected | ConvertTo-Json -Depth 8 -Compress)) {
    throw 'Exact after snapshot differs from the expected row changes.'
}
Write-Host "11790 verified; $expectedCount reminder date(s) advanced, duplicate rejected, writes off. Evidence: $output"
