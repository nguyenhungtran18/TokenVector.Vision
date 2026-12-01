. (Join-Path $PSScriptRoot '_helpers.ps1')
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$py = Find-Python
$fx = Join-Path $env:TEMP 'tv_test02_fixtures'
if (Test-Path $fx) { Remove-Item $fx -Recurse -Force }
New-Item -ItemType Directory -Path $fx -Force | Out-Null
$pass = 0; $fail = 0
function T($name, $cond) { if ($cond) { Write-Output "PASS $name"; $script:pass++ } else { Write-Output "FAIL $name"; $script:fail++ } }

$cases = @()
# BMP 24bpp (WIC fallback fixture)
$cases += @{ fmt='bmp'; name='bmp24' }
# QOI (tkv generated)
# PNG/JPEG/GIF/TIFF via PIL
foreach ($f in @('png','jpeg','gif','tiff')) { $cases += @{ fmt=$f; name=$f } }

foreach ($c in $cases) {
    $fmt = $c.fmt
    $path = Join-Path $fx ("img_" + $c.name + "." + ($fmt -replace 'jpeg','jpg'))
    if ($fmt -eq 'qoi') { continue }
    $ok = New-FixtureImage -Format $fmt -Path $path -W 32 -H 24 -Python $py
    if (-not $ok) { Write-Output "SKIP $fmt (no fixture)"; continue }
    $outdir = Join-Path $fx ("out_" + $c.name)
    New-Item -ItemType Directory -Path $outdir -Force | Out-Null
    $r = Invoke-Viewer -CliArgs @('-Path',$path,'-OutDir',$outdir) -Root $root
    T "$fmt.exit0" ($r.Exit -eq 0)
    T "$fmt.html" (Test-Path (Join-Path $outdir 'preview.html'))
    T "$fmt.png" (Test-Path (Join-Path $outdir 'preview.png'))
    T "$fmt.json" (Test-Path (Join-Path $outdir 'preview.json'))
    T "$fmt.log" (Test-Path (Join-Path $outdir 'preview.log'))
    # dims
    try { Assert-Png (Join-Path $outdir 'preview.png') 32 24 $py; T "$fmt.pngvalid" $true } catch { Write-Output $_; T "$fmt.pngvalid" $false }
    # backend reported
    if ($fmt -eq 'bmp') { T "$fmt.backend" ($r.Stdout -match 'backend=tkv-bmp') }
    elseif ($fmt -in @('png','jpeg','gif','tiff')) { T "$fmt.backend" ($r.Stdout -match 'backend=wic') }
}

# QOI fixture
$qoiPath = Join-Path $fx 'img_qoi.qoi'
try {
    New-QoiFixture -Path $qoiPath -W 32 -H 24 -Root $root | Out-Null
    $outdir = Join-Path $fx 'out_qoi'
    New-Item -ItemType Directory -Path $outdir -Force | Out-Null
    $r = Invoke-Viewer -CliArgs @('-Path',$qoiPath,'-OutDir',$outdir) -Root $root
    T 'qoi.exit0' ($r.Exit -eq 0)
    T 'qoi.backend' ($r.Stdout -match 'backend=tkv-qoi')
    try { Assert-Png (Join-Path $outdir 'preview.png') 32 24 $py; T 'qoi.pngvalid' $true } catch { Write-Output $_; T 'qoi.pngvalid' $false }
} catch { Write-Output "QOI fixture/test error: $_"; T 'qoi.exit0' $false }

# PPM fixture
$ppmPath = Join-Path $fx 'img_p6.ppm'
New-PpmFixture -Path $ppmPath -W 32 -H 24
$outdir = Join-Path $fx 'out_ppm'
New-Item -ItemType Directory -Path $outdir -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$ppmPath,'-OutDir',$outdir) -Root $root
T 'ppm.exit0' ($r.Exit -eq 0)
T 'ppm.backend' ($r.Stdout -match 'backend=tkv-pnm')
try { Assert-Png (Join-Path $outdir 'preview.png') 32 24 $py; T 'ppm.pngvalid' $true } catch { Write-Output $_; T 'ppm.pngvalid' $false }

# real_640.bmp from benchmark
$r = Invoke-Viewer -CliArgs @('-Path', (Join-Path $env:TEMP 'opencode\real_images\real_640.bmp'), '-OutDir', (Join-Path $fx 'out_640')) -Root $root
T 'real640.exit0' ($r.Exit -eq 0)
# 4K smoke (real_4k.bmp) - just open, no crash
$r = Invoke-Viewer -CliArgs @('-Path', (Join-Path $env:TEMP 'opencode\real_images\real_4k.bmp'), '-OutDir', (Join-Path $fx 'out_4k')) -Root $root
T '4k.exit0' ($r.Exit -eq 0)

Write-Output "TOTAL_CHECKS=$($pass+$fail) FAILED=$fail"
if ($fail -gt 0) { exit 1 }
exit 0