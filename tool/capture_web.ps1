<#
.SYNOPSIS
  Captures a PNG screenshot of the running Tday Flutter web app with headless Chrome/Edge.

.DESCRIPTION
  Agent-independent screenshot helper used by the `tday-dev` skill
  (.claude/skills/tday-dev/SKILL.md). Start the app first, e.g.:
      flutter run -d web-server --web-port 8787 --web-hostname 127.0.0.1
  then call this script once per screen x viewport x theme.

  It drives headless Chrome over the DevTools protocol so the viewport is the
  exact SCREEN_SPEC artboard (headless windows cannot shrink below ~500px) and
  prefers-color-scheme is emulated for light/dark captures.

.EXAMPLE
  ./tool/capture_web.ps1 -Out docs/screenshots/home-dashboard__home__mobile__light__v1.png -Viewport mobile
  ./tool/capture_web.ps1 -Out docs/screenshots/x.png -Viewport desktop -Url "http://127.0.0.1:8787/#/settings" -Theme dark
#>
param(
  [Parameter(Mandatory = $true)][string]$Out,
  [ValidateSet('mobile', 'tablet', 'desktop')][string]$Viewport = 'mobile',
  [string]$Url = 'http://127.0.0.1:8787/',
  [ValidateSet('light', 'dark')][string]$Theme = 'light',
  # Seconds to wait after navigation so Flutter can finish its first frames.
  [int]$WaitSeconds = 6,
  [int]$DebugPort = 9333
)

$ErrorActionPreference = 'Stop'

# Breakpoint artboards from docs/SCREEN_SPEC.md section 1.2.
$artboards = @{ mobile = @(390, 844); tablet = @(834, 1194); desktop = @(1440, 900) }
$width = $artboards[$Viewport][0]
$height = $artboards[$Viewport][1]

$candidates = @(
  "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
  "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
  "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
  "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
  "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
)
$browser = $candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $browser) { throw 'Chrome or Edge not found. Install one or capture with your agent browser tool.' }

$outPath = if ([System.IO.Path]::IsPathRooted($Out)) { $Out } else { Join-Path (Get-Location) $Out }
$outPath = [System.IO.Path]::GetFullPath($outPath)
New-Item -ItemType Directory -Force -Path (Split-Path $outPath) | Out-Null

# A throwaway profile keeps the capture isolated from the user's browser state.
$profileDir = Join-Path ([System.IO.Path]::GetTempPath()) ("tday-capture-" + [guid]::NewGuid())

$script:ws = $null
$script:nextId = 0

function Send-Cdp([string]$method, [hashtable]$params = @{}) {
  $script:nextId++
  $id = $script:nextId
  $json = @{ id = $id; method = $method; params = $params } | ConvertTo-Json -Depth 8 -Compress
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
  $segment = New-Object System.ArraySegment[byte] -ArgumentList @(, $bytes)
  $script:ws.SendAsync($segment, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).Wait()

  # Read messages until the reply with our id arrives (events are skipped).
  $buffer = New-Object byte[] 1048576
  while ($true) {
    $stream = New-Object System.IO.MemoryStream
    do {
      $recvSegment = New-Object System.ArraySegment[byte] -ArgumentList @(, $buffer)
      $result = $script:ws.ReceiveAsync($recvSegment, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
      $stream.Write($buffer, 0, $result.Count)
    } while (-not $result.EndOfMessage)
    $text = [System.Text.Encoding]::UTF8.GetString($stream.ToArray())
    $message = $text | ConvertFrom-Json
    if ($message.id -eq $id) {
      if ($message.error) { throw "CDP $method failed: $($message.error.message)" }
      return $message.result
    }
  }
}

$proc = $null
try {
  $browserArgs = @(
    '--headless=new',
    '--disable-gpu',
    '--hide-scrollbars',
    '--no-first-run',
    '--no-default-browser-check',
    "--remote-debugging-port=$DebugPort",
    "--user-data-dir=$profileDir",
    'about:blank'
  )
  $proc = Start-Process -FilePath $browser -ArgumentList $browserArgs -PassThru -WindowStyle Hidden

  $target = $null
  foreach ($i in 1..50) {
    Start-Sleep -Milliseconds 200
    try {
      $targets = Invoke-RestMethod -Uri "http://127.0.0.1:$DebugPort/json/list" -TimeoutSec 2
      $target = $targets | Where-Object { $_.type -eq 'page' } | Select-Object -First 1
      if ($target) { break }
    }
    catch { }
  }
  if (-not $target) { throw "Headless browser did not expose DevTools on port $DebugPort." }

  $script:ws = New-Object System.Net.WebSockets.ClientWebSocket
  $script:ws.ConnectAsync([Uri]$target.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()

  Send-Cdp 'Emulation.setDeviceMetricsOverride' @{ width = $width; height = $height; deviceScaleFactor = 1; mobile = $false } | Out-Null
  Send-Cdp 'Emulation.setEmulatedMedia' @{ features = @(@{ name = 'prefers-color-scheme'; value = $Theme }) } | Out-Null
  Send-Cdp 'Page.enable' | Out-Null
  Send-Cdp 'Page.navigate' @{ url = $Url } | Out-Null

  # Wait until Flutter has mounted its view (debug builds compile on first load),
  # then give it a few seconds to settle animations and fonts.
  $ready = $false
  foreach ($i in 1..120) {
    Start-Sleep -Milliseconds 500
    $probe = Send-Cdp 'Runtime.evaluate' @{ expression = "!!document.querySelector('flutter-view, flt-glass-pane')"; returnByValue = $true }
    if ($probe.result.value) { $ready = $true; break }
  }
  if (-not $ready) { Write-Warning 'Flutter view not detected after 60s; capturing anyway.' }
  Start-Sleep -Seconds $WaitSeconds

  $shot = Send-Cdp 'Page.captureScreenshot' @{ format = 'png'; captureBeyondViewport = $false }
  [System.IO.File]::WriteAllBytes($outPath, [Convert]::FromBase64String($shot.data))
}
finally {
  if ($script:ws) { $script:ws.Dispose() }
  if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 300
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
}

$len = (Get-Item $outPath).Length
if ($len -lt 5000) { Write-Warning "Screenshot is only $len bytes - the page may be blank. Open it and check before using it." }
Write-Output "Saved $outPath ($Viewport ${width}x${height}, $Theme, $len bytes)"
