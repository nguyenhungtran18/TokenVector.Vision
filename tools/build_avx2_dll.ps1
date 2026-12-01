# Build the pure-TokenVector helper DLL that replaces TkvAvx2.dll.
# 1) tkvc-tv.exe compiles tools\tkv_avx2_kernel.tkv to IL (--emit-il).
# 2) The compiler hardcodes the emitted class/assembly name as TKVApp, which
#    collides with the main exe's class. Rename it in the IL to TkvAvx2Kernel.
# 3) ilasm /dll assembles the renamed IL into dist\TkvAvx2Kernel.dll.

param(
    [string]$Compiler = 'D:\TokenVector\Release\dist\tkvc-tv.exe',
    [string]$Ilasm = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\ilasm.exe',
    [string]$Root = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$src = Join-Path $Root 'tools\tkv_avx2_kernel.tkv'
$out = Join-Path $Root 'dist\TkvAvx2Kernel.dll'
$manifest = Join-Path $Root 'src\tokenvector\ds_gop.txt'
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) 'tkv_avx2_kernel_build'
if (-not (Test-Path $tmp)) { [void](New-Item -ItemType Directory -Path $tmp -Force) }
$kernelExe = Join-Path $tmp 'kernel.exe'
$il = Join-Path $tmp 'kernel.il'

# The kernel calls core helpers (clamp_i32, floor, ...), so concatenate the
# library modules first, as build_tokenvector.ps1 does.
$sb = New-Object System.Text.StringBuilder
foreach ($line in (Get-Content -LiteralPath $manifest -Encoding UTF8)) {
    $rel = $line.Trim()
    if ($rel -eq '' -or $rel.StartsWith('#')) { continue }
    $module = Join-Path $Root ('src\tokenvector\' + $rel)
    if (-not (Test-Path $module)) { throw "Module missing: $rel" }
    [void]$sb.AppendLine((Get-Content -Raw -LiteralPath $module -Encoding UTF8))
}
[void]$sb.AppendLine((Get-Content -Raw -LiteralPath $src -Encoding UTF8))
$fullSrc = Join-Path $tmp 'kernel_full.tkv'
[System.IO.File]::WriteAllText($fullSrc, $sb.ToString(), (New-Object System.Text.UTF8Encoding $false))

& $Compiler $fullSrc $kernelExe 'run' '--emit-il' 2>&1 | Select-Object -First 5
if ($LASTEXITCODE -ne 0) { throw "tkvc failed with exit $LASTEXITCODE" }

$text = Get-Content -Raw -LiteralPath $il -Encoding UTF8
$text = $text.Replace('TKVApp', 'TkvAvx2Kernel')
$text = [regex]::Replace($text, '(?m)^\s*\.entrypoint\s*$', '')
[System.IO.File]::WriteAllText($il, $text, (New-Object System.Text.UTF8Encoding $false))

Remove-Item $out -Force -ErrorAction SilentlyContinue
& $Ilasm '/nologo' '/dll' "/output:$out" $il 2>&1 | Select-Object -Last 6
if (-not (Test-Path $out)) { throw 'ilasm did not produce the DLL' }
Write-Output ("[avx2-dll] " + $out + ' bytes=' + (Get-Item $out).Length)
