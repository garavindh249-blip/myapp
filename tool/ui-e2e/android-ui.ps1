# Android UI helper for the emulator E2E harness.
#
# Flutter paints to a canvas, but it DOES publish its semantics tree to the
# Android accessibility layer, so `uiautomator dump` exposes every labelled
# widget with real screen bounds. These helpers turn that into find/tap/wait
# primitives so the flows can be driven with plain adb.
#
# Dot-source it:   . .\tool\ui-e2e\android-ui.ps1

$ErrorActionPreference = 'Continue'

# A fixed, writable temp path inside the app's own scratch dir on the device.
$script:RemoteUi = '/sdcard/window_dump.xml'
$script:LocalUi = Join-Path $env:TEMP 'android-ui-dump.xml'

# adb writes its progress ("1 file pulled") to stderr, which PowerShell would
# otherwise surface as an error record. Swallow it so only real output remains.
function Invoke-Adb {
    param([Parameter(ValueFromRemainingArguments)][string[]]$Args)
    $out = & adb @Args 2>$null
    return $out
}

function Get-UiDump {
    <# Dumps the current window hierarchy and returns the parsed XML document.

       A UNIQUE remote name is used per call and both the remote and local copies
       are removed first. Without this, a failed dump (uiautomator refuses to
       dump while the UI is not idle) leaves the previous file in place and the
       next pull would silently return STALE UI — which once made a dismissed
       snackbar look permanently stuck. #>
    for ($attempt = 0; $attempt -lt 5; $attempt++) {
        $remote = '/sdcard/window_dump_{0}.xml' -f (Get-Random)
        Invoke-Adb shell uiautomator dump $remote | Out-Null
        Invoke-Adb shell rm -f $script:LocalUi | Out-Null
        if (Test-Path $script:LocalUi) { Remove-Item $script:LocalUi -Force -ErrorAction SilentlyContinue }
        Invoke-Adb pull $remote $script:LocalUi | Out-Null
        Invoke-Adb shell rm -f $remote | Out-Null
        if (Test-Path $script:LocalUi) {
            try {
                $xml = [xml](Get-Content $script:LocalUi -Raw)
                if ($xml.hierarchy.node) { return $xml }
            } catch { }
        }
        Start-Sleep -Milliseconds 700
    }
    throw 'Could not dump the Android UI hierarchy.'
}

function ConvertTo-UiNodes {
    <# Turns a dumped hierarchy into labelled nodes with screen-centre coords. #>
    param([Parameter(Mandatory)][xml]$Xml)
    $nodes = @()
    foreach ($n in $Xml.SelectNodes('//node')) {
        $desc = [string]$n.'content-desc'
        $text = [string]$n.text
        $label = if ($desc) { $desc } else { $text }
        if ([string]::IsNullOrWhiteSpace($label)) { continue }
        if ($n.bounds -match '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') {
            $x1 = [int]$matches[1]; $y1 = [int]$matches[2]
            $x2 = [int]$matches[3]; $y2 = [int]$matches[4]
            $nodes += [pscustomobject]@{
                Label     = $label
                Text      = $text
                Class     = [string]$n.class
                Clickable = ([string]$n.clickable -eq 'true')
                Enabled   = ([string]$n.enabled -eq 'true')
                X         = [int](($x1 + $x2) / 2)
                Y         = [int](($y1 + $y2) / 2)
                Bounds    = [string]$n.bounds
            }
        }
    }
    return $nodes
}

function Get-UiFast {
    <# Single-shot dump via `uiautomator dump /dev/tty`, NO retry.

       Get-UiDump retries up to five times while the UI is animating, which can
       take >8s and therefore MISSES a transient SnackBar. This one returns in
       ~2.5s, which is fast enough to catch a 4-5s SnackBar. Returns $null on
       failure rather than throwing, so a missed frame is not a hard error. #>
    $raw = (& adb exec-out uiautomator dump /dev/tty 2>$null) -join "`n"
    $start = $raw.IndexOf('<hierarchy')
    if ($start -lt 0) { return $null }
    try { return [xml]$raw.Substring($start) } catch { return $null }
}

function Get-UiNodesFast {
    <# Labels from a single-shot dump (see Get-UiFast). #>
    $xml = Get-UiFast
    if ($null -eq $xml) { return @() }
    return ConvertTo-UiNodes -Xml $xml
}

function Get-UiNodes {
    <# All labelled nodes with screen-centre coordinates. #>
    $xml = Get-UiDump
    return ConvertTo-UiNodes -Xml $xml
}

function Find-UiNode {
    <# First node whose label contains $Text (case-insensitive). #>
    param(
        [Parameter(Mandatory)][string]$Text,
        [switch]$ClickableOnly
    )
    $nodes = Get-UiNodes
    foreach ($n in $nodes) {
        if ($n.Label.ToLower().Contains($Text.ToLower())) {
            if ($ClickableOnly -and -not $n.Clickable) { continue }
            return $n
        }
    }
    return $null
}

function Wait-UiNode {
    <# Polls until a node containing $Text appears (or times out). #>
    param(
        [Parameter(Mandatory)][string]$Text,
        [int]$TimeoutSec = 30,
        [switch]$ClickableOnly
    )
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        $n = Find-UiNode -Text $Text -ClickableOnly:$ClickableOnly
        if ($n) { return $n }
        Start-Sleep -Milliseconds 600
    }
    return $null
}

function Tap-UiNode {
    <# Taps the centre of the first node containing $Text. #>
    param(
        [Parameter(Mandatory)][string]$Text,
        [int]$TimeoutSec = 20,
        [switch]$ClickableOnly
    )
    $n = Wait-UiNode -Text $Text -TimeoutSec $TimeoutSec -ClickableOnly:$ClickableOnly
    if (-not $n) { throw "Tap-UiNode: no node matching '$Text' within ${TimeoutSec}s." }
    Invoke-AdbTap -X $n.X -Y $n.Y
    return $n
}

function Invoke-AdbTap {
    param([Parameter(Mandatory)][int]$X, [Parameter(Mandatory)][int]$Y)
    Invoke-Adb shell input tap $X $Y | Out-Null
    Start-Sleep -Milliseconds 500
}

function Show-UiLabels {
    <# Prints the visible labels — a text-only 'screenshot' for the logs. #>
    Get-UiNodes | ForEach-Object { "{0,-60} {1}" -f $_.Label, $_.Bounds }
}

function Save-UiShot {
    param([Parameter(Mandatory)][string]$Name)
    $dir = Join-Path $PSScriptRoot 'shots'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Invoke-Adb shell screencap -p /sdcard/shot.png | Out-Null
    Invoke-Adb pull /sdcard/shot.png (Join-Path $dir "$Name.png") | Out-Null
}
