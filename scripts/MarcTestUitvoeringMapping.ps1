function Get-MarcTestUitvoeringConfig {
    param(
        [Parameter(Mandatory)][string]$PropertiesPath,
        [Parameter(Mandatory)][bool]$HasHandler
    )

    $route = '/npp/taken'
    $handlerClass = 'Luna.Web.NPPUitvoeringHandler'
    $marker = '# Managed by Luna deploy: NPP uitvoering'
    # Round-trip the original bytes, including a UTF-8 BOM and legacy characters.
    $encoding = [Text.Encoding]::GetEncoding(28591)
    $original = [IO.File]::ReadAllBytes($PropertiesPath)
    $source = $encoding.GetString($original)
    if ($source.Contains([char]0)) { throw 'Expected a byte-oriented openedge.properties file.' }
    $lines = [Collections.Generic.List[string]]::new()
    $lines.AddRange([string[]]($source -split '(?<=\n)'))
    if ($lines[$lines.Count - 1] -eq '') { $lines.RemoveAt($lines.Count - 1) }
    $handlers = @()
    $sectionStart = -1
    $sectionEnd = $lines.Count
    $inWeb = $false

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($i -eq 0 -and $line.StartsWith($encoding.GetString([byte[]](239, 187, 191)))) {
            $line = $line.Substring(3)
        }
        if ($line -match '^\s*\[([^\]]+)\]') {
            if ($inWeb) { $sectionEnd = $i }
            $inWeb = $Matches[1] -eq 'MarcTest.ROOT.WEB'
            if ($inWeb) {
                if ($sectionStart -ge 0) { throw 'Duplicate [MarcTest.ROOT.WEB] section.' }
                $sectionStart = $i
            }
        } elseif ($inWeb -and $line -match '^\s*handler[0-9]+\s*=') {
            if ($line.TrimEnd() -notmatch '^\s*handler([0-9]+)\s*=\s*(\S+)\s*:\s*(.+)$') {
                throw 'Unsupported handler entry in [MarcTest.ROOT.WEB].'
            }
            $handlers += [pscustomobject]@{ Number = [int]$Matches[1]; Class = $Matches[2]; Route = $Matches[3]; Line = $i }
        }
    }

    $existing = @($handlers | Where-Object { $_.Route.TrimEnd('/') -ceq $route -or $_.Route -ceq "$route/*" })
    if (-not $HasHandler -and $existing.Count -eq 0) { return }
    if ($sectionStart -lt 0) { throw 'Missing [MarcTest.ROOT.WEB] in openedge.properties.' }
    if ($existing.Count -gt 1 -or ($existing.Count -eq 1 -and $existing[0].Class -ne $handlerClass)) {
        throw "Conflicting PASOE registration for $route in [MarcTest.ROOT.WEB]."
    }
    if ($handlers | Group-Object Number | Where-Object Count -GT 1) {
        throw 'Duplicate handler number in [MarcTest.ROOT.WEB].'
    }

    $broader = @($handlers | Where-Object {
        if ($_.Class -eq $handlerClass) { return $false }
        $pattern = $_.Route -creplace '\{[A-Za-z_][\w-]*:\s*([^{}]+)\}', '(?:$1)'
        $pattern = $pattern -creplace '\{[A-Za-z_][\w-]*\}', '[^/]+'
        $route -cmatch "^(?:$pattern)" -or "$route/zagen/1/0/1" -cmatch "^(?:$pattern)"
    } | Sort-Object Number)

    if ($existing.Count -eq 1) {
        $entry = $existing[0]
        if ($HasHandler) {
            if ($broader.Count -gt 0 -and $broader[0].Number -lt $entry.Number) {
                throw "PASOE registration for $route is shadowed by handler$($broader[0].Number)."
            }
            return
        }
        $markerLine = $lines[$entry.Line - 1].Trim()
        if ($entry.Line -le $sectionStart + 1 -or $markerLine -notin @($marker, "$marker (shifted)")) {
            throw "The build lacks $handlerClass, but $route has an unmanaged registration."
        }
        if ($markerLine -eq "$marker (shifted)") {
            foreach ($later in $handlers | Where-Object Number -GT $entry.Number) {
                $lines[$later.Line] = $lines[$later.Line] -replace '^(\s*handler)[0-9]+(?=\s*=)', ('${1}' + ($later.Number - 1))
            }
        }
        $lines.RemoveRange($entry.Line - 1, 2)
    } else {
        $lastHandler = $handlers | Sort-Object Number | Select-Object -Last 1
        $newLine = if ($lines[$sectionStart].EndsWith("`r`n")) { "`r`n" } else { "`n" }
        if ($broader.Count -gt 0) {
            $number = $broader[0].Number
            $insertAt = ($broader | Measure-Object Line -Minimum).Minimum
            foreach ($entry in $handlers | Where-Object Number -GE $number) {
                $lines[$entry.Line] = $lines[$entry.Line] -replace '^(\s*handler)[0-9]+(?=\s*=)', ('${1}' + ($entry.Number + 1))
            }
            $marker += ' (shifted)'
        } else {
            $number = if ($lastHandler) { $lastHandler.Number + 1 } else { 1 }
            $insertAt = $sectionEnd
        }
        if (-not $lines[$insertAt - 1].EndsWith("`n")) { $lines[$insertAt - 1] += $newLine }
        $lines.Insert($insertAt, "$marker$newLine")
        $lines.Insert($insertAt + 1, "handler$number=${handlerClass}: $route$newLine")
    }

    return [pscustomobject]@{ Original = $original; Updated = $encoding.GetBytes(($lines -join '')) }
}
