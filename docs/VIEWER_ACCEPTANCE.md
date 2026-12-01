# VIEWER_ACCEPTANCE — điều kiện pass và test trước

Ngày: 2026-12-01. Nguồn sự thật: [`IMAGE_VIEWER_PLAN.md`](../IMAGE_VIEWER_PLAN.md).
Tài liệu này chốt điều kiện **PASS** cho viewer.
Trạng thái hiện tại: **đã triển khai** pipeline `tools\view_image.ps1` và ứng dụng
desktop `tools\TokenVectorApp.ps1`; toàn bộ test viewer pass
(`tools\run_viewer_tests.ps1`, 8 file test).

## 1. Nguyên tắc chung (mọi phần PASS đều phải thoả)

1. **Sản phẩm vẫn thuần `.tkv`.** Không thêm `.cs`, `.py`, hay helper ngôn ngữ
   Viewer chỉ dùng hai decoder xác định: pure TKV cho BMP/QOI/PNM và Windows WIC cho các định dạng phổ biến. Không có fallback PIL/OpenCV.
2. **Không sửa ảnh gốc.** Viewer chỉ đọc input; overlay/channel/compare render
   vào buffer riêng. Không ghi đè file nguồn hay làm mất dữ liệu `ImageBuffer`.
3. **Đầu ra tách biệt.** Sinh preview vào `dist\preview\`, không để file tạm trong
   root repo. Không phá file benchmark hay test data.
4. **Không memoization để làm sai benchmark.** Cache phải trong suốt, khoá đầy đủ
   (input path + mtime/size + geometry + options), invalidate đúng, tắt được bằng
   flag, và kết quả đúng không phụ thuộc cache. Viewer có thể cache để hiển thị,
   nhưng benchmark phải chạy uncached. Không so sánh "thắng" bằng dữ liệu trùng lặp
   giả tạo.
5. **Fail rõ ràng.** File thiếu, không decode được, codec/extension thiếu, output
   không ghi được, hoặc JSON box sai => thông báo có path/lý do, **mã thoát khác 0**,
   không crash hoặc trả preview giả.
6. **Metadata đúng.** Width, height, channels, `format`, `layout`, `origin_x`,
   `origin_y`, `stride_elems`, `is_float`, `ref_count`, `is_disposed`, và kích
   thước thực sự phải được hiển thị/đưa vào JSON đúng, không suy đoán.
7. **Backend xác định.** Log `--verbose` ghi đúng backend (`tkv-bmp`, `tkv-qoi`, `tkv-pnm`, `wic`); nếu định dạng không được hỗ trợ hoặc backend lỗi thì trả lỗi, không thử backend khác. Không âm thầm đổi ảnh.
8. **Giữ fidelity.** Không crop/resize/scale/channel-filter âm thầm khi chỉ xem
   ảnh đơn. `--width`, `--height`, `--channel`, overlay, compare là opt-in.
9. **Hồi quy bắt buộc.**
   - `powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -VerifyOnly`
     exit `0`.
   - Suite gốc không được hỏng: `TOTAL=12 FAILED=0`.
   - Test trước mới chạy riêng: `TOTAL=1 FAILED=0`.
   - Khi đã triển khai viewer, suite đầy đủ dự kiến `TOTAL=13 FAILED=0`
     (12 gốc + `smoke_viewer.tkv`); mọi test viewer format mới thêm cũng phải
     pass. Không sửa/không xoá test để lách; test sai phải sửa có lý do và nêu rõ.

## 2. MVP acceptance — `tools\view_image.ps1`

Lệnh dự kiến:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\view_image.ps1 `
  -Path <image> [-OutDir dist\preview] [-Width <px>] [-Height <px>] `
  [-Channel all|R|G|B] [-Compare <image2>] [-Boxes <boxes.json>] [-Verbose]
```

(Plan dùng `--path`; wrapper có thể chấp nhận cả `--path` và `-Path`, nhưng
contract chung chỉ được tuyên bố sau khi test pass.)

### PASS cho MVP (đã triển khai + test)

- [x] Script tồn tại `tools\view_image.ps1`, chạy từ root repo và từ thư mục khác.
      Test: `tests\viewer\test_01_cli.ps1`.
- [x] Mở được `real_640.bmp` trong benchmark và ảnh 4K trong benchmark.
      Test: `tests\viewer\test_02_render.ps1` (4k.exit0).
- [x] Tạo `preview.html`, `preview.png`, `preview.json`, `preview.log` trong
      `dist\preview\` (đường dẫn output báo lại).
      Test: `tests\viewer\test_02_render.ps1`.
- [x] `preview.html` mở được offline; `preview.png` thật sự không rỗng; kích
      thước pixel của PNG khớp ảnh render (đọc độc lập bằng PIL).
      Test: `tests\viewer\test_02_render.ps1`, `test_03_formats.ps1`.
- [x] Một ảnh đơn không bị resize/crop/filter âm thầm.
      Test: `tests\viewer\test_04_ops.ps1` (none.exit0).
- [x] `--Width/--Height` chỉ resize khi user truyền, tỉ lệ được ghi vào log.
      Test: `tests\viewer\test_04_ops.ps1` (resize.*).
- [x] `--Channel all|R|G|B` trả kết quả đúng; `all` giữ nguyên.
      Test: `tests\viewer\test_04_ops.ps1` (ch*).
- [x] Overlay `BoxSet` từ `nms_filter` (`x1,y1,x2,y2,score,class_id`) vẽ đúng box,
      nhãn, class, score; box ngoài ảnh được clip; box sai => nonzero.
      Test: `tests\viewer\test_06_boxes.ps1`.
- [x] `--Compare` tạo side-by-side + absolute diff, ghi `max_abs_diff`,
      `mean_abs_diff`, kích thước/layout mismatch.
      Test: `tests\viewer\test_05_compare.ps1`.
- [ ] Xem pipeline nếu đã có: ảnh gốc vs fused decode+resize vs normalize CHW;
      (chưa triển khai tensor export trong viewer — ngoài MVP, xem mục 4).
- [x] Điều hướng next/prev + filmstrip.
      Test: `tests\viewer\test_07_app.ps1` (filmstrip.items, keyboard.next).

### PASS cho ứng dụng desktop native (WPF)

- [x] Cửa sổ Windows thật (không web): có `MainWindowHandle`, tiêu đề chứa
      `TokenVector`, kích thước > 600x400.
      Test: `tests\viewer\test_07_app.ps1`.
- [x] Mở ảnh qua UI, hiển thị đúng kích thước; backend báo rõ (`wic` / `tkv-*`).
      Test: `test_07_app.ps1` (app.width/height/backend).
- [x] Filmstrip thumbnail theo thư mục, chọn/bấm để mở; next/prev bằng phím.
      Test: `test_07_app.ps1` (filmstrip.present/items, keyboard.next).
- [x] Ảnh render thật, không rỗng: screenshot cửa sổ có > 30 màu khác nhau.
      Test: `test_07_app.ps1` (screenshot.rendered).
- [x] Có launcher `.exe`/`.cmd` + shortcut Desktop/Start Menu + icon.
      `tools\install_tokenvector_app.ps1` -> `dist\app\TokenVector.exe`,
      `TokenVector.cmd`, `TokenVector.lnk`.
- [x] Chạy **trực tiếp bằng `.exe`**, không cần PowerShell bên ngoài: process là
      `TokenVector` (không phải `powershell.exe`), mở đúng file truyền vào và
      render cửa sổ thật — kể cả khi ExecutionPolicy của máy là `Restricted`
      (như lúc double-click từ Explorer; launcher tự đặt Bypass nội bộ).
      Test: `tests\viewer\test_08_exe.ps1` (exe.process_name, exe.no_powershell,
      exe.ready, exe.window, exe.screenshot.rendered).
- [x] Ảnh lớn hơn cửa sổ (vd. 2560x1440, 3840x2160) hiển thị đúng: fit thu nhỏ,
      canh giữa, không trống/không lệch góc.
      Test: `test_08_exe.ps1` phase 2 (exe.big.drawn: 44/44 điểm ảnh đúng màu).
- [x] Scale chất lượng cao (`BitmapScalingMode=HighQuality`), fit/1:1/zoom/pan;
      không resize/crop âm thầm dữ liệu export.
- [x] Channel all/R/G/B, Compare, Boxes, Slideshow, Fullscreen, drag & drop.
      (dùng chung pipeline `tools\view_image.ps1` đã test ở mục 2).

## 3. Ma trận định dạng

"Mở được" = exit `0`, `preview.html` + `preview.png` tạo ra, metadata đúng,
preview không rỗng, `max_abs_diff` với reference đã ghi (không crash).
Cho định dạng lossy, so sánh với output decode của **cùng backend/reference**,
không hứa pixel-exact với file gốc; cho lossless, kiểm pixel exact khi dtype/range
như nhau.

| Nhóm | Định dạng cần test | Backend kỳ vọng | Điều kiện PASS |
|---|---|---|---|
| TKV native | BMP 24/32-bit | pure TKV `vision_codecs.tkv` | exact pixel roundtrip; `max_abs_diff=0` |
| TKV native | QOI | pure TKV `vision_codecs.tkv` | exact pixel roundtrip; `max_abs_diff=0` |
| TKV native | PNM/PPM/PGM/PBM | pure TKV `vision_codecs.tkv` | exact cho dữ liệu lossless được hỗ trợ; header đúng |
| Phổ biến | JPEG, PNG, GIF, TIFF, ICO, WebP | Windows WIC | mở được; metadata đúng; log backend; lossy không pixel-exact |
| Hiện đại | AVIF, HEIC/HEIF, JPEG XL, JPEG XR | không hỗ trợ | `exit_code=3`, `unsupported`, không fallback |
| Ảnh kỹ thuật | OpenEXR, HDR, TGA, PSD, PGM/PBM floats | không hỗ trợ | `exit_code=3`, `unsupported` |
| Không MVP | ảnh trong ZIP/CBZ, SVG, PDF | không | nonzero + `unsupported`, không render giả |

Các bản test định dạng không được tự sinh bằng cách lưu đè input. File mẫu phải
đặt trong temp/`dist`, dùng reference riêng, và test phải tự dọn. Không đổi test
data.

### Test trước cho format (đã triển khai)

- `tests\tkv\smoke_viewer.tkv` (nền tảng) + `tests\viewer\test_02_render.ps1`,
  `test_03_formats.ps1`: ít nhất 1 file mỗi nhóm; BMP 24/32, QOI, PNM/PPM/PGM/PBM,
  PNG, JPEG, GIF, TIFF, ICO, WebP; AVIF/HEIC/ASCII PNM phải trả unsupported; so sánh
  với PIL reference `max_abs_diff` (lossless = 0); thiếu file/codec/unsupported
  test nonzero. Chạy: `tools\run_viewer_tests.ps1`.
- Kiểm chứng `preview.png` với trình đọc độc lập (PIL), kiểm width/height, không
  rỗng, không đen toàn phần trừ input đen.
- Kiểm `preview.json` schema trước khi so pixel.

## 4. Pipeline/vision fidelity

Các điều kiện sau dựa trên plan và benchmark hiện có, nhưng **không tính PASS cho
viewer nếu chưa có test**:

- Normalize dùng đúng mean/std ImageNet, layout CHW/NCHW, `float32`, thứ tự kênh;
  không âm thầm clamp 0..255 sau khi normalize khi viewer xuất tensor.
- Fused decode+resize phải khớp đường không fused với `max_abs_diff` đã ghi;
  hiện tại benchmark tham chiếu ~`1e-6`.
- Original vs processed vs overlay phải cùng source frame; không so nhầm file,
  không memoize nhầm key.
- NMS overlay phải khớp `nms_filter`/`nms_filter_simd` output; nếu có mixed class,
  semantics class-aware phải giữ; không âm thầm chuyển class-agnostic.
- Nếu có tensor export, shape/dtype/layout/stride và label/box metadata phải
  khớp `ImageBuffer`/`NbBridgeView`; không export nhầm HWC/CHW.
- AI advantages trong plan (train AI, AI enhance, camera-speed) **không phải điều
  kiện MVP**. Chỉ PASS khi có acceptance/test riêng và model/camera được chỉ định;
  không tự thêm model AI vào sản phẩm `.tkv`.

## 5. Performance acceptance

- Performance không làm correctness sai. Chạy sau correctness.
- Benchmark viewer/open path phải dùng **uncached**, cùng machine/input/geometry,
  không memoization. Ghi raw number, `n`, median/mean/p95 nếu có, và reference
  command/version (OpenCV/TorchVision/Windows Photos nếu so sánh).
- MVP không cần thắng đối thủ viewer; nó cần mở ảnh nhanh và đúng. Pipeline PASS
  dùng metric `max_abs_diff`, không dùng FPS thay thế correctness.
- Nếu HUD benchmark B1-B5/E2E được thêm, dùng harness LIVE uncached hiện có; không
  báo số từ cache. Ghi hiện tại trung thực: các số đã biết không phải lý do bỏ test.
- Độ trễ camera khi làm sau phải có ngân sách frame-time và jitter log; không tuyên
  bố 60 FPS nếu chưa đo end-to-end.

## 6. Test trước hiện có

`tests\tkv\smoke_viewer.tkv` không tuyên bố viewer đã có. Nó khóa contract nền
tảng mà viewer sẽ dùng, và phải pass **trước** khi triển khai viewer:

1. `ImageBuffer` RGB metadata: width/height/channels/format/layout/origin/stride/
   element count.
2. Không mất pixel khi đọc/ghi `buf_get`/`buf_set`.
3. BMP roundtrip lossless qua `codec_encode_to_bytes` + `codec_decode_new`.
4. QOI roundtrip lossless.
5. PPM/P6 roundtrip lossless.
6. `max_abs_diff` original vs identical copy = `0`; sai 1 pixel => `1`.
7. `BoxSet.add` giữ corner normalize + metadata.
8. `nms_filter` output đúng index/score ordering và loại trùng lặp.
9. `painter_draw_bounding_box` vẽ border đúng, `fill_alpha=0` không sửa interior,
   không sửa ảnh nguồn nếu render trên copy.
10. Painter không vẽ ngoài biên; không sửa ảnh khi không gọi painter.
11. Overlay dùng output `nms_filter`; không tự đổi box semantics.

Chạy:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_tokenvector_tests.ps1 `
  -Filter smoke_viewer.tkv
```

Sau đó chạy lại full suite và `build -VerifyOnly`. Không dùng kết quả của chính
test để sửa reference; test sai phải có lý do.

## 7. Kết quả cần báo

Mỗi lần chạy viewer phải báo:

```text
PASS/FAIL
input=<path>
backend=<tkv-bmp|tkv-qoi|tkv-pnm|wic|unsupported>
width/height/channels/format/layout/stride/dtype
output=<preview.html>
preview=<preview.png>
max_abs_diff=<n> (nếu compare/pipeline)
exit_code=<n>
```

Không báo `PASS` nếu output không mở được, không có test, hoặc correctness chưa
kiểm. Không báo `PASS` cho tất cả định dạng nếu mới test BMP/QOI/PNM.
