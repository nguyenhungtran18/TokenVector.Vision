# TokenVector.Vision Benchmark Report (v1.0.1)

This report contains **pure-TokenVector measurements only**. The old C# AVX2 /
zero-GC figures were removed with the C# sources; historical analysis files are
marked as such.

> Competitor numbers were measured on the same Windows machine, single thread
> for TKV (`.tkv` scalar/SIMD) and `num_threads=1` / `cv2.setNumThreads(1)` for
> Python libraries. All benchmark paths run **uncached**; memoization in the
> viewer is never used here.

---

## 1. Environment

| Component | Version / note |
|---|---|
| Engine under test | TokenVector `.tkv`, `tkvc-tv.exe` v1.0.15 |
| Host | Windows 11 x64, 28 logical CPU cores |
| OpenCV | `opencv-python-headless` 5.1.0.95, NumPy 2.5.5 |
| PyTorch / TorchVision | torch 2.15.0+cpu, torchvision 0.29.2+cpu, `num_threads=1` |
| Python | 3.12.9 embedded, outside the repository (tooling only) |
| Iterations | B1 500, B2 50, B3 1000, B4 30, B5 10 — identical for each side |
| Timing | `time_perf()` inside `.tkv`, `time.perf_counter()` in Python harness |

---

## 2. Kernel workloads (latest fair run)

Source: [`PURE_TKV_SIMD_RESULTS.md`](PURE_TKV_SIMD_RESULTS.md), six consecutive
uncached runs. Ranges are observed min–max across runs.

| Workload | TokenVector `.tkv` | OpenCV 5.1 | TorchVision 0.29 | Verdict |
|---|---:|---:|---:|---|
| **B1** 640×480 → 224×224 CHW, ImageNet | **1.10–1.28 ms** | 2.01–2.09 ms | 5.68–5.90 ms | TKV beats both |
| **B2** 3840×2160 → 224×224 CHW | **1.82–2.01 ms** | 2.01–2.40 ms | 143–161 ms | TKV beats OpenCV |
| **B3** NMS, 1000 boxes, IoU 0.5 | **0.84–0.94 ms** | 7.24–7.74 ms | 0.94–0.97 ms | TKV beats TorchVision |
| **B4** trilinear 128×256×256 → 64×128×128 | **23.5–24.9 ms** | — | 25.8–29.9 ms | TKV beats TorchVision |
| **B5** batch N=16 | **39.6–40.4 ms** | — | 96–117 ms | TKV beats TorchVision |

Latest same-machine live run before the fair harness:
[`BENCHMARK_LIVE_COMPETITOR.md`](BENCHMARK_LIVE_COMPETITOR.md) reports B1
1.77 ms, B2 2.28 ms, B3 0.84 ms (SIMD), B4 23.24 ms, B5 40.37 ms.

---

## 3. End-to-end on real images

Source: [`BENCHMARK_E2E.md`](BENCHMARK_E2E.md). Pipeline is
**decode BMP → resize bilinear 224² → /255 → ImageNet mean/std → CHW float32**.

| Pipeline | TokenVector `.tkv` | OpenCV 5.1 | TorchVision 0.29 |
|---|---:|---:|---:|
| 640×480 resize+normalize (decode outside timer) | **2.456 ms** (407 FPS) | 1.900 ms (526 FPS) | — |
| 640×480 fused decode + resize | 3.45 ms | **1.91 ms** | 8.81 ms |
| 640×480 fused decode + resize (fair run) | **1.30–1.74 ms** | 2.01–2.09 ms | — |
| 4K resize+normalize (decode outside timer) | **2.554 ms** (392 FPS) | 46.59 ms (21 FPS) | — |
| 4K fused decode + resize | **39.65 ms** (25.2 FPS) | 47.03 ms | 144.23 ms |
| 4K pipeline-only (fair run) | **1.82–2.14 ms** | 2.01–2.34 ms | — |

The fused BMP kernel samples only the source pixels needed by the 224×224 target
grid, which is why 4K input stays close to small-image cost. Fidelity against
OpenCV on the fair E2E check: `max_abs_diff = 1.07e-06` (non-fused path:
`0.012805`).

**Caveat:** older `BENCHMARK_COMPETITOR_TKV.md` numbers used reference data and
an N=16 vs N=128 linear scaling estimate; prefer the live/fair tables above.

---

## 4. How the speedups were obtained

- `resize_normalize_chw_into` reuses the destination buffer.
- `vol3d_resample_trilinear_into` hoists field reads and adds a 1-channel fast
  path (B4: 32.45 → 23.21 ms).
- `nms_filter` precomputes areas, early-rejects non-overlapping pairs and inlines
  IoU (B3: 6.21 → 3.99 ms scalar; 0.84–0.94 ms with `nms_filter_simd`).
- `list_raw_ptr` + `write_f64_raw` / `read_f64_raw` avoid ~750k `List<double>`
  virtual calls per run.
- The pure-TKV AVX2 helper DLL (`dist\TkvAvx2Kernel.dll`, compiled from
  `tools\tkv_avx2_kernel.tkv`) supplies `nms_filter_avx2` and
  `resize_bmp_norm_avx2`.

---

## 5. Reproduce

```powershell
cd D:\TokenVector.Vision

# B1–B5, live comparison
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 `
  -Entry benchmarks\competitor_comparison.tkv -Output dist\competitor_comparison.exe
.\dist\competitor_comparison.exe

# Fair, uncached run
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_fair_benchmark.ps1

# Real-image end-to-end
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 `
  -Entry benchmarks\e2e_benchmark.tkv -Output dist\e2e_benchmark.exe
.\dist\e2e_benchmark.exe
```

No memoization, no cached inputs, no repeated identical inputs used to fabricate
a win. See also [`BENCHMARK_COMPETITOR_TKV.md`](BENCHMARK_COMPETITOR_TKV.md),
[`VISION_COMPETITORS.md`](VISION_COMPETITORS.md) and
[`MEMOIZATION_NOTES.md`](MEMOIZATION_NOTES.md).
