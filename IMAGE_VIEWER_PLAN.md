# Kế hoạch: trình xem ảnh trong TokenVector.Vision

Ngày lập: 2026-12-01. Thực hiện: **2026-12-02 (mai)**.

## Mục tiêu
Có cách xem ảnh trực tiếp trong repo mà không cần mở công cụ ngoài thủ công.
Trạng thái: **đã triển khai**.
- Pipeline/tooling: `tools\view_image.ps1` (MVP, 2026-12-02).
- Ứng dụng desktop hoàn chỉnh: `tools\TokenVectorApp.ps1` (WPF, 2026-12-02) —
  cửa sổ Windows thật, có menu/toolbar/filmstrip/slideshow/fullscreen.
- Vẫn có `vision_painter.tkv` (vẽ lên `ImageBuffer`) và `vision_codecs.tkv`
  (decode/encode BMP/QOI/PNM) làm nền.

Bước làm mẫu ban đầu: `dist\preview\preview_real_640.html` +
`preview_real_640.png` là output phụ của tooling (tạo ảnh mẫu), không phải backend của viewer.
browser của OpenCode. (Đã dời khỏi root repo.)

**Mở rộng yêu cầu (2026-12-01):** viewer phải mở được **tất cả định dạng ảnh
thông dụng**, không chỉ BMP/QOI/PNM — xem mục "Định dạng ảnh" bên dưới.

## Phạm vi ngày mai (MVP)
1. Script `tools\view_image.ps1`
   - Input: **bất kỳ định dạng ảnh thông dụng** (xem bảng định dạng bên dưới), hoặc output JSON của benchmark.
  - Gửi TKV để decode/encode sang định dạng browser hiểu được (PNG qua tooling độc lập).
     hoặc PPM→PNG trong bước tooling), ghi file preview vào `dist\preview\`.
   - Sinh `preview.html` trong cùng thư mục và mở bằng browser tool / trình
     duyệt mặc định.
   - Tham số: `--path`, `--width`, `--height`, `--channel all|R|G|B`,
     `--compare <file2>`, `--boxes <json>`.
2. Python/PIL/OpenCV chỉ là tooling độc lập trong `tools\` để tạo fixture/reference; viewer không gọi và không fallback sang các backend này.
   `bench_env` hiện có). Source sản phẩm vẫn thuần `.tkv`.
3. Tận dụng API có sẵn:
   - `codec_decode_file_new`, `codec_decode_file` → `ImageBuffer`
   - `codec_encode_to_file` / `codec_encode_to_bytes` → ghi ảnh
   - `vision_painter.tkv` → vẽ bounding box/lên đề lên ảnh trước khi preview
   - `vision_normalize.tkv` → xem ảnh đã normalize (tuỳ chọn)

## Ứng dụng Windows hoàn chỉnh (WPF, 2026-12-02)

Đây là giao diện chính người dùng mở — **cửa sổ Windows thật**, không qua web.

| Thành phần | Đường dẫn |
|---|---|
| App | `tools\TokenVectorApp.ps1` (WPF XAML + PowerShell, không `.cs`) |
| Launcher `.exe` | `dist\app\TokenVector.exe` — **chạy thẳng, không cần PowerShell** |
| Launcher `.cmd` | `TokenVector.cmd` (fallback) |
| Icon | `dist\app\tokenvector.ico` / `.png` |
| Shortcut | Desktop + Start Menu (`TokenVector.lnk`) |
| Cài đặt | `tools\install_tokenvector_app.ps1` |

Chạy trực tiếp: nhấp đôi `dist\app\TokenVector.exe` (hoặc shortcut
`TokenVector` ở Desktop / Start Menu), hoặc kéo-thả ảnh lên `.exe`.
Process hiện ra là **`TokenVector`**, không còn cửa sổ `powershell.exe`:
launcher nạp engine PowerShell trong tiến trình của chính nó và chạy app WPF.
Truyền file: `TokenVector.exe "D:\anh.jpg"`.

Tính năng:
- Menu **File/View/Tools/Help** + toolbar; filmstrip thumbnail theo thư mục.
- Fit / 1:1 / zoom (con lăn, `+`/`-`) / pan (kéo chuột), scale chất lượng cao.
- Kênh **all/R/G/B**, **Compare…**, **Boxes…**, **Slideshow** (Space),
  **Fullscreen** (F11), **filmstrip** (Ctrl+B).
- Phím tắt: `Ctrl+O`, `←/→` next/prev, `0` fit, `1` actual, `F11`, `Esc`.
- Kéo-thả file ảnh vào cửa sổ; mở thư mục; recent files.
- Thông tin overlay: tên, `WxH`, backend, channel; status bar: đường dẫn + zoom %.

Backend: định dạng phổ biến dùng WIC trực tiếp cho mở tức thì; BMP/QOI/PNM
hoặc khi có thao tác (channel/resize/compare/boxes) đi qua pipeline thuần TKV
(`tools\view_image.ps1` + `dist\tkv_viewer_ops.exe`) để giữ fidelity.

Ảnh lớn hơn cửa sổ (kể cả 4K) được fit thu nhỏ và canh giữa bằng
`ScaleTransform` gốc `(0,0)` + `TranslateTransform` tính từ kích thước viewport
(không dựa vào căn giữa của `Grid`, vốn cắt ảnh lớn). Ảnh nhỏ vẫn phóng to vừa
khung như trước.

## Tính năng mong muốn (ưu tiên theo thứ tự)
- [x] Mở được mọi định dạng ảnh thông dụng (BMP/JPEG/PNG/GIF/TIFF/WebP/AVIF/HEIC…).
- [x] Xem ảnh đơn + thông tin kích thước/format/layout.
- [x] Zoom/pan, xem từng kênh R/G/B.
- [x] So sánh 2 ảnh (side-by-side + diff tuyệt đối, max/mean diff).
- [x] Overlay bounding box từ `BoxSet` (`nms_filter` output) lên ảnh.
- [ ] Xem kết quả pipeline: ảnh gốc vs fused resize vs normalize CHW (ngoài MVP).
- [x] Điều hướng thư mục ảnh (next/prev + filmstrip).


## Định dạng ảnh: mở được tất cả

Nguyên tắc: **sản phẩm vẫn thuần `.tkv`; decoder bộ sung nằm ở `tools\`**.
Xem ảnh là công cụ (tooling), không phải engine, nên được phép dùng decoder nền tảng.

### Chuỗi decoder (ưu tiên theo thứ tự)
1. **Pure TKV** (`vision_codecs.tkv`): BMP, QOI, PNM/PPM/PGM/PBM — giữ nguyên
   đường decode của thư viện, dùng khi muốn kiểm chứng fidelity.
2. **Windows WIC** (P/Invoke/COM trong `tools\`, không đưa vào sản phẩm): JPEG,
   PNG, TIFF, GIF, ICO, WebP, AVIF/HEIF (tuỳ extension cài đặt), JPEG XR, RAW
   (tuỳ codec). Đây là nền tảng giống Windows Photos/IrfanView dùng.
3. **Không dùng PIL/OpenCV làm decoder dự phòng.** Định dạng ngoài TKV/WIC trả lỗi rõ.
   định dạng WIC không hỗ trợ (QOI, AVIF tuỳ bản, PNM đặc thù) và để tạo PNG
   preview cho browser.

### Bảng định dạng mục tiêu
| Nhóm | Định dạng | Backend |
|---|---|---|
| TKV native | BMP (24/32bpp), QOI, PNM/PPM/PGM/PBM | `vision_codecs.tkv` |
| Phổ biến | JPEG, PNG, GIF, TIFF, ICO, WebP | Windows WIC (backend duy nhất) |
| Hiện đại | AVIF, HEIC/HEIF, JPEG XL, JPEG XR | không hỗ trợ, `exit_code=3` |
| Ảnh kỹ thuật | PGM/PBM floats, OpenEXR, HDR, TGA, PSD | không hỗ trợ, `exit_code=3` |
| Lung tung | ảnh trong ZIP/CBZ, SVG, PDF | **không** trong MVP; ghi rõ unsupported |

### Yêu cầu với tool
- Mọi backend phải trả về cùng một `định dạng trung gian`: RGB24/RGBA32
  `ImageBuffer` (hoặc `list[f64]` HWC) rồi mới render preview.
- Ghi rõ backend xác định vào log (`--verbose`); lỗi thì báo lỗi, không fallback.
- Nếu không decode được: in danh sách định dạng hỗ trợ và thoát mã nonzero,
  không crash.
- Thêm test `tests\tkv\smoke_viewer_formats.tkv` / script kiểm tra với ít nhất
  1 file mỗi nhóm; so sánh với PIL reference (`max_abs_diff`) cho BMP/QOI/PNM.

## Ưu thế cạnh tranh đề xuất (quan điểm của tôi)

Không cạnh tranh ở "số định dạng" hay bộ edit ảnh — IrfanView/XnView/FastStone
đã làm rất tốt. Ưu thế của repo này là **viewer là bàn điều khiển debug cho pipeline
vision**, không phải trình xem ảnh đa dụng:

1. **Xem được dữ liệu nội bộ, không chỉ file ảnh**: `ImageBuffer` (HWC/CHW/NCHW,
   f64/f32), `BoxSet`, `Volume3D` slice; hiện thị dtype/layout/stride/ref_count.
   Đối thủ chỉ mở file.
2. **So sánh pipeline trước/sau**: ảnh gốc ↔ fused decode+resize ↔ normalize CHW
   ↔ overlay box từ `nms_filter`, side-by-side + diff `max/mean_abs_diff` + heatmap.
3. **HUD benchmark LIVE ngay trên ảnh**: khi mở ảnh, chạy B1–B5/E2E uncached và
   hiện ms + FPS + tỉ lệ so với OpenCV/TorchVision (cùng máy, cùng input).
4. **Raw-memory fast path**: đọc file P/Invoke (`0,52 ms` so với `1,21 ms` của
   `ReadAllBytes`), raw pointer vào backing `List<double>`; mở ảnh 4K nhanh.
5. **Frame-sequence workflow**: next/prev frame, flicker A/B, diff theo thời gian
   — phù hợp pipeline video/thử nghiệm tối ưu kernel.
6. **Pure TKV + compiler tự sửa**: mọi thay đổi kernel/builtin có thể biên dịch lại
   và đo lại ngay trong viewer; không phụ thuộc helper C#.

Ưu tiên làm mai: **(2) + (3) + overlay box** — đó là thứ không trình xem ảnh nào có.
Định dạng chỉ cần ngang bằng (đã có WIC), không cần hơn.

### Thêm trục AI (đề xuất của người dùng, 2026-12-01)

Viewer không chỉ để xem — nó là **bàn chuẩn bị dữ liệu và đánh giá chất lượng cho AI**,
rồi làm bước đệm tích hợp xử lý ảnh camera:

1. **Phục vụ train AI**
   - Viewer hiển thị/kiểm chứng đúng pipeline tiền xử lý: resize, normalize
     ImageNet, CHW/NCHW, letterbox, augment — cùng code với `vision_datasets.tkv`,
     `vision_fused.tkv`, `vision_normalize.tkv`.
   - Xuất tensor ra file nhị phân/`.npy`-like cho training (kèm shape/dtype/label/box)
     để train không bị lệch giữa lúc xem và lúc huấn luyện.
   - Dataset inspector: class/label, `BoxSet`, seed shuffle, batch preview,
     phát hiện sample lỗi (ảnh đen, box ngoài ảnh, nhãn sai).
2. **AI nâng chất lượng ảnh**
   - So sánh trước/sau các tác vụ AI: super-resolution, denoise, deblur,
     inpainting, colorization; hiện PSNR/SSIM/perceptual diff ngay trên viewer.
   - Gọi model qua ONNX Runtime (tooling) hoặc port dần sang TKV; kết quả phải
     đi chung `ImageBuffer` để đo tốc độ/độ đúng như kernel khác.
   - Lưu cặp before/after + metric thành bộ kiểm chứng cho từng phiên bản model.
3. **Xử lý tốc độ cao → bước đệm camera**
   - Pipeline frame liên tục (camera/file/video) với raw/zero-copy, ring buffer,
     đo latency end-to-end và HUD FPS/ms; mục tiêu ngân sách khung hình (ví dụ
     16,7 ms @60 FPS) trước khi tích hợp camera thật.
   - Tận dụng các kernel đã thắng benchmark (B1–B5, E2E fused) làm nền tảng.
   - Timeline CPU/kernel + log thông số máy để theo dõi jitter/nhiệt khi chạy dài.

Thứ tự đề xuất: MVP xem ảnh (ngày mai) → (1) dataset/tensor export →
(3) pipeline camera tốc độ cao → (2) AI enhance khi có model. Không tự ý thêm
model AI vào sản phẩm `.tkv` khi chưa có yêu cầu/model cụ thể.

## Cơ sở so sánh (khảo sát 2026-12-01)

Nguồn: bảng so sánh trình xem ảnh trên Wikipedia (`Comparison_of_image_viewers`)
và kiểm tra công cụ có sẵn trên máy này.

### Đối thủ tham khảo
| Trình | Điểm mạnh đáng tham khảo | Ghi chú |
|---|---|---|
| IrfanView | Nhẹ, ~70 định dạng, thumbnail 18 kích cỡ, histogram RGB, batch convert/rename | Free cho dùng phi thương mại |
| XnView Classic/MP | >500 định dạng đọc, thumbnail tuỳ biến, slideshow, cache, IPTC/Exif | Free phi thương mại |
| ImageGlass | Giao diện hiện đại, AVIF/HEIF/JPEG XL/WebP, cross-platform | GPL-3.0 |
| FastStone Image Viewer | Fullscreen, magnifier 2%–5000%, so sánh ảnh, histogram, resize/crop | Proprietary |
| FastPictureViewer | GPU pan/zoom 50%–6400%, histogram RGB realtime, kiosk mode | Proprietary |
| Windows Photos | Có sẵn trên máy, fullscreen/slideshow/fit/zoom, AVIF/WebP/HEIC | Proprietary |
| `mspaint.exe` | Có sẵn (`C:\Windows\System32\mspaint.exe`), vẽ/chú thích cơ bản | Không phải viewer chuyên dụng |
| Browser + PIL/cv2 (có sẵn: PIL 13.0.0, OpenCV 5.1.0) | Preview tức thì, zoom tự do, dễ script hoá | Không phải sản phẩm TKV |

### Tiêu chí so sánh khi làm MVP
- Định dạng: phủ tất cả định dạng phổ biến qua chuỗi decoder ở trên;
  so sánh độ phủ và tốc độ mở với IrfanView/XnView/Windows Photos.
- Tốc độ mở ảnh 640×480 và 4K: mục tiêu ≤ thời gian mở bằng Windows Photos.
- Thao tác: fit/1:1/zoom/pan, next/prev, slideshow, thumbnail.
- Thông tin: kích thước, format, layout, kênh; histogram RGB (có trong FastStone/IrfanView).
- Khác biệt của TKV viewer: xem trực tiếp `ImageBuffer` + overlay `BoxSet` từ
  `nms_filter`, so sánh output pipeline (gốc/fused/normalize) — đối thủ không có.

## Kiểm chứng
- Điều kiện PASS + test matrix: [`docs/VIEWER_ACCEPTANCE.md`](docs/VIEWER_ACCEPTANCE.md).
- Viewer pipeline: `tools\view_image.ps1` + helper thuần TKV
  `tools\tkv\viewer_ops.tkv`. Chạy: `tools\run_viewer_tests.ps1`.
- Ứng dụng native: `tools\TokenVectorApp.ps1`; test mở cửa sổ thật + chụp
  screenshot: `tests\viewer\test_07_app.ps1`;
  chạy trực tiếp bằng `dist\app\TokenVector.exe`: `test_08_exe.ps1`.
- Test trước nền tảng: `tests\tkv\smoke_viewer.tkv` (`ImageBuffer`, BMP/QOI/PPM,
  `BoxSet`, `nms_filter`, `painter_draw_bounding_box`, original-vs-processed diff).
- Test pipeline/format/ops/compare/boxes: `tests\viewer\test_0{1..6}_*.ps1`.
- Toàn bộ viewer suite: **8 file, 148 checks, 0 fail**
  (`tools\run_viewer_tests.ps1`). Ảnh chụp cửa sổ: `dist\preview\window_shot.png`.
- `build -VerifyOnly` OK (compiler_exit=0); smoke suite gốc 13/13 PASS.
- Mở được `real_640.bmp`, ảnh 4K trong benchmark và ảnh JPEG người dùng
  (`Hinh soi nhieu mau-test TokenVector.Vision.jpg`, 228x405).
- Ảnh preview khớp nội dung decode của TKV: so sánh `max_abs_diff` với output
  `resize_normalize_chw` / `codec_decode_file_new`.

## Ghi chú quyết định
- Giao diện chính: **cửa sổ native WPF** (`tools\TokenVectorApp.ps1`), có
  launcher `.exe` + shortcut. Browser preview (`preview.html`) chỉ còn là output
  phụ của pipeline `tools\view_image.ps1`.
- `preview.html` / `preview_real_640.png` ở root được dời vào `dist\preview\`.
- Source sản phẩm vẫn thuần `.tkv`; decoder bổ sung (WIC) nằm trong `tools\`.
  `tools\`.
