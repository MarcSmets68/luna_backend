param(
    [string]$OutputPath = (Join-Path $HOME 'docs-bewijs\bon-5001024\snapshot.txt')
)

$ErrorActionPreference = 'Stop'
$abl = Join-Path $PSScriptRoot '7-bon-prijssnapshot.p'
$dlc = 'C:\Progress\OpenEdge'
$progress = Join-Path $dlc 'bin\_progres.exe'
if (-not (Test-Path -LiteralPath $progress -PathType Leaf)) { throw "OpenEdge not found at $progress." }
if (-not (Test-Path -LiteralPath $abl -PathType Leaf)) { throw "Missing snapshot program: $abl." }

$outputFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
if (Test-Path -LiteralPath $outputFile) { throw "Snapshot already exists: $outputFile." }

$process = [Diagnostics.Process]::new()
try {
    $process.StartInfo.FileName = $progress
    $process.StartInfo.Arguments = '-b -p "{0}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8' -f $abl
    $process.StartInfo.EnvironmentVariables['DLC'] = $dlc
    $process.StartInfo.UseShellExecute = $false
    $process.StartInfo.CreateNoWindow = $true
    $process.StartInfo.RedirectStandardOutput = $true
    $process.StartInfo.RedirectStandardError = $true
    $process.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
    if (-not $process.Start()) { throw 'Could not start OpenEdge.' }
    $out = $process.StandardOutput.ReadToEndAsync()
    $err = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit(90000)) {
        if (-not $process.HasExited) { $process.Kill() }
        throw 'Read-only snapshot timed out; no retry.'
    }
    if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out, $err), 2000)) {
        throw 'Read-only snapshot output did not close.'
    }
    $lines = @($out.Result -split '\r?\n')
    if ($process.ExitCode -ne 0 -or $err.Result.Trim() -or @($lines -ceq 'BON_PRIJSSNAPSHOT_OK').Count -ne 1) {
        $diagnostics = @($lines -match '\(\d+\)|was not found|comparison orders|Expected LunaNew')
        throw "Read-only snapshot failed; no retry. $($err.Result.Trim()) $($diagnostics -join ' ')"
    }

    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($outputFile)) | Out-Null
    $file = [IO.File]::Open($outputFile, [IO.FileMode]::CreateNew)
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($out.Result)
        $file.Write($bytes, 0, $bytes.Length)
    } finally {
        $file.Dispose()
    }
    Write-Output "BON_PRIJSSNAPSHOT_OK: $outputFile (private evidence)"
} finally {
    $process.Dispose()
}
