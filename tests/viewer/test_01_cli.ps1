. (Join-Path $PSScriptRoot '_helpers.ps1')
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$py = Find-Python
$pass = 0; $fail = 0
function T($name, $cond) { if ($cond) { Write-Output "PASS $name"; $script:pass++ } else { Write-Output "FAIL $name"; $script:fail++ } }

# missing file -> exit 2
$r = Invoke-Viewer -CliArgs @('-Path','C:\nope\missing_xyz.bmp') -Root $root
T 'missing.exit2' ($r.Exit -eq 2)

# unknown -> exit 3
$tmp = Join-Path $env:TEMP 'tv_cli_unknown.txt'; 'hello' | Set-Content $tmp
$r = Invoke-Viewer -CliArgs @('--path', $tmp) -Root $root
T 'unknown.exit3' ($r.Exit -eq 3)

# svg -> exit 3 unsupported
$svg = Join-Path $env:TEMP 'tv_cli.svg'; '<svg xmlns="http://www.w3.org/2000/svg"></svg>' | Set-Content $svg
$r = Invoke-Viewer -CliArgs @('-Path', $svg) -Root $root
T 'svg.exit3' ($r.Exit -eq 3)

# sniff only for bmp
$bmp = Join-Path $env:TEMP 'tv_cli.bmp'
New-FixtureImage -Format bmp -Path $bmp -W 16 -H 12 -Python $py | Out-Null
$r = Invoke-Viewer -CliArgs @('-SniffOnly','--path',$bmp) -Root $root
T 'sniff.exit0' ($r.Exit -eq 0)
T 'sniff.format' ($r.Stdout -match 'format=bmp')
T 'sniff.backend' ($r.Stdout -match 'backend=')

# --path alias works
$r = Invoke-Viewer -CliArgs @('--path',$bmp,'-SniffOnly') -Root $root
T 'alias.exit0' ($r.Exit -eq 0)

# runs from another cwd (use WorkingDirectory via manual)
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName='powershell'
$psi.Arguments="-NoProfile -ExecutionPolicy Bypass -File `"$root\tools\view_image.ps1`" -SniffOnly -Path `"$bmp`""
$psi.WorkingDirectory = $env:TEMP
$psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true; $psi.UseShellExecute=$false
$p=[System.Diagnostics.Process]::Start($psi); $p.WaitForExit()
T 'othercwd.exit0' ($p.ExitCode -eq 0)

# bad channel -> exit 4
$r = Invoke-Viewer -CliArgs @('-Path',$bmp,'-Channel','Z') -Root $root
T 'badchannel.exit4' ($r.Exit -eq 4)

# bad geometry -> exit 4
$r = Invoke-Viewer -CliArgs @('-Path',$bmp,'-Width','10') -Root $root
T 'badgeom.exit4' ($r.Exit -eq 4)

# report fields present
$r = Invoke-Viewer -CliArgs @('-Path',$bmp) -Root $root
T 'report.pass' ($r.Stdout -match '^PASS')
T 'report.input' ($r.Stdout -match 'input=')
T 'report.backend' ($r.Stdout -match 'backend=')
T 'report.exitcode' ($r.Stdout -match 'exit_code=0')

Write-Output "TOTAL_CHECKS=$($pass+$fail) FAILED=$fail"
if ($fail -gt 0) { exit 1 }
exit 0