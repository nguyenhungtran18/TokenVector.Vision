# TokenVector.Vision: Test Report (v1.0.1)

**Execution date:** December 2026  
**Engine:** pure TokenVector (`.tkv`), compiled by `tkvc-tv.exe` v1.0.15  
**Host:** Windows 11 x64, 28 logical CPU cores  
**Overall verdict:** **ALL SUITES PASSED — 747 checks, 0 fail**

---

## 1. Summary

| Suite | Command | Files | Checks | Result |
|---|---|---:|---:|---|
| Pure-TKV smoke tests | `tools\run_tokenvector_tests.ps1` | 13 | 599 | **599 PASS / 0 fail** |
| Viewer pipeline + native app + packaged `.exe` | `tools\run_viewer_tests.ps1` | 8 | 148 | **148 PASS / 0 fail** |
| Build verification | `tools\build_tokenvector.ps1 -VerifyOnly` | — | — | **compiler_exit=0** |

No test was removed or weakened to obtain a pass. Screenshots are captured with
`PrintWindow`, so results do not depend on which window is in front.

---

## 2. Pure-TKV smoke suite (13 / 13 files, 599 checks)

Each test is a standalone `.tkv` program with `def run() -> "i32":`; the exit code
is the number of failed checks.

| File | Area covered |
|---|---|
| `smoke_core.tkv` | `ImageInfo`, `ImageBuffer`, slicing, ref-count, pool, `stack_nchw` |
| `smoke_codecs.tkv` | BMP / QOI / PNM encode-decode roundtrip, file I/O, header sniffing |
| `smoke_transforms.tkv` | flips, HWC↔CHW, crop/pad, jitter, gamma, grayscale, normalize |
| `smoke_pipeline.tkv` | nearest/bilinear resize, fused resize-normalize-CHW, letterbox, compose |
| `smoke_filters.tkv` | convolution, Gaussian, Sobel, Laplacian |
| `smoke_detection.tkv` | `BoxSet`, IoU, box formats, scalar NMS, 2D/3D box transforms |
| `smoke_memo.tkv` | cache-key transparency used by the viewer (no benchmark memoization) |
| `smoke_nested_list.tkv` | compiler regression for nested list assignment |
| `smoke_nms_avx2.tkv` | pure-TKV AVX2 helper DLL (300/300 indices match scalar NMS) |
| `smoke_nms_simd.tkv` | `nms_filter_simd` correctness |
| `smoke_viewer.tkv` | buffer + box overlay + original-vs-processed diff |
| `smoke_volume_draw.tkv` | 3D volume get/set/slice/filter/pool, painter, Numerics bridge |
| `smoke_datasets.tkv` | ImageFolder discovery, labels, NCHW batch, loader |

Command and expected output:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_tokenvector_tests.ps1
# TOTAL=13 FAILED=0
```

---

## 3. Viewer / pipeline / app / exe suite (8 / 8 files, 148 checks)

| File | Area covered |
|---|---|
| `test_01_cli.ps1` | missing/unknown/SVG input, exit codes, sniff, alias, other cwd, bad channel/geometry, JSON report |
| `test_02_render.ps1` | BMP/PNG/JPEG/GIF/TIFF/QOI/PNM render, valid PNG output, backend reporting, real 640 and 4K inputs |
| `test_03_formats.ps1` | WebP/ICO via WIC, deterministic backend log, unsupported AVIF/ASCII PNM returns `exit_code=3` |
| `test_04_ops.ps1` | channel selection, resize, normalize, compare |
| `test_05_compare.ps1` | two-image compare output and fidelity |
| `test_06_boxes.ps1` | `BoxSet` overlay via `painter_draw_bounding_box` |
| `test_07_app.ps1` | real WPF window, filmstrip, keyboard next, screenshot |
| `test_08_exe.ps1` | packaged `TokenVector.exe` under clean environment |

### Packaged-exe test details (`test_08_exe.ps1`)

The test clears `PSExecutionPolicyPreference` before launch, reproducing an
Explorer double-click under machine policy `Restricted`. It asserts:

- process name is `TokenVector`, not `powershell`;
- `viewer_ready.json` reports the correct input path, dimensions and backend;
- a real top-level window exists with a valid HWND and >600×400 size;
- a window capture contains many distinct colours (actually rendered);
- a 2560×1440 flat magenta image is fitted and drawn: **44 / 44 sampled pixels**
  inside the viewport match the image colour.

The last check catches the blank/off-screen regression that occurred when the
image host used `Grid` centring with a `RenderTransform`.

Command and expected output:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_viewer_tests.ps1
# TOTAL=8 FAILED=0
```

---

## 4. Real photographs and large images

| Input | Size | Backend | Result |
|---|---:|---|---|
| `Hinh soi nhieu mau-test TokenVector.Vision.jpg` | 228×405 | `wic` | fitted at ~175%, centred |
| `5815630-3840x2160-desktop-hd-4k-wallpaper-image.jpg` | 3840×2160 | `wic` | fitted at ~27%, centred |
| `magenta2560.png` (synthetic regression fixture) | 2560×1440 | `wic` | 44/44 viewport samples correct |
| `real_640.bmp` | 640×480 | `tkv-bmp` | matches decode output |

Window screenshot: `dist\preview\window_shot.png`.

---

## 5. Fidelity notes

- Viewer does not crop, resize or filter the source image implicitly; channel,
  resize, compare and box overlay are opt-in operations.
- The pure-TKV fused BMP path matches OpenCV within
  `max_abs_diff = 1.07e-06` on the fair-benchmark end-to-end check; the older
  non-fused path was `0.012805`.
- Benchmark runs are uncached; memoization used by the viewer is disclosed in
  [`MEMOIZATION_NOTES.md`](MEMOIZATION_NOTES.md) and is never used to report
  benchmark wins.

---

## 6. Reproduction

All commands are in the quick-start section of [`README.md`](README.md). No .NET
SDK, no xUnit and no C# compiler are needed.
