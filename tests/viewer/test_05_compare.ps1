. (Join-Path $PSScriptRoot '_helpers.ps1')
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$py = Find-Python
$fx = Join-Path $env:TEMP 'tv_test05'
if (Test-Path $fx) { Remove-Item $fx -Recurse -Force }
New-Item -ItemType Directory -Path $fx -Force | Out-Null
$pass = 0; $fail = 0
function T($name, $cond) { if ($cond) { Write-Output "PASS $name"; $script:pass++ } else { Write-Output "FAIL $name"; $script:fail++ } }

# base image
$base = Join-Path $fx 'base.png'
$code = @'
import os, warnings
warnings.filterwarnings('ignore')
from PIL import Image
p=os.environ["TV_FIX_PATH"]
im=Image.new("RGB",(16,12))
for y in range(12):
    for x in range(16):
        im.putpixel((x,y),((x*13+y*7)%256,(x*5+y*11)%256,(x*3+y*17)%256))
im.save(p,format="PNG")
print("ok")
'@
$env:TV_FIX_PATH=$base
$res = Invoke-Py -Code $code -Python $py
Assert-True ($res.Exit -eq 0) 'base fixture'

# identical
$od = Join-Path $fx 'out_same'; New-Item -ItemType Directory -Path $od -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$base,'-OutDir',$od,'-Compare',$base) -Root $root
T 'same.exit0' ($r.Exit -eq 0)
T 'same.max0' ($r.Stdout -match 'max_abs_diff=0')
T 'same.mean0' ($r.Stdout -match 'mean_abs_diff=0')
T 'same.diffpng' (Test-Path (Join-Path $od 'preview_diff.png'))
T 'same.sidepng' (Test-Path (Join-Path $od 'preview_compare.png'))

# one-pixel different
$one = Join-Path $fx 'one.png'
$code2 = @'
import os, warnings
warnings.filterwarnings('ignore')
from PIL import Image
p=os.environ["TV_SRC"]; q=os.environ["TV_DST"]
im=Image.open(p).convert("RGB")
px=im.load(); px[3,4]=(px[3,4][0]+1, px[3,4][1], px[3,4][2])
im.save(q,format="PNG")
print("ok")
'@
$env:TV_SRC=$base; $env:TV_DST=$one
$res = Invoke-Py -Code $code2 -Python $py
Assert-True ($res.Exit -eq 0) 'one fixture'
$od2 = Join-Path $fx 'out_one'; New-Item -ItemType Directory -Path $od2 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$base,'-OutDir',$od2,'-Compare',$one) -Root $root
T 'one.exit0' ($r.Exit -eq 0)
T 'one.max1' ($r.Stdout -match 'max_abs_diff=1')

# mismatched dims
$big = Join-Path $fx 'big.png'
$code3 = @'
import os, warnings
warnings.filterwarnings('ignore')
from PIL import Image
p=os.environ["TV_FIX_PATH"]
im=Image.new("RGB",(32,24))
im.save(p,format="PNG")
print("ok")
'@
$env:TV_FIX_PATH=$big
$res = Invoke-Py -Code $code3 -Python $py
$od3 = Join-Path $fx 'out_mm'; New-Item -ItemType Directory -Path $od3 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$base,'-OutDir',$od3,'-Compare',$big) -Root $root
T 'mm.exit5' ($r.Exit -eq 5)
T 'mm.mismatch' ($r.Stdout -match 'compare=mismatch')

# missing compare file -> exit 2
$r = Invoke-Viewer -CliArgs @('-Path',$base,'-Compare','C:\nope\missing.png') -Root $root
T 'cmpmissing.exit2' ($r.Exit -eq 2)

Write-Output "TOTAL_CHECKS=$($pass+$fail) FAILED=$fail"
if ($fail -gt 0) { exit 1 }
exit 0