# Shared helpers for viewer tests. Dot-source this file.

function Find-Python {
    $cands = @($env:TV_PYTHON, 'C:\Users\Admin\AppData\Local\Temp\opencode\bench_env\python.exe')
    $cmd = Get-Command python -ErrorAction SilentlyContinue
    if ($cmd) { $cands += $cmd.Source }
    foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath $c)) { return $c } }
    return ''
}

function Invoke-Py {
    param([string]$Code, [string]$Python)
    $tmp = Join-Path $env:TEMP ("tv_py_" + [guid]::NewGuid().ToString('N') + '.py')
    [System.IO.File]::WriteAllText($tmp, $Code)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = & $Python $tmp 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
    return @{ Exit = $code; Output = ($out -join "`n") }
}

function Invoke-Viewer {
    param([string[]]$CliArgs, [string]$Root)
    $script = Join-Path $Root 'tools\view_image.ps1'
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell'
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$script`" " + ($CliArgs -join ' ')
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.WorkingDirectory = $Root
    $p = [System.Diagnostics.Process]::Start($psi)
    $stdout = $p.StandardOutput.ReadToEnd()
    $stderr = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    return @{ Exit = $p.ExitCode; Stdout = $stdout; Stderr = $stderr }
}

function Assert-True($cond, $msg) {
    if (-not $cond) { throw "ASSERT FAIL: $msg" }
}

function Assert-File($path, $msg) {
    if (-not (Test-Path -LiteralPath $path)) { throw "ASSERT FAIL: $msg ($path)" }
}

function Assert-Png($path, $expW, $expH, $python) {
    Assert-File $path 'preview.png missing'
    $len = (Get-Item $path).Length
    if ($len -lt 100) { throw "ASSERT FAIL: png too small ($len bytes)" }
    # independent read: prefer PIL
    if ($python -and (Test-Path -LiteralPath $python)) {
        $env:TV_PNG = $path
        $code = 'import os; from PIL import Image; im=Image.open(os.environ["TV_PNG"]); print(im.width, im.height); im.load()'
        $res = Invoke-Py -Code $code -Python $python
        if ($res.Exit -ne 0) { throw "ASSERT FAIL: PIL cannot read png: $($res.Output)" }
        $parts = ($res.Output -join ' ') -split '\s+'
        if ([int]$parts[0] -ne $expW -or [int]$parts[1] -ne $expH) { throw "ASSERT FAIL: png dims $($parts[0])x$($parts[1]) != ${expW}x${expH}" }
        # not all black check (unless input black) - basic: at least one nonzero byte in raw decode
    } else {
        # WIC header parse
        Add-Type -AssemblyName PresentationCore -ErrorAction SilentlyContinue
        $dec = [System.Windows.Media.Imaging.BitmapDecoder]::Create([Uri]::new($path), [System.Windows.Media.Imaging.BitmapCreateOptions]::None, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
        $f = $dec.Frames[0]
        if ($f.PixelWidth -ne $expW -or $f.PixelHeight -ne $expH) { throw "ASSERT FAIL: png dims $($f.PixelWidth)x$($f.PixelHeight) != ${expW}x${expH}" }
    }
}

function New-FixtureImage {
    param([string]$Format, [string]$Path, [int]$W=64, [int]$H=48, [string]$Python='')
    # returns $true if created
    $fmt = $Format.ToLower()
    if ($fmt -in @('bmp','png','jpg','jpeg','gif','tif','tiff','webp','avif') -and $Python -and (Test-Path -LiteralPath $Python)) {
        $env:TV_FIX_FMT = $fmt
        $env:TV_FIX_PATH = $Path
        $env:TV_FIX_W = "$W"
        $env:TV_FIX_H = "$H"
        $py = @'
import os
from PIL import Image
fmt=os.environ["TV_FIX_FMT"]
p=os.environ["TV_FIX_PATH"]
w=int(os.environ["TV_FIX_W"]); h=int(os.environ["TV_FIX_H"])
im=Image.new("RGB",(w,h))
# deterministic gradient
for y in range(h):
    for x in range(w):
        im.putpixel((x,y),( (x*13+y*7)%256, (x*5+y*11)%256, (x*3+y*17)%256 ))
ext = fmt
if fmt in ("jpg","jpeg"): ext="jpeg"
if fmt == "tif": ext="tiff"
im.save(p, format=ext.upper() if ext!="jpg" else "JPEG")
print("ok")
'@
        $res = Invoke-Py -Code $py -Python $Python
        if ($res.Exit -ne 0) { throw "fixture create failed: $($res.Output)" }
        return $true
    }
    # fallback: WIC for bmp/png/jpg/gif/tiff
    if ($fmt -in @('bmp','png','jpg','jpeg','gif','tiff','tif')) {
        Add-Type -AssemblyName PresentationCore -ErrorAction SilentlyContinue
        $w=$W; $h=$H
        $stride=$w*4
        $px=New-Object byte[] ($stride*$h)
        for ($y=0;$y -lt $h;$y++){ for($x=0;$x -lt $w;$x++){
            $i=($y*$w+$x)*4
            $px[$i+0]= [byte](($x*5+$y*11)%256)
            $px[$i+1]= [byte](($x*13+$y*7)%256)
            $px[$i+2]= [byte](($x*3+$y*17)%256)
            $px[$i+3]=255
        } }
        $wb=New-Object System.Windows.Media.Imaging.WriteableBitmap($w,$h,96.0,96.0,[System.Windows.Media.PixelFormats]::Bgra32,$null)
        $wb.WritePixels([System.Windows.Int32Rect]::new(0,0,$w,$h),$px,$stride,0)
        $enc=$null
        switch ($fmt) {
            'bmp' { $enc=New-Object System.Windows.Media.Imaging.BmpBitmapEncoder }
            'png' { $enc=New-Object System.Windows.Media.Imaging.PngBitmapEncoder }
            'jpg' { $enc=New-Object System.Windows.Media.Imaging.JpegBitmapEncoder }
            'jpeg' { $enc=New-Object System.Windows.Media.Imaging.JpegBitmapEncoder }
            'gif' { $enc=New-Object System.Windows.Media.Imaging.GifBitmapEncoder }
            'tiff' { $enc=New-Object System.Windows.Media.Imaging.TiffBitmapEncoder }
            'tif' { $enc=New-Object System.Windows.Media.Imaging.TiffBitmapEncoder }
        }
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($wb))
        $fs=[System.IO.File]::Open($Path,[System.IO.FileMode]::Create)
        $enc.Save($fs); $fs.Close()
        return $true
    }
    return $false
}

function New-QoiFixture {
    param([string]$Path, [int]$W=64, [int]$H=48, [string]$Root, [string]$Python='')
    # Use TKV helper? Simpler: generate via a temp tkv program encoding QOI.
    # We'll instead generate a BMP and convert? No QOI writer in PS.
    # Use python? PIL may not write QOI. Use tkv helper encode mode? viewer_ops doesn't encode.
    # Fallback: use build + a tiny tkv entry that creates an image and codec_encode_to_file.
    $entry = Join-Path $env:TEMP 'tkv_qoi_fixture.tkv'
    $code = @"
def run() -> "i32":
    img = image_buffer_create_rgb($W, $H)
    for y in range($H):
        for x in range($W):
            buf_set(img.data, img.stride_elems, 0, 0, 3, x, y, 0, float((x*13+y*7)%256))
            buf_set(img.data, img.stride_elems, 0, 0, 3, x, y, 1, float((x*5+y*11)%256))
            buf_set(img.data, img.stride_elems, 0, 0, 3, x, y, 2, float((x*3+y*17)%256))
    codec_encode_to_file(img, "$($Path.Replace('\','\\'))")
    return 0
"@
    [System.IO.File]::WriteAllText($entry, $code)
    $build = Join-Path $Root 'tools\build_tokenvector.ps1'
    & $build -Entry $entry -Output (Join-Path $env:TEMP 'tkv_qoi_fixture.exe') | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'qoi fixture build failed' }
    & (Join-Path $env:TEMP 'tkv_qoi_fixture.exe') | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'qoi fixture run failed' }
    # codec_encode_to_file writes base64 text; convert to raw bytes for a real QOI file
    $txt = [System.IO.File]::ReadAllText($Path)
    $bytes = [Convert]::FromBase64String($txt)
    [System.IO.File]::WriteAllBytes($Path, $bytes)
    return $true
}

function New-PpmFixture {
    param([string]$Path, [int]$W=64, [int]$H=48)
    # P6 binary
    $header = "P6`n$W $H`n255`n"
    $hb = [System.Text.Encoding]::ASCII.GetBytes($header)
    $out = New-Object byte[] ($hb.Length + $W*$H*3)
    [Array]::Copy($hb,0,$out,0,$hb.Length)
    $off = $hb.Length
    for ($y=0;$y -lt $H;$y++){ for($x=0;$x -lt $W;$x++){
        $out[$off+0]= [byte](($x*13+$y*7)%256)
        $out[$off+1]= [byte](($x*5+$y*11)%256)
        $out[$off+2]= [byte](($x*3+$y*17)%256)
        $off += 3
    } }
    [System.IO.File]::WriteAllBytes($Path,$out)
}