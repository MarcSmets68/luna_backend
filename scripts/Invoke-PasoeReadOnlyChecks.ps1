param(
    [Parameter(Mandatory)][string]$CollectionPath,
    [Parameter(Mandatory)][string]$Requests,
    [string]$ReportPath,
    [switch]$ValidateOnly
)

$ErrorActionPreference = 'Stop'

$checks = foreach ($request in ($Requests -split '[\r\n,]+')) {
    $request = $request.Trim()
    if (-not $request) { continue }
    if ($request -notmatch '^(?:[\w -]+/)*[\w -]+\.bru$') {
        throw "Expected a .bru request path relative to the collection: $request"
    }
    $source = Get-Content -LiteralPath (Join-Path $CollectionPath $request) -Raw
    $get = [regex]::Match($source, '(?ms)^get[ \t]*\{\r?\n(.*?)^\}')
    $url = [regex]::Match($get.Groups[1].Value, '(?m)^[ \t]*url:[ \t]*\{\{baseUrl\}\}(/web/[a-zA-Z0-9/_%=&+.:~-]+(?:\?[a-zA-Z0-9/_%?=&+.:~*-]*)?)[ \t]*\r?$')
    if (-not $url.Success -or $get.Groups[1].Value -notmatch '(?m)^[ \t]*body:[ \t]*none\s*$') {
        throw "Request must be a bodyless GET using {{baseUrl}}/web/: $request"
    }
    $status = [regex]::Match($source, '(?m)^[ \t]*res\.status:[ \t]*eq[ \t]*([1-5][0-9]{2})[ \t]*\r?$')
    $requestHeaders = [regex]::Match($source, '(?ms)^headers[ \t]*\{\r?\n(.*?)^\}')
    [pscustomobject]@{
        name = $request
        url = $url.Groups[1].Value
        expectedStatus = if ($status.Success) { [int]$status.Groups[1].Value } else { 200 }
        sendsAuthToken = $requestHeaders.Groups[1].Value -match '(?m)^[ \t]*X-Auth-Token[ \t]*:'
    }
}

if (-not $checks) { throw 'Select at least one read-only Bruno request.' }
if ($ValidateOnly) { return }
if (-not $ReportPath) { throw 'Specify a path for the read-only check report.' }

$results = foreach ($check in $checks) {
    $headers = @{ Accept = 'application/json' }
    if ($check.sendsAuthToken -and $env:LUNA_CI_AUTH_TOKEN) { $headers['X-Auth-Token'] = $env:LUNA_CI_AUTH_TOKEN }
    $statusCode = $null
    $arrayCounts = @{}
    try {
        $response = Invoke-WebRequest -Uri "http://localhost:8080$($check.url)" -Method Get -Headers $headers `
            -UseBasicParsing -MaximumRedirection 0 -TimeoutSec 90
        $statusCode = [int]$response.StatusCode
        if ($response.Content -match '^\s*\{') {
            $body = ConvertFrom-Json -InputObject $response.Content -ErrorAction SilentlyContinue
            foreach ($property in $body.PSObject.Properties) {
                if ($property.Value -is [array]) { $arrayCounts[$property.Name] = $property.Value.Count }
            }
        }
    } catch {
        if ($_.Exception.Response) { $statusCode = [int]$_.Exception.Response.StatusCode }
    }
    [pscustomobject]@{
        request = $check.name
        status = $statusCode
        expectedStatus = $check.expectedStatus
        arrayCounts = $arrayCounts
        passed = $statusCode -eq $check.expectedStatus
    }
}

ConvertTo-Json -InputObject @($results) -Depth 4 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
$results | Format-Table -Property request, status, expectedStatus, passed
if ($results | Where-Object { -not $_.passed }) { throw 'One or more read-only PASOE checks failed.' }
