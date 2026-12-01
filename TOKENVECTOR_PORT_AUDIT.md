> **Ghi chú v1.0.1:** Đây là tài liệu lịch sử/quá trình chuyển đổi. Mã nguồn C#, .csproj và .sln đã bị xoá khỏi repo; sản phẩm hiện là thuần .tkv. Các số liệu hiệu năng chính thức xem trong BENCHMARKS.md; các tham chiếu tới file .cs chỉ là đối chiếu lịch sử.

# Rà soát tính năng & chuyển mã sang TokenVector (`.tkv`)

Ngày: 2026-11-29  
Phạm vi: `D:\TokenVector.Vision` (thư viện C# gốc) → `src\tokenvector\*.tkv` (bản dịch)  
Ngôn ngữ/tham chiếu: `D:\TokenVector` (compiler `tkvc-tv.exe` v1.0.15 + `Release\docs\REFERENCE.md`)

---

## 1. Kết quả tóm tắt

| Hạng mục | Kết quả |
|---|---|
| Module C# được rà soát | 109 file `.cs` + 5 file `.csproj`/`.sln` (đã xoá theo yêu cầu; dự phòng: `%TEMP%\opencode\TokenVector.Vision_cs_backup.zip` và `TokenVector.Vision_csproj_sln_backup.zip`) |
| File `.tkv` sau chuyển đổi | **22** (1 core + 21 module), ~320 hàm, 18 record, ~310 KB + helper `dist\TkvAvx2.dll` (AVX2) |
| Build thư viện | `[tkvc] da dich: dist\tkv_vision.exe` (`--verify-all`, exit 0) |
| Test `.tkv` của Vision | **10/10 file PASS**, mỗi file exit 0 (gồm `smoke_nested_list.tkv` kiểm tra tính năng compiler mới) |
| Benchmark | `benchmarks\torchvision_benchmark.py` → `benchmarks\torchvision_benchmark.tkv`, chạy `EXIT=0`, 5/5 bài đo |
| Benchmark E2E ảnh thật | `benchmarks\e2e_benchmark.tkv` + `BENCHMARK_E2E.md`: decode BMP thật → resize → normalize; Base64 bridge → `path_read_bytes` → `path_read_bytes_b` (`bytes`) + decoder `*_b` + fused decode-resize → 4K `1.182→39,65 ms` (25,2 FPS, thắng OpenCV 47,0 ms / Torch 144,2 ms), output vẫn khớp OpenCV |
| So sánh đối thủ | `benchmarks\competitor_comparison.tkv` + `BENCHMARK_COMPETITOR_TKV.md` (số liệu tham chiếu) và `BENCHMARK_LIVE_COMPETITOR.md` (đo LIVE thật với **OpenCV 5.1 + TorchVision 0.29** cài tạm trong temp, 5/5 workload) |
| Phân tích nguyên nhân thua | `PERF_TKV_LOSS_ANALYSIS.md`: đếm `get_Item`/`call` trong IL + đo `gc_allocated_bytes()` (B1 4.2 MB/call, B5 159.5 MB/call) |
| Tối ưu đã áp dụng | 2 vòng: `*_into` tái dùng buffer + inline IoU + hoist List ref/fast-path 1-channel + tiền tính offset + early-reject NMS → B1 **3.15→1.76 ms**, B2 **4.67→2.40 ms**, B3 **6.21→4.27 ms**, B4 **42.7→23.2 ms**, B5 **217.7→40.4 ms**; vòng 3 tiền tính area NMS → B3 **4.27→3.95 ms**; B1/B4/B5 thắng đối thủ, functional đúng (9/9 smoke) |
| Compiler | Gán chỉ số mảng lồng nhau; sửa suy kiểu `outer.append(make_inner())`; Base64 Latin-1; **`path_read_bytes` + `path_read_bytes_b` (binary I/O, `bytes` annotation)**; self-host fixpoint `IL_IDENTICAL` |
| Helper DLL | `dist\TkvAvx2Kernel.dll` **thuần TokenVector**: `tools\tkv_avx2_kernel.tkv` → `tkvc-tv.exe --emit-il` → đổi tên class `TKVApp` → `TkvAvx2Kernel` → `ilasm /dll` (`tools\build_avx2_dll.ps1`). Gọi qua extern method; `smoke_nms_avx2.tkv` khớp 300/300, resize max diff `0,012805`. Hiệu năng thua bản C# AVX2: NMS **23,4 ms** (C# 1,9 ms), E2E 4K **40,6 ms** (C# 24,4 ms) — do kernel chạy scalar trong IL |
| SIMD / TRIZ | `PERF_TKV_LOSS_ANALYSIS.md`: đo 5 cổng SIMD (đều chậm hơn scalar) + 5 hướng TRIZ (parallel_for lỗi compiler, thread spawn 16 ms, mirror 2,75 ms, native NMS 21,5 s, lưới 9,9 ms → rollback); giữ kernel scalar đã tối ưu |
| Regression compiler | Bài test mới `nested_list_i32_store_test.tkv` (4/4), `nested_list_append_call_test.tkv` (4/4), `path_read_bytes_test.tkv` (4/4); `testkit_gate.ps1`: **139/139 PASS**, negative **44/44** |

Toàn bộ file `.cs`, file `.csproj`/`.sln`/`.props`/`.targets` và các artifact `bin/`, `obj/`, `packages/`, `TestResults/` đã được xoá khỏi repo theo yêu cầu (bản sao dự phòng của `.cs` và `.csproj`/`.sln` được giữ ngoài repo trong `%TEMP%\opencode\` để đối chiếu). Bản `.tkv` là implementation duy nhất còn lại trong `D:\TokenVector.Vision`, biên dịch và chạy độc lập bằng `tkvc-tv.exe`.

---

## 2. Bảng rà soát tính năng (C# → `.tkv`)

| C# module | Chức năng chính | File `.tkv` | Trạng thái |
|---|---|---|---|
| `Common/PixelFormat`, `MemoryLayout`, `InterpolationMode`, `ImageInfo` | hằng số, accessor, factory, `Equals/Hash` | `tv/__init__.tkv` | ✅ đầy đủ |
| `Common/ImageBuffer` | cấp phát, slice, copy, clear, ref-count | `tv/__init__.tkv` | ✅ đầy đủ |
| `Common/VisionBufferPool` | pool đệm, prewarm, rent/return/dispose | `tv/__init__.tkv` | ✅ đầy đủ |
| `Batching/BatchOps` | `StackNCHW` | `tv/__init__.tkv` (`stack_nchw`) | ✅ đầy đủ |
| `Transforms/ResizeTransform` | nearest / bilinear / bicubic | `vision_resize.tkv` | ✅ |
| `Transforms/FusedTransforms` | `ResizeNormalizeCHW`, `LetterboxNormalizeCHW` | `vision_fused.tkv` | ✅ |
| `Transforms/CropTransforms` | CenterCrop / RandomCrop / Pad | `vision_crop_transforms.tkv` | ✅ |
| `Transforms/GeometricTransforms` | HFlip / VFlip / Rotate(bilinear) | `vision_geometric.tkv` | ✅ |
| `Transforms/PhotometricTransforms` | ColorJitter / Gamma LUT / Grayscale BT.601 | `vision_photometric.tkv` | ✅ |
| `Transforms/NormalizeTransform` | ImageNet mean/std, CHW + HWC float/byte | `vision_normalize.tkv` | ✅ |
| `Transforms/LayoutTransforms` | HWC↔CHW transpose | `vision_layout_transforms.tkv` | ✅ |
| `Transforms/ComposePipeline` | Add/Resize/Crop/Flip/Rotate/Jitter/Normalize/ToCHW/Execute | `vision_compose.tkv` | ✅ |
| `Filters/Convolution2D` | kernel 3×3 lẻ, replicate border | `vision_convolution2d.tkv` | ✅ |
| `Filters/GaussianBlur` | kernel 1D 2-pass, σ→kích thước | `vision_gaussian_blur.tkv` | ✅ |
| `Filters/EdgeDetection` | Sobel / Laplacian | `vision_edge_detection.tkv` | ✅ |
| `Filters/CannyDetector` | 5 bước + hysteresis | `vision_canny.tkv` | ✅ |
| `Codecs/ImageDecoder` | BMP / QOI / PNM(P5,P6) / PNG-header | `vision_codecs.tkv` (`codec_*`) | ✅ (xem §4) |
| `Codecs/ImageEncoder` | encode BMP / QOI / PPM + file | `vision_codecs.tkv` | ✅ (xem §4) |
| `Datasets/ImageFolderDataset` | class discovery, label, GetItem | `vision_datasets.tkv` | ✅ |
| `Datasets/VisionDataLoader` | double-buffer prefetch, shuffle, batch NCHW | `vision_datasets.tkv` (`loader_*`) | ⚠️ API đồng bộ (xem §4) |
| `Detection/BoundingBox`, `NonMaximumSuppression` | IoU/Clip/Scale/FromFormat, quicksort NMS | `vision_detection.tkv` | ✅ |
| `Detection/BoundingBoxTransforms`, `BoundingBox3D` | flip/crop, 3D IoU/hash/toString | `vision_box_transforms.tkv` | ✅ |
| `Detection/LetterboxTransform` | letterbox resize + `InverseTransform` | `vision_letterbox.tkv` | ✅ |
| `Drawing/ImagePainter` | pixel/line/rect/circle/text font 8×8/alpha/NMS box | `vision_painter.tkv` | ✅ |
| `Interop/NumericsBridge` | shape/stride metadata + copy kernel | `vision_numerics_bridge.tkv` | ⚠️ chỉ metadata/copy (xem §4) |
| `Volumetric/Volume3DBuffer`, `Volume3DInfo`, `Volume3DTransforms` | slice, subvolume, trilinear, box, max-pool | `vision_volume3d.tkv` | ✅ |
| `IVisionTransform`, `IVisionFilter`, `IImage*`, `IDisposable` | hợp đồng interface | marker/constant trong `tv/__init__.tkv` | ✅ tương đương |

---

#### 2.1 Benchmark

`benchmarks\torchvision_benchmark.py` đã được thay bằng
`benchmarks\torchvision_benchmark.tkv`. Vì TokenVector không có CPython/torch,
bản `.tkv` **đo trực tiếp implementation TokenVector** trên đúng 5 workload
(2D resize+normalize, 4K, NMS 1000 boxes, trilinear 3D, batch stack) thay vì
đo đối thủ; header file ghi rõ ánh xạ API và phần nào được scale (batch
128 → 16 do giới hạn bộ nhớ của `list[f64]`). Chạy:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -Entry benchmarks\torchvision_benchmark.tkv -Output dist\torchvision_benchmark.exe
.\dist\torchvision_benchmark.exe
```

Kết quả thực tế: B1 `3.087 ms / 323.9 FPS`, B2 `5.024 ms / 199.1 FPS`,
B3 `6.4316 ms / 155.5 NMS ops/s`, B4 `41.88 ms / 25.04 MegaVoxels/s`,
B5 `213.155 ms / 75.1 FPS`, exit 0.

---

## 3. Bổ sung tính năng cho compiler

Vấn đề phát hiện khi rà soát: phép gán phần tử của danh sách lồng nhau
`grid[0] = [1, 2, 3]` với `grid: "list[list[i32]]"` biên dịch được nhưng **nổ
`System.OverflowException: chi so int qua lon`** lúc chạy. Nguyên nhân:

1. `il_codegen._compile_index_store()` dùng `type_ann.dtype` (chỉ là **leaf**
   `i32`) làm kiểu ngữ cảnh của giá trị, khiến `_widen_if_needed()` phát
   `TkvInt::ToI32` ngay trên **toàn bộ tham chiếu List**.
2. Literal `[1, 2, 3]` trong hàm được suy là `list[int]` (`List<TkvInt>`),
   không gán được vào `List<List<int32>>` nếu không ép phần tử.

Đã sửa trong `D:\TokenVector\Release\compiler_bootstrap\compiler\il_codegen.tkv`:

- `_compile_index_store()`: với phần tử là container lồng nhau, dùng đường
  **container coercion** (`_coerce_can` / `_list_coerce_pair` /
  `_emit_container_coerce`) y hệt đường ép đối số hàm; nếu không cần ép thì
  truyền spec đầy đủ `ta_to_spec(elem_ta)` thay vì `dtype` lá.
- `_fpw_idx_assign()`: khai báo 3 local ẩn `__coerceN_src/_out/_i` trong
  first-pass của lệnh `idx_assign` (trước đây chỉ có cho lời gọi hàm).

Biên dịch lại compiler bằng cơ chế self-host:

```
cd D:\TokenVector\Release
tools\vong.exe        # lần 1: IL KHAC NHAU -> nang cap g2
tools\vong.exe        # lan 2: IL_IDENTICAL -> cap nhat dist\tkvc-tv.exe
```

Bài test regression mới: `D:\TokenVector\Release\tests\nested_list_i32_store_test.tkv`
(4/4 PASS, cả `list[list[i32]]` lẫn `list[list[f64]]`, biến và literal).

---

## 4. Điểm khác biệt có chủ đích so với C# (fidelity)

- **SIMD/AVX2/Parallel.For** → vòng lặp tuần tự, giữ nguyên thứ tự phép toán;
  nội dung từng file `.tkv` đều có mục `Fidelity notes:` giải thích.
- **Unmanaged memory** (`NativeMemory.AlignedAlloc`, `stackalloc`, `Span<T>`,
  pointer) → `list[f64]`/`list[i32]` + shape/stride tường minh; GC thay cho free.
- **Tham số tùy chọn / overload / `output ?? new ...`** → tách thành hàm riêng
  (`*_apply`, `*_apply_to`, `*_into`) vì TV-1001 không có default parameter.
- **Record/list chứa record** (`list[BoundingBox]`, `NDArray<T>`) → danh sách
  song song hoặc record metadata; không tạo object .NET giả.
- **Codec I/O nhị phân**: `open()` của TokenVector chỉ có `"r"/"w"/"a"`.
  `vision_codecs.tkv` dùng `list[i32]` làm luồng byte và Base64 qua
  `path_read_text`/`path_write_text` cho file wrapper.
- **DataLoader**: `Channel<T>`/producer-thread → API prefetch hai slot đồng bộ
  (`loader_prefetch_next` + `loader_take_batch`); không mô phỏng luồng/channel.
- **NumericsBridge**: không tạo `NDArray<T>` thật; trả record `NdBridgeView`
  (rank/shape/stride/offset) + kernel copy tương đương.
- Ngoại lệ .NET được gom về `ValueError` (TV-1001 có nhóm exception hạn chế).

---

## 5. Cách build và kiểm tra lại

```powershell
# 1. Biên dịch toàn bộ thư viện .tkv thành một exe (verify mọi hàm)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -VerifyOnly

# 2. Chạy toàn bộ smoke test (.tkv), exit code 0 = tất cả PASS
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_tokenvector_tests.ps1

# 3. Kiểm tra compiler sau khi sửa
cd D:\TokenVector\Release
tools\vong.exe                       # phải in IL_IDENTICAL
powershell -NoProfile -ExecutionPolicy Bypass -File tools\testkit_gate.ps1
dist\tkvc-tv.exe tests\nested_list_i32_store_test.tkv build\nested.exe run
```

Manifest thứ tự nối module: `src\tokenvector\ds_gop.txt` (21 dòng).

---

## 6. Kết quả kiểm chứng (log tóm tắt)

```
[build] modules=21 bytes=280832
[tkvc] da dich: D:\TokenVector.Vision\dist\tkv_vision.exe
[build] compiler_exit=0

TOTAL=9 FAILED=0        # tools\run_tokenvector_tests.ps1

nested list[list[i32]] OK: 3,5     # bài test feature compiler, EXIT=0
=== nested_list_i32_store_test: 4/4 PASS ===

=== SUMMARY (out of 137 tests) ===
PASS=137  BUILDFAIL=0  TESTFAIL=0  ILFAIL=0  NEG=44/44
GATE: PASS (137/137, negative 44/44)
```
