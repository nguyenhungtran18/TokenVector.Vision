# Run viewer (PowerShell) tests. Each test_*.ps1 exits 0 on success.
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$Filter = ''
)
$ErrorActionPreference = 'Stop'
$tests = Get-ChildItem -LiteralPath (Join-Path $Root 'tests\viewer') -Filter 'test_*.ps1' -File | Sort-Object Name
if ($Filter -ne '') { $tests = $tests | Where-Object { $_.Name -like $Filter } }
$total = 0; $failed = 0
foreach ($t in $tests) {
    $total++
    Write-Output ("=== " + $t.Name + " ===")
    & powershell -NoProfile -ExecutionPolicy Bypass -File $t.FullName
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        Write-Output ("FAIL " + $t.Name + " (exit=" + $code + ")")
        $failed++
    } else {
        Write-Output ("PASS " + $t.Name)
    }
}
Write-Output ("TOTAL=" + $total + " FAILED=" + $failed)
if ($failed -ne 0) { exit 1 }
exit 0