<#
.SYNOPSIS
    Smoke-tests the MarcTest PASOE app after a restart: polls GET /web/test
    until it responds, then fails if the ABL session isn't connected to LunaNew.
.DESCRIPTION
    Meant to run right after RestartMarcDev.ps1 in CI, so a compile that
    succeeded but a PASOE that came up broken (agent didn't reconnect,
    handler mapping typo, etc.) still fails the pipeline instead of shipping
    silently - same failure mode the "shipped but PASOE never restarted"
    incident in AGENTS.md is about, just automated.
#>

param(
    [ValidateRange(1, 65535)][int]$HttpPort = 8080
)

$ErrorActionPreference = "Stop"

$url            = "http://localhost:${HttpPort}/web/test"
$maxWaitSeconds = 60
$waited         = 0

Write-Output "Waiting for MarcTest to answer $url ..."
while ($true) {
    try {
        $response = Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 5 -MaximumRedirection 0
        break
    } catch {
        if ($waited -ge $maxWaitSeconds) {
            Write-Error "MarcTest did not respond on $url after $maxWaitSeconds seconds."
            exit 1
        }
        Start-Sleep -Seconds 2
        $waited += 2
    }
}

Write-Output ($response | ConvertTo-Json -Compress)

if ($response.database -ne 'LunaNew' -or $response.databaseConnected -isnot [bool] -or -not $response.databaseConnected) {
    Write-Error "MarcTest is up but did not confirm a connection to LunaNew."
    exit 1
}

Write-Output "MarcTest smoke test passed (waited ${waited}s, databaseConnected=true)."
