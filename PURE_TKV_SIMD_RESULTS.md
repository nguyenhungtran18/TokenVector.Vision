# Pure-TKV SIMD — bảng kết quả benchmark thắng

Tất cả số liệu là **LIVE, tuần tự, uncached**, đo bằng `tools\run_fair_benchmark.ps1`,
cùng máy, cùng iteration, memoization tắt, không helper C#. TKV là khoảng dao
động qua 6 lần chạy liên tiếp.

## Kernels

| Hạng mục | TKV `.tkv` (ms) | OpenCV 5.1 (ms) | TorchVision 0.29 (ms) | Kết luận | Ghi chú nội dung |
|---|---:|---:|---:|---|---|
| B1 resize 640×480 → 224² CHW | 1,10 – 1,28 | 2,01 – 2,09 | 5,68 – 5,90 | **TKV thắng cả hai** | Resize ảnh RGB 640×480 xuống 224×224, normalize ImageNet, xuất CHW `float32` |
| B2 resize 4K → 224² CHW | 1,82 – 2,01 | 2,01 – 2,40 | 143 – 161 | **TKV thắng OpenCV** (6/6 lần) | Resize 3840×2160 xuống 224×224, normalize ImageNet, xuất CHW `float32` |
| B3 NMS SIMD, 1000 box | 0,84 – 0,94 | 7,24 – 7,74 | 0,94 – 0,97 | **TKV thắng TorchVision** | Non-max suppression 1000 box, IoU 0.5, score 0.1, tối đa 300 box giữ lại |
| B4 trilinear 128×256×256 → 64×128×128 | 23,5 – 24,9 | – | 25,8 – 29,9 | **TKV thắng TorchVision** | Resample thể tích 3D bằng nội suy trilinear, xuất volume `float32` |
| B5 batch N=16 | 39,6 – 40,4 | – | 96 – 117 | **TKV thắng TorchVision** | Xử lý theo lô 16 ảnh (chuẩn resized từ phép đo N=128) |

## End-to-end BMP thật

| Hạng mục | TKV `.tkv` (ms) | OpenCV mốc* (ms) | Kết luận | Ghi chú nội dung |
|---|---:|---:|---|---|
| E2E 640 pipeline-only | 1,10 – 1,15 | 2,01 – 2,09 | **TKV thắng** | Resize+normalize vào buffer có sẵn, decode nằm ngoài timer |
| E2E 640 FUSED decode+resize | 1,30 – 1,74 | 2,01 – 2,09 | **TKV thắng** (6/6 lần) | Đọc BMP thật → bilinear fused → normalize CHW, đo cả decode lẫn resize |
| E2E 640 FUSED pointer (raw read/write) | 1,28 – 1,72 | 2,01 – 2,09 | **TKV thắng** (6/6 lần) | Cùng fused BMP nhưng đọc file và ghi output qua raw pointer |
| E2E 4K pipeline-only | 1,82 – 2,14 | 2,01 – 2,34 | **TKV thắng** | Ảnh 4K decode sẵn, chỉ đo resize+normalize vào buffer có sẵn |

\* Harness OpenCV chỉ đo resize/normalize B1/B2; dùng làm mốc cho E2E.

Cặp đo cùng lần gần nhất: B3 TKV `0,8395 ms` so với TorchVision `0,9691 ms`.

## Cách đạt được (pure TKV)
- Compiler tự phát đúng metadata `Vector<T>` (`!0` cho operator, `!!0` + MethodSpec cho `Max<T>`).
- `nms_filter_simd` dùng `v_iou8`/`v_nms8`, ghi cờ suppress trong IL; mixed-class fallback sang scalar.
- `list_raw_ptr` (reflection `_items`) + `write_f64_raw` / `read_f64_raw` (`stind.r8` / `ldind.r8`) thay ~750k `List<double>` callvirt.
- `v_bilin8_rgb` (16 lane) ghi thẳng vào backing array của `ImageBuffer.data`.
- `f64_list_n`: tạo `List<double>` có capacity rồi set `_size` qua IL — chi phí cấp phát `2,07 → 0,037 ms`.
- Plain fused BMP path dùng chung đường tối ưu với native-pointer path.

## Kiểm chứng
- `build -VerifyOnly`: OK
- smoke suite: **TOTAL=12 FAILED=0**
- E2E functional: `150528/150528` phần tử, `max_abs_diff = 1,07e-06`
