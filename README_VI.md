# TokenVector.Vision v1.0.1 — Engine Thị giác thuần TokenVector (`.tkv`)

[![Version](https://img.shields.io/badge/version-1.0.1-blue.svg)](RELEASE_NOTES_VI.md)
[![Language](https://img.shields.io/badge/source-100%25%20TokenVector-6f42c1.svg)](src/tokenvector)
[![C#](https://img.shields.io/badge/C%23-0%20file-lightgrey.svg)](src/tokenvector)
[![Tests](https://img.shields.io/badge/tests-747%20check%20%2F%200%20fail-brightgreen.svg)](TEST_REPORT_VI.md)
[![Platform](https://img.shields.io/badge/platform-Windows%20x64-0078d4.svg)](docs/VIEWER_ACCEPTANCE.md)
[![License](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

**TokenVector.Vision** là engine thị giác máy tính và biến đổi ảnh, được viết
**hoàn toàn bằng TokenVector (`.tkv`)**. Bản C# cũ đã được loại bỏ: repository
**không còn file `.cs`, `.csproj` hay `.sln`**, sản phẩm được biên dịch bằng
compiler TokenVector (`tkvc-tv.exe`).

Repo gồm **22 module `.tkv`** (khoảng 320 hàm, 18 record): buffer ảnh, codec,
resize, normalize, fused preprocessing, filter, edge/Canny, dataset/dataloader,
detection + NMS, letterbox, painter, cầu nối Numerics và volume 3D — kèm ứng dụng
xem ảnh native trên Windows và bộ test đầy đủ.

---

## Bắt đầu nhanh

Yêu cầu: Windows 10/11 x64 và toolchain TokenVector (`tkvc-tv.exe` v1.0.15).
Không cần .NET SDK hay runtime để build dự án này.

```powershell
cd D:\TokenVector.Vision

# 1. Biên dịch toàn bộ thư viện (verify, không cần entry point)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -VerifyOnly

# 2. Chạy smoke suite thuần TKV (13 file)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_tokenvector_tests.ps1

# 3. Chạy suite viewer / pipeline (8 file)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_viewer_tests.ps1

# 4. Build và cài ứng dụng xem ảnh (icon, launcher .exe, shortcut)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\install_tokenvector_app.ps1
```

Mở ảnh bằng launcher:

```powershell
& .\dist\app\TokenVector.exe "C:\duong\dan\anh.jpg"
```

Có thể nhấp đúp shortcut **TokenVector**, hoặc kéo ảnh thả vào
`TokenVector.exe`. Launcher chạy UI ngay trong tiến trình của nó (tên
`TokenVector`, không phải `powershell.exe`) và hoạt động cả khi ExecutionPolicy
của máy là `Restricted`.

---

## Kiến trúc

```
src\tokenvector\
  tv\__init__.tkv            ImageInfo, ImageBuffer, VisionBufferPool, stack_nchw
  vision_codecs.tkv          decode/encode BMP / QOI / PNM, fused BMP→CHW
  vision_resize.tkv          nearest / bilinear / bicubic
  vision_fused.tkv           resize+normalize+CHW, letterbox fused
  vision_compose.tkv         pipeline (resize/crop/flip/rotate/jitter/CHW)
  vision_normalize.tkv       ImageNet / mean-std tùy chỉnh, CHW + HWC
  vision_crop_transforms.tkv center/random crop, pad
  vision_geometric.tkv       flip ngang/dọc, rotate
  vision_photometric.tkv     color jitter, gamma, grayscale
  vision_layout_transforms.tkv chuyển HWC ↔ CHW
  vision_convolution2d.tkv   convolution 3×3 / 5×5 / 7×7
  vision_gaussian_blur.tkv   Gaussian 1D tách rời
  vision_edge_detection.tkv  Sobel / Laplacian
  vision_canny.tkv           Canny 5 bước + hysteresis
  vision_letterbox.tkv       letterbox YOLO + tọa độ nghịch đảo
  vision_detection.tkv       BoxSet, IoU, NMS scalar/SIMD
  vision_nms_avx2.tkv        cầu nối AVX2 (DLL IL thuần TKV)
  vision_box_transforms.tkv  box 2D/3D, IoU 3D
  vision_painter.tkv         box, line, text, point, alpha mask
  vision_datasets.tkv        ImageFolderDataset + DataLoader prefetch
  vision_numerics_bridge.tkv cầu nối NDArray view/copy
  vision_volume3d.tkv        volume 3D, slice, trilinear, box filter, pool
```

Build tạo ra executable native. Helper DLL `dist\TkvAvx2Kernel.dll` được biên
dịch từ `tools\tkv_avx2_kernel.tkv`, không phải từ C#.

### Mô hình dữ liệu

- `ImageInfo` — width, height, channels, pixel format, stride, layout, cờ float.
- `ImageBuffer` — vùng nhớ pixel kèm origin/stride; hỗ trợ slice.
- `BoxSet` — `x1,y1,x2,y2`, score và class id cho detection.
- `Volume3DInfo` / `Volume3DBuffer` — volume `D×H×W×C` cho thị giác 3D.
- Layout: `HWC`, `CHW`, `NCHW`; nội suy: nearest, bilinear, bicubic.

---

## Ứng dụng xem ảnh (native Windows)

| Thành phần | Đường dẫn |
|---|---|
| App (WPF XAML + PowerShell, không `.cs`) | `tools\TokenVectorApp.ps1` |
| Launcher độc lập | `dist\app\TokenVector.exe` |
| Installer (icon, launcher, shortcut) | `tools\install_tokenvector_app.ps1` |
| CLI pipeline (preview / ops) | `tools\view_image.ps1` |
| Tiêu chí nghiệm thu | [`docs/VIEWER_ACCEPTANCE.md`](docs/VIEWER_ACCEPTANCE.md) |
| Kế hoạch và quyết định | [`IMAGE_VIEWER_PLAN.md`](IMAGE_VIEWER_PLAN.md) |

Tính năng: menu + toolbar, filmstrip theo thư mục, fit / 1:1 / zoom / pan, xem
kênh RGB, compare, overlay box, slideshow, fullscreen, kéo thả, phím tắt và
danh sách ảnh gần đây. Giao diện nền xám nhạt/trắng, chữ đen.

Render theo cơ chế hybrid:

- **WIC trực tiếp** cho PNG, JPEG, GIF, TIFF, ICO và codec Windows khác — mở
  tức thì, không cần file phụ.
- **Pipeline thuần TKV** (`tools\view_image.ps1` + `dist\tkv_viewer_ops.exe`) cho
  BMP, QOI, PNM và mọi thao tác cần `ImageBuffer`/`BoxSet`.

Backend được chọn xác định: mỗi định dạng chỉ có **một** decoder. **Không có
fallback PIL** — định dạng không hỗ trợ hoặc decode lỗi sẽ trả lỗi rõ
(`exit_code=3`), không âm thầm đổi backend. PIL/OpenCV chỉ dùng trong tooling
test để tạo fixture/reference, không bao giờ nằm trong viewer.

Ảnh lớn hơn cửa sổ (kể cả 4K) được fit và canh giữa; ảnh nhỏ được phóng to vừa
khung. Test viewer kiểm tra pixel thật trên cửa sổ render, không chỉ log.

---

## Benchmark

Toàn bộ số dưới đây là **đo LIVE trên cùng máy**, do `benchmarks\*.tkv` và
`tools\run_fair_benchmark.ps1` tạo ra. Đây là số thuần TKV, không mượn từ engine
C# đã xoá.

| Workload | TokenVector `.tkv` | OpenCV 5.1 | TorchVision 0.29 |
|---|---:|---:|---:|
| B1: 640×480 → 224² CHW, ImageNet | **1,10–1,28 ms** | 2,01–2,09 ms | 5,68–5,90 ms |
| B2: 3840×2160 → 224² CHW | **1,82–2,01 ms** | 2,01–2,40 ms | 143–161 ms |
| B3: NMS, 1000 box (SIMD) | **0,84–0,94 ms** | 7,24–7,74 ms | 0,94–0,97 ms |
| B4: trilinear 128×256×256 → 64×128×128 | **23,5–24,9 ms** | — | 25,8–29,9 ms |
| B5: batch N=16 | **39,6–40,4 ms** | — | 96–117 ms |

End-to-end trên file BMP thật:

| Workload | TokenVector `.tkv` | OpenCV 5.1 |
|---|---:|---:|
| 640×480 fused decode + resize + normalize | **1,30–1,74 ms** | 2,01–2,09 ms |
| 4K pipeline-only (decode ngoài timer) | **1,82–2,14 ms** | 2,01–2,34 ms |
| 4K fused decode + resize (`BENCHMARK_E2E.md`) | **39,65 ms** (25,2 FPS) | 47,03 ms |

Đường fused BMP chỉ đọc các pixel nguồn cần cho lưới đích, nên input 4K vẫn gần
chi phí ảnh nhỏ. Sai lệch so với OpenCV: `max_abs_diff = 1,07e-06` ở kiểm tra
E2E của fair benchmark.

Chi tiết và lưu ý:

- [`BENCHMARKS.md`](BENCHMARKS.md) / [`BENCHMARKS_VI.md`](BENCHMARKS_VI.md) — bảng đầy đủ.
- [`PURE_TKV_SIMD_RESULTS.md`](PURE_TKV_SIMD_RESULTS.md) — kết quả SIMD.
- [`BENCHMARK_E2E.md`](BENCHMARK_E2E.md) — end-to-end ảnh thật.
- [`BENCHMARK_LIVE_COMPETITOR.md`](BENCHMARK_LIVE_COMPETITOR.md) — so sánh LIVE mới nhất.
- [`VISION_COMPETITORS.md`](VISION_COMPETITORS.md) — ánh xạ đối thủ.

Không dùng memoization để làm đẹp số: đường benchmark chạy uncached.

---

## Kiểm thử

| Suite | File | Check | Kết quả |
|---|---:|---:|---|
| Smoke thuần TKV (`tools\run_tokenvector_tests.ps1`) | 13 | 599 | **599 / 0 fail** |
| Viewer + app + `.exe` đóng gói (`tools\run_viewer_tests.ps1`) | 8 | 148 | **148 / 0 fail** |
| Build verification (`-VerifyOnly`) | — | — | **compiler_exit=0** |

Suite viewer bao gồm lỗi CLI, mọi định dạng hỗ trợ, ops, compare, boxes, cửa sổ
WPF thật (filmstrip + bàn phím), và `TokenVector.exe` đóng gói chạy với môi
trường sạch. Test `.exe` còn render ảnh phẳng 2560×1440 và kiểm 44/44 pixel mẫu,
bắt được lỗi cửa sổ trống hoặc ảnh vẽ lệch góc.

Xem [`TEST_REPORT.md`](TEST_REPORT.md) / [`TEST_REPORT_VI.md`](TEST_REPORT_VI.md).

---

## Gói NuGet (v1.0.1)

Đây là **content/tool package** vì sản phẩm là source `.tkv` + executable native;
không còn managed assembly để tham chiếu.

| Gói | Nội dung |
|---|---|
| `TokenVector.Vision` 1.0.1 | 22 module `.tkv`, `tkv_vision.exe`, viewer ops, helper DLL AVX2, app launcher, docs |
| `TokenVector.Vision.Benchmarks` 1.0.1 | source benchmark `.tkv` và executable benchmark |
| `TokenVector.Numerics` 1.0.1 | dependency do repo Numerics phát hành |

Cài cục bộ:

```powershell
nuget install TokenVector.Vision -Version 1.0.1 -Source .\dist\nuget -OutputDirectory .\dist\nuget_install
```

Gói nằm trong `dist\nuget\`. Xem [`RELEASE_NOTES_VI.md`](RELEASE_NOTES_VI.md) cho
breaking change so với layout `lib/net8.0` cũ.

---

## Tài liệu

| Tài liệu | Mục đích |
|---|---|
| [`USER_GUIDE.md`](USER_GUIDE.md) / [`USER_GUIDE_VI.md`](USER_GUIDE_VI.md) | Hướng dẫn API `.tkv` kèm ví dụ chạy được |
| [`RELEASE_NOTES.md`](RELEASE_NOTES.md) / [`RELEASE_NOTES_VI.md`](RELEASE_NOTES_VI.md) | Thay đổi v1.0.1 |
| [`TOKENVECTOR_SYNTAX_SPEC.md`](TOKENVECTOR_SYNTAX_SPEC.md) | Ghi chú ngôn ngữ/cú pháp cho bản port |
| [`TOKENVECTOR_PORT_AUDIT.md`](TOKENVECTOR_PORT_AUDIT.md) | Audit đối chiếu tính năng |
| [`PROJECT_PURE_TKV_PLAN.md`](PROJECT_PURE_TKV_PLAN.md) | Kế hoạch chuyển đổi và trạng thái |
| [`DLL_IL_COMPARISON.md`](DLL_IL_COMPARISON.md) | So sánh IL lịch sử của helper DLL |
| [`IMAGE_VIEWER_PLAN.md`](IMAGE_VIEWER_PLAN.md) | Thiết kế và quyết định viewer |
| [`docs/VIEWER_ACCEPTANCE.md`](docs/VIEWER_ACCEPTANCE.md) | Ma trận nghiệm thu viewer |

---

## Giấy phép

MIT License. Copyright (c) 2026 TokenVector Project Team. Xem [`LICENSE`](LICENSE).
