# Build the TokenVector (.tkv) port of TokenVector.Vision into a standalone .exe.
#
# The TokenVector compiler has no linker: every module listed in
# src\tokenvector\ds_gop.txt is concatenated (UTF-8, no BOM) into one source
# file before compilation. TypeScript/Python-style `from ... import ...` lines
# are ignored by the compiler and serve only as documentation.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -VerifyOnly
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -Entry tests\tkv\smoke_core.tkv -Output dist\smoke_core.exe

param(
    [string]$Compiler = 'D:\TokenVector\Release\dist\tkvc-tv.exe',
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$Output = '',
    [string]$Entry = '',
    [switch]$VerifyOnly
)

$ErrorActionPreference = 'Stop'
$srcDir = Join-Path $Root 'src\tokenvector'
$manifest = Join-Path $srcDir 'ds_gop.txt'
if (-not (Test-Path $Compiler)) { throw "Compiler not found: $Compiler" }
if (-not (Test-Path $manifest)) { throw "Manifest not found: $manifest" }

$utf8NoBom = New-Object System.Text.UTF8Encoding $false
$sb = New-Object System.Text.StringBuilder
$count = 0
foreach ($line in (Get-Content -LiteralPath $manifest -Encoding UTF8)) {
    $rel = $line.Trim()
    if ($rel -eq '' -or $rel.StartsWith('#')) { continue }
    $path = Join-Path $srcDir $rel
    if (-not (Test-Path $path)) { throw "Module in manifest missing: $rel" }
    [void]$sb.AppendLine((Get-Content -Raw -LiteralPath $path -Encoding UTF8))
    $count++
}
if ($Entry -ne '') {
    $entryPath = if ([System.IO.Path]::IsPathRooted($Entry)) { $Entry } else { Join-Path $Root $Entry }
    if (-not (Test-Path $entryPath)) { throw "Entry file not found: $entryPath" }
    [void]$sb.AppendLine((Get-Content -Raw -LiteralPath $entryPath -Encoding UTF8))
}

$tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ('tkv_vision_build_' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tmpDir -Force)
$concat = Join-Path $tmpDir 'vision_all.tkv'
[System.IO.File]::WriteAllText($concat, $sb.ToString(), $utf8NoBom)

if ($Output -eq '') { $Output = Join-Path $Root 'dist\tkv_vision.exe' }
$outputPath = if ([System.IO.Path]::IsPathRooted($Output)) { $Output } else { Join-Path $Root $Output }
$outDir = Split-Path -Parent $outputPath
if (-not (Test-Path $outDir)) { [void](New-Item -ItemType Directory -Path $outDir -Force) }

Write-Output ("[build] modules=" + $count + " bytes=" + (Get-Item $concat).Length)
if ($VerifyOnly) {
    & $Compiler $concat $outputPath '--verify-all' 2>&1
} else {
    & $Compiler $concat $outputPath 'run' 2>&1
}
$code = $LASTEXITCODE
Write-Output ("[build] compiler_exit=" + $code)
if ($code -eq 0) { Write-Output ("[build] output=" + $outputPath) }
exit $code
