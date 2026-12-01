. (Join-Path $PSScriptRoot '_helpers.ps1')
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$py = Find-Python
$fx = Join-Path $env:TEMP 'tv_test04'
if (Test-Path $fx) { Remove-Item $fx -Recurse -Force }
New-Item -ItemType Directory -Path $fx -Force | Out-Null
$pass = 0; $fail = 0
function T($name, $cond) { if ($cond) { Write-Output "PASS $name"; $script:pass++ } else { Write-Output "FAIL $name"; $script:fail++ } }

# source fixture 16x12
$src = Join-Path $fx 'src.png'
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
$env:TV_FIX_PATH=$src
$res = Invoke-Py -Code $code -Python $py
Assert-True ($res.Exit -eq 0) 'fixture create'

# no resize keeps dims
$od = Join-Path $fx 'out_none'; New-Item -ItemType Directory -Path $od -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od) -Root $root
T 'none.exit0' ($r.Exit -eq 0)
Assert-Png (Join-Path $od 'preview.png') 16 12 $py

# resize
$od2 = Join-Path $fx 'out_res'; New-Item -ItemType Directory -Path $od2 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od2,'-Width','8','-Height','6') -Root $root
T 'resize.exit0' ($r.Exit -eq 0)
Assert-Png (Join-Path $od2 'preview.png') 8 6 $py
$log = Get-Content (Join-Path $od2 'preview.log') -Raw
T 'resize.logged' ($log -match 'resize=8x6')

# channel R
$od3 = Join-Path $fx 'out_r'; New-Item -ItemType Directory -Path $od3 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od3,'-Channel','R') -Root $root
T 'chR.exit0' ($r.Exit -eq 0)
# verify G and B are zero in preview
$code2 = @'
import os, warnings
warnings.filterwarnings('ignore')
from PIL import Image
im=Image.open(os.environ["TV_PNG"])
data=list(im.getdata())
g=[p[1] for p in data]; b=[p[2] for p in data]
print("maxG", max(g), "maxB", max(b))
'@
$env:TV_PNG=(Join-Path $od3 'preview.png')
$res2 = Invoke-Py -Code $code2 -Python $py
T 'chR.Gzero' ($res2.Output -match 'maxG 0')
T 'chR.Bzero' ($res2.Output -match 'maxB 0')

# channel G
$od4 = Join-Path $fx 'out_g'; New-Item -ItemType Directory -Path $od4 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od4,'-Channel','G') -Root $root
T 'chG.exit0' ($r.Exit -eq 0)
$env:TV_PNG=(Join-Path $od4 'preview.png')
$res2 = Invoke-Py -Code $code2 -Python $py  # maxG? need check R/B zero instead
# reuse a generic check: R and B zero
$code3 = @'
import os, warnings
warnings.filterwarnings('ignore')
from PIL import Image
im=Image.open(os.environ["TV_PNG"])
data=list(im.getdata())
r=[p[0] for p in data]; b=[p[2] for p in data]
print("maxR", max(r), "maxB", max(b))
'@
$env:TV_PNG=(Join-Path $od4 'preview.png')
$res3 = Invoke-Py -Code $code3 -Python $py
T 'chG.Rzero' ($res3.Output -match 'maxR 0')
T 'chG.Bzero' ($res3.Output -match 'maxB 0')

# channel B
$od5 = Join-Path $fx 'out_b'; New-Item -ItemType Directory -Path $od5 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od5,'-Channel','B') -Root $root
T 'chB.exit0' ($r.Exit -eq 0)
$env:TV_PNG=(Join-Path $od5 'preview.png')
$res3 = Invoke-Py -Code $code3 -Python $py
T 'chB.Rzero' ($res3.Output -match 'maxR 0')
$code4 = @'
import os, warnings
warnings.filterwarnings('ignore')
from PIL import Image
im=Image.open(os.environ["TV_PNG"])
data=list(im.getdata())
g=[p[1] for p in data]
print("maxG", max(g))
'@
$env:TV_PNG=(Join-Path $od5 'preview.png')
$res4 = Invoke-Py -Code $code4 -Python $py
T 'chB.Gzero' ($res4.Output -match 'maxG 0')

# channel all keeps data (not all zero)
$od6 = Join-Path $fx 'out_all'; New-Item -ItemType Directory -Path $od6 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od6,'-Channel','all') -Root $root
T 'chAll.exit0' ($r.Exit -eq 0)
$env:TV_PNG=(Join-Path $od6 'preview.png')
$res4 = Invoke-Py -Code $code4 -Python $py
T 'chAll.nonzeros' (-not ($res4.Output -match 'maxG 0'))

Write-Output "TOTAL_CHECKS=$($pass+$fail) FAILED=$fail"
if ($fail -gt 0) { exit 1 }
exit 0