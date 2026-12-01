# TokenVector.Vision v1.0.1 — Pure TokenVector (`.tkv`) Vision Engine

[![Version](https://img.shields.io/badge/version-1.0.1-blue.svg)](RELEASE_NOTES.md)
[![Language](https://img.shields.io/badge/source-100%25%20TokenVector-6f42c1.svg)](src/tokenvector)
[![C#](https://img.shields.io/badge/C%23-0%20files-lightgrey.svg)](src/tokenvector)
[![Tests](https://img.shields.io/badge/tests-747%20checks%20%2F%200%20fail-brightgreen.svg)](TEST_REPORT.md)
[![Platform](https://img.shields.io/badge/platform-Windows%20x64-0078d4.svg)](docs/VIEWER_ACCEPTANCE.md)
[![License](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

**TokenVector.Vision** is a computer-vision and image-transformation engine written
entirely in **TokenVector (`.tkv`)**. The former C# implementation is gone: there
are **no `.cs`, `.csproj` or `.sln` files** in this repository, and the product is
built with the TokenVector compiler (`tkvc-tv.exe`).

The repository contains **22 `.tkv` modules** (≈320 functions, 18 records) covering
image buffers, codecs, resizing, normalization, fused preprocessing, filters,
edge/Canny detection, datasets/dataloaders, detection + NMS, letterbox, painting,
the Numerics bridge and 3D volumes — plus a native Windows image viewer and a
complete test suite.

---

## Quick start

Requirements: Windows 10/11 x64 and the TokenVector toolchain
(`tkvc-tv.exe` v1.0.15). No .NET SDK or runtime is required to build this project.

```powershell
cd D:\TokenVector.Vision

# 1. Compile the whole library (verify mode, no entry point needed)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -VerifyOnly

# 2. Run the pure-TKV smoke suite (13 files)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_tokenvector_tests.ps1

# 3. Run the viewer / pipeline suite (8 files)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_viewer_tests.ps1

# 4. Build and install the native viewer (icon, .exe launcher, shortcuts)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\install_tokenvector_app.ps1
```

Open an image with the installer output:

```powershell
& .\dist\app\TokenVector.exe "C:\path\to\photo.jpg"
```

You can also double-click the **TokenVector** shortcut, or drag an image onto
`TokenVector.exe`. The launcher hosts the UI in its own process (`TokenVector`,
not `powershell.exe`) and works even when the machine policy is `Restricted`.

---

## Architecture

```
src\tokenvector\
  tv\__init__.tkv            ImageInfo, ImageBuffer, VisionBufferPool, stack_nchw
  vision_codecs.tkv          BMP / QOI / PNM decode + encode, fused BMP→CHW
  vision_resize.tkv          nearest / bilinear / bicubic
  vision_fused.tkv           resize+normalize+CHW, letterbox fused operators
  vision_compose.tkv         fluent pipeline (resize/crop/flip/rotate/jitter/CHW)
  vision_normalize.tkv       ImageNet / custom mean-std, CHW + HWC
  vision_crop_transforms.tkv center/random crop, pad
  vision_geometric.tkv       horizontal/vertical flip, rotate
  vision_photometric.tkv     color jitter, gamma, grayscale
  vision_layout_transforms.tkv HWC ↔ CHW transpose
  vision_convolution2d.tkv   3×3 / 5×5 / 7×7 convolution
  vision_gaussian_blur.tkv   separable 1D Gaussian
  vision_edge_detection.tkv  Sobel / Laplacian
  vision_canny.tkv           5-stage Canny + hysteresis
  vision_letterbox.tkv       YOLO letterbox + inverse coordinates
  vision_detection.tkv       BoxSet, IoU, scalar/SIMD NMS
  vision_nms_avx2.tkv        AVX2 helper bridge (pure-TKV IL DLL)
  vision_box_transforms.tkv  2D/3D box transforms, 3D IoU
  vision_painter.tkv         boxes, lines, text, points, alpha masks
  vision_datasets.tkv        ImageFolderDataset + prefetch DataLoader
  vision_numerics_bridge.tkv NDArray view/copy bridge
  vision_volume3d.tkv        3D buffers, slices, trilinear, box filter, pool
```

Build outputs are native executables. The helper DLL
`dist\TkvAvx2Kernel.dll` is compiled from `tools\tkv_avx2_kernel.tkv`, not from C#.

### Data model

- `ImageInfo` — width, height, channels, pixel format, stride, layout, float flag.
- `ImageBuffer` — pixel storage plus origin/stride metadata; supports slicing.
- `BoxSet` — `x1,y1,x2,y2`, scores and class ids for detection.
- `Volume3DInfo` / `Volume3DBuffer` — `D×H×W×C` volumes for 3D vision.
- Layouts: `HWC`, `CHW`, `NCHW`; interpolation: nearest, bilinear, bicubic.

---

## Image viewer (native Windows app)

The repository ships a complete desktop viewer:

| Component | Path |
|---|---|
| App (WPF XAML + PowerShell, no `.cs`) | `tools\TokenVectorApp.ps1` |
| Standalone launcher | `dist\app\TokenVector.exe` |
| Installer (icon, launcher, shortcuts) | `tools\install_tokenvector_app.ps1` |
| Pipeline CLI (preview / ops) | `tools\view_image.ps1` |
| Acceptance criteria | [`docs/VIEWER_ACCEPTANCE.md`](docs/VIEWER_ACCEPTANCE.md) |
| Plan and decisions | [`IMAGE_VIEWER_PLAN.md`](IMAGE_VIEWER_PLAN.md) |

Features: menu + toolbar, folder filmstrip, fit / 1:1 / zoom / pan, RGB channel
view, compare, box overlays, slideshow, fullscreen, drag & drop, keyboard
shortcuts and recent files. The UI uses a light grey/white theme with black text.

Rendering is hybrid:

- **WIC direct** for PNG, JPEG, GIF, TIFF, ICO and other Windows codecs — instant
  open with no extra files.
- **Pure-TKV pipeline** (`tools\view_image.ps1` + `dist\tkv_viewer_ops.exe`) for
  BMP, QOI, PNM and for any operation that needs `ImageBuffer`/`BoxSet` work.

Backend selection is deterministic: each format has exactly one decoder. There
is **no PIL fallback** — an unsupported format or a failed decode returns a clear
error (`exit_code=3`) instead of silently switching backends. PIL/OpenCV are used
only by test tooling to create fixtures/references, never by the viewer.

Oversized images (including 4K) are fitted and centred; small images are scaled
up to fit the viewport. Viewer tests assert the rendered window with real pixels,
not just a log line.

---

## Benchmarks

All numbers below are **live measurements on the same machine**, produced by
`benchmarks\*.tkv` and `tools\run_fair_benchmark.ps1`. They are pure-TKV numbers,
not inherited from the removed C# engine.

| Workload | TokenVector `.tkv` | OpenCV 5.1 | TorchVision 0.29 |
|---|---:|---:|---:|
| B1: 640×480 → 224² CHW, ImageNet | **1.10–1.28 ms** | 2.01–2.09 ms | 5.68–5.90 ms |
| B2: 3840×2160 → 224² CHW | **1.82–2.01 ms** | 2.01–2.40 ms | 143–161 ms |
| B3: NMS, 1000 boxes (SIMD) | **0.84–0.94 ms** | 7.24–7.74 ms | 0.94–0.97 ms |
| B4: trilinear 128×256×256 → 64×128×128 | **23.5–24.9 ms** | — | 25.8–29.9 ms |
| B5: batch N=16 | **39.6–40.4 ms** | — | 96–117 ms |

End-to-end on a real BMP file:

| Workload | TokenVector `.tkv` | OpenCV 5.1 |
|---|---:|---:|
| 640×480 fused decode + resize + normalize | **1.30–1.74 ms** | 2.01–2.09 ms |
| 4K pipeline-only (decode outside timer) | **1.82–2.14 ms** | 2.01–2.34 ms |
| 4K fused decode + resize (from `BENCHMARK_E2E.md`) | **39.65 ms** (25.2 FPS) | 47.03 ms |

The fused BMP path reads only the source pixels needed for the target grid, which
is why 4K input stays close to the small-image cost. Output fidelity against
OpenCV: `max_abs_diff = 1.07e-06` on the fair-benchmark E2E check.

Details and caveats:

- [`BENCHMARKS.md`](BENCHMARKS.md) / [`BENCHMARKS_VI.md`](BENCHMARKS_VI.md) — full table.
- [`PURE_TKV_SIMD_RESULTS.md`](PURE_TKV_SIMD_RESULTS.md) — SIMD results.
- [`BENCHMARK_E2E.md`](BENCHMARK_E2E.md) — real-image end-to-end.
- [`BENCHMARK_LIVE_COMPETITOR.md`](BENCHMARK_LIVE_COMPETITOR.md) — latest live comparison.
- [`VISION_COMPETITORS.md`](VISION_COMPETITORS.md) — competitor mapping.

No memoization is used to inflate these numbers: the benchmark path is uncached.

---

## Testing

| Suite | Files | Checks | Result |
|---|---:|---:|---|
| Pure-TKV smoke suite (`tools\run_tokenvector_tests.ps1`) | 13 | 599 | **599 / 0 fail** |
| Viewer + app + packaged `.exe` (`tools\run_viewer_tests.ps1`) | 8 | 148 | **148 / 0 fail** |
| Build verification (`-VerifyOnly`) | — | — | **compiler_exit=0** |

The viewer suite covers CLI errors, all supported formats, ops, compare, boxes,
the real WPF window (filmstrip + keyboard), and a packaged `TokenVector.exe`
launched with a clean environment. The `.exe` test also renders a 2560×1440 flat
image and checks 44/44 sampled pixels, which catches blank/off-screen rendering.

See [`TEST_REPORT.md`](TEST_REPORT.md) / [`TEST_REPORT_VI.md`](TEST_REPORT_VI.md).

---

## NuGet packages (v1.0.1)

The packages are **content/tool packages** because the product is `.tkv` source
plus native executables; there is no managed assembly to reference.

| Package | Contents |
|---|---|
| `TokenVector.Vision` 1.0.1 | 22 `.tkv` modules, `tkv_vision.exe`, viewer ops, AVX2 helper DLL, app launcher, docs |
| `TokenVector.Vision.Benchmarks` 1.0.1 | benchmark `.tkv` sources and compiled benchmark executables |
| `TokenVector.Numerics` 1.0.1 | dependency published by the Numerics repository |

Local install:

```powershell
nuget install TokenVector.Vision -Version 1.0.1 -Source .\dist\nuget -OutputDirectory .\dist\nuget_install
```

Packages live in `dist\nuget\`. See [`RELEASE_NOTES.md`](RELEASE_NOTES.md) for the
breaking change from the old `lib/net8.0` package layout.

---

## Documentation

| Document | Purpose |
|---|---|
| [`USER_GUIDE.md`](USER_GUIDE.md) / [`USER_GUIDE_VI.md`](USER_GUIDE_VI.md) | `.tkv` API guide with working examples |
| [`RELEASE_NOTES.md`](RELEASE_NOTES.md) / [`RELEASE_NOTES_VI.md`](RELEASE_NOTES_VI.md) | v1.0.1 changes |
| [`TOKENVECTOR_SYNTAX_SPEC.md`](TOKENVECTOR_SYNTAX_SPEC.md) | language/syntax notes for this port |
| [`TOKENVECTOR_PORT_AUDIT.md`](TOKENVECTOR_PORT_AUDIT.md) | feature-by-feature parity audit |
| [`PROJECT_PURE_TKV_PLAN.md`](PROJECT_PURE_TKV_PLAN.md) | migration plan and completion status |
| [`DLL_IL_COMPARISON.md`](DLL_IL_COMPARISON.md) | historical IL comparison of helper DLLs |
| [`IMAGE_VIEWER_PLAN.md`](IMAGE_VIEWER_PLAN.md) | viewer design and decisions |
| [`docs/VIEWER_ACCEPTANCE.md`](docs/VIEWER_ACCEPTANCE.md) | viewer acceptance matrix |

---

## License

MIT License. Copyright (c) 2026 TokenVector Project Team. See [`LICENSE`](LICENSE).
