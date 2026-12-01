# Build pure-TokenVector NuGet content/tool packages for TokenVector.Vision v1.0.1.
#
# The product has no managed assembly, so these packages intentionally contain
# .tkv sources, native executables, docs and no lib/ folder.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\pack_nuget.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\pack_nuget.ps1 -NuGetExe C:\tools\nuget.exe

param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$NuGetExe = '',
    [string]$Version = ''
)

$ErrorActionPreference = 'Stop'

if (-not $Version) {
    $vf = Join-Path $Root 'VERSION'
    $Version = if (Test-Path -LiteralPath $vf) { (Get-Content -LiteralPath $vf -Raw).Trim() } else { '1.0.1' }
}

if (-not $NuGetExe) {
    $cmd = Get-Command nuget.exe -ErrorAction SilentlyContinue
    if ($cmd) { $NuGetExe = $cmd.Source }
    elseif (Test-Path -LiteralPath (Join-Path $env:TEMP 'opencode\nuget.exe')) {
        $NuGetExe = Join-Path $env:TEMP 'opencode\nuget.exe'
    }
}
if (-not $NuGetExe -or -not (Test-Path -LiteralPath $NuGetExe)) {
    $NuGetExe = Join-Path $env:TEMP 'opencode\nuget.exe'
    Write-Output '[pack] downloading nuget.exe'
    Invoke-WebRequest -Uri 'https://dist.nuget.org/win-x86-commandline/latest/nuget.exe' -OutFile $NuGetExe -UseBasicParsing
}
if (-not (Test-Path -LiteralPath $NuGetExe)) { throw "nuget.exe not found: $NuGetExe" }

$outDir = Join-Path $Root 'dist\nuget'
if (-not (Test-Path -LiteralPath $outDir)) { [void](New-Item -ItemType Directory -Path $outDir -Force) }
$stage = Join-Path ([System.IO.Path]::GetTempPath()) ('tv_nuget_pack_' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $stage -Force)

function Copy-ItemSafe($src, $dst) {
    if (-not (Test-Path -LiteralPath $src)) { throw "missing package input: $src" }
    $dir = Split-Path -Parent $dst
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    Copy-Item -LiteralPath $src -Destination $dst -Force
}

function Write-Nuspec($path, $id, $description, $tags, $withNumerics, $withVision) {
    $deps = ''
    if ($withNumerics -or $withVision) {
        $lines = @('    <dependencies>', '      <group targetFramework="net8.0">')
        if ($withNumerics) { $lines += '        <dependency id="TokenVector.Numerics" version="1.0.1" exclude="Build,Analyzers" />' }
        if ($withVision) { $lines += "        <dependency id=`"TokenVector.Vision`" version=`"$Version`" exclude=`"Build,Analyzers`" />" }
        $lines += '      </group>'
        $lines += '    </dependencies>'
        $deps = $lines -join "`r`n"
    }
    $xml = @"
<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd">
  <metadata>
    <id>$id</id>
    <version>$Version</version>
    <title>$id - pure TokenVector vision engine</title>
    <authors>TokenVector Project Team</authors>
    <owners>TokenVector Project Team</owners>
    <license type="expression">MIT</license>
    <projectUrl>https://github.com/nguyenhungtran18/TokenVector.Vision</projectUrl>
    <repository type="git" url="https://github.com/nguyenhungtran18/TokenVector.Vision" />
    <requireLicenseAcceptance>false</requireLicenseAcceptance>
    <readme>README.md</readme>
    <description>$description</description>
    <tags>$tags</tags>
$deps
    <contentFiles>
      <files include="any/any/**" buildAction="None" copyToOutput="true" flatten="false" />
    </contentFiles>
  </metadata>
</package>
"@
    [System.IO.File]::WriteAllText($path, $xml, (New-Object System.Text.UTF8Encoding $false))
}

try {
    # ---------- TokenVector.Vision ----------
    $p1 = Join-Path $stage 'vision'
    [void](New-Item -ItemType Directory -Path $p1 -Force)
    Copy-ItemSafe (Join-Path $Root 'README.md') (Join-Path $p1 'README.md')
    Copy-ItemSafe (Join-Path $Root 'LICENSE') (Join-Path $p1 'LICENSE')
    foreach ($d in @('USER_GUIDE.md','RELEASE_NOTES.md','TEST_REPORT.md','BENCHMARKS.md','TOKENVECTOR_SYNTAX_SPEC.md')) {
        Copy-ItemSafe (Join-Path $Root $d) (Join-Path $p1 $d)
    }
    foreach ($tkv in (Get-ChildItem (Join-Path $Root 'src\tokenvector') -Recurse -File -Filter '*.tkv')) {
        $rel = $tkv.FullName.Substring((Join-Path $Root 'src\tokenvector').Length + 1)
        Copy-ItemSafe $tkv.FullName (Join-Path $p1 ("content\tkv\" + $rel))
        Copy-ItemSafe $tkv.FullName (Join-Path $p1 ("contentFiles\any\any\tkv\" + $rel))
    }
    foreach ($bin in @('tkv_vision.exe','tkv_viewer_ops.exe','TkvAvx2Kernel.dll','System.Numerics.Vectors.dll')) {
        Copy-ItemSafe (Join-Path $Root ("dist\" + $bin)) (Join-Path $p1 ("tools\win-x64\" + $bin))
    }
    foreach ($bin in @('TokenVector.exe','tokenvector.ico','tokenvector.png')) {
        Copy-ItemSafe (Join-Path $Root ("dist\app\" + $bin)) (Join-Path $p1 ("tools\win-x64\app\" + $bin))
    }
    Write-Nuspec (Join-Path $p1 'TokenVector.Vision.nuspec') 'TokenVector.Vision' `
        'Pure TokenVector (.tkv) vision and image transform engine: buffers, codecs, transforms, fused ops, filters, detection, datasets and 3D volumes. Content/tool package (no managed assembly).' `
        'vision image-processing transforms simd tokenvector deep-learning dataloader' $true $false

    # ---------- TokenVector.Vision.Benchmarks ----------
    $p2 = Join-Path $stage 'benchmarks'
    [void](New-Item -ItemType Directory -Path $p2 -Force)
    Copy-ItemSafe (Join-Path $Root 'README.md') (Join-Path $p2 'README.md')
    Copy-ItemSafe (Join-Path $Root 'LICENSE') (Join-Path $p2 'LICENSE')
    Copy-ItemSafe (Join-Path $Root 'BENCHMARKS.md') (Join-Path $p2 'BENCHMARKS.md')
    foreach ($f in (Get-ChildItem (Join-Path $Root 'benchmarks') -File -Filter '*.tkv')) {
        Copy-ItemSafe $f.FullName (Join-Path $p2 ("content\benchmarks\" + $f.Name))
        Copy-ItemSafe $f.FullName (Join-Path $p2 ("contentFiles\any\any\benches\" + $f.Name))
    }
    foreach ($exe in @('competitor_comparison.exe','e2e_benchmark.exe','nms_simd_bench.exe','torchvision_benchmark.exe')) {
        $src = Join-Path $Root ("dist\" + $exe)
        if (Test-Path -LiteralPath $src) { Copy-ItemSafe $src (Join-Path $p2 ("tools\win-x64\" + $exe)) }
    }
    Write-Nuspec (Join-Path $p2 'TokenVector.Vision.Benchmarks.nuspec') 'TokenVector.Vision.Benchmarks' `
        'Benchmark sources and compiled runners for TokenVector.Vision (pure TokenVector .tkv).' `
        'benchmark vision tokenvector simd' $false $true

    # ---------- pack ----------
    foreach ($dir in @($p1, $p2)) {
        $nuspec = Get-ChildItem -LiteralPath $dir -Filter '*.nuspec' | Select-Object -First 1
        Write-Output ("[pack] " + $nuspec.Name)
        & $NuGetExe pack $nuspec.FullName -BasePath $dir -OutputDirectory $outDir -NoPackageAnalysis | Write-Output
        if ($LASTEXITCODE -ne 0) { throw ("nuget pack failed for " + $nuspec.Name) }
    }
    Get-ChildItem -LiteralPath $outDir -Filter "*.nupkg" | Where-Object { $_.Name -like "*$Version*" } |
        ForEach-Object { Write-Output ("[pack] output=" + $_.FullName + " bytes=" + $_.Length) }
} finally {
    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
}
