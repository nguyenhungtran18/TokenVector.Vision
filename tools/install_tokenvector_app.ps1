# Install the TokenVector desktop app: icon, launcher .exe, .cmd, and shortcuts.
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tools\install_tokenvector_app.ps1
# Adds no .cs/.py source files to the repo (launcher is compiled from an inline here-string).

$ErrorActionPreference = 'Stop'

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$appDir = Join-Path $root 'dist\app'
if (-not (Test-Path -LiteralPath $appDir)) { New-Item -ItemType Directory -Path $appDir -Force | Out-Null }
$ps1 = Join-Path $root 'tools\TokenVectorApp.ps1'
if (-not (Test-Path -LiteralPath $ps1)) { throw "missing $ps1" }

Add-Type -AssemblyName System.Drawing

# ---------- icon (PNG + ICO) ----------
$png = Join-Path $appDir 'tokenvector.png'
$ico = Join-Path $appDir 'tokenvector.ico'
# A running instance may still hold the old icon for a moment; retry the delete.
for ($i = 0; $i -lt 20; $i++) {
    try {
        if (Test-Path -LiteralPath $png) { Remove-Item -LiteralPath $png -Force -ErrorAction Stop }
        if (Test-Path -LiteralPath $ico) { Remove-Item -LiteralPath $ico -Force -ErrorAction Stop }
        break
    } catch { Start-Sleep -Milliseconds 150 }
}
$size = 64
$bmp = New-Object System.Drawing.Bitmap($size, $size)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$rect = New-Object System.Drawing.Rectangle(0, 0, $size, $size)
$c1 = [System.Drawing.Color]::FromArgb(0, 122, 204)
$c2 = [System.Drawing.Color]::FromArgb(0, 60, 130)
$bg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $c1, $c2, 45.0)
$g.FillRectangle($bg, $rect)
$pen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 3)
$g.DrawRectangle($pen, 12, 16, 40, 32)
$pts = [System.Drawing.Point[]]@(
    (New-Object System.Drawing.Point(14, 46)),
    (New-Object System.Drawing.Point(26, 30)),
    (New-Object System.Drawing.Point(35, 41)),
    (New-Object System.Drawing.Point(43, 33)),
    (New-Object System.Drawing.Point(50, 46))
)
$g.FillPolygon([System.Drawing.Brushes]::White, $pts)
$g.FillEllipse([System.Drawing.Brushes]::White, 40, 20, 7, 7)
$g.Dispose()
$bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()

$pngBytes = [System.IO.File]::ReadAllBytes($png)
$ms = New-Object System.IO.MemoryStream
$bw = New-Object System.IO.BinaryWriter($ms)
$bw.Write([UInt16]0); $bw.Write([UInt16]1); $bw.Write([UInt16]1)
$bw.Write([Byte]64); $bw.Write([Byte]64); $bw.Write([Byte]0); $bw.Write([Byte]0)
$bw.Write([UInt16]1); $bw.Write([UInt16]32)
$bw.Write([UInt32]$pngBytes.Length); $bw.Write([UInt32]22)
$bw.Write($pngBytes)
$bw.Flush()
[System.IO.File]::WriteAllBytes($ico, $ms.ToArray())
$bw.Dispose(); $ms.Dispose()
Write-Output "icon: $ico"

# ---------- launcher .exe ----------
$exe = Join-Path $appDir 'TokenVector.exe'
if (Test-Path -LiteralPath $exe) { Remove-Item -LiteralPath $exe -Force }
$code = @'
using System;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Text;
using System.Threading;
using System.Windows.Forms;

public class TokenVectorLauncher
{
    [STAThread]
    static void Main(string[] args)
    {
        string exeDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        string root = Path.GetFullPath(Path.Combine(exeDir, "..", ".."));
        string ps1 = Path.Combine(root, "tools", "TokenVectorApp.ps1");
        if (!File.Exists(ps1))
        {
            MessageBox.Show("Cannot find " + ps1, "TokenVector");
            return;
        }
        Environment.CurrentDirectory = root;
        Runspace rs = RunspaceFactory.CreateRunspace();
        rs.ApartmentState = ApartmentState.STA;
        rs.ThreadOptions = PSThreadOptions.UseCurrentThread;
        rs.Open();
        try
        {
            using (PowerShell ps = PowerShell.Create())
            {
                ps.Runspace = rs;
                ps.AddCommand(ps1);
                foreach (string a in args) ps.AddArgument(a);
                ps.Invoke();
                if (ps.Streams.Error.Count > 0)
                {
                    StringBuilder sb = new StringBuilder();
                    foreach (object e in ps.Streams.Error) sb.AppendLine(e.ToString());
                    MessageBox.Show(sb.ToString(), "TokenVector");
                }
            }
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.ToString(), "TokenVector");
        }
        finally
        {
            rs.Close();
        }
    }
}
'@

# Bypass the machine execution policy inside the hosted engine: the launcher runs
# the app script from its own process, so it must not depend on the shell that
# started it (double-clicking the .exe has no -ExecutionPolicy Bypass).
$code = $code.Replace('        Environment.CurrentDirectory = root;',
@'
        Environment.CurrentDirectory = root;
        Environment.SetEnvironmentVariable("PSExecutionPolicyPreference", "Bypass");
        InitialSessionState iss = InitialSessionState.CreateDefault();
        iss.ExecutionPolicy = Microsoft.PowerShell.ExecutionPolicy.Bypass;
'@)
$code = $code.Replace('        Runspace rs = RunspaceFactory.CreateRunspace();',
                      '        Runspace rs = RunspaceFactory.CreateRunspace(iss);')
$psDll = [System.Management.Automation.PSObject].Assembly.Location
try {
    Add-Type -TypeDefinition $code -OutputAssembly $exe -OutputType WindowsApplication -ReferencedAssemblies $psDll, 'System.Windows.Forms'
    Write-Output "exe: $exe"
} catch {
    Write-Output "WARN: launcher exe build failed: $($_.Exception.Message)"
}

# ---------- .cmd launcher ----------
$cmd = Join-Path $root 'TokenVector.cmd'
$cmdText = "@echo off`r`nstart `"`" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"%~dp0tools\TokenVectorApp.ps1`" %*`r`n"
[System.IO.File]::WriteAllText($cmd, $cmdText)
Write-Output "cmd: $cmd"

# ---------- shortcuts ----------
$ws = New-Object -ComObject WScript.Shell
$target = if (Test-Path -LiteralPath $exe) { $exe } else { $cmd }
$places = @()
$places += [Environment]::GetFolderPath('Desktop')
$programs = [Environment]::GetFolderPath('Programs')
if ($programs) { $places += $programs }
foreach ($dir in ($places | Select-Object -Unique)) {
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    $lnkPath = Join-Path $dir 'TokenVector.lnk'
    $lnk = $ws.CreateShortcut($lnkPath)
    $lnk.TargetPath = $target
    $lnk.WorkingDirectory = $root
    $lnk.IconLocation = "$ico,0"
    $lnk.Description = 'TokenVector Image Viewer'
    $lnk.Save()
    Write-Output "shortcut: $lnkPath"
}

# ---------- info ----------
$versionFile = Join-Path $root 'VERSION'
$version = if (Test-Path -LiteralPath $versionFile) { (Get-Content -LiteralPath $versionFile -Raw).Trim() } else { '1.0.1' }
$info = @(
    "TokenVector app installed - v$version",
    "version: $version",
    "app: $ps1",
    "exe: $exe",
    "cmd: $cmd",
    "icon: $ico",
    "shortcuts: $($places -join '; ')"
)
[System.IO.File]::WriteAllText((Join-Path $appDir 'app_info.txt'), ($info -join "`r`n"))
Write-Output 'done'
