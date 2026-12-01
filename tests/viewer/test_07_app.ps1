# Test 07: the complete TokenVector desktop app (WPF) launches as a real window,
# opens an image through the app UI, builds the folder filmstrip and renders it.

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_helpers.ps1')

$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:fail = 0
$script:checks = 0
function T([string]$name, $cond) {
    $script:checks++
    if ($cond) { Write-Output "PASS $name" }
    else { Write-Output "FAIL $name"; $script:fail++ }
}

$python = Find-Python
$fx = Join-Path $env:TEMP ('tv_app_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fx -Force | Out-Null

# three images so the filmstrip has content
$imgA = Join-Path $fx 'a.png'
$imgB = Join-Path $fx 'b.png'
$imgC = Join-Path $fx 'c.png'
New-FixtureImage -Format 'png' -Path $imgA -W 80 -H 60 -Python $python | Out-Null
New-FixtureImage -Format 'png' -Path $imgB -W 64 -H 48 -Python $python | Out-Null
New-FixtureImage -Format 'bmp' -Path $imgC -W 72 -H 54 -Python $python | Out-Null
T 'fixtures.created' ((Test-Path $imgA) -and (Test-Path $imgB) -and (Test-Path $imgC))

$appDir = Join-Path $root 'dist\app'
if (-not (Test-Path -LiteralPath $appDir)) { New-Item -ItemType Directory -Path $appDir -Force | Out-Null }
$ready = Join-Path $appDir 'viewer_ready.json'
Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue

$appScript = Join-Path $root 'tools\TokenVectorApp.ps1'

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class TvShot {
    [DllImport("user32.dll")]
    public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdc, uint flags);
}
'@

function Find-AppWindow([int]$procId, [string]$titlePart) {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    $cond = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
    $wins = $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
    foreach ($w in $wins) { if ($w.Current.Name -like "*$titlePart*") { return $w } }
    return $null
}

$proc = $null
try {
    $argStr = '-NoProfile -ExecutionPolicy Bypass -File "{0}" "{1}"' -f $appScript, $imgA
    $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argStr -PassThru

    $deadline = (Get-Date).AddSeconds(45)
    while ((Get-Date) -lt $deadline -and -not (Test-Path -LiteralPath $ready)) {
        Start-Sleep -Milliseconds 200
        if ($proc.HasExited) { break }
    }
    T 'app.ready' (Test-Path -LiteralPath $ready)
    if (Test-Path -LiteralPath $ready) {
        $info = Get-Content -LiteralPath $ready -Raw | ConvertFrom-Json
        T 'app.width'  ($info.width -eq 80)
        T 'app.height' ($info.height -eq 60)
        T 'app.backend' (-not [string]::IsNullOrEmpty($info.backend))
        T 'app.filmstrip' ($info.files -ge 3)
        T 'app.title' ($info.title -like '*TokenVector*')
    }

    $win = $null
    $deadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $deadline -and -not $win) {
        $proc.Refresh()
        $win = Find-AppWindow -procId $proc.Id -titlePart 'TokenVector'
        if (-not $win) { Start-Sleep -Milliseconds 200 }
    }
    T 'window.exists' ($null -ne $win)
    if ($win) {
        T 'window.title' ($win.Current.Name -like '*TokenVector*')
        T 'window.hwnd' ($win.Current.NativeWindowHandle -ne 0)

        $rect = $win.Current.BoundingRectangle
        $w = [int]$rect.Width; $h = [int]$rect.Height
        T 'window.size' ($w -gt 600 -and $h -gt 400)

        $shell = New-Object -ComObject WScript.Shell
        $shell.AppActivate($proc.Id) | Out-Null
        Start-Sleep -Milliseconds 1200

        $shot = Join-Path $fx 'app.png'
        $bmp = New-Object System.Drawing.Bitmap($w, $h)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $hdc = $g.GetHdc()
        try { [void][TvShot]::PrintWindow([IntPtr]$win.Current.NativeWindowHandle, $hdc, 2) }
        finally { $g.ReleaseHdc($hdc); $g.Dispose() }
        $bmp.Save($shot, [System.Drawing.Imaging.ImageFormat]::Png)

        $colors = New-Object 'System.Collections.Generic.HashSet[string]'
        $stepX = [Math]::Max(1, [int]($w / 50))
        $stepY = [Math]::Max(1, [int]($h / 50))
        for ($y = 0; $y -lt $h; $y += $stepY) {
            for ($x = 0; $x -lt $w; $x += $stepX) {
                $c = $bmp.GetPixel($x, $y)
                [void]$colors.Add("$($c.R),$($c.G),$($c.B)")
            }
        }
        $bmp.Dispose()
        T 'screenshot.saved' ((Test-Path -LiteralPath $shot) -and ((Get-Item -LiteralPath $shot).Length -gt 5000))
        T 'screenshot.rendered' ($colors.Count -gt 30)

        # the filmstrip is a ListBox with one item per image
        $listCond = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
            [System.Windows.Automation.ControlType]::List)
        $lists = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, $listCond)
        T 'filmstrip.present' ($lists.Count -ge 1)
        if ($lists.Count -ge 1) {
            $itemCond = New-Object System.Windows.Automation.PropertyCondition(
                [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                [System.Windows.Automation.ControlType]::ListItem)
            $items = $lists[0].FindAll([System.Windows.Automation.TreeScope]::Children, $itemCond)
            T 'filmstrip.items' ($items.Count -ge 3)
        }

        # keyboard navigation: Right arrow advances to the next image
        Add-Type -AssemblyName System.Windows.Forms
        $before = (Get-Content -LiteralPath $ready -Raw | ConvertFrom-Json).input
        $changed = $false
        for ($attempt = 0; $attempt -lt 3 -and -not $changed; $attempt++) {
            try { $shell.AppActivate($proc.Id) | Out-Null } catch { }
            try { $win.SetFocus() } catch { }
            Start-Sleep -Milliseconds 600
            [System.Windows.Forms.SendKeys]::SendWait('{RIGHT}')
            $deadline = (Get-Date).AddSeconds(8)
            while ((Get-Date) -lt $deadline) {
                Start-Sleep -Milliseconds 250
                try {
                    $now = Get-Content -LiteralPath $ready -Raw | ConvertFrom-Json
                    if ($now.input -and $now.input -ne $before) { $changed = $true; break }
                } catch { }
            }
        }
        T 'keyboard.next' $changed
    }
} finally {
    if ($proc -and -not $proc.HasExited) {
        $proc.CloseMainWindow() | Out-Null
        if (-not $proc.WaitForExit(5000)) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
    }
    if (Test-Path -LiteralPath $fx) { Remove-Item -LiteralPath $fx -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Output "TOTAL_CHECKS=$($script:checks) FAILED=$($script:fail)"
if ($script:fail -gt 0) { exit 1 }
exit 0
