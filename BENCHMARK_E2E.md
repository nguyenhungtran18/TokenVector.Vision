# Benchmark có ý nghĩa: decode ảnh THẬT → resize → normalize → CHW

Ngày: 2026-11-29 · Cùng máy · Cùng 1 luồng (`cv2.setNumThreads(1)`, `torch.set_num_threads(1)`, `.tkv` scalar) · Cùng số iteration.

## 1. Dữ liệu thật

Ảnh được tạo bằng OpenCV (gradient + hình chữ nhật + hình tròn + vạch kẻ), lưu thành:
- `real_640.bmp` (640×480, 921.654 byte) + bản PNG tương đương (cho TorchVision, không decode được BMP).
- `real_4k.bmp` (3840×2160, 24.883.254 byte) + PNG.

Script tạo ảnh: `%TEMP%\opencode\make_real_images.py`.

`.tkv` không mở file binary được (`open()` chỉ có `"r"/"w"/"a"`), nên BMP được bọc trong file Base64 text `*.b64.txt` và decode bằng `codec_decode_file_new`. Đây chính là điểm nghẽn (xem §3).

## 2. Pipeline đo

`decode file → RGB HWC uint8/byte → resize bilinear 224×224 → /255 → ImageNet mean/std → CHW float32`

| Bước | TokenVector `.tkv` | OpenCV | TorchVision |
|---|---|---|---|
| Decode | `codec_decode_file_new` (Base64 text → BMP) | `cv2.imread` + `cvtColor` | `torchvision.io.read_image` |
| Resize+normalize | `resize_normalize_chw_into` | `cv2.resize(INTER_LINEAR)` + `/255` + normalize + transpose | `v2.Compose([ToDtype(scale=True), Resize(BILINEAR), Normalize])` |
| Lần lặp | 640: 200 · 4K: 20 | cùng | cùng |

## 3. Kết quả (ms/iteration)

| Pipeline | TKV `.tkv` | OpenCV 5.1 | TorchVision 0.29 |
|---|---:|---:|---:|
| 640 — resize+normalize (decode ngoài timer) | **2,456** (407 FPS) | **1,900** (526 FPS) | — |
| 640 — decode + resize + normalize (trước binary I/O) | 37,94 (26 FPS) | **1,91** (524 FPS) | **8,81** (113 FPS) |
| 640 — decode + resize + normalize (**sau binary I/O**) | **19,50** (51 FPS) | **1,91** (524 FPS) | **8,81** (113 FPS) |
| 4K — resize+normalize (decode ngoài timer) | **2,554** (392 FPS) | **46,59** (21 FPS) | — |
| 4K — decode + resize + normalize (trước binary I/O) | 1.182,64 (0,85 FPS) | **47,03** (21 FPS) | **144,23** (6,9 FPS) |
| 4K — decode + resize + normalize (sau binary I/O) | 601,82 (1,66 FPS) | **47,03** (21 FPS) | **144,23** (6,9 FPS) |
| 640 — **FUSED decode+resize** (mới) | **3,45** (290 FPS) | **1,91** (524 FPS) | 8,81 (113 FPS) |
| 4K — **FUSED decode+resize** (mới) | **39,65** (25,2 FPS) | **47,03** (21 FPS) | **144,23** (6,9 FPS) |
| 640 — **AVX2 fused** (helper DLL) | 4,98 (201 FPS) | **1,91** (524 FPS) | 8,81 (113 FPS) |
| 4K — **AVX2 fused** (helper DLL) | **24,45** (41 FPS) | **47,03** (21 FPS) | **144,23** (6,9 FPS) |

### Đọc kết quả

- **Phần compute của `.tkv` không tệ**: bỏ decode ra khỏi timer thì 2,46 ms (640) và 2,28 ms (4K) — gần OpenCV ở 640, hơn hẳn OpenCV ở 4K nhờ fused 1-pass.
- **Nút thắt là I/O bridge, không phải kernel**: ban đầu decode qua Base64 text tốn ~35 ms (640) và ~1.180 ms (4K). Nguyên nhân: `path_read_text` đọc 33 MB text, `base64_decode_latin1` giải mã 24,9 triệu byte, rồi `codec_text_to_bytes` lặp 24,9 triệu lần `ord()`/append trong interpreter.
- **Đã thêm builtin compiler `path_read_bytes`** (`File.ReadAllBytes` + IL loop → `list[i32]`); codec tự nhận diện magic byte BMP/QOI/PNM để đọc nhị phân, vẫn hỗ trợ file Base64 cũ. Kết quả: 640 `37,94→19,50 ms`, 4K `1.182→602 ms` (**~2×**).
- **Đã khắc phục hoàn toàn nút thắt Add()**: thêm builtin `path_read_bytes_b` → `bytes` (`List<uint8>`) dựng từ `byte[]` qua ctor `IEnumerable<byte>` (1 memcpy native), và đường decoder `*_b` song song (tham số `"bytes"` — compiler giờ cho phép annotation này). File read 640: `12,9→1,58 ms`; 4K decode+fuse: `602→463 ms`.
- **Fused decode+resize (TRIZ: hợp nhất phép toán)**: thay vì decode 24,9 triệu pixel rồi resize, kernel đọc trực tiếp byte BMP tại 50.176 tọa độ đầu ra → 4K `463→39,65 ms` (**25,2 FPS, nhanh hơn OpenCV 47,0 ms và TorchVision 144,2 ms**). 640: `3,45 ms` (OpenCV 1,91 ms). Output đối chiếu với OpenCV: max diff `0,012805`, mean `0,001756` — giữ nguyên độ đúng như đường không fused.
- **AVX2 helper (hướng 2)**: `TkvAvx2.Kernels.ResizeBmpNormAvx2` đọc file + resize + normalize bằng `Vector<float>` (JIT AVX2); 4K xuống **24,45 ms (41 FPS)** — nhanh hơn OpenCV **1,9×**, TorchVision **5,9×**. 640 chậm hơn (4,98 ms) do chi phí convert 150k kết quả từ buffer native sang `list[f64]`. Output vẫn max diff `0,012818` so với OpenCV.
- Đây là điểm mà benchmark tổng hợp trước đó (B1–B5) **không thấy**, vì nó chỉ đo kernel trên buffer có sẵn.

## 4. Đối chiếu tính năng trên ảnh thật

So sánh output CHW của `.tkv` và OpenCV trên `real_640.bmp`:

```
n = 150.528
max_abs_diff  = 0,012805
mean_abs_diff = 0,001756
```

Sai số tập trung ở cạnh sắc do khác biệt quy ước bilinear giữa kernel tự viết và `cv::INTER_LINEAR`; giá trị trung bình rất nhỏ. Đây là **không khớp bit-exact**, nhưng đúng về mặt số học.

## 5. Kết luận & việc tiếp theo

1. Benchmark có ý nghĩa cho thấy port `.tkv` **thua rất xa ở decode file**, dù kernel resize cạnh tranh được.
2. Để sửa triệt để cần **binary file I/O trong compiler** (ví dụ builtin `path_read_bytes(path) -> list[i32]` hoặc mở file `"rb"`), thay vì Base64 text. Đây là tính năng compiler, không phải lỗi kernel.
3. Các bảng trước (`BENCHMARK_LIVE_COMPETITOR.md`) vẫn đúng nhưng chỉ đo **kernel**, không đo pipeline; không được dùng để tuyên bố hiệu năng end-to-end.

## 6. Tái tạo

```powershell
$py = 'C:\Users\Admin\AppData\Local\Temp\opencode\bench_env\python.exe'
& $py 'C:\Users\Admin\AppData\Local\Temp\opencode\make_real_images.py'
cd D:\TokenVector.Vision
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -Entry benchmarks\e2e_benchmark.tkv -Output dist\e2e_benchmark.exe
.\dist\e2e_benchmark.exe
& $py 'C:\Users\Admin\AppData\Local\Temp\opencode\bench_e2e.py'
```
