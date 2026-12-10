function Invoke-DocumentenAblBatch([string]$Executable, [string]$Arguments, [string]$Log) {
    $utf8 = [Text.UTF8Encoding]::new($false)
    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo.FileName = $Executable
        $process.StartInfo.Arguments = "-b $Arguments -cpinternal UTF-8 -cpstream UTF-8"
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = $utf8
        $process.StartInfo.StandardErrorEncoding = $utf8
        if (-not $process.Start()) { throw "Could not start OpenEdge: $Log." }
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $finished = $process.WaitForExit(90000)
        if (-not $finished -and -not $process.HasExited) { $process.Kill() }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout, $stderr), 2000)) {
            throw "OpenEdge output did not close; no retry: $Log."
        }
        [IO.File]::WriteAllText($Log, $stdout.Result, $utf8)
        [IO.File]::WriteAllText("$Log.err", $stderr.Result, $utf8)
        if (-not $finished) { throw "OpenEdge timed out; no retry: $Log." }
        if ($process.ExitCode -ne 0 -or $stderr.Result.Length -ne 0) {
            throw "OpenEdge failed (exit=$($process.ExitCode), stderr chars=$($stderr.Result.Length)); no retry: $Log."
        }
        $stdout.Result -split '\r?\n' | ForEach-Object { $_.Trim().TrimStart([char]0xFEFF).Trim() }
    } finally { $process.Dispose() }
}
