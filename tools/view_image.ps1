# TokenVector.Vision image viewer (MVP, tooling only).
# Pure product source stays .tkv; this script is tooling with TWO explicit
# decoders: pure-TKV (BMP/QOI/PNM) and Windows WIC (PNG/JPEG/GIF/TIFF/ICO/...).
# There is deliberately NO PIL fallback: an unsupported format or a failed
# decoder returns an error instead of silently trying another backend.
# Exit codes: 0=PASS, 2=input not found, 3=unsupported/decode failed,
# 4=invalid option, 5=compare mismatch/internal, 6=invalid boxes.

$ErrorActionPreference = 'Stop'

# ---------- manual arg parsing (supports -X and --x and --x=v) ----------
$argsList = $args
$Path = ''
$OutDir = 'dist\preview'
$Width = 0
$Height = 0
$Channel = 'all'
$Compare = ''
$Boxes = ''
$Decoder = 'auto'
$Open = $false
$NoCache = $false
$SniffOnly = $false
$Verbose = $false
$i = 0
while ($i -lt $argsList.Count) {
    $a = $argsList[$i]
    $name = ''
    $val = $null
    if ($a -match '^(--|-)([A-Za-z]+)=(.*)$') { $name = $matches[2]; $val = $matches[3] }
    elseif ($a -match '^(--|-)([A-Za-z]+)$') { $name = $matches[2] }
    if ($name -ne '') {
        $switchNames = @('open','nocache','sniffonly','verbose')
        if ($switchNames -contains $name.ToLower() -and $val -eq $null) {
            $val = $true
        } elseif ($val -eq $null) {
            $i++
            if ($i -ge $argsList.Count) { Write-Output "FAIL"; Write-Output "error=missing value for $a"; exit 4 }
            $val = $argsList[$i]
        }
        switch ($name.ToLower()) {
            'path' { $Path = $val }
            'outdir' { $OutDir = $val }
            'width' { $Width = [int]$val }
            'height' { $Height = [int]$val }
            'channel' { $Channel = $val }
            'compare' { $Compare = $val }
            'boxes' { $Boxes = $val }
            'decoder' { $Decoder = $val }
            'open' { $Open = $true }
            'nocache' { $NoCache = $true }
            'sniffonly' { $SniffOnly = $true }
            'verbose' { $Verbose = $true }
            default { Write-Output "FAIL"; Write-Output "error=unknown arg $a"; exit 4 }
        }
    } else {
        if ([string]::IsNullOrEmpty($Path)) { $Path = $a } else { Write-Output "FAIL"; Write-Output "error=unknown arg $a"; exit 4 }
    }
    $i++
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not [System.IO.Path]::IsPathRooted($OutDir)) { $OutDir = Join-Path $root $OutDir }
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

# resolve input path
if (-not [string]::IsNullOrEmpty($Path) -and -not (Test-Path -LiteralPath $Path)) {
    $cand = Join-Path $root $Path
    if (Test-Path -LiteralPath $cand) { $Path = $cand }
}

function Fail-Exit($code, $reason) {
    Write-Output 'FAIL'
    if ($Path) { Write-Output "input=$Path" }
    Write-Output "error=$reason"
    Write-Output "exit_code=$code"
    exit $code
}

# ---------- format sniff ----------
function Get-ImageFormat($p) {
    $bytes = [System.IO.File]::ReadAllBytes($p)
    if ($bytes.Length -lt 4) { return 'unknown' }
    # BMP
    if ($bytes[0] -eq 0x42 -and $bytes[1] -eq 0x4D) {
        $bpp = 24
        if ($bytes.Length -ge 30) { $bpp = [BitConverter]::ToInt16($bytes, 28) }
        if ($bpp -eq 32) { return 'bmp32' }
        return 'bmp'
    }
    # PNG
    if ($bytes.Length -ge 8 -and $bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50 -and $bytes[2] -eq 0x4E -and $bytes[3] -eq 0x47 -and $bytes[4] -eq 0x0D -and $bytes[5] -eq 0x0A -and $bytes[6] -eq 0x1A -and $bytes[7] -eq 0x0A) { return 'png' }
    # JPEG
    if ($bytes[0] -eq 0xFF -and $bytes[1] -eq 0xD8 -and $bytes[2] -eq 0xFF) { return 'jpeg' }
    # GIF
    if ($bytes[0] -eq 0x47 -and $bytes[1] -eq 0x49 -and $bytes[2] -eq 0x46) { return 'gif' }
    # TIFF
    if (($bytes[0] -eq 0x49 -and $bytes[1] -eq 0x49 -and $bytes[2] -eq 0x2A -and $bytes[3] -eq 0x00) -or ($bytes[0] -eq 0x4D -and $bytes[1] -eq 0x4D -and $bytes[2] -eq 0x00 -and $bytes[3] -eq 0x2A)) { return 'tiff' }
    # WebP
    if ($bytes.Length -ge 12 -and $bytes[0] -eq 0x52 -and $bytes[1] -eq 0x49 -and $bytes[2] -eq 0x46 -and $bytes[3] -eq 0x46 -and $bytes[8] -eq 0x57 -and $bytes[9] -eq 0x45 -and $bytes[10] -eq 0x42 -and $bytes[11] -eq 0x50) { return 'webp' }
    # QOI
    if ($bytes[0] -eq 0x71 -and $bytes[1] -eq 0x6F -and $bytes[2] -eq 0x69 -and $bytes[3] -eq 0x66) { return 'qoi' }
    # PNM
    if ($bytes[0] -eq 0x50 -and $bytes[1] -ge 0x31 -and $bytes[1] -le 0x36) {
        $magic = [char]$bytes[0] + [char]$bytes[1]
        if ($magic -eq 'P5' -or $magic -eq 'P6') { return 'pnm' }
        return 'pnm-ascii'
    }
    # ICO
    if ($bytes.Length -ge 4 -and $bytes[0] -eq 0 -and $bytes[1] -eq 0 -and $bytes[2] -eq 1 -and $bytes[3] -eq 0) { return 'ico' }
    # ftyp (AVIF/HEIC)
    if ($bytes.Length -ge 12 -and $bytes[4] -eq 0x66 -and $bytes[5] -eq 0x74 -and $bytes[6] -eq 0x79 -and $bytes[7] -eq 0x70) {
        $brand = [System.Text.Encoding]::ASCII.GetString($bytes, 8, 4)
        if ($brand -in @('avif','avis')) { return 'avif' }
        if ($brand -in @('heic','heix','hevc','hevx','mif1','msf1')) { return 'heic' }
        return 'ftyp-unknown'
    }
    # base64-text tkv encoded
    $text = [System.Text.Encoding]::ASCII.GetString($bytes)
    if ($text -match '^[A-Za-z0-9+/=\r\n]+$') {
        try {
            $dec = [Convert]::FromBase64String($text)
            if ($dec.Length -ge 2) {
                if ($dec[0] -eq 0x42 -and $dec[1] -eq 0x4D) { return 'bmp-b64' }
                if ($dec[0] -eq 0x71 -and $dec[1] -eq 0x6F) { return 'qoi-b64' }
                if ($dec[0] -eq 0x50 -and ($dec[1] -eq 0x35 -or $dec[1] -eq 0x36)) { return 'pnm-b64' }
            }
        } catch { }
    }
    if ($text.TrimStart().StartsWith('<')) { return 'svg-or-xml' }
    if ($bytes[0] -eq 0x50 -and $bytes[1] -eq 0x4B) { return 'zip' }
    return 'unknown'
}

# ---------- deterministic backend selection (no fallback) ----------
# Each format has exactly one decoder. If it fails, the caller reports the
# error; it never retries with a different backend.
function Get-Backend($fmt, $decoder) {
    if ($decoder -and $decoder -ne 'auto') {
        switch ($decoder.ToLower()) {
            'tkv' { return 'tkv' }
            'wic' { return 'wic' }
            'pil' { return '' }   # PIL was removed; reject explicitly
            default { return '' }
        }
    }
    switch ($fmt) {
        'bmp' { return 'tkv' }
        'bmp32' { return 'tkv' }
        'bmp-b64' { return 'tkv' }
        'qoi' { return 'tkv' }
        'qoi-b64' { return 'tkv' }
        'pnm' { return 'tkv' }
        'pnm-b64' { return 'tkv' }
        'png' { return 'wic' }
        'jpeg' { return 'wic' }
        'gif' { return 'wic' }
        'tiff' { return 'wic' }
        'ico' { return 'wic' }
        'webp' { return 'wic' }
        default { return '' }     # avif/heic/pnm-ascii/etc. are unsupported
    }
}

function TkBackendLabel($fmt) {
    if ($fmt -match 'qoi') { return 'tkv-qoi' }
    if ($fmt -match 'pnm') { return 'tkv-pnm' }
    return 'tkv-bmp'
}

# ---------- helper management ----------
function Ensure-Helper {
    $helper = Join-Path $root 'dist\tkv_viewer_ops.exe'
    $src = Join-Path $root 'tools\tkv\viewer_ops.tkv'
    $build = Join-Path $root 'tools\build_tokenvector.ps1'
    $need = $false
    if (-not (Test-Path -LiteralPath $helper)) { $need = $true }
    elseif ((Get-Item $src).LastWriteTime -gt (Get-Item $helper).LastWriteTime) { $need = $true }
    if ($need) {
        & $build -Entry 'tools\tkv\viewer_ops.tkv' -Output 'dist\tkv_viewer_ops.exe' | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'helper build failed' }
    }
    return $helper
}

function Clear-TvEnv {
    foreach ($v in @('TV_MODE','TV_IN','TV_OUT','TV_CHANNEL','TV_W','TV_H','TV_BOXES')) {
        Remove-Item "Env:$v" -ErrorAction SilentlyContinue
    }
}

function Invoke-HelperDecode($inPath, $outPath) {
    Ensure-Helper | Out-Null
    $helper = Join-Path $root 'dist\tkv_viewer_ops.exe'
    Clear-TvEnv
    $env:TV_MODE = 'decode'
    $env:TV_IN = $inPath
    $env:TV_OUT = $outPath
    $env:TV_CHANNEL = 'all'
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $helper 1>$null 2>$null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    Clear-TvEnv
    return $code
}

function Invoke-HelperPayload($inPath, $outPath, $channel, $w, $h, $boxesCsv) {
    Ensure-Helper | Out-Null
    $helper = Join-Path $root 'dist\tkv_viewer_ops.exe'
    Clear-TvEnv
    $env:TV_MODE = 'payload'
    $env:TV_IN = $inPath
    $env:TV_OUT = $outPath
    $env:TV_CHANNEL = $channel
    if ($w -gt 0) { $env:TV_W = "$w" } 
    if ($h -gt 0) { $env:TV_H = "$h" }
    if ($boxesCsv) { $env:TV_BOXES = $boxesCsv }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $helper 1>$null 2>$null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    Clear-TvEnv
    return $code
}

function Read-Payload($path) {
    $raw = [System.IO.File]::ReadAllText($path)
    $idx = $raw.IndexOf("`n")
    if ($idx -lt 0) { throw 'bad payload (no newline)' }
    $meta = $raw.Substring(0, $idx)
    $b64 = $raw.Substring($idx + 1).Trim()
    $kv = @{}
    foreach ($part in $meta.Split(';')) {
        if ($part -match '^(.+?)=(.*)$') { $kv[$matches[1]] = $matches[2] }
    }
    $bytes = [Convert]::FromBase64String($b64)
    return @{ Meta = $kv; Bytes = $bytes; Width = [int]$kv['w']; Height = [int]$kv['h']; Channels = [int]$kv['c'] }
}

function Write-PayloadFile($path, $w, $h, $c, $srcW, $srcH, $srcC, $channel, $boxes, $rgb) {
    $b64 = [Convert]::ToBase64String($rgb)
    $meta = "w=$w;h=$h;c=$c;src_w=$srcW;src_h=$srcH;src_c=$srcC;channel=$channel;boxes=$boxes"
    [System.IO.File]::WriteAllText($path, $meta + "`n" + $b64)
}

# ---------- decoders ----------
function Decode-Wic($path) {
    Add-Type -AssemblyName PresentationCore -ErrorAction SilentlyContinue
    $uri = [Uri]::new($path)
    $dec = [System.Windows.Media.Imaging.BitmapDecoder]::Create($uri, [System.Windows.Media.Imaging.BitmapCreateOptions]::None, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
    $frame = $dec.Frames[0]
    $cb = New-Object System.Windows.Media.Imaging.FormatConvertedBitmap
    $cb.BeginInit()
    $cb.Source = $frame
    $cb.DestinationFormat = [System.Windows.Media.PixelFormats]::Bgra32
    $cb.EndInit()
    $w = $cb.PixelWidth; $h = $cb.PixelHeight
    $stride = $w * 4
    $pixels = New-Object byte[] ($stride * $h)
    $cb.CopyPixels($pixels, $stride, 0)
    $rgb = New-Object byte[] ($w * $h * 3)
    for ($i = 0; $i -lt $w * $h; $i++) {
        $rgb[$i * 3] = $pixels[$i * 4 + 2]
        $rgb[$i * 3 + 1] = $pixels[$i * 4 + 1]
        $rgb[$i * 3 + 2] = $pixels[$i * 4 + 0]
    }
    return @{ Width = $w; Height = $h; Channels = 3; Rgb = $rgb }
}

function Decode-ByBackend($path, $fmt, $backend) {
    switch ($backend) {
        'tkv' {
            $tmpPayload = Join-Path $env:TEMP ("tkv_tk_" + [guid]::NewGuid().ToString('N') + '.txt')
            $code = Invoke-HelperDecode $path $tmpPayload
            if ($code -ne 0) { throw "tkv decode failed (exit $code)" }
            $p = Read-Payload $tmpPayload
            Remove-Item -LiteralPath $tmpPayload -ErrorAction SilentlyContinue
            return @{ Width = $p.Width; Height = $p.Height; Channels = $p.Channels; Rgb = $p.Bytes; SourceFormat = $fmt; Backend = (TkBackendLabel $fmt) }
        }
        'wic' {
            $r = Decode-Wic $path
            $r.SourceFormat = $fmt; $r.Backend = 'wic'; return $r
        }
    }
    throw "unknown backend $backend"
}

# ---------- boxes conversion ----------
function Convert-BoxesFileToCsv($path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $text = [System.IO.File]::ReadAllText($path).Trim()
    if ([string]::IsNullOrEmpty($text)) { return '' }
    if ($text.StartsWith('[') -or $text.StartsWith('{')) {
        try { $obj = $text | ConvertFrom-Json } catch { return $null }
        $arr = $null
        if ($obj -is [array]) { $arr = $obj }
        elseif ($obj.boxes) { $arr = $obj.boxes }
        elseif ($obj.detections) { $arr = $obj.detections }
        else { $arr = @($obj) }
        $lines = @()
        foreach ($b in $arr) {
            $x1 = $b.x1; if ($null -eq $x1) { $x1 = $b.xmin }
            $y1 = $b.y1; if ($null -eq $y1) { $y1 = $b.ymin }
            $x2 = $b.x2; if ($null -eq $x2) { $x2 = $b.xmax }
            $y2 = $b.y2; if ($null -eq $y2) { $y2 = $b.ymax }
            $sc = $b.score; if ($null -eq $sc) { $sc = $b.confidence; if ($null -eq $sc) { $sc = 0 } }
            $cl = $b.class_id; if ($null -eq $cl) { $cl = $b.class; if ($null -eq $cl) { $cl = $b.label; if ($null -eq $cl) { $cl = 0 } } }
            if ($null -eq $x1 -or $null -eq $y1 -or $null -eq $x2 -or $null -eq $y2) { return $null }
            $lines += ("{0},{1},{2},{3},{4},{5}" -f $x1, $y1, $x2, $y2, $sc, $cl)
        }
        return ($lines -join ';')
    }
    $lines = $text -split "\r?\n" | Where-Object { $_.Trim() -ne '' }
    if ($lines.Count -eq 0) { return '' }
    $first = $lines[0].Trim()
    if ($first -match 'x1') {
        $header = $first -split ',' | ForEach-Object { $_.Trim().ToLower() }
        $idx = @{}
        for ($k = 0; $k -lt $header.Count; $k++) { $idx[$header[$k]] = $k }
        if (-not $idx.ContainsKey('x1') -or -not $idx.ContainsKey('y1') -or -not $idx.ContainsKey('x2') -or -not $idx.ContainsKey('y2')) { return $null }
        $out = @()
        for ($r = 1; $r -lt $lines.Count; $r++) {
            $cols = $lines[$r] -split ','
            $x1 = $cols[$idx['x1']]; $y1 = $cols[$idx['y1']]; $x2 = $cols[$idx['x2']]; $y2 = $cols[$idx['y2']]
            $sc = if ($idx.ContainsKey('score')) { $cols[$idx['score']] } elseif ($idx.ContainsKey('confidence')) { $cols[$idx['confidence']] } else { 0 }
            $cl = if ($idx.ContainsKey('class_id')) { $cols[$idx['class_id']] } elseif ($idx.ContainsKey('class')) { $cols[$idx['class']] } else { 0 }
            $out += "$x1,$y1,$x2,$y2,$sc,$cl"
        }
        return ($out -join ';')
    }
    $out = @()
    foreach ($ln in $lines) {
        $cols = $ln.Trim() -split '[,\s]+'
        if ($cols.Count -lt 4) { return $null }
        $x1 = $cols[0]; $y1 = $cols[1]; $x2 = $cols[2]; $y2 = $cols[3]
        $sc = if ($cols.Count -ge 5) { $cols[4] } else { 0 }
        $cl = if ($cols.Count -ge 6) { $cols[5] } else { 0 }
        $out += "$x1,$y1,$x2,$y2,$sc,$cl"
    }
    return ($out -join ';')
}

# ---------- main ----------
if ([string]::IsNullOrEmpty($Path)) { Fail-Exit 4 'Path is required' }
if (-not (Test-Path -LiteralPath $Path)) { Fail-Exit 2 "input not found: $Path" }

$fmt = Get-ImageFormat $Path
if ($SniffOnly) {
    Write-Output 'PASS'
    Write-Output "input=$Path"
    Write-Output "format=$fmt"
    $b = Get-Backend $fmt $Decoder
    if ($b) { Write-Output "backend=$b" } else { Write-Output 'backend=unsupported' }
    Write-Output "exit_code=0"
    exit 0
}

$backend = Get-Backend $fmt $Decoder
if (-not $backend) { Fail-Exit 3 "unsupported format: $fmt (decoder=$Decoder)" }

# validate channel
if ($Channel -notin @('all','R','G','B','r','g','b')) { Fail-Exit 4 "bad channel: $Channel" }
$Channel = $Channel.ToUpper()
if ($Channel -notin @('ALL','R','G','B')) { $Channel = 'all' }
if ($Channel -eq 'ALL') { $Channel = 'all' }

# validate geometry
if ($Width -lt 0 -or $Height -lt 0) { Fail-Exit 4 'negative geometry' }
if (($Width -gt 0) -ne ($Height -gt 0)) { Fail-Exit 4 'Width and Height must both be set' }

# validate compare path
if ($Compare -and -not (Test-Path -LiteralPath $Compare)) {
    # try root
    $cand = Join-Path $root $Compare
    if (Test-Path -LiteralPath $cand) { $Compare = $cand } else { Fail-Exit 2 "compare input not found: $Compare" }
}

# boxes file
$boxesCsv = ''
if ($Boxes) {
    if (-not (Test-Path -LiteralPath $Boxes)) {
        $cand = Join-Path $root $Boxes
        if (Test-Path -LiteralPath $cand) { $Boxes = $cand } else { Fail-Exit 2 "boxes file not found: $Boxes" }
    }
    $boxesCsv = Convert-BoxesFileToCsv $Boxes
    if ($null -eq $boxesCsv) { Fail-Exit 4 "invalid boxes file: $Boxes" }
}

# decode with the single deterministic backend — no silent fallback
try {
    $raw = Decode-ByBackend $Path $fmt $backend
} catch {
    Fail-Exit 3 "decode failed (backend=$backend): $($_.Exception.Message)"
}

# apply ops if needed
$opsNeeded = ($Width -gt 0 -or $Height -gt 0 -or $Channel -ne 'all' -or -not [string]::IsNullOrEmpty($Boxes))
if ($opsNeeded) {
    $rawPayload = Join-Path $env:TEMP ("tkv_raw_" + [guid]::NewGuid().ToString('N') + '.txt')
    Write-PayloadFile $rawPayload $raw.Width $raw.Height $raw.Channels $raw.Width $raw.Height $raw.Channels 'all' 0 $raw.Rgb
    $finalPayload = Join-Path $env:TEMP ("tkv_final_" + [guid]::NewGuid().ToString('N') + '.txt')
    $code = Invoke-HelperPayload $rawPayload $finalPayload $Channel $Width $Height $boxesCsv
    Remove-Item -LiteralPath $rawPayload -ErrorAction SilentlyContinue
    if ($code -ne 0) {
        Remove-Item -LiteralPath $finalPayload -ErrorAction SilentlyContinue
        if ($Boxes) { Fail-Exit 6 "boxes invalid (helper exit $code)" }
        Fail-Exit 5 "processing failed (helper exit $code)"
    }
    $p = Read-Payload $finalPayload
    Remove-Item -LiteralPath $finalPayload -ErrorAction SilentlyContinue
    $raw.Width = $p.Width
    $raw.Height = $p.Height
    $raw.Rgb = $p.Bytes
}

# compare handling
$cmpRaw = $null
$cmpMax = $null
$cmpMean = $null
$cmpMismatch = $false
if ($Compare) {
    $cmpFmt = Get-ImageFormat $Compare
    $cmpBackend = Get-Backend $cmpFmt $Decoder
    if (-not $cmpBackend) { Fail-Exit 3 "compare decode: unsupported format: $cmpFmt" }
    try {
        $cmpRaw = Decode-ByBackend $Compare $cmpFmt $cmpBackend
    } catch {
        Fail-Exit 3 "compare decode failed (backend=$cmpBackend): $($_.Exception.Message)"
    }
    if ($cmpRaw.Width -ne $raw.Width -or $cmpRaw.Height -ne $raw.Height) { $cmpMismatch = $true }
}

# write PNG
$w = $raw.Width; $h = $raw.Height
$stride = $w * 4
$px = New-Object byte[] ($stride * $h)
for ($i = 0; $i -lt $w * $h; $i++) {
    $px[$i * 4 + 0] = $raw.Rgb[$i * 3 + 2]
    $px[$i * 4 + 1] = $raw.Rgb[$i * 3 + 1]
    $px[$i * 4 + 2] = $raw.Rgb[$i * 3 + 0]
    $px[$i * 4 + 3] = 255
}
$previewPng = Join-Path $OutDir 'preview.png'
Add-Type -AssemblyName PresentationCore -ErrorAction SilentlyContinue
$wb = New-Object System.Windows.Media.Imaging.WriteableBitmap($w, $h, 96.0, 96.0, [System.Windows.Media.PixelFormats]::Bgra32, $null)
$wb.WritePixels([System.Windows.Int32Rect]::new(0, 0, $w, $h), $px, $stride, 0)
$enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
$enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($wb))
$fs = [System.IO.File]::Open($previewPng, [System.IO.FileMode]::Create)
$enc.Save($fs); $fs.Close()

# compare metrics / diff image
$diffPng = $null
$sidePng = $null
if ($Compare -and -not $cmpMismatch) {
    $n = $raw.Rgb.Length
    $max = 0; $sum = 0.0
    $diffBytes = New-Object byte[] $n
    for ($i = 0; $i -lt $n; $i++) {
        $d = [Math]::Abs([int]$raw.Rgb[$i] - [int]$cmpRaw.Rgb[$i])
        if ($d -gt $max) { $max = $d }
        $sum += $d
        $diffBytes[$i] = [byte]$d
    }
    $cmpMax = $max
    $cmpMean = $sum / $n
    # diff png (grayscale abs diff)
    $diffPng = Join-Path $OutDir 'preview_diff.png'
    $dstride = $w * 4
    $dpx = New-Object byte[] ($dstride * $h)
    for ($i = 0; $i -lt $w * $h; $i++) {
        $v = $diffBytes[$i * 3]
        $dpx[$i * 4 + 0] = $v; $dpx[$i * 4 + 1] = $v; $dpx[$i * 4 + 2] = $v; $dpx[$i * 4 + 3] = 255
    }
    $dwb = New-Object System.Windows.Media.Imaging.WriteableBitmap($w, $h, 96.0, 96.0, [System.Windows.Media.PixelFormats]::Bgra32, $null)
    $dwb.WritePixels([System.Windows.Int32Rect]::new(0, 0, $w, $h), $dpx, $dstride, 0)
    $denc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $denc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($dwb))
    $dfs = [System.IO.File]::Open($diffPng, [System.IO.FileMode]::Create)
    $denc.Save($dfs); $dfs.Close()
    # side-by-side
    $sidePng = Join-Path $OutDir 'preview_compare.png'
    $sw = $w * 2; $sh = $h
    $sstride = $sw * 4
    $spx = New-Object byte[] ($sstride * $sh)
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            $src = ($y * $w + $x) * 4
            $dstL = ($y * $sw + $x) * 4
            $dstR = ($y * $sw + ($x + $w)) * 4
            # left = raw
            $spx[$dstL + 0] = $px[$src + 0]; $spx[$dstL + 1] = $px[$src + 1]; $spx[$dstL + 2] = $px[$src + 2]; $spx[$dstL + 3] = 255
            # right = cmp
            $ci = ($y * $w + $x) * 3
            $spx[$dstR + 0] = $cmpRaw.Rgb[$ci + 2]; $spx[$dstR + 1] = $cmpRaw.Rgb[$ci + 1]; $spx[$dstR + 2] = $cmpRaw.Rgb[$ci]; $spx[$dstR + 3] = 255
        }
    }
    $swb = New-Object System.Windows.Media.Imaging.WriteableBitmap($sw, $sh, 96.0, 96.0, [System.Windows.Media.PixelFormats]::Bgra32, $null)
    $swb.WritePixels([System.Windows.Int32Rect]::new(0, 0, $sw, $sh), $spx, $sstride, 0)
    $senc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $senc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($swb))
    $sfs = [System.IO.File]::Open($sidePng, [System.IO.FileMode]::Create)
    $senc.Save($sfs); $sfs.Close()
}

# write json
$previewJson = Join-Path $OutDir 'preview.json'
$jsonObj = [ordered]@{
    input = $Path
    backend = $raw.Backend
    source_format = $raw.SourceFormat
    width = $w
    height = $h
    channels = 3
    format = 'RGB24'
    layout = 'HWC'
    stride = $w * 3
    dtype = 'uint8'
    channel = $Channel
    resized = ($Width -gt 0)
    boxes = if ($Boxes) { 1 } else { 0 }
    compare = if ($Compare) { $Compare } else { $null }
    compare_mismatch = $cmpMismatch
    max_abs_diff = $cmpMax
    mean_abs_diff = $cmpMean
    output = (Join-Path $OutDir 'preview.html')
    preview = $previewPng
}
$jsonObj | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $previewJson -Encoding UTF8

# write log
$previewLog = Join-Path $OutDir 'preview.log'
$logLines = @()
$logLines += 'PASS'
$logLines += "input=$Path"
$logLines += "backend=$($raw.Backend)"
$logLines += "width=$w height=$h channels=3 format=RGB24 layout=HWC stride=$($w*3) dtype=uint8"
$logLines += "channel=$Channel"
if ($Width -gt 0) { $logLines += "resize=${Width}x${Height}" }
if ($Boxes) { $logLines += "boxes=$Boxes" }
if ($Compare) {
    if ($cmpMismatch) { $logLines += "compare=mismatch (src=$($raw.Width)x$($raw.Height) vs cmp=$($cmpRaw.Width)x$($cmpRaw.Height))" }
    else { $logLines += "max_abs_diff=$cmpMax"; $logLines += "mean_abs_diff=$cmpMean" }
}
$logLines += "output=$(Join-Path $OutDir 'preview.html')"
$logLines += "preview=$previewPng"
$logLines += "exit_code=0"
$logLines -join "`n" | Set-Content -LiteralPath $previewLog -Encoding UTF8

# write html
$previewHtml = Join-Path $OutDir 'preview.html'
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('<!DOCTYPE html>')
[void]$sb.AppendLine('<html><head><meta charset="utf-8"><title>TokenVector preview</title>')
[void]$sb.AppendLine('<style>body{margin:0;background:#111;color:#eee;font-family:sans-serif} .meta{padding:8px;font-size:12px;white-space:pre-wrap} img{max-width:100%;height:auto;display:block;margin:8px auto;border:1px solid #333} .row{display:flex;gap:8px;flex-wrap:wrap;justify-content:center}</style>')
[void]$sb.AppendLine('</head><body>')
[void]$sb.AppendLine("<div class='meta'>input: $Path`nbackend: $($raw.Backend)`nsize: ${w}x${h} channels=3</div>")
[void]$sb.AppendLine("<img src='preview.png' alt='preview'>")
if ($Compare) {
    if ($cmpMismatch) {
        [void]$sb.AppendLine("<div class='meta'>COMPARE MISMATCH: $($raw.Width)x$($raw.Height) vs $($cmpRaw.Width)x$($cmpRaw.Height)</div>")
    } else {
        [void]$sb.AppendLine("<div class='meta'>max_abs_diff=$cmpMax mean_abs_diff=$cmpMean</div>")
        [void]$sb.AppendLine("<div class='row'><img src='preview_compare.png' alt='compare'><img src='preview_diff.png' alt='diff'></div>")
    }
}
[void]$sb.AppendLine('</body></html>')
[System.IO.File]::WriteAllText($previewHtml, $sb.ToString())

if ($Open) { Start-Process $previewHtml }

# stdout report
Write-Output 'PASS'
Write-Output "input=$Path"
Write-Output "backend=$($raw.Backend)"
Write-Output "width=$w height=$h channels=3 format=RGB24 layout=HWC stride=$($w*3) dtype=uint8"
Write-Output "output=$previewHtml"
Write-Output "preview=$previewPng"
if ($Compare) {
    if ($cmpMismatch) { Write-Output "compare=mismatch" } else { Write-Output "max_abs_diff=$cmpMax"; Write-Output "mean_abs_diff=$cmpMean" }
}
Write-Output "exit_code=0"

if ($Compare -and $cmpMismatch) { exit 5 }
exit 0