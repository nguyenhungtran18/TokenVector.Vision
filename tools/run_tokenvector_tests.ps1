# Compile and run every .tkv smoke test against the full TokenVector port.
# Each test is a standalone program with `def run() -> "i32":`; its exit code
# is the number of failed checks (0 = all passed).
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_tokenvector_tests.ps1

param(
    [string]$Compiler = 'D:\TokenVector\Release\dist\tkvc-tv.exe',
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$Filter = ''
)

$ErrorActionPreference = 'Stop'
$buildScript = Join-Path $PSScriptRoot 'build_tokenvector.ps1'
$tests = Get-ChildItem -LiteralPath (Join-Path $Root 'tests\tkv') -Filter '*.tkv' -File | Sort-Object Name
if ($Filter -ne '') { $tests = $tests | Where-Object { $_.Name -like $Filter } }

$total = 0
$failed = 0
foreach ($t in $tests) {
    $total++
    $rel = 'tests\tkv\' + $t.Name
    $exeName = 'dist\tkv_test_' + $t.BaseName + '.exe'
    Write-Output ("=== " + $t.Name + " ===")
    & $buildScript -Compiler $Compiler -Root $Root -Entry $rel -Output $exeName | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Output ("FAIL " + $t.Name + " (compile)")
        $failed++
        continue
    }
    $exePath = Join-Path $Root $exeName
    & $exePath
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        Write-Output ("FAIL " + $t.Name + " (run, exit=" + $code + ")")
        $failed++
    } else {
        Write-Output ("PASS " + $t.Name)
    }
}
Write-Output ("TOTAL=" + $total + " FAILED=" + $failed)
if ($failed -ne 0) { exit 1 }
exit 0
