# Test 08: the packaged launcher runs as a real standalone .exe.
# The process must be named TokenVector (not powershell.exe), it must open the
# image passed on the command line and render an actual window on screen.
# The launcher is started with no inherited PowerShell execution policy, which
# is what a double-click from Explorer does (default policy here is Restricted).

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
$fx = Join-Path $env:TEMP ('tv_exe_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fx -Force | Out-Null

$img = Join-Path $fx 'exe.png'
New-FixtureImage -Format 'png' -Path $img -W 96 -H 64 -Python $python | Out-Null
T 'fixture.created' (Test-Path -LiteralPath $img)

# Large image (bigger than the viewport) in a single flat colour: if the viewer
# leaves it blank or draws it off-screen we can detect it by sampling pixels.
$big = Join-Path $fx 'big_magenta.png'
$py = @'
import os
from PIL import Image
Image.new("RGB", (2560, 1440), (255, 0, 255)).save(os.environ["TV_BIG"])
'@
$env:TV_BIG = $big
$res = Invoke-Py -Code $py -Python $python
T 'fixture.big' ((Test-Path -LiteralPath $big) -and ((Get-Item -LiteralPath $big).Length -gt 1000))
Remove-Item Env:TV_BIG -ErrorAction SilentlyContinue

$appDir = Join-Path $root 'dist\app'
$exe = Join-Path $appDir 'TokenVector.exe'
if (-not (Test-Path -LiteralPath $exe)) {
    $installer = Join-Path $root 'tools\install_tokenvector_app.ps1'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer | Out-Null
}
T 'exe.exists' (Test-Path -LiteralPath $exe)

$ready = Join-Path $appDir 'viewer_ready.json'

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class TvWin32 {
    // Capture the window itself (works even when another window is in front),
    // so the test does not depend on desktop focus.
    [DllImport("user32.dll")]
    public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdc, uint flags);
}
'@

function Find-AppWindow([int]$procId) {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    $cond = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
    $wins = $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
    foreach ($w in $wins) { if ($w.Current.Name -like '*TokenVector*') { return $w } }
    return $null
}

# Launch exactly like a double-click: no PSExecutionPolicyPreference in the env.
function Start-App([string]$Image) {
    Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue
    [Environment]::SetEnvironmentVariable('PSExecutionPolicyPreference', $null)
    return Start-Process -FilePath $exe -ArgumentList ('"' + $Image + '"') -PassThru
}

function Wait-Ready($proc, [int]$Seconds = 45) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline -and -not (Test-Path -LiteralPath $ready)) {
        Start-Sleep -Milliseconds 200
        if ($proc.HasExited) { break }
    }
    return (Test-Path -LiteralPath $ready)
}

function Stop-App($proc) {
    if ($proc -and -not $proc.HasExited) {
        $proc.CloseMainWindow() | Out-Null
        if (-not $proc.WaitForExit(5000)) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
    }
}

function Save-Shot($win, [string]$Path) {
    $rect = $win.Current.BoundingRectangle
    $w = [int]$rect.Width; $h = [int]$rect.Height
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $g.GetHdc()
    try { [void][TvWin32]::PrintWindow([IntPtr]$win.Current.NativeWindowHandle, $hdc, 2) }
    finally { $g.ReleaseHdc($hdc); $g.Dispose() }
    $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    return $bmp
}

$proc = $null
try {
    # ---------- phase 1: normal image, clean environment ----------
    $proc = Start-App $img
    T 'exe.process_name' ($proc.ProcessName -eq 'TokenVector')
    T 'exe.no_powershell' ($proc.ProcessName -ne 'powershell')
    T 'exe.ready' (Wait-Ready $proc)
    if (Test-Path -LiteralPath $ready) {
        $info = Get-Content -LiteralPath $ready -Raw | ConvertFrom-Json
        T 'exe.width'  ($info.width -eq 96)
        T 'exe.height' ($info.height -eq 64)
        T 'exe.backend' (-not [string]::IsNullOrEmpty($info.backend))
        T 'exe.input' ($info.input -eq $img)
    }

    $win = $null
    $deadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $deadline -and -not $win) {
        $proc.Refresh()
        $win = Find-AppWindow $proc.Id
        if (-not $win) { Start-Sleep -Milliseconds 200 }
    }
    T 'exe.window' ($null -ne $win)
    if ($win) {
        T 'exe.window.title' ($win.Current.Name -like '*TokenVector*')
        T 'exe.window.hwnd' ($win.Current.NativeWindowHandle -ne 0)
        $rect = $win.Current.BoundingRectangle
        T 'exe.window.size' (($rect.Width -gt 600) -and ($rect.Height -gt 400))

        Start-Sleep -Milliseconds 1200

        $shot = Join-Path $fx 'exe_window.png'
        $bmp = Save-Shot $win $shot
        $w = $bmp.Width; $h = $bmp.Height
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
        T 'exe.screenshot.saved' ((Test-Path -LiteralPath $shot) -and ((Get-Item -LiteralPath $shot).Length -gt 5000))
        T 'exe.screenshot.rendered' ($colors.Count -gt 30)
    }
    Stop-App $proc
    $proc = $null

    # ---------- phase 2: image larger than the viewport ----------
    $proc = Start-App $big
    T 'exe.big.ready' (Wait-Ready $proc)
    if (Test-Path -LiteralPath $ready) {
        $info = Get-Content -LiteralPath $ready -Raw | ConvertFrom-Json
        T 'exe.big.size' (($info.width -eq 2560) -and ($info.height -eq 1440))
        T 'exe.big.fitted' ($info.zoom -gt 0 -and $info.zoom -lt 1)
    }

    $win = $null
    $deadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $deadline -and -not $win) {
        $proc.Refresh()
        $win = Find-AppWindow $proc.Id
        if (-not $win) { Start-Sleep -Milliseconds 200 }
    }
    T 'exe.big.window' ($null -ne $win)
    if ($win) {
        # Large first paints can take a moment; retry the capture until the
        # viewport is really showing the image (guards against a slow raster).
        $best = 0; $samples = 0
        for ($attempt = 0; $attempt -lt 6; $attempt++) {
            Start-Sleep -Milliseconds 900
            $bmp = Save-Shot $win (Join-Path $fx 'exe_big.png')
            $w = $bmp.Width; $h = $bmp.Height
            $magenta = 0; $samples = 0
            for ($fy = 0.35; $fy -le 0.80; $fy += 0.15) {
                for ($fx2 = 0.40; $fx2 -le 0.95; $fx2 += 0.05) {
                    $x = [int]($w * $fx2); $y = [int]($h * $fy)
                    $c = $bmp.GetPixel($x, $y)
                    $samples++
                    if ($c.R -gt 200 -and $c.G -lt 60 -and $c.B -gt 200) { $magenta++ }
                }
            }
            $bmp.Dispose()
            $best = [Math]::Max($best, $magenta)
            if ($magenta -ge [int]($samples * 0.9)) { break }
        }
        T 'exe.big.pixels' ($samples -gt 20)
        T 'exe.big.drawn' ($best -ge [int]($samples * 0.9))
        Write-Output "   magenta samples (best): $best / $samples"
    }
} finally {
    Stop-App $proc
    if (Test-Path -LiteralPath $fx) { Remove-Item -LiteralPath $fx -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Output "TOTAL_CHECKS=$($script:checks) FAILED=$($script:fail)"
if ($script:fail -gt 0) { exit 1 }
exit 0
