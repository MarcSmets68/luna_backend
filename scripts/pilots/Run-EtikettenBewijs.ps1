#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Read')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Read')][string]$EvidenceDirectory,
    [Parameter(Mandatory, ParameterSetName = 'Resume')][string]$ResumeEvidenceDirectory,
    [Parameter(ParameterSetName = 'Read')][string]$CredentialFile = 'C:\Users\Marc\.luna-pilot-cred.xml'
)

$ErrorActionPreference = 'Stop'
if ($env:COMPUTERNAME -ine 'LH-BART') { throw 'Run only on LH-BART.' }
$backend = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$frontend = 'C:\Users\Marc\etiket-fe-wt'
$envFile = 'C:\LunaWEB - Workspace\luna_backend\scripts\luna-env.local'
$v12Dlc = 'C:\Dlc12210-32'
$prowin = Join-Path $v12Dlc 'bin\prowin32.exe'
$v12Ini = 'O:\LunaV12\LunaNew32.ini'
$utf8 = [Text.UTF8Encoding]::new($false)
$resume = $PSCmdlet.ParameterSetName -eq 'Resume'
$root = [IO.Path]::GetFullPath($(if ($resume) { $ResumeEvidenceDirectory } else { $EvidenceDirectory }))
$modes = @('artikel-met', 'artikel-zonder', 'prijs-met', 'prijs-zonder', 'doos')
if ($backend -ine 'C:\Users\Marc\pilots-wt') { throw 'Use the dedicated backend worktree at C:\Users\Marc\pilots-wt.' }
foreach ($checkout in @($backend, $frontend, 'C:\LunaWEB - Workspace', 'C:\actions-runner')) {
    if (($root.TrimEnd('\') + '\').StartsWith(($checkout + '\'), [StringComparison]::OrdinalIgnoreCase)) {
        throw 'EvidenceDirectory must be outside the worktrees, workspace and runner.'
    }
}
if (-not (Test-Path -LiteralPath $prowin -PathType Leaf)) { throw "Required file missing: $prowin" }
if (-not (Test-Path -LiteralPath 'O:\LunaV12' -PathType Container)) { throw 'O:\LunaV12 is not mapped for this user.' }
if (-not (Test-Path -LiteralPath $v12Ini -PathType Leaf)) { throw "Required V12 INI missing: $v12Ini" }
if (-not (Test-Path -LiteralPath 'C:\TEMP' -PathType Container)) { throw 'Required V12 temp directory C:\TEMP is missing.' }
$backendHead = (& git -C $backend rev-parse --short HEAD)
if ($LASTEXITCODE -ne 0) { throw 'Could not identify backend HEAD.' }
$frontendHead = $null
$webRaw = $null
$stampName = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fff')
if ($resume) {
    $webRaw = Join-Path $root 'private'
    foreach ($mode in $modes) {
        if (-not (Test-Path -LiteralPath (Join-Path $webRaw "nieuw-$mode.pdf") -PathType Leaf)) {
            throw "Missing captured browser PDF in ${webRaw}: nieuw-$mode.pdf."
        }
    }
    $stampName = "resume-v12-$stampName"
} else {
    foreach ($file in @($CredentialFile, $envFile, (Join-Path $frontend 'package-lock.json'))) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Required file missing: $file" }
    }
    $node = (Get-Command node.exe -ErrorAction Stop).Source
    $npm = (Get-Command npm.cmd -ErrorAction Stop).Source
    $frontendHead = (& git -C $frontend rev-parse --short=7 HEAD)
    if ($LASTEXITCODE -ne 0 -or $frontendHead -ne 'aec6951') { throw 'Expected frontend worktree at aec6951.' }
    if (Test-Path -LiteralPath (Join-Path $backend 'scripts\luna-env.local')) { throw 'Unexpected local env in the pilot worktree.' }
    $credential = Import-Clixml -LiteralPath $CredentialFile
    if ($credential -isnot [PSCredential]) { throw 'Expected a DPAPI-encrypted PSCredential.' }
    $root = (New-Item -ItemType Directory -Path $root -Force).FullName
}
$run = (New-Item -ItemType Directory -Path (Join-Path $root $stampName)).FullName
$raw = (New-Item -ItemType Directory -Path (Join-Path $run 'private')).FullName
$share = (New-Item -ItemType Directory -Path (Join-Path $run 'share')).FullName
if (-not $resume) { $webRaw = $raw }
$notes = [Collections.Generic.List[string]]::new()
$v12Launches = [Collections.Generic.List[object]]::new()
$v12Temp = $null
$phase = 'setup'
$outcome = 'failed'
$oldDlc = $env:DLC
$oldWrites = $env:ONTVANGST_PICK_WRITES_ENABLED
$oldV12Driver = $env:LUNA_V12_REFERENCE_DRIVER

function Write-Text([string]$Path, [string]$Value) {
    [IO.File]::WriteAllText($Path, $Value, $utf8)
}

function Invoke-LoggedChild([string]$Name, [string]$Script, [string[]]$Options) {
    $log = Join-Path $raw "$Name.log"
    & "$PSHOME\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Script @Options *> $log
    if ($LASTEXITCODE -ne 0) { throw "$Name failed (exit $LASTEXITCODE); see $log." }
}

function Wait-Http([string]$Url, [int]$Seconds, [scriptblock]$Accept) {
    $deadline = [DateTime]::UtcNow.AddSeconds($Seconds)
    do {
        try {
            $result = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 10 -MaximumRedirection 0
            if (& $Accept $result) { return $result.Content }
        } catch {
            if ($Url -like '*/web/test' -and $_.Exception -is [Net.WebException] -and
                $_.Exception.Status -eq [Net.WebExceptionStatus]::ConnectFailure) {
                throw 'MarcTest connection refused; stopping without retry.'
            }
        }
        Start-Sleep -Seconds 2
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "Readiness timed out: $Url"
}

function Start-Frontend {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    try { $listener.Start(); $port = $listener.LocalEndpoint.Port } finally { $listener.Stop() }
    if ($port -eq 3000) { throw 'Refusing to use port 3000.' }
    $oldUrl = $env:API_BASE_URL
    $oldSecure = $env:AUTH_COOKIE_SECURE
    try {
        $env:API_BASE_URL = 'http://localhost:8080/web'
        $env:AUTH_COOKIE_SECURE = 'false'
        $proc = Start-Process -FilePath $node -ArgumentList "node_modules/next/dist/bin/next dev --hostname 127.0.0.1 --port $port" `
            -WorkingDirectory $frontend -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $raw 'next.log') `
            -RedirectStandardError (Join-Path $raw 'next-error.log')
        return @{ Process = $proc; Url = "http://127.0.0.1:$port" }
    } finally {
        $env:API_BASE_URL = $oldUrl
        $env:AUTH_COOKIE_SECURE = $oldSecure
    }
}

function Stop-Frontend($DevServer) {
    if ($DevServer -and -not $DevServer.Process.HasExited) {
        & "$env:SystemRoot\System32\taskkill.exe" /PID $DevServer.Process.Id /T /F *> $null
        if (-not $DevServer.Process.WaitForExit(5000)) { throw 'Could not stop the pilot Next.js process.' }
    }
}

$browserDriver = @'
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');
const cfg = JSON.parse(fs.readFileSync(0, 'utf8'));
const file = name => path.join(cfg.output, name);
const write = (name, data) => fs.writeFileSync(file(name), JSON.stringify(data, null, 2));
let step = 'browser launch';
const notes = [];

async function launch() {
  for (const channel of [undefined, 'msedge', 'chrome']) {
    try { return await chromium.launch({ channel, headless: true, timeout: 15000 }); } catch {}
  }
  throw Error('No browser');
}

(async () => {
  const browser = await launch();
  try {
    const context = await browser.newContext({ viewport: { width: 1440, height: 1000 }, acceptDownloads: true });
    const page = await context.newPage();
    page.setDefaultTimeout(25000);
    page.setDefaultNavigationTimeout(60000);
    let loginPost = true;
    await page.route('**/*', route => {
      const req = route.request();
      const url = new URL(req.url());
      if (url.origin !== cfg.url) return route.abort();
      if (['GET', 'HEAD'].includes(req.method())) return route.continue();
      if (loginPost && req.method() === 'POST' && url.pathname === '/login' && req.headers()['next-action']) {
        loginPost = false;
        return route.continue();
      }
      return route.abort();
    });
    step = 'UI login';
    await page.goto(cfg.url + '/login');
    await page.getByLabel('Gebruikerskode').fill(cfg.kode);
    await page.getByLabel('Wachtwoord').fill(cfg.password);
    await Promise.all([page.waitForURL(url => url.pathname !== '/login'), page.getByRole('button', { name: 'Inloggen', exact: true }).click()]);

    async function read(api) {
      const response = await context.request.get(cfg.url + '/api/backend/' + api);
      if (!response.ok()) throw Error('Read API failed');
      return response.json();
    }
    async function writesOff(name) {
      const config = await read('bestelorder/ontvangst-pick-config');
      if (config.writesEnabled !== false) throw Error('Writes are not off');
      write(name, { writesEnabled: false });
    }
    async function download(button, name) {
      await button.waitFor({ state: 'visible' });
      const [item] = await Promise.all([page.waitForEvent('download'), button.click()]);
      await item.saveAs(file(name + '.pdf'));
    }
    step = 'writes-off before browser checks';
    await writesOff('writes-off-before.json');
    const labelProbe = await read('artikel?mode=etiket&artnr=FORM.F6.107.81');
    if (labelProbe.artnr !== 'FORM.F6.107.81') throw Error('Unexpected label response after backend pilot');
    write('backend-label-probe.json', { status: 200, artnr: labelProbe.artnr });
    try {
      for (const [tag, sku] of [['met', 'FORM.F6.107.81'], ['zonder', 'FORM.F9.116.06']]) {
        step = 'article and price ' + tag;
        await page.goto(cfg.url + '/voorraad/' + sku);
        const article = page.getByRole('button', { name: 'Artikeletiket-PDF', exact: true });
        await article.waitFor();
        await page.screenshot({ path: file('ui-artikel-' + tag + '.png') });
        await download(article, 'nieuw-artikel-' + tag);
        await download(page.getByRole('button', { name: 'Prijsetiket-PDF', exact: true }), 'nieuw-prijs-' + tag);
      }
      step = 'receipt fixture';
      const boxArticle = await read('artikel?mode=etiket&artnr=' + encodeURIComponent('LOD.15942 3527'));
      if (boxArticle.artnr !== 'LOD.15942 3527' || boxArticle.dozen !== 1) throw Error('Unexpected box article or box count');
      await page.goto(cfg.url + '/bestellingen/2169063');
      const row = page.getByRole('row').filter({ has: page.getByRole('cell', { name: '2000', exact: true }) })
        .filter({ has: page.getByRole('link', { name: 'LOD.15942 3527', exact: true }) });
      const box = row.getByRole('button', { name: 'Etiket besteld aantal', exact: true });
      await box.scrollIntoViewIfNeeded();
      await page.screenshot({ path: file('ui-ontvangst.png') });
      await download(box, 'nieuw-doos');

      step = 'shipment fixture';
      const order = await read('bestelorder/2169063');
      if (Number(order.levnr) > 0) {
        await page.goto(cfg.url + '/bestellingen/verzending?levnr=' + order.levnr);
        const heading = page.getByRole('heading', { name: 'Artikelverzending' });
        await heading.waitFor();
        const shipment = page.getByRole('row').filter({ has: page.getByRole('link', { name: '2169063/2000', exact: true }) })
          .getByRole('button', { name: 'Doosetiket-PDF', exact: true });
        if (await shipment.count() === 1) {
          await shipment.scrollIntoViewIfNeeded();
          await page.screenshot({ path: file('ui-verzending.png') });
          await download(shipment, 'nieuw-verzending');
        } else notes.push('No unique existing shipment action for 2169063/2000; no transaction submitted.');
      } else notes.push('Order response did not expose a supplier; shipment comparison skipped.');
      notes.push('Article labels use live syspara media; the other article size is not forced.');
    } finally {
      const failedStep = step;
      step = 'writes-off after browser checks';
        await writesOff('writes-off-after.json');
        const article = await read('artikel?mode=etiket&artnr=FORM.F6.107.81');
        if (article.artnr !== 'FORM.F6.107.81') throw Error('Unexpected final label response');
        write('browser-label-probe.json', { status: 200, artnr: article.artnr });
      step = failedStep;
      write('browser-notes.json', notes);
    }
  } finally { await browser.close(); }
})().catch(() => { console.error('Browser evidence failed: ' + step); process.exitCode = 1; });
'@

function Install-BrowserDriver {
    $tools = Join-Path $root 'tools'
    if (-not (Test-Path -LiteralPath (Join-Path $tools 'node_modules\playwright\package.json'))) {
        & $npm install --prefix $tools --no-save --no-package-lock --no-audit --no-fund playwright@1.57.0 *> (Join-Path $raw 'playwright-install.log')
        if ($LASTEXITCODE -ne 0) { throw 'Playwright installation failed; see playwright-install.log.' }
    }
    $js = Join-Path $tools 'etiket-evidence.cjs'
    Write-Text $js $browserDriver
    return $js
}

function Invoke-Browser([string]$Url, [string]$Driver) {
    $proc = [Diagnostics.Process]::new()
    $started = $false
    try {
        $proc.StartInfo.FileName = $node
        $proc.StartInfo.Arguments = '"{0}"' -f $Driver
        $proc.StartInfo.UseShellExecute = $false
        $proc.StartInfo.CreateNoWindow = $true
        $proc.StartInfo.RedirectStandardInput = $true
        if (-not $proc.Start()) { throw 'Could not start the browser driver.' }
        $started = $true
        $payload = @{ output = $raw; url = $Url; kode = $credential.UserName; password = $credential.GetNetworkCredential().Password }
        try {
            $data = $utf8.GetBytes(($payload | ConvertTo-Json -Compress))
            $proc.StandardInput.BaseStream.Write($data, 0, $data.Length)
        } finally {
            Remove-Variable payload, data -ErrorAction SilentlyContinue
            $proc.StandardInput.Close()
        }
        if (-not $proc.WaitForExit(300000)) { throw 'Browser evidence timed out after five minutes.' }
        if ($proc.ExitCode -ne 0) { throw 'Browser evidence failed; partial artifacts remain private.' }
    } finally {
        if ($started -and -not $proc.HasExited) { & "$env:SystemRoot\System32\taskkill.exe" /PID $proc.Id /T /F *> $null }
        $proc.Dispose()
    }
}

function Test-CiActive {
    $null -ne (Get-Process -Name 'Runner.Worker' -ErrorAction SilentlyContinue)
}

function Wait-CiIdle {
    $deadline = [DateTime]::UtcNow.AddMinutes(30)
    $idle = 0
    do {
        if (Test-CiActive) { $idle = 0 } else { $idle++ }
        if ($idle -ge 3) { return }
        Start-Sleep -Seconds 5
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'LH-BART GitHub Actions Runner.Worker did not become idle; no MarcTest redeploy attempted.'
}

function Get-DeploymentStamp {
    if (Test-CiActive) { throw 'LH-BART CI worker started during evidence capture; discard this run.' }
    $section = ''
    $entries = @()
    $properties = 'C:\OpenEdge\MarcOepas\conf\openedge.properties'
    foreach ($line in [IO.File]::ReadLines($properties)) {
        if ($line -match '^\s*\[([^\]]+)\]\s*$') { $section = $Matches[1] }
        elseif ($section -eq 'AppServer.Agent.MarcTest' -and $line -match '^\s*PROPATH\s*=\s*(.+)$') {
            $entries += @($Matches[1] -split ',' | ForEach-Object { $_.Trim().Trim('"').Replace('/', '\').TrimEnd('\') })
        }
    }
    $paths = @($entries | Where-Object { $_ -match '^[A-Za-z]:\\.+\\build$' -and $entries -icontains ($_ -replace 'build$', 'src') })
    if ($paths.Count -ne 1) { throw 'Cannot identify the deployed MarcTest build.' }
    $listener = @(Get-NetTCPConnection -LocalPort 8080 -State Listen | Select-Object -ExpandProperty OwningProcess -Unique)
    if ($listener.Count -ne 1) { throw 'Expected exactly one MarcTest listener.' }
    $process = Get-Process -Id $listener[0]
    $parts = @($process.Id, $process.StartTime.ToUniversalTime().Ticks, (Get-FileHash -LiteralPath $properties).Hash)
    foreach ($name in 'Luna\BusinessLogic\EtiketBE.r','Luna\Web\ArtikelHandler.r','Luna\Web\BestelorderHandler.r') {
        $expected = (Get-FileHash -LiteralPath (Join-Path $backend "build\$name")).Hash
        $deployed = Join-Path $paths[0] $name
        if (-not (Test-Path -LiteralPath $deployed -PathType Leaf) -or (Get-FileHash -LiteralPath $deployed).Hash -cne $expected) {
            throw "MarcTest build replaced or incomplete: $name. Discard this run."
        }
        $parts += $expected
    }
    return ($parts -join ':')
}

function Assert-Deployment([string]$Stamp) {
    if ((Get-DeploymentStamp) -cne $Stamp) { throw 'MarcTest restarted or changed during evidence capture; discard this run.' }
}

function Initialize-PdfRenderer {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime, System.Drawing
    [void][Windows.Storage.StorageFile, Windows.Storage, ContentType=WindowsRuntime]
    [void][Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType=WindowsRuntime]
    [void][Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType=WindowsRuntime]
    [void][Windows.Data.Pdf.PdfPageRenderOptions, Windows.Data.Pdf, ContentType=WindowsRuntime]
    $script:asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    }
    $script:actionAsTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and -not $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.FullName -eq 'Windows.Foundation.IAsyncAction'
    }
    $script:asReadStream = [System.IO.WindowsRuntimeStreamExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsStreamForRead' -and $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.FullName -eq 'Windows.Storage.Streams.IInputStream'
    }
    if (-not $asTask -or -not $actionAsTask -or -not $asReadStream) { throw 'Required Windows Runtime PDF adapters were not found.' }
}

function Receive-WinRt($Operation, [type]$ResultType) {
    $task = $asTask.MakeGenericMethod($ResultType).Invoke($null, @($Operation))
    if (-not $task.Wait(30000)) { throw 'Windows PDF operation timed out.' }
    return $task.Result
}

function Convert-Pdf([string]$Name, [string]$SourceDirectory = $raw) {
    $path = Join-Path $SourceDirectory "$Name.pdf"
    $file = Receive-WinRt ([Windows.Storage.StorageFile]::GetFileFromPathAsync($path)) ([Windows.Storage.StorageFile])
    $pdf = Receive-WinRt ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($file)) ([Windows.Data.Pdf.PdfDocument])
    if ($pdf.PageCount -ne 1) { throw "$Name PDF has $($pdf.PageCount) pages; expected one." }
    $page = $pdf.GetPage(0)
    $stream = [Windows.Storage.Streams.InMemoryRandomAccessStream]::new()
    try {
        $size = $page.Size
        $options = [Windows.Data.Pdf.PdfPageRenderOptions]::new()
        $options.DestinationWidth = [uint32][Math]::Round($size.Width * 203 / 96)
        $options.DestinationHeight = [uint32][Math]::Round($size.Height * 203 / 96)
        $render = $page.RenderToStreamAsync($stream, $options)
        $task = $actionAsTask.Invoke($null, (,$render))
        if (-not $task.Wait(30000)) { throw 'Windows PDF rendering timed out.' }
        $inputStream = $stream.GetInputStreamAt(0)
        $source = $asReadStream.Invoke($null, (,$inputStream))
        try {
            $image = [Drawing.Image]::FromStream($source)
            try { $image.Save((Join-Path $raw "$Name.png"), [Drawing.Imaging.ImageFormat]::Png) } finally { $image.Dispose() }
        } finally { $source.Dispose() }
        return @{
            Width = [Math]::Round($size.Width * 25.4 / 96, 2); Height = [Math]::Round($size.Height * 25.4 / 96, 2)
            PixelWidth = $options.DestinationWidth; PixelHeight = $options.DestinationHeight
        }
    } finally {
        $stream.Dispose()
        $page.Dispose()
    }
}

function Convert-V12Preview([string]$Mode, $Web) {
    $size = @(Get-Content -LiteralPath (Join-Path $raw "v12-$Mode-preview.txt"))
    $width = [Math]::Round([int]$size[1] * 25.4 / 1440, 2)
    $height = [Math]::Round([int]$size[2] * 25.4 / 1440, 2)
    $notes.Add("$Mode media (mm): V12 $width x $height, web $($Web.Width) x $($Web.Height).")
    if ([Math]::Abs($width - $Web.Width) -gt 1 -or [Math]::Abs($height - $Web.Height) -gt 1) {
        throw 'V12 preview media does not match the web PDF; the capture remains in private evidence.'
    }
    $picture = [Drawing.Bitmap]::new((Join-Path $raw "v12-$Mode-preview-page.png"))
    try {
        $bitmap = [Drawing.Bitmap]::new([int]$Web.PixelWidth, [int]$Web.PixelHeight)
        try {
            $bitmap.SetResolution(203, 203)
            $drawing = [Drawing.Graphics]::FromImage($bitmap)
            try {
                $drawing.Clear([Drawing.Color]::White)
                $drawing.DrawImage($picture, [Drawing.Rectangle]::new(0, 0, $bitmap.Width, $bitmap.Height))
            } finally { $drawing.Dispose() }
            $bitmap.Save((Join-Path $raw "v12-$Mode.png"), [Drawing.Imaging.ImageFormat]::Png)
        } finally { $bitmap.Dispose() }
    } finally { $picture.Dispose() }
}

function New-Comparison([string]$Mode) {
    $left = [Drawing.Bitmap]::new((Join-Path $raw "v12-$Mode.png"))
    try {
        $right = [Drawing.Bitmap]::new((Join-Path $raw "nieuw-$Mode.png"))
        try {
            $gap = 20
            $top = 36
            $bitmap = [Drawing.Bitmap]::new(($left.Width + $right.Width + $gap * 3), ([Math]::Max($left.Height, $right.Height) + $top + $gap))
            try {
                $drawing = [Drawing.Graphics]::FromImage($bitmap)
                try {
                    $drawing.Clear([Drawing.Color]::WhiteSmoke)
                    $xRight = $left.Width + $gap * 2
                    $font = [Drawing.Font]::new('Arial', 12)
                    try {
                        $drawing.DrawString('Luna V12', $font, [Drawing.Brushes]::Black, $gap, 6)
                        $drawing.DrawString('Luna Web', $font, [Drawing.Brushes]::Black, $xRight, 6)
                    } finally { $font.Dispose() }
                    $drawing.DrawImageUnscaled($left, $gap, $top)
                    $drawing.DrawImageUnscaled($right, $xRight, $top)
                    $bitmap.Save((Join-Path $raw "vergelijk-$Mode.png"), [Drawing.Imaging.ImageFormat]::Png)
                    if ($Mode -eq 'doos') {
                        # Opaque masks prevent recovery of the customer name and (sub)reference.
                        $drawing.FillRectangle([Drawing.Brushes]::Black, $gap, $top, $left.Width, [int][Math]::Ceiling($left.Height * 0.38))
                        $drawing.FillRectangle([Drawing.Brushes]::Black, $xRight, $top, $right.Width, [int][Math]::Ceiling($right.Height * 0.36))
                    }
                    $bitmap.Save((Join-Path $share "vergelijk-$Mode.png"), [Drawing.Imaging.ImageFormat]::Png)
                } finally { $drawing.Dispose() }
            } finally { $bitmap.Dispose() }
        } finally { $right.Dispose() }
    } finally { $left.Dispose() }
}

function New-V12Launch([string]$Name, [string]$Executable, [string]$Parameters, [string]$Program, [string]$Ini) {
    $clientLog = Join-Path $raw "v12-$Name.lg"
    $temp = (New-Item -ItemType Directory -Path (Join-Path $v12Temp $Name)).FullName
    $arguments = '-mmax 6192 -cpinternal ISO8859-15 -cpstream ISO8859-15 -s 2500 -d dmy -E -T "{0}" -p "{1}" -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -clientlog "{2}" -logginglevel 4 -logentrytypes 4GLMessages,4GLTrace' -f
        $temp, $Program, $clientLog
    if ($Ini) { $arguments = ('-basekey INI -ininame "{0}" ' -f $Ini) + $arguments }
    if ($Parameters) { $arguments += $Parameters }
    $launch = [pscustomobject]@{
        mode = $Name; executable = $Executable; arguments = $arguments; pid = $null
        exitCode = $null; status = 'not started'; clientLog = $clientLog; temp = $temp; startedUtc = [DateTime]::UtcNow
    }
    $v12Launches.Add($launch)
    return $launch
}

function Write-V12LogTail([string]$Path) {
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        Write-Host "--- $Path (last 35 lines) ---"
        try {
            $lines = @(Get-Content -LiteralPath $Path -Tail 35)
            if (-not $lines.Count) { Write-Host '(empty)' }
            $lines | ForEach-Object { Write-Host $_ }
        }
        catch { Write-Host "Could not read diagnostic log: $($_.Exception.Message)" }
    } else { Write-Host "--- No log created: $Path ---" }
}

function Write-V12StartupDiagnostics($Launch) {
    $code = if ($null -eq $Launch.exitCode) { 'unavailable' } else { $Launch.exitCode }
    Write-Host ("V12 {0}: {1}; exit code: {2}" -f $Launch.mode, $Launch.status, $code)
    Write-Host ('"{0}" {1}' -f $Launch.executable, $Launch.arguments)
    Write-V12LogTail $Launch.clientLog
    $logs = @(Get-ChildItem -LiteralPath $Launch.temp -File | Where-Object {
        $_.Extension -ieq '.lg' -or $_.Name -like 'protrace.*'
    })
    if ($Launch.pid) {
        foreach ($folder in 'C:\TEMP', $backend) {
            $logs += @(Get-ChildItem -LiteralPath $folder -File -Filter "protrace.$($Launch.pid)" |
                Where-Object { $_.CreationTimeUtc -ge $Launch.startedUtc })
        }
    }
    foreach ($log in $logs) {
        $saved = Join-Path $raw "v12-$($Launch.mode)-$($log.Name)"
        try {
            Copy-Item -LiteralPath $log.FullName -Destination $saved
            Write-V12LogTail $saved
        } catch { Write-Host "Could not collect diagnostic log: $($_.Exception.Message)" }
    }
}

function Invoke-V12Batch($launch, [string]$SuccessMarker) {
    $report = Join-Path $raw "v12-$($launch.mode)-report.txt"
    $stdout = Join-Path $raw "v12-$($launch.mode)-stdout.txt"
    $stderr = Join-Path $raw "v12-$($launch.mode)-stderr.txt"
    $launch.arguments = '-b ' + $launch.arguments
    $previousReport = $env:LUNA_V12_PREFLIGHT_REPORT
    $proc = $null
    $foundMarker = $false
    try {
        $env:LUNA_V12_PREFLIGHT_REPORT = $report
        $proc = Start-Process -FilePath $launch.executable -ArgumentList $launch.arguments -PassThru -WorkingDirectory $backend `
            -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        $launch.pid = $proc.Id
        $launch.status = 'running'
        if (-not $proc.WaitForExit(90000)) {
            $launch.status = 'timed out'
            throw "V12 $($launch.mode) timed out; no label GUI was launched."
        }
        $proc.Refresh()
        $launch.exitCode = $proc.ExitCode
        $foundMarker = (Test-Path -LiteralPath $report -PathType Leaf) -and
            (Select-String -LiteralPath $report -Pattern ('^{0}$' -f [regex]::Escape($SuccessMarker)) -Quiet)
        $launch.status = 'failed'
        if (($null -ne $launch.exitCode -and $launch.exitCode -ne 0) -or -not $foundMarker) {
            throw "V12 $($launch.mode) failed; no label GUI was launched."
        }
        $launch.status = 'passed'
        Get-Content -LiteralPath $report | ForEach-Object { Write-Host $_ }
    } finally {
        $env:LUNA_V12_PREFLIGHT_REPORT = $previousReport
        if ($proc) {
            try {
                if (-not $proc.HasExited) { $proc.Kill(); $null = $proc.WaitForExit(5000) }
                if ($proc.HasExited -and $null -eq $launch.exitCode) { $launch.exitCode = $proc.ExitCode }
            } finally { $proc.Dispose() }
        }
        $code = if ($null -eq $launch.exitCode) { 'unavailable' } else { $launch.exitCode }
        Write-Host "V12 $($launch.mode): $($launch.status); exit code: $code; $SuccessMarker found: $foundMarker"
        if ($launch.status -ne 'passed') {
            Write-V12LogTail $report
            Write-V12LogTail $stdout
            Write-V12LogTail $stderr
            Write-V12StartupDiagnostics $launch
        }
    }
}

function Stage-V12Preview {
    $bytes = [Text.Encoding]::GetEncoding(28591)
    $source = [IO.File]::ReadAllText('O:\LunaV12\Lijst\VsPrint8.w', $bytes)
    $endDoc = [regex]'(?ims)(^PROCEDURE Proc_EndDoc[ \t]*:[^\r\n]*\r?\n(?:(?!^[ \t]*END PROCEDURE\.).)*?^[ \t]*NO-RETURN-VALUE chOcxPrt:ENDDOC\(\)\.)'
    if ($endDoc.Matches($source).Count -ne 1) { throw 'Could not identify the native VsPrint8 Proc_EndDoc capture point.' }
    $hook = @'

IF plPreview AND OS-GETENV("LUNA_V12_PREVIEW_PATH") NE ? THEN DO:
    RUN ShowPilotPreview (INPUT OS-GETENV("LUNA_V12_PREVIEW_PATH")).
    RUN disable_UI.
    RETURN.
END.
'@
    $adapter = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '7-v12-preview.i'), $bytes)
    $staged = $endDoc.Replace($source, ('$1' + $hook + "$([Environment]::NewLine)"), 1)
    [IO.File]::WriteAllText((Join-Path $v12Rcode 'VsPrint8.w'), ($staged + [Environment]::NewLine + $adapter), $bytes)
}

function New-V12CompilerIni {
    $path = Join-Path $v12Temp 'compiler-visuals.ini'
    $reader = [IO.StreamReader]::new($v12Ini, [Text.Encoding]::GetEncoding(28591), $true)
    try {
        $sections = [Collections.Generic.List[string]]::new()
        $keepSection = $false
        $foundFonts = $false
        while ($null -ne ($line = $reader.ReadLine())) {
            if ($line -match '^\s*\[([^\]]+)\]\s*(?:;.*)?$') {
                $section = $Matches[1].Trim()
                $keepSection = $section -in 'Fonts', 'Colors'
                if ($section -ieq 'Fonts') { $foundFonts = $true }
                if ($keepSection) { $sections.Add("[$section]") }
            } elseif ($keepSection -and $line -notmatch '^\s*(DLC|PROPATH)\s*=') {
                $sections.Add($line)
            }
        }
        if (-not $foundFonts) { throw "V12 INI has no [Fonts] section: $v12Ini" }
        [IO.File]::WriteAllLines($path, $sections, $reader.CurrentEncoding)
    } finally { $reader.Dispose() }
    return $path
}

function Initialize-V12Rcode {
    $compilerDlc = $env:DLC
    $compiler = Join-Path $compilerDlc 'bin\prowin.exe'
    $batch = Join-Path $v12Dlc 'bin\_progres.exe'
    if (-not (Test-Path -LiteralPath $batch -PathType Leaf)) { $batch = $prowin }
    foreach ($exe in $compiler, $batch) {
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "OpenEdge executable not found: $exe" }
        $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
        $message = "OpenEdge $exe file version: $($version.FileVersion); product version: $($version.ProductVersion)"
        $notes.Add($message)
        Write-Host $message
    }
    $null = New-Item -ItemType Directory -Path (Join-Path $v12Rcode 'Lijst') -Force
    Stage-V12Preview
    $compileIni = New-V12CompilerIni
    $compileParams = ' -param "{0};{1}"' -f $PSScriptRoot, $v12Rcode
    $compile = New-V12Launch 'compile' $compiler $compileParams (Join-Path $PSScriptRoot '7-v12-compile.p') $compileIni
    Invoke-V12Batch $compile 'V12_COMPILE_OK'

    foreach ($file in '7-v12-launch.r', '7-v12-referentie.r', 'VsPrint8.r') {
        if (-not (Test-Path -LiteralPath (Join-Path $v12Rcode $file) -PathType Leaf)) {
            throw "V12 compiler did not create $file."
        }
    }
    $env:DLC = $v12Dlc
    $env:LUNA_V12_REFERENCE_DRIVER = Join-Path $v12Rcode '7-v12-referentie.r'
    $launcher = Join-Path $v12Rcode '7-v12-launch.r'
    $preflight = New-V12Launch 'preflight' $batch ' -param v12-load-check' $launcher $v12Ini
    try {
        Invoke-V12Batch $preflight 'V12_PREFLIGHT_OK'
    } catch {
        $diagnostics = @(Get-ChildItem -LiteralPath $raw -File -Filter 'v12-preflight*')
        if ($preflight.status -ne 'failed' -or -not $diagnostics.Count -or
            -not (Select-String -LiteralPath $diagnostics.FullName -Pattern '\(2888\)|(?:load|RCODE-INFO) 2888:' -Quiet)) { throw }

        $message = 'V12 32-bit preflight rejected the r-code version (OpenEdge 2888); trying the licensed 64-bit GUI with source.'
        $notes.Add($message)
        Write-Host $message
        $env:DLC = $compilerDlc
        $env:LUNA_V12_REFERENCE_DRIVER = Join-Path $PSScriptRoot '7-v12-referentie.p'
        return [pscustomobject]@{ Executable = $compiler; Program = (Join-Path $PSScriptRoot '7-v12-launch.p'); Ini = $compileIni }
    }
    return [pscustomobject]@{ Executable = $prowin; Program = $launcher; Ini = $v12Ini }
}

function Save-V12WindowCapture([Diagnostics.Process]$Process, [string]$Mode, [string]$PreviewInfo) {
    $prefix = if ($PreviewInfo) { "v12-$Mode-preview" } else { "v12-$Mode-timeout-$($Process.Id)" }
    $helper = Join-Path $PSScriptRoot 'Save-V12TimeoutWindows.ps1'
    $args = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -OwnerId {1} -OwnerStartUtcTicks {2} -OutputDirectory "{3}" -Prefix {4}' -f
        $helper, $Process.Id, $Process.StartTime.ToUniversalTime().Ticks, $raw, $prefix
    if ($PreviewInfo) { $args += ' -PreviewInfo "{0}"' -f $PreviewInfo }
    $capture = Start-Process -FilePath "$PSHOME\powershell.exe" -ArgumentList $args -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput (Join-Path $raw "$prefix.log") -RedirectStandardError (Join-Path $raw "$prefix-error.log")
    try {
        if (-not $capture.WaitForExit(15000)) {
            throw "PrintWindow exceeded 15 seconds; see $prefix.log."
        }
        $capture.Refresh()
        if ($capture.ExitCode -ne 0) { throw "PrintWindow failed; see $prefix-error.log." }
    } finally {
        try { if (-not $capture.HasExited) { $capture.Kill() } } finally { $capture.Dispose() }
    }
}

function Invoke-V12([string]$Mode, $Client) {
    $path = Join-Path $raw "v12-$Mode-preview.txt"
    $previousPath = $env:LUNA_V12_PREVIEW_PATH
    $proc = $null
    $launch = New-V12Launch $Mode $Client.Executable (' -param "{0};DYMO LabelWriter 450"' -f $Mode) $Client.Program $Client.Ini
    try {
        $env:LUNA_V12_PREVIEW_PATH = $path
        $proc = Start-Process -FilePath $launch.executable -ArgumentList $launch.arguments -PassThru -WorkingDirectory $backend
        $launch.pid = $proc.Id
        $launch.status = 'running'
        $deadline = [DateTime]::UtcNow.AddSeconds(70)
        do {
            if ($proc.WaitForExit(200)) {
                $launch.exitCode = $proc.ExitCode
                $launch.status = 'failed'
                throw "V12 client exited ($($launch.exitCode)) before its preview could be captured."
            }
            try {
                $ready = (Test-Path -LiteralPath $path -PathType Leaf) -and @(Get-Content -LiteralPath $path).Count -eq 3
            } catch [IO.IOException] { $ready = $false }
        } until ($ready -or [DateTime]::UtcNow -ge $deadline)
        if (-not $ready) {
            $launch.status = 'timed out'
            try { Save-V12WindowCapture $proc $Mode } catch { $notes.Add("${Mode}: $($_.Exception.Message)") }
            throw "V12 client timed out (PID $($proc.Id)); see private timeout captures and logs."
        }
        $launch.status = 'failed'
        Save-V12WindowCapture $proc $Mode $path
        if (-not (Test-Path -LiteralPath (Join-Path $raw "v12-$Mode-preview-page.png") -PathType Leaf)) { throw 'No cropped V12 preview was captured.' }
        if ($proc.WaitForExit(5000)) {
            $launch.exitCode = $proc.ExitCode
            if ($null -ne $launch.exitCode -and $launch.exitCode -ne 0) { throw "V12 client returned $($launch.exitCode) after capture." }
        } else { $notes.Add("${Mode}: Preview captured; runner stopped its own V12 client after the close grace period.") }
        $launch.status = 'passed'
    } finally {
        $env:LUNA_V12_PREVIEW_PATH = $previousPath
        try {
            if ($proc) {
                try {
                    if (-not $proc.HasExited) { $proc.Kill(); $null = $proc.WaitForExit(5000) }
                    if ($proc.HasExited) { $launch.exitCode = $proc.ExitCode }
                } finally { $proc.Dispose() }
            }
        } finally {
            if ($launch.status -ne 'passed') { Write-V12StartupDiagnostics $launch }
        }
    }
}

function Invoke-MarcTestEvidence {
    $env:ONTVANGST_PICK_WRITES_ENABLED = 'false'
    $script:phase = 'frontend dependencies'
    Push-Location -LiteralPath $frontend
    try {
        $npmProcesses = @(Get-CimInstance Win32_Process -Filter "Name = 'node.exe'" | Where-Object { $_.CommandLine -match 'npm-cli\.js"?\s+ci(?:\s|$)' })
        if ($npmProcesses.Count) { throw 'An npm ci process is still running. Let it finish before retrying; no redeploy attempted.' }
        & $npm ls --depth=0 *> (Join-Path $raw 'npm-ls.log')
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath 'node_modules\next\dist\bin\next')) {
            & $npm ci --no-audit --no-fund *> (Join-Path $raw 'npm-ci.log')
            if ($LASTEXITCODE -ne 0) { throw 'npm ci failed; see npm-ci.log.' }
        }
    } finally { Pop-Location }
    $driver = Install-BrowserDriver

    $script:phase = 'backend compile'
    Invoke-LoggedChild 'compile' (Join-Path $backend 'scripts\compile.ps1') @('-BackendRoot', $backend)
    $script:phase = 'wait for CI, then deploy'
    Wait-CiIdle
    if (Test-CiActive) { throw 'CI worker acquired LH-BART just before restart; no redeploy attempted.' }
    Invoke-LoggedChild 'restart' (Join-Path $backend 'scripts\RestartMarcDev.ps1') @('-BuildPath', (Join-Path $backend 'build'), '-EnvFile', $envFile)
    $stamp = Get-DeploymentStamp
    $ready = Wait-Http 'http://127.0.0.1:8080/web/test' 60 {
        param($Response)
        $candidate = $Response.Content | ConvertFrom-Json
        $candidate.database -ceq 'LunaNew' -and $candidate.databaseConnected -is [bool] -and $candidate.databaseConnected
    }
    Write-Text (Join-Path $raw 'marctest-ready.json') $ready

    $script:phase = 'backend read-only pilot'
    $api = Join-Path $raw 'api'
    Invoke-LoggedChild 'read-only' (Join-Path $PSScriptRoot 'Run-EtikettenReadOnly.ps1') @(
        '-RecupelArtnr', 'FORM.F6.107.81', '-ZonderRecupelArtnr', 'FORM.F9.116.06', '-Ordnr', '2169063', '-Lijnnr', '2000',
        '-CredentialFile', $CredentialFile, '-EvidenceDirectory', $api)
    Assert-Deployment $stamp
    $r = Get-Content -LiteralPath (Join-Path $api 'artikel-met-recupel.json') -Raw | ConvertFrom-Json
    $z = Get-Content -LiteralPath (Join-Path $api 'artikel-zonder-recupel.json') -Raw | ConvertFrom-Json
    $order = Get-Content -LiteralPath (Join-Path $api 'bestelregel-etiket.json') -Raw | ConvertFrom-Json
    if ($null -eq $z.recupelIncl -or [decimal]$r.totaalIncl -ne 481.59 -or [decimal]$r.recupelIncl -ne 0.01 -or
        [decimal]$z.totaalIncl -ne 73.81 -or [decimal]$z.recupelIncl -ne 0 -or $order.bonnr -ne 2177618) {
        throw 'Live label fixture values changed; check private API evidence before proceeding.'
    }
    $notes.Add('Backend: three HTTP 200 label GETs, writes off, empty snapshot diff; totals 481.59 and 73.81.')

    $script:phase = 'browser capture'
    $server = Start-Frontend
    try {
        $null = Wait-Http "$($server.Url)/login" 120 { param($Response) $Response.StatusCode -eq 200 }
        Invoke-Browser $server.Url $driver
    } finally { Stop-Frontend $server }
    Assert-Deployment $stamp
    foreach ($note in (Get-Content -LiteralPath (Join-Path $raw 'browser-notes.json') -Raw | ConvertFrom-Json)) { $notes.Add($note) }
    $notes.Add('Browser: authenticated article label HTTP 200 after capture; writes off before and after. Browser login is outside the snapshot window.')
    Write-Host 'MarcTest evidence complete; no subsequent phase uses PASOE. MarcTest remains running with writes off.'
}

try {
    Initialize-PdfRenderer
    if (-not (Get-Printer -Name 'DYMO LabelWriter 450' -ErrorAction SilentlyContinue)) { throw 'DYMO LabelWriter 450 is not installed; V12 preview needs its paper settings.' }
    $env:DLC = 'C:\Progress\OpenEdge'
    if ($resume) {
        $notes.Add('V12-only resume: reusing captured browser PDFs; no PASOE, browser or authentication steps run.')
    } else {
        Invoke-MarcTestEvidence
    }
    $phase = 'V12 compilation and batch preflight'
    $v12Temp = (New-Item -ItemType Directory -Path (Join-Path 'C:\TEMP' "LunaLabel-$([guid]::NewGuid())")).FullName
    $oldV12Path = $env:PROPATH
    $v12Rcode = Join-Path $v12Temp 'rcode'
    $v12LegacyPath = 'O:\LunaV12,O:\LunaV12\Lijst,O:\LunaV12\Include'
    $env:PROPATH = "$v12Rcode,$v12LegacyPath"
    $v12Client = Initialize-V12Rcode
    $phase = 'V12 previews and comparisons'
    foreach ($mode in $modes) {
        try {
            Invoke-V12 $mode $v12Client
            $web = Convert-Pdf "nieuw-$mode" $webRaw
            Convert-V12Preview $mode $web
            New-Comparison $mode
        } catch {
            $notes.Add("${mode}: $($_.Exception.Message)")
        }
    }
    if (Test-Path -LiteralPath (Join-Path $webRaw 'nieuw-verzending.pdf')) { $null = Convert-Pdf 'nieuw-verzending' $webRaw }
    $count = @(Get-ChildItem -LiteralPath $share -Filter 'vergelijk-*.png').Count
    if ($count -ne 5) { throw "Only $count of 5 same-media comparisons rendered; review manifest before any PR." }
    $outcome = 'captured; review clipping, fonts and privacy before sharing'
} catch {
    $notes.Add("Failed during ${phase}: $($_.Exception.Message)")
    throw
} finally {
    $env:DLC = $oldDlc
    if ($v12Temp) {
        $env:PROPATH = $oldV12Path
        $env:LUNA_V12_REFERENCE_DRIVER = $oldV12Driver
        try { Remove-Item -LiteralPath $v12Temp -Recurse -Force }
        catch { $notes.Add("Could not remove V12 temp directory: $v12Temp") }
    }
    if (-not $resume) { $env:ONTVANGST_PICK_WRITES_ENABLED = $oldWrites }
    $manifest = [ordered]@{
        status = $outcome; backend = $backendHead; frontend = $frontendHead; notes = $notes.ToArray()
        sourceEvidence = $(if ($resume) { $root })
        v12Launches = $v12Launches.ToArray()
        files = @(Get-ChildItem -LiteralPath $run -Recurse -File | ForEach-Object { $_.FullName.Substring($run.Length + 1) })
    }
    Write-Text (Join-Path $run 'manifest.json') ($manifest | ConvertTo-Json -Depth 4)
    Write-Host "Evidence: $run"
    $notes | ForEach-Object { Write-Host $_ }
    Write-Host $outcome
}
