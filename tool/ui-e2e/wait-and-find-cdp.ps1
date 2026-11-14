# Waits for the `flutter run -d chrome` dev server, then finds the remote
# debugging port of the Chrome instance it launched, so the Playwright UI test
# can attach to that exact browser (a second browser would never boot the app:
# the DWDS hot-reload client only completes its handshake in the tab flutter
# opened). Prints the port on success.
$ErrorActionPreference = 'SilentlyContinue'

# 1. Wait for the web server to answer.
$deadline = (Get-Date).AddSeconds(240)
$up = $false
while ((Get-Date) -lt $deadline) {
  try {
    $r = Invoke-WebRequest 'http://127.0.0.1:7357/' -UseBasicParsing -TimeoutSec 3
    if ($r.StatusCode -eq 200) { $up = $true; break }
  } catch {}
  Start-Sleep -Seconds 3
}
if (-not $up) {
  # The port can be bound while the app is still compiling; give it more time.
  Start-Sleep -Seconds 30
}
if (-not $up) { Write-Output 'ERR server not up'; exit 1 }

# 2. Find Chrome's DevTools port among the listening Chrome processes.
#    Prefer the port whose tab is the booted app (URL contains "7357/#/"), so a
#    leftover Chrome from a previous run is never chosen by mistake.
$chromePids = (Get-Process chrome -ErrorAction SilentlyContinue).Id
$candidates = @()
foreach ($c in (Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue)) {
  if ($chromePids -contains $c.OwningProcess) {
    try {
      Invoke-WebRequest "http://127.0.0.1:$($c.LocalPort)/json/version" -UseBasicParsing -TimeoutSec 2 | Out-Null
      $candidates += $c.LocalPort
    } catch {}
  }
}
$port = $null
foreach ($cand in ($candidates | Select-Object -Unique)) {
  try {
    $list = (Invoke-WebRequest "http://127.0.0.1:$cand/json/list" -UseBasicParsing -TimeoutSec 3).Content
    if ($list -match '7357/#/') { $port = $cand; break }
  } catch {}
}
if (-not $port) {
  foreach ($cand in ($candidates | Select-Object -Unique)) { $port = $cand; break }
}
if (-not $port) { Write-Output 'ERR no devtools port'; exit 1 }
Write-Output "CDP_PORT=$port"
