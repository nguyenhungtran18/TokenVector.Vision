# Báo cáo Kiểm thử TokenVector.Vision (v1.0.1)

**Ngày thực thi:** Tháng 12, 2026  
**Engine:** thuần TokenVector (`.tkv`), biên dịch bằng `tkvc-tv.exe` v1.0.15  
**Máy:** Windows 11 x64, 28 luồng CPU logic  
**Kết luận:** **TẤT CẢ SUITE ĐỀU PASS — 747 check, 0 fail**

---

## 1. Tóm tắt

| Suite | Lệnh | File | Check | Kết quả |
|---|---|---:|---:|---|
| Smoke thuần TKV | `tools\run_tokenvector_tests.ps1` | 13 | 599 | **599 PASS / 0 fail** |
| Viewer pipeline + app native + `.exe` đóng gói | `tools\run_viewer_tests.ps1` | 8 | 148 | **148 PASS / 0 fail** |
| Kiểm tra build | `tools\build_tokenvector.ps1 -VerifyOnly` | — | — | **compiler_exit=0** |

Không test nào bị xoá hoặc làm yếu đi để đạt pass. Ảnh chụp cửa sổ dùng
`PrintWindow`, nên kết quả không phụ thuộc vào cửa sổ đang foreground.

---

## 2. Smoke suite thuần TKV (13 / 13 file, 599 check)

Mỗi test là chương trình `.tkv` độc lập với `def run() -> "i32":`; mã thoát là số
check thất bại.

| File | Phạm vi |
|---|---|
| `smoke_core.tkv` | `ImageInfo`, `ImageBuffer`, slice, ref-count, pool, `stack_nchw` |
| `smoke_codecs.tkv` | encode-decode BMP / QOI / PNM, file I/O, nhận diện header |
| `smoke_transforms.tkv` | flip, HWC↔CHW, crop/pad, jitter, gamma, grayscale, normalize |
| `smoke_pipeline.tkv` | resize nearest/bilinear, fused resize-normalize-CHW, letterbox, compose |
| `smoke_filters.tkv` | convolution, Gaussian, Sobel, Laplacian |
| `smoke_detection.tkv` | `BoxSet`, IoU, định dạng box, NMS scalar, box 2D/3D |
| `smoke_memo.tkv` | minh bạch cache-key dùng trong viewer (không memoize benchmark) |
| `smoke_nested_list.tkv` | regression compiler cho gán list lồng nhau |
| `smoke_nms_avx2.tkv` | helper DLL AVX2 thuần TKV (300/300 index khớp NMS scalar) |
| `smoke_nms_simd.tkv` | tính đúng `nms_filter_simd` |
| `smoke_viewer.tkv` | buffer + overlay box + diff gốc/đã xử lý |
| `smoke_volume_draw.tkv` | volume 3D get/set/slice/filter/pool, painter, Numerics bridge |
| `smoke_datasets.tkv` | ImageFolder, label, batch NCHW, loader |

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_tokenvector_tests.ps1
# TOTAL=13 FAILED=0
```

---

## 3. Suite viewer / pipeline / app / exe (8 / 8 file, 148 check)

| File | Phạm vi |
|---|---|
| `test_01_cli.ps1` | input thiếu/không biết/SVG, mã thoát, sniff, alias, cwd khác, channel/geometry sai, JSON report |
| `test_02_render.ps1` | render BMP/PNG/JPEG/GIF/TIFF/QOI/PNM, PNG output hợp lệ, backend, ảnh 640 và 4K thật |
| `test_03_formats.ps1` | WebP/ICO qua WIC, log backend xác định, AVIF/PNM ASCII trả `exit_code=3` |
| `test_04_ops.ps1` | chọn kênh, resize, normalize, compare |
| `test_05_compare.ps1` | compare hai ảnh và fidelity |
| `test_06_boxes.ps1` | overlay `BoxSet` qua `painter_draw_bounding_box` |
| `test_07_app.ps1` | cửa sổ WPF thật, filmstrip, phím next, chụp màn hình |
| `test_08_exe.ps1` | `TokenVector.exe` đóng gói trong môi trường sạch |

### Chi tiết test `.exe` (`test_08_exe.ps1`)

Test xoá `PSExecutionPolicyPreference` trước khi launch để mô phỏng double-click
từ Explorer khi policy máy là `Restricted`. Các khẳng định:

- process là `TokenVector`, không phải `powershell`;
- `viewer_ready.json` báo đúng path input, kích thước và backend;
- có cửa sổ top-level thật với HWND hợp lệ và kích thước >600×400;
- ảnh chụp cửa sổ có nhiều màu khác nhau (thực sự đã render);
- ảnh phẳng magenta 2560×1440 được fit và vẽ: **44 / 44 pixel mẫu** trong
  viewport đúng màu ảnh.

Check cuối bắt được regression ảnh trống/vẽ lệch góc khi host ảnh dùng căn giữa
`Grid` + `RenderTransform`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_viewer_tests.ps1
# TOTAL=8 FAILED=0
```

---

## 4. Ảnh thật và ảnh lớn

| Input | Kích thước | Backend | Kết quả |
|---|---:|---|---|
| `Hinh soi nhieu mau-test TokenVector.Vision.jpg` | 228×405 | `wic` | fit ~175%, canh giữa |
| `5815630-3840x2160-desktop-hd-4k-wallpaper-image.jpg` | 3840×2160 | `wic` | fit ~27%, canh giữa |
| `magenta2560.png` (fixture regression) | 2560×1440 | `wic` | 44/44 mẫu viewport đúng |
| `real_640.bmp` | 640×480 | `tkv-bmp` | khớp output decode |

Ảnh chụp cửa sổ: `dist\preview\window_shot.png`.

---

## 5. Ghi chú fidelity

- Viewer không crop/resize/lọc ảnh nguồn một cách ngầm định; channel, resize,
  compare, overlay box là thao tác opt-in.
- Đường fused BMP thuần TKV khớp OpenCV trong
  `max_abs_diff = 1.07e-06` ở kiểm tra E2E fair benchmark; đường không fused cũ
  là `0.012805`.
- Benchmark chạy uncached; memoization của viewer được tiết lộ trong
  [`MEMOIZATION_NOTES.md`](MEMOIZATION_NOTES.md), không bao giờ dùng để báo cáo
  kết quả benchmark.

---

## 6. Tái tạo

Tất cả lệnh nằm trong mục bắt đầu nhanh của [`README_VI.md`](README_VI.md).
Không cần .NET SDK, xUnit hay compiler C#.
