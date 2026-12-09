#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Preview')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Apply')][switch]$Apply,
    [string]$PropertiesPath = 'C:\OpenEdge\MarcOepas\conf\openedge.properties'
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\MarcTestUitvoeringMapping.ps1"

$path = (Resolve-Path -LiteralPath $PropertiesPath).ProviderPath
$original = [IO.File]::ReadAllBytes($path)
$bytes = $original
$routes = [ordered]@{
    '/projecten' = 'Luna.Web.ProjectPlaatsingHandler'
    '/plaatsingen' = 'Luna.Web.PlaatsingHandler'
}
foreach ($route in $routes.Keys) {
    $update = Get-MarcTestUitvoeringConfig -PropertiesPath $path -HasHandler $true -Route $route `
        -HandlerClass $routes[$route] -DetailProbe '/1' -SourceBytes $bytes
    if ($null -ne $update) {
        Write-Output "Add /web${route} -> $($routes[$route])"
        $bytes = $update.Updated
    }
}

$before = [Convert]::ToBase64String($original)
$after = [Convert]::ToBase64String($bytes)
if ($before -ceq $after) {
    Write-Output 'Both MarcTest mappings already exist. No files changed.'
    return
}
if (-not $Apply) {
    Write-Output 'Preview only. Use -Apply to write a backup and update the file.'
    return
}
if (-not $PSCmdlet.ShouldProcess($path, 'Back up and add the MarcTest project and placement mappings')) { return }

$backup = "$path.bak.$([DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss.fffffff'))"
$staged = "$path.staged.$([Guid]::NewGuid())"
try {
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) -cne $before) {
        throw 'openedge.properties changed during preview. Nothing written.'
    }
    [IO.File]::Copy($path, $backup, $false)
    Write-Output "Backup: $backup"
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($backup)) -cne $before) {
        throw 'Backup content differs. The configuration was not replaced.'
    }
    [IO.File]::WriteAllBytes($staged, $bytes)
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) -cne $before) {
        throw 'openedge.properties changed during staging. The configuration was not replaced.'
    }
    [IO.File]::Replace($staged, $path, [NullString]::Value)
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) -cne $after) {
        throw "Updated bytes could not be verified. Original backup: $backup"
    }
    Write-Output 'Updated and verified both MarcTest mappings. PASOE was not restarted.'
} finally {
    if ([IO.File]::Exists($staged)) { [IO.File]::Delete($staged) }
}
