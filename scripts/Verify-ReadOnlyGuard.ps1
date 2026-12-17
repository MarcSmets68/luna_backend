[CmdletBinding()]
param(
    [Parameter(Mandatory)][uri]$BaseUrl,
    [Parameter(Mandatory)][pscredential]$Credential,
    [switch]$FullMatrix
)

$ErrorActionPreference = 'Stop'

if (-not $BaseUrl.IsAbsoluteUri -or $BaseUrl.Scheme -notin @('http', 'https') -or
    -not $BaseUrl.AbsolutePath.TrimEnd('/').EndsWith('/web', [StringComparison]::Ordinal) -or
    $BaseUrl.Query -or $BaseUrl.Fragment -or $BaseUrl.UserInfo) {
    throw 'BaseUrl must be an absolute HTTP(S) PASOE base URL ending in /web.'
}
if ($BaseUrl.Scheme -eq 'http' -and -not $BaseUrl.IsLoopback) {
    throw 'BaseUrl must use HTTPS for non-loopback hosts.'
}
$base = $BaseUrl.AbsoluteUri.TrimEnd('/')

function Invoke-PasoeCheck {
    param(
        [string]$Method,
        [string]$Path,
        [int]$ExpectedStatus = 200,
        [hashtable]$Headers = @{},
        [string]$Body
    )

    $request = @{
        Uri = "$base$Path"
        Method = $Method
        Headers = $Headers
        UseBasicParsing = $true
        MaximumRedirection = 0
        TimeoutSec = 30
        ErrorAction = 'Stop'
    }
    if ($PSBoundParameters.ContainsKey('Body')) {
        $request.Body = [Text.Encoding]::UTF8.GetBytes($Body)
        $request.ContentType = 'application/json; charset=utf-8'
    }

    try {
        $response = Invoke-WebRequest @request
        $status = [int]$response.StatusCode
        $content = $response.Content
        $contentType = $response.Headers['Content-Type'] -join ''
    } catch {
        $failure = $_
        $response = $failure.Exception.Response
        if (-not $response) { throw "$Method ${Path}: no HTTP response." }
        $status = [int]$response.StatusCode
        $content = $failure.ErrorDetails.Message
        if ($response -is [System.Net.HttpWebResponse]) {
            $contentType = $response.ContentType
            if (-not $content -and $status -eq $ExpectedStatus) {
                $stream = $response.GetResponseStream()
                if ($stream -and $stream.CanRead) {
                    $reader = [IO.StreamReader]::new($stream)
                    try { $content = $reader.ReadToEnd() } finally { $reader.Dispose() }
                }
            }
        } else {
            $contentType = [string]$response.Content.Headers.ContentType
        }
    }

    if ($status -ne $ExpectedStatus) {
        throw "$Method ${Path}: expected HTTP $ExpectedStatus, got $status."
    }
    if ($ExpectedStatus -eq 403) {
        if ($contentType -notmatch '^application/json(?:\s*;|$)') {
            throw "$Method ${Path}: expected a JSON read-only error."
        }
        try { $json = ConvertFrom-Json -InputObject $content } catch {
            throw "$Method ${Path}: expected a JSON read-only error."
        }
        if ($json.error.code -ne 403 -or $json.error.message -cne 'Deze omgeving is alleen-lezen.') {
            throw "$Method ${Path}: did not return the read-only guard error."
        }
    }
    Write-Host "$Method $Path -> $status"
    return $content
}

Invoke-PasoeCheck -Method GET -Path '/test' | Out-Null
$loginBody = @{
    kode = $Credential.UserName
    password = $Credential.GetNetworkCredential().Password
} | ConvertTo-Json -Compress
$loginContent = Invoke-PasoeCheck -Method POST -Path '/login' -Body $loginBody
try { $login = ConvertFrom-Json -InputObject $loginContent } catch {
    throw 'POST /login: expected a JSON login response.'
}
if (-not ($login.token -is [string]) -or [string]::IsNullOrWhiteSpace($login.token)) {
    throw 'POST /login: response did not include a session token.'
}
$headers = @{ 'X-Auth-Token' = $login.token }

Invoke-PasoeCheck -Method GET -Path '/klant?page=1&pageSize=1' -Headers $headers | Out-Null
Invoke-PasoeCheck -Method POST -Path '/klant' -Headers $headers -Body '{"klnr":0}' -ExpectedStatus 403 | Out-Null
if ($FullMatrix) {
    foreach ($method in @('PUT', 'PATCH')) {
        Invoke-PasoeCheck -Method $method -Path '/klant/not-a-number' -Headers $headers -Body '{"klnr":0}' -ExpectedStatus 403 | Out-Null
    }
    Invoke-PasoeCheck -Method DELETE -Path '/klant/not-a-number' -Headers $headers -ExpectedStatus 403 | Out-Null
    Invoke-PasoeCheck -Method POST -Path '/logout' -Headers $headers | Out-Null
}
