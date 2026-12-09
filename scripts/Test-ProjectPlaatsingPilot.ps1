#requires -Version 5.1
$ErrorActionPreference = 'Stop'

function Read-ScriptAst([string]$Path) {
    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors) { throw ($errors | Out-String) }
    return $ast
}

$scriptsRoot = $PSScriptRoot
$restartAst = Read-ScriptAst (Join-Path $scriptsRoot 'RestartMarcDev.ps1')
$restartBlock = [scriptblock]::Create(('$PSScriptRoot = $scriptsRoot' + "`n" +
    $restartAst.EndBlock.Statements[-1].Extent.Text))
$EnvFile = [IO.Path]::GetTempFileName()
$prior = $env:PROJECT_PLAATSING_WRITES_ENABLED
try {
    [IO.File]::WriteAllText($EnvFile, 'PROJECT_PLAATSING_WRITES_ENABLED=false')
    $hasProjectOverride = $true
    $priorProjectFlag = 'original'
    $BuildPath = $null
    function Stop-Pasoe([switch]$AfterStartAttempt) {
        if (-not $AfterStartAttempt) { throw 'Expected stop even before the listener opens.' }
    }
    function Start-Pasoe {
        if ($env:PROJECT_PLAATSING_WRITES_ENABLED -cne $ProjectPlaatsingWritesEnabled) {
            throw 'Expected explicit override after loading persistent config.'
        }
    }
    foreach ($ProjectPlaatsingWritesEnabled in 'true', 'false') {
        if ($ProjectPlaatsingWritesEnabled -eq 'false') {
            [IO.File]::WriteAllText($EnvFile, 'PROJECT_PLAATSING_WRITES_ENABLED=true')
        }
        & $restartBlock
        if ($env:PROJECT_PLAATSING_WRITES_ENABLED -cne $priorProjectFlag) { throw 'Caller flag was not restored.' }
    }
    Write-Output 'PASS: restart loads the env file, applies each explicit override and restores the caller flag.'
} finally {
    Remove-Item -LiteralPath $EnvFile
    $env:PROJECT_PLAATSING_WRITES_ENABLED = $prior
}

$pilot = Read-ScriptAst (Join-Path $PSScriptRoot 'pilots/Run-ProjectPlaatsingPilot.ps1')
$functions = $pilot.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $_.Name -in 'Wait-MarcTestReady', 'Restart-WithFlag', 'Assert-Flag'
}
$entry = $pilot.EndBlock.Statements[-3..-1]
$run = [scriptblock]::Create(('[CmdletBinding()] param()' + "`n" + '$PSScriptRoot = (Join-Path $scriptsRoot "pilots")' + "`n" +
    (($functions + $entry | ForEach-Object { $_.Extent.Text }) -join "`n")))

function Assert-TestConfig {}
function Get-Stamp { 'stamp' }
function Get-Listener {
    if ($state.Flag -and -not $state.Ready) { throw 'No listener yet.' }
    return 1
}
function Import-Clixml([string]$LiteralPath) {
    [PSCredential]::new('mock-user', (ConvertTo-SecureString 'mock-password' -AsPlainText -Force))
}
function Read-Snapshot([int]$Project, [int]$Plaatsing) {
    if ($state.Flag -eq 'true') { throw 'Original pilot failure.' }
    return @{ 'customer.exists' = 'yes'; 'customer.eligible' = 'yes'; 'customer.klnr' = '14871' }
}
function Start-Sleep([int]$Seconds) {}
function Invoke-Local([string]$Method, [string]$Path, [int]$ExpectedStatus, [string]$Body) {
    switch ($Path) {
        'login' { return @{ token = 'mock-token' } }
        'test' {
            if (-not $state.Flag) { return @{ database = 'LunaNew'; databaseConnected = $true } }
            $state.Polls++
            if ($state.Polls -eq 1) { throw 'Startup HTTP 500.' }
            $state.Ready = $state.Polls -ge 3
            return @{ database = 'LunaNew'; databaseConnected = $state.Ready }
        }
        default {
            if ($state.Flag -and -not $state.Ready) { throw 'Checked flags before readiness.' }
            if ($Path.EndsWith('/config')) { return @{ writesEnabled = ($state.Flag -eq 'true') } }
            if ($ExpectedStatus -ne 403 -or $state.Flag -eq 'true') { throw 'Unexpected write attempt.' }
            if ($state.Flag -eq 'false') { $state.OffChecks++ }
        }
    }
}

$restart = {
    param($InstancePath, $AblApp, $HttpPort, $EnvFile, $ProjectPlaatsingWritesEnabled)
    if ($EnvFile -cne 'mock-env') { throw 'Expected deployed env path.' }
    if ($ProjectPlaatsingWritesEnabled -eq 'false' -and $failCleanup) { throw 'Cleanup restart failed.' }
    $state.Flag = $ProjectPlaatsingWritesEnabled
    $state.Polls = 0
    $state.Ready = $false
}

$envFile = 'mock-env'
$Klnr = 14871
$RunApprovedWrite = $true
$expected = $Approval = 'APPROVE CREATE PROJECT AND PLAATSING FOR 14871'
foreach ($failCleanup in $false, $true) {
    $state = @{ Flag = ''; Ready = $true; Polls = 0; OffChecks = 0 }
    $auth = @{}
    $cleanup = $false
    $pilotError = $cleanupError = $null
    $caught = $null
    try { & $run }
    catch { $caught = $_ }
    if ($caught.Exception.Message -cne 'Original pilot failure.') { throw "Unexpected pilot error: $caught" }
    if ($failCleanup) {
        if ($caught.ErrorDetails.Message -notlike "*Original pilot failure.*URGENT: writes-off was not verified*Cleanup restart failed.*") {
            throw 'Expected original error plus urgent cleanup error.'
        }
    } elseif ($state.Polls -ne 3 -or $state.OffChecks -ne 4) {
        throw 'Expected readiness polling and all four writes-off checks after cleanup restart.'
    }
}
Write-Output 'PASS: startup HTTP errors and disconnected DB are polled after both restarts; cleanup verifies 403s and preserves the original error.'
