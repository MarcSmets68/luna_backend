function Invoke-PilotHttp([string]$Method, [string]$Path, [int]$Expected, [string]$Body, [string]$Evidence) {
    $request = [Net.HttpWebRequest][Net.WebRequest]::Create("http://127.0.0.1:8080/web/$Path")
    $request.Method = $Method
    $request.Accept = 'application/json'
    $request.AllowAutoRedirect = $false
    $request.Proxy = $null
    $request.Timeout = 10000
    $request.ReadWriteTimeout = 10000
    if ($token) { $request.Headers['X-Auth-Token'] = $token }
    try {
        if ($Body) {
            $bytes = [Text.Encoding]::UTF8.GetBytes($Body)
            $request.ContentType = 'application/json; charset=utf-8'
            $request.ContentLength = $bytes.Length
            $stream = $request.GetRequestStream()
            try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
        } elseif ($Method -eq 'POST') { $request.ContentLength = 0 }
        $response = $request.GetResponse()
    } catch {
        $response = $_.Exception.GetBaseException().Response
        if (-not $response) { throw "$Method /web/${Path}: no HTTP response: $($_.Exception.GetBaseException().Message)" }
    }
    try {
        $status = [int]$response.StatusCode
        $reader = [IO.StreamReader]::new($response.GetResponseStream(), [Text.Encoding]::UTF8)
        try { $content = $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $response.Dispose() }
    if ($Evidence) {
        [IO.File]::WriteAllText((Join-Path $output "$Evidence.http.txt"), "HTTP $status`r`n$content", $utf8)
    }
    Write-Host "$Method /web/${Path}: HTTP $status"
    if ($status -ne $Expected) { throw "$Method /web/${Path}: expected HTTP $Expected, got $status." }
    if ($status -lt 300) { return ($content | ConvertFrom-Json) }
}

function Assert-PilotConfig([bool]$Enabled, [string]$Evidence) {
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        try {
            $config = Invoke-PilotHttp GET 'documenten/config' 200 '' "$Evidence-$attempt"
            if ($config.pakbonWritesEnabled -isnot [bool] -or $config.pakbonWritesEnabled -ne $Enabled -or
                $config.factuurWritesEnabled -isnot [bool] -or $config.factuurWritesEnabled -ne $Enabled) {
                throw "Expected both definitief flags to be $Enabled."
            }
            return
        } catch {
            if ($attempt -eq 2 -or $_.Exception.Message -match 'no HTTP response') { throw }
            Write-Warning $_.Exception.Message
        }
    }
}

function Assert-PilotRejection([string]$Path, [int]$Status, [string]$Evidence) {
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        try {
            Invoke-PilotHttp POST $Path $Status '' "$Evidence-$attempt"
            return
        } catch {
            $log = Join-Path $output "$Evidence-$attempt.http.txt"
            if ($attempt -eq 2 -or -not (Test-Path -LiteralPath $log) -or
                (Get-Content -LiteralPath $log -TotalCount 1) -notmatch '^HTTP (?:409|403|404|5\d\d)$') { throw }
            Write-Warning $_.Exception.Message
        }
    }
}
