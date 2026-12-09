$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/MarcTestUitvoeringMapping.ps1"

function Assert-Equal($Actual, $Expected, $Case) {
    if ($Actual -cne $Expected) { throw "Failed: $Case" }
}

function Assert-Throws([scriptblock]$Action, [string]$Expected) {
    try { & $Action }
    catch {
        if ($_.Exception.Message -notlike "*$Expected*") { throw }
        return
    }
    throw "Expected an error containing: $Expected"
}

$config = [IO.Path]::GetTempFileName()
$encoding = [Text.Encoding]::GetEncoding(28591)
$route = 'Luna.Web.NPPUitvoeringHandler: /npp/taken'
try {
    $original = $encoding.GetString([byte[]](239, 187, 191)) +
        (@('[MarcTest.ROOT.WEB]', 'handler1=Luna.Web.TestHandler: /test',
            'handler2=Luna.Web.NPPReservatieHandler: /npp/reservaties',
            'handler3=Luna.Web.NPPGenericHandler: /npp/*', 'handler4=Luna.Web.DefaultHandler: /*',
            "# caf$([char]233)", '[Other.ROOT.WEB]', 'handler3=Other.Handler: /*', '') -join "`r`n")
    [IO.File]::WriteAllBytes($config, $encoding.GetBytes($original))
    $update = Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $true
    $registered = $encoding.GetString($update.Updated)
    $expected = $original.Replace('handler3=Luna.Web.NPPGenericHandler',
        "handler3=$route`r`nhandler4=Luna.Web.NPPGenericHandler").
        Replace('handler4=Luna.Web.DefaultHandler', 'handler5=Luna.Web.DefaultHandler')
    Assert-Equal $registered $expected 'insert before broad mappings with no other section or encoding changes'
    Assert-Equal ($encoding.GetString($update.Original)) $original 'retain original for backup'
    Assert-Equal ($encoding.GetString([IO.File]::ReadAllBytes($config))) $original 'compute without touching disk'

    $projectRoute = 'Luna.Web.ProjectPlaatsingHandler: /project'
    $projectUpdate = Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $true `
        -Route '/project' -HandlerClass 'Luna.Web.ProjectPlaatsingHandler' -DetailProbe '/1' -SourceBytes $update.Updated
    $expectedProject = $registered.Replace('handler5=Luna.Web.DefaultHandler',
        "handler5=$projectRoute`r`nhandler6=Luna.Web.DefaultHandler")
    Assert-Equal ($encoding.GetString($projectUpdate.Updated)) $expectedProject 'compose project and NPP mappings before the catch-all'
    Assert-Equal ($encoding.GetString([IO.File]::ReadAllBytes($config))) $original 'combined mapping does not write the input file'

    [IO.File]::WriteAllBytes($config, $update.Updated)
    Assert-Equal (Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $true) $null 'idempotent'
    $update = Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $false
    Assert-Equal ($encoding.GetString($update.Updated)) $original 'older build restores original handler ordering'

    $noCatchAll = "[MarcTest.ROOT.WEB]`nhandler1=Luna.Web.TestHandler: /test`n"
    [IO.File]::WriteAllBytes($config, $encoding.GetBytes($noCatchAll))
    Assert-Equal (Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $false) $null 'older build needs no change'
    $update = Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $true
    Assert-Equal ($encoding.GetString($update.Updated)) (
        $noCatchAll + "handler2=$route`n") 'append after specific mappings'

    $pattern = 'handler2=Other.Handler: /{module: npp}/.*'
    [IO.File]::WriteAllBytes($config, $encoding.GetBytes($noCatchAll + "$pattern`n"))
    $update = Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $true
    Assert-Equal ($encoding.GetString($update.Updated)) ($noCatchAll +
        "handler2=$route`n" +
        "$($pattern.Replace('handler2=', 'handler3='))`n") 'precede a generic PASOE path parameter and regex'

    [IO.File]::WriteAllBytes($config, $encoding.GetBytes($noCatchAll + "handler2=$route`n"))
    Assert-Equal (Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $true) $null 'keep existing mapping'
    $update = Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $false
    Assert-Equal ($encoding.GetString($update.Updated)) $noCatchAll 'remove only the registration for the missing 3A class'

    $crlf = "[MarcTest.ROOT.WEB]`r`nhandler1=Luna.Web.TestHandler: /test`r`n"
    foreach ($originalEncoding in @([Text.UTF8Encoding]::new($true), [Text.UTF8Encoding]::new($false), $encoding)) {
        $before = $crlf + "# caf$([char]233)`r`n[Other.ROOT.WEB]`r`n"
        $after = $before.Replace('[Other.ROOT.WEB]', "handler2=$route`r`n[Other.ROOT.WEB]")
        $originalBytes = $originalEncoding.GetPreamble() + $originalEncoding.GetBytes($before)
        $expectedBytes = $originalEncoding.GetPreamble() + $originalEncoding.GetBytes($after)
        [IO.File]::WriteAllBytes($config, $originalBytes)
        $update = Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $true
        Assert-Equal ([Convert]::ToBase64String($update.Updated)) ([Convert]::ToBase64String($expectedBytes)) 'one CRLF line, all original bytes and BOM preserved'
    }

    [IO.File]::WriteAllBytes($config, $encoding.GetBytes($noCatchAll + "handler2=Other.Handler: /npp/taken`n"))
    Assert-Throws { Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $true } 'Conflicting PASOE registration'

    [IO.File]::WriteAllBytes($config, $encoding.GetBytes($noCatchAll + "handler2=Luna.Web.DefaultHandler: /*`nhandler3=$route`n"))
    Assert-Throws { Get-MarcTestUitvoeringConfig -PropertiesPath $config -HasHandler $true } 'shadowed by handler2'
    Write-Output 'MarcTest NPP mapping tests passed.'

    $mapping = Join-Path $PSScriptRoot 'Set-MarcTestProjectPlaatsingMapping.ps1'
    [IO.File]::WriteAllBytes($config, $encoding.GetBytes($original))
    & $mapping -PropertiesPath $config
    & $mapping -PropertiesPath $config -Apply -WhatIf
    Assert-Equal ($encoding.GetString([IO.File]::ReadAllBytes($config))) $original 'plural mappings preview and WhatIf are read-only'
    Assert-Equal (@(Get-ChildItem -Path "$config.bak.*").Count) 0 'no preview backup'
    & $mapping -PropertiesPath $config -Apply
    $expected = $original.Replace('handler4=Luna.Web.DefaultHandler',
        "handler4=Luna.Web.ProjectPlaatsingHandler: /projecten`r`nhandler5=Luna.Web.PlaatsingHandler: /plaatsingen`r`nhandler6=Luna.Web.DefaultHandler")
    Assert-Equal ($encoding.GetString([IO.File]::ReadAllBytes($config))) $expected 'both plural routes before the catch-all with untouched bytes'
    $backups = @(Get-ChildItem -Path "$config.bak.*")
    Assert-Equal $backups.Count 1 'one timestamped backup'
    Assert-Equal ($encoding.GetString([IO.File]::ReadAllBytes($backups[0].FullName))) $original 'backup matches original bytes'
    & $mapping -PropertiesPath $config -Apply
    Assert-Equal (@(Get-ChildItem -Path "$config.bak.*").Count) 1 'reapplying is idempotent'
    Write-Output 'MarcTest project and placement mapping tests passed.'
} finally {
    Remove-Item -LiteralPath $config -Force
    Get-ChildItem -Path "$config.bak.*" | Remove-Item -Force
}
