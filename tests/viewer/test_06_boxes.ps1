. (Join-Path $PSScriptRoot '_helpers.ps1')
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$py = Find-Python
$fx = Join-Path $env:TEMP 'tv_test06'
if (Test-Path $fx) { Remove-Item $fx -Recurse -Force }
New-Item -ItemType Directory -Path $fx -Force | Out-Null
$pass = 0; $fail = 0
function T($name, $cond) { if ($cond) { Write-Output "PASS $name"; $script:pass++ } else { Write-Output "FAIL $name"; $script:fail++ } }

$src = Join-Path $fx 'src.png'
$code = @'
import os, warnings
warnings.filterwarnings('ignore')
from PIL import Image
p=os.environ["TV_FIX_PATH"]
im=Image.new("RGB",(32,24))
for y in range(24):
    for x in range(32):
        im.putpixel((x,y),((x*13+y*7)%256,(x*5+y*11)%256,(x*3+y*17)%256))
im.save(p,format="PNG")
print("ok")
'@
$env:TV_FIX_PATH=$src
$res = Invoke-Py -Code $code -Python $py
Assert-True ($res.Exit -eq 0) 'fixture'

# valid boxes JSON (class 1 -> green)
$boxes = Join-Path $fx 'boxes.json'
@'
[{"x1":4,"y1":4,"x2":12,"y2":10,"score":0.9,"class_id":1}]
'@ | Set-Content $boxes
$od = Join-Path $fx 'out_ok'; New-Item -ItemType Directory -Path $od -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od,'-Boxes',$boxes) -Root $root
T 'valid.exit0' ($r.Exit -eq 0)
Assert-File (Join-Path $od 'preview.png') 'preview.png'
# border pixel at (4,4) should be green
$code2 = @'
import os, warnings
warnings.filterwarnings('ignore')
from PIL import Image
im=Image.open(os.environ["TV_PNG"])
print("px44", im.getpixel((4,4)))
'@
$env:TV_PNG=(Join-Path $od 'preview.png')
$res2 = Invoke-Py -Code $code2 -Python $py
T 'valid.border_green' ($res2.Output -match 'px44 \(0, 255, 0, 255\)')

# class 0 -> red
$boxes2 = Join-Path $fx 'boxes2.json'
@'
[{"x1":2,"y1":2,"x2":6,"y2":6,"score":0.5,"class_id":0}]
'@ | Set-Content $boxes2
$od2 = Join-Path $fx 'out_red'; New-Item -ItemType Directory -Path $od2 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od2,'-Boxes',$boxes2) -Root $root
T 'red.exit0' ($r.Exit -eq 0)
$env:TV_PNG=(Join-Path $od2 'preview.png')
$res2 = Invoke-Py -Code $code2 -Python $py
# check (2,2) red
$code3 = @'
import os, warnings
warnings.filterwarnings('ignore')
from PIL import Image
im=Image.open(os.environ["TV_PNG"])
print("px22", im.getpixel((2,2)))
'@
$env:TV_PNG=(Join-Path $od2 'preview.png')
$res3 = Invoke-Py -Code $code3 -Python $py
T 'red.border_red' ($res3.Output -match 'px22 \(255, 0, 0, 255\)')

# OOB box (clipped) still succeeds
$boxes3 = Join-Path $fx 'boxes3.json'
@'
[{"x1":28,"y1":20,"x2":40,"y2":30,"score":0.7,"class_id":2}]
'@ | Set-Content $boxes3
$od3 = Join-Path $fx 'out_oob'; New-Item -ItemType Directory -Path $od3 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od3,'-Boxes',$boxes3) -Root $root
T 'oob.exit0' ($r.Exit -eq 0)

# invalid box (x2<x1) -> exit 6
$boxes4 = Join-Path $fx 'boxes4.json'
@'
[{"x1":10,"y1":10,"x2":5,"y2":8,"score":0.7,"class_id":1}]
'@ | Set-Content $boxes4
$od4 = Join-Path $fx 'out_bad'; New-Item -ItemType Directory -Path $od4 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od4,'-Boxes',$boxes4) -Root $root
T 'invalid.exit6' ($r.Exit -eq 6)

# CSV format
$csv = Join-Path $fx 'boxes.csv'
" x1, y1, x2, y2, score, class_id`n 1,1,5,5,0.3,3" | Set-Content $csv
$od5 = Join-Path $fx 'out_csv'; New-Item -ItemType Directory -Path $od5 -Force | Out-Null
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-OutDir',$od5,'-Boxes',$csv) -Root $root
T 'csv.exit0' ($r.Exit -eq 0)

# missing boxes file -> exit 2
$r = Invoke-Viewer -CliArgs @('-Path',$src,'-Boxes','C:\nope\missing.json') -Root $root
T 'missingboxes.exit2' ($r.Exit -eq 2)

Write-Output "TOTAL_CHECKS=$($pass+$fail) FAILED=$fail"
if ($fail -gt 0) { exit 1 }
exit 0