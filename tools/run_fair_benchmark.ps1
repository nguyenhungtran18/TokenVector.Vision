# Fair benchmark harness: run all three backends SEQUENTIALLY (never in
# parallel) on the same machine, same real images, same iteration counts,
# single thread everywhere. No reference/legacy numbers are used.
param([string]$Root = (Split-Path -Parent $PSScriptRoot))

$ErrorActionPreference = 'Stop'
$py = 'C:\Users\Admin\AppData\Local\Temp\opencode\bench_env\python.exe'
$tmp = 'C:\Users\Admin\AppData\Local\Temp\opencode'

Write-Output "=== [1/4] TokenVector kernels (B1-B5) ==="
& (Join-Path $Root 'dist\competitor_comparison.exe') | Select-String -Pattern '^  B|TokenVector .tkv \(LIVE\)' | ForEach-Object { $_.Line.Trim() }

Write-Output "=== [2/4] TokenVector E2E real BMP ==="
& (Join-Path $Root 'dist\e2e_benchmark.exe') | Select-String -Pattern '^E2E' | ForEach-Object { $_.Line.Trim() }

Write-Output "=== [3/4] OpenCV 5.1 (LIVE) ==="
& $py (Join-Path $tmp 'bench_opencv.py')

Write-Output "=== [4/4] TorchVision 0.29 (LIVE) ==="
& $py (Join-Path $tmp 'bench_torch_all.py')
