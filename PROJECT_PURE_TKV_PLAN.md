> **Ghi chú v1.0.1:** Đây là tài liệu lịch sử/quá trình chuyển đổi. Mã nguồn C#, .csproj và .sln đã bị xoá khỏi repo; sản phẩm hiện là thuần .tkv. Các số liệu hiệu năng chính thức xem trong BENCHMARKS.md; các tham chiếu tới file .cs chỉ là đối chiếu lịch sử.

# Kế hoạch hoàn thiện TokenVector.Vision dạng thuần TokenVector (`.tkv`)

Ngày lập: 2026-11-30. Phạm vi: `D:\TokenVector.Vision` (không còn file `.cs`/`.py`; bản C# gốc chỉ còn trong `%TEMP%\opencode\TokenVector.Vision_cs_backup.zip` để đối chiếu).

---

## 0. Định nghĩa "hoàn thiện" và tiêu chí nghiệm thu

"Hoàn thiện" ở đây = **đầy đủ tính năng (functional parity)** với thư viện C# gốc, có thể build, chạy và kiểm tra được bằng chính compiler TokenVector. **Không** đồng nghĩa với ngang tốc độ TorchVision/OpenCV — đó là Pha 5 (backend compiler), tách riêng vì đã chứng minh là giới hạn hạ tầng.

Tiêu chí mỗi pha:
1. Mọi API liệt kê ở mục 4 tồn tại với signature đúng.
2. Mỗi module có ít nhất một smoke test trong `tests\tkv\`.
3. `tools\build_tokenvector.ps1 -VerifyOnly` exit 0.
4. `tools\run_tokenvector_tests.ps1` FAILED = 0.
5. `docs`/README cập nhật trạng thái module.

---

## 1. Hiện trạng (inventory thật)

| File `.tkv` | Lớp / record | Số hàm | C# counterpart | Trạng thái |
|---|---|---:|---|---|
| `tv\__init__.tkv` | `ImageInfo`, `ImageBuffer`, `VisionBufferPool` | ~90 | Common/* + Batching | ✅ có, cần audit invariant (Pha 1) |
| `vision_resize.tkv` | – | 7 | ResizeTransform | ✅ |
| `vision_fused.tkv` | `FusedLetterboxMetadata`, `LetterboxNormalizeResult` | 3 | FusedTransforms | ✅ |
| `vision_crop_transforms.tkv` | – | 7 | CropTransforms | ✅ |
| `vision_geometric.tkv` | – | 3 | GeometricTransforms | ✅ |
| `vision_photometric.tkv` | – | 7 | PhotometricTransforms | ✅ |
| `vision_normalize.tkv` | – | 9 | NormalizeTransform | ✅ |
| `vision_layout_transforms.tkv` | – | 6 | LayoutTransforms | ✅ |
| `vision_convolution2d.tkv` | – | 2 | Convolution2D | ✅ |
| `vision_gaussian_blur.tkv` | – | 3 | GaussianBlur | ✅ |
| `vision_edge_detection.tkv` | – | 2 | EdgeDetection | ✅ |
| `vision_canny.tkv` | – | 2 | CannyDetector | ✅ |
| `vision_compose.tkv` | `ComposePipeline` | 14 | ComposePipeline | ✅ |
| `vision_letterbox.tkv` | `LetterboxMetadata`, `LetterboxResult` | 7 | LetterboxTransform | ✅ |
| `vision_codecs.tkv` | – | 46 | Codecs/* | ✅ BMP/QOI/PNM; ⚠️ chưa JPEG/PNG |
| `vision_datasets.tkv` | `ImageFolderDataset`, `SampleData`, `VisionBatch`, `ResizeAxisMap`, `VisionDataLoader` | 32 | Datasets/* | ✅ |
| `vision_detection.tkv` | `BoxSet` | 8 | BoundingBox + NMS | ✅ |
| `vision_box_transforms.tkv` | – | 19 | BoundingBox3D/Transforms | ✅ |
| `vision_painter.tkv` | `RgbColor` | 26 | ImagePainter | ✅ |
| `vision_numerics_bridge.tkv` | `NdBridgeView` | 9 | NumericsBridge | ✅ metadata/copy (không NDArray thật) |
| `vision_volume3d.tkv` | `Volume3DInfo`, `Volume3DBuffer` | 48 | Volumetric/* | ✅ |
| `vision_nms_avx2.tkv` | – | 2 | helper bridge | ⚠️ thử nghiệm SIMD, hiện trỏ DLL C# |

Tổng: **21 module chính**, ~320 hàm, 18 record/class, ~310 KB source.

---

## 2. Hệ kiểu và quy ước ngôn ngữ

### Kiểu dữ liệu chính
- `ImageInfo` (7 field `i32`): `width, height, channels, format, stride, layout, is_floating_point`.
- `ImageBuffer` (15 field): `width, height, channels, format, layout, origin_x, origin_y, stride_elems, is_owner, ref_count, is_disposed, stride, is_float, data: list[f64]`.
- `BoxSet` (6 field): `x1,y1,x2,y2,scores: list[f64]`, `class_ids: list[i32]`.
- `Volume3DInfo` / `Volume3DBuffer`: shape, stride, `data_f/data_b`.
- `NdBridgeView`: rank, shape0..3, stride0..3, dtype, elem_size, offset, owns_memory.

### Hằng số
`PIXEL_FORMAT_GRAYSCALE8=1, RGB24=3, FLOAT32_GRAYSCALE=10, FLOAT32_RGB=11, FLOAT32_PLANAR=12`; `MEMORY_LAYOUT_HWC=0, CHW=1, NCHW=2`; `INTERPOLATION_NEAREST=0, BILINEAR=1, BICUBIC=2, LANCZOS=3`.

### Giới hạn TV-1001 (đã xác nhận bằng probe)
- Mọi signature/class field phải có annotation dạng chuỗi (`"i32"`, `"f64"`, `"list[f64]"`). Local trong hàm **không** được annotate.
- Module level chỉ nhận `def`, `class`, hằng số UPPERCASE, biến global có kiểu, `__tkv_import__`; **không** có list literal ở module level.
- Không default parameter, không keyword argument, không `list[Record]`, không `import os/re/math` (dùng builtin toàn cục).
- Chia số nguyên dùng `//` (`/` trả f64).
- `-> "void"` đã được compiler hỗ trợ (để dùng `parallel_for`) sau đợt sửa 2026-11-30.
- `bytes` = `List<unsigned int8>`; dùng `path_read_bytes_b` để đọc file nhị phân.

---

## 3. Các pha triển khai

### Pha 1 — Core types & invariants (1–2 lượt)
- Audit `tv\__init__.tkv` theo C# gốc: PixelFormat/MemoryLayout/InterpolationMode/ImageInfo/ImageBuffer/VisionBufferPool/stack_nchw.
- Bổ sung test invariant: stride, origin, slice, ref-count, clone, clear, format/layout name.
- Không đổi signature công khai; chỉ sửa lỗi sai lệch đã phát hiện.

### Pha 2 — Operator 2D (2–3 lượt)
- Các module: resize, fused, crop, geometric, photometric, normalize, layout, convolution2d, gaussian_blur, edge_detection, canny, compose, letterbox.
- Đối chiếu từng hàm với C# (mapping ở mục 4); giữ fidelity notes.
- Test: geometry output, giá trị sampled, exception branches.

### Pha 3 — I/O & data (2–3 lượt)
- `vision_codecs.tkv`: hoàn thiện BMP/QOI/PNM, file wrapper, header parse; đánh giá thêm JPEG/PNG (cần thuật toán mới, hiện chưa có).
- `vision_datasets.tkv`: class discovery, label map, seeded shuffle, fused slot, double-buffer API.
- Test: encode→decode round-trip, dataset trên thư mục thật.

### Pha 4 — Detection / drawing / interop / 3D (2–3 lượt)
- `vision_detection.tkv`, `vision_box_transforms.tkv`: BoxSet, IoU, NMS, 3D box; giữ NMS scalar đã tối ưu.
- `vision_painter.tkv`, `vision_numerics_bridge.tkv`, `vision_volume3d.tkv`.
- Test: IoU, NMS kept-index, font rows, slice/subvolume/resample/filter/pool.

### Pha 5 — Backend compiler / hiệu năng (dự án lớn, tách riêng)
- Mục tiêu: phát metadata `Vector<T>` đúng hoặc Reflection.Emit đầy đủ (`Type[]`, `OpCode`) để SIMD chạy được từ `.tkv`.
- Trạng thái hiện tại: đã tải runtime .NET 10 + ilasm10 + Mono.Cecil; lỗi vẫn là `MissingMethodException`/PE không tương thích host .NET 10.
- **Không** được dùng memoization để giả tạo số đo (đã loại bỏ).

### Pha 6 — Tài liệu & release
- Cập nhật `TOKENVECTOR_PORT_AUDIT.md`, README, báo cáo benchmark sau mỗi pha.

---

## 4. API surface (method-by-method, trạng thái ✅ = đã có)

### Core (`tv\__init__.tkv`)
`pixel_format_is_float`, `pixel_format_bytes_per_element`, `pixel_format_default_channels`, `pixel_format_name`, `memory_layout_rank`, `memory_layout_name`, `interpolation_name`, `interpolation_support` ✅
`ImageInfo`: `total_pixels`, `total_elements`, `bytes_per_element`, `total_bytes`, `to_string`, `__init__(width,height,channels,fmt,stride,layout,is_floating_point)` ✅
Factories: `image_info_make`, `_rgb`, `_grayscale`, `_rgba`, `_float32_chw`, `_float32_nchw`, `_float32_hwc`, `image_info_equals`, `image_info_hash` ✅
`ImageBuffer`: `element_count`, `bytes_per_element`, `byte_length`, `total_pixels`, `alloc`, `to_string`, `__init__(15 args)` ✅
`image_buffer_create*`, `image_buffer_info`, `image_buffer_slice`, `buf_element_count`, `buf_alloc`, `buf_row_base`, `buf_get`, `buf_set`, `buf_plane_base`, `buf_plane`, `buf_row`, `buf_copy`, `buf_clear`, `buf_fill`, `buf_crop`, `clamp_i32`, `clamp_f64`, `min_f64`, `max_f64`, `abs_f64`, `max_i32`, `min_i32`, `atan2_f64` ✅
`VisionBufferPool`: `available_count`, `total_allocated`, `slot_count`; `vision_buffer_pool_create/rent/return/dispose`, `pool_slot_data`, `pool_slot_element_count` ✅
`stack_nchw`, `stack_nchw_into`, `image_buffer_wrap` ✅

### Resize / fused / crop / geometric / photometric / normalize / layout
- `vision_resize`: `resize_validate`, `resize_output_info`, `resize_apply`, `resize_bilinear`, `resize_cubic_weight`, `resize_bicubic`, `resize_nearest` ✅
- `vision_fused`: `resize_normalize_chw_into`, `resize_normalize_chw`, `letterbox_normalize_chw` ✅
- `vision_crop_transforms`: `center_crop_output_info/apply`, `random_crop_output_info/apply`, `pad_output_info`, `pad_apply`, `pad_apply_sides` ✅
- `vision_geometric`: `geometric_horizontal_flip`, `geometric_vertical_flip`, `geometric_rotate` ✅
- `vision_photometric`: `color_jitter_lut`, `color_jitter_apply`, `_pow_f64`, `adjust_gamma_lut`, `adjust_gamma_apply`, `grayscale_output_info`, `grayscale_apply` ✅
- `vision_normalize`: `imagenet_mean/std`, `normalize_validate`, `normalize_inv_std`, `normalize_output_info`, `normalize_apply_chw`, `normalize_apply_hwc_float`, `normalize_apply_hwc_byte`, `normalize_apply`, `normalize_apply_imagenet` ✅
- `vision_layout_transforms`: `layout_output_info`, `layout_transpose_hwc_to_chw`, `layout_transpose_chw_to_hwc`, `layout_apply`, `layout_to_chw`, `layout_to_hwc` ✅

### Filters
- `vision_convolution2d`: `conv2d_flatten_kernel`, `conv2d_apply` ✅
- `vision_gaussian_blur`: `gaussian_kernel_1d`, `gaussian_blur_apply`, `gaussian_blur` ✅
- `vision_edge_detection`: `edge_sobel`, `edge_laplacian` ✅
- `vision_canny`: `canny_validate`, `canny_apply` ✅

### Compose / letterbox
`compose_create`, `compose_transform_count`, `compose_empty_f64_list`, `compose_add`, `compose_resize`, `compose_center_crop`, `compose_random_crop`, `compose_horizontal_flip`, `compose_vertical_flip`, `compose_rotate`, `compose_color_jitter`, `compose_clone_f64`, `compose_normalize`, `compose_normalize_imagenet`, `compose_to_chw`, `compose_execute` ✅
`letterbox_metadata_make`, `_lb_round_i32`, `letterbox_metadata_compute`, `letterbox_inverse_transform`, `letterbox_apply_to`, `letterbox_apply`, `letterbox_apply_result` ✅

### Codecs (`vision_codecs.tkv`) — 46 hàm
Helpers: `codec_u8/i8/byte_of/abs_i32/format_for_channels/is_ascii_digit`; read/write LE/BE cho `list[i32]` và `bytes` (`*_b`) ✅
Text bridge: `codec_bytes_to_text`, `codec_text_to_bytes` ✅
Decode: `codec_parse_netpbm_header[_b]`, `codec_decode_header[_b]`, `codec_decode_bmp[_b]`, `codec_decode_qoi[_b]`, `codec_decode_netpbm[_b]`, `codec_decode_impl[_b]`, `codec_decode[_b]`, `codec_decode_new[_b]` ✅
File: `codec_decode_file_header`, `codec_is_raw_binary`, `codec_decode_file`, `codec_read_file_bytes`, `codec_decode_file_new`, `codec_resize_normalize_chw_bmp_b` ✅
Encode: `codec_encode_bmp`, `codec_encode_qoi`, `codec_encode_ppm`, `codec_encode`, `codec_encode_to_bytes`, `codec_encode_to_file` ✅
⚠️ Chưa hỗ trợ: JPEG/PNG decode (cần thuật toán mới).

### Datasets (`vision_datasets.tkv`) — 32 hàm
`dataset_extension_supported`, `dataset_validate_root`, `dataset_list_subdirs`, `dataset_collect_files`, `dataset_discover_classes`, `dataset_discover_samples`, `dataset_create`, `dataset_set_transform`, `dataset_class_index`, `dataset_check_index`, `dataset_count`, `dataset_sample_path`, `dataset_sample_label`, `dataset_imagenet_mean/std`, `dataset_center_crop_data`, `dataset_normalize_chw_data`, `dataset_copy_into_sample`, `dataset_transform_sample`, `dataset_get_item`, `loader_shuffle_indices`, `loader_create`, `loader_submit_decoded`, `loader_submit_data`, `loader_floor_i32`, `loader_resize_x_map`, `loader_fused_slot`, `loader_copy_slot`, `loader_produce_batch`, `loader_prefetch_next`, `loader_empty_batch`, `loader_take_batch`, `loader_has_next`, `loader_dispose` ✅

### Detection / box transforms
`BoxSet`: `count`, `add`, `width`, `height`, `area`, `center_x`, `center_y`, `iou`, `clip`, `scale`, `shift` ✅
`det_max_f`, `det_min_f`, `det_clamp_f`, `box_from_format`, `nms_sort_indices_by_score`, `nms_filter` ✅
`_max_f`, `_min_f`, `_max0`, `_clamp_f`, `box3d_store/size_x/size_y/size_z/volume/center_x/center_y/center_z/from_center_size/iou/equals/hash/to_string`, `box2d_horizontal_flip/vertical_flip/crop/horizontal_flip_all` ✅

### Drawing / bridge / volume
`RgbColor` + 9 factory màu + `painter_set_pixel`, `painter_fill_circle`, `painter_draw_keypoint`, `painter_draw_line`, `painter_draw_rectangle`, `_painter_blend_pixel`, `painter_fill_rectangle`, `painter_blend_alpha_mask`, font helpers (5), `painter_draw_char`, `painter_draw_text_with_font`, `painter_draw_text`, `painter_draw_box`, `painter_draw_bounding_box` ✅
`NdBridgeView`: `nb_strides_for_shape`, `nb_view_from_shape`, `nb_shape_for_layout`, `nb_to_nd_array_view`, `nb_to_nd_array_byte_view`, `nb_as_image_buffer_info`, `nb_as_image_buffer_byte_info`, `nb_copy_to_nd_array`, `nb_copy_to_nd_array_byte` ✅
`volume_layout_name`, `Volume3DInfo` factories/accessors (13), `Volume3DBuffer` alloc/get/set/slice/subvolume/pool (20), `_vol3d_round_even`, `_vol3d_byte_from_float`, `vol3d_resample_trilinear[_into/_byte/_for]`, `vol3d_filter_box[_into]`, `vol3d_max_pool` ✅

---

## 5. Rủi ro đã biết
- **Hiệu năng uncached**: B3 ~3,87 ms so với Torch 1,01 ms; E2E 640 ~3,82 ms so với OpenCV 2,04 ms — chỉ giải bằng Pha 5.
- **SIMD**: builtin `v_*8` có trong compiler nhưng `Vector<T>` MethodSpec không resolve; `Vector4` lane extraction trả sai.
- **Codec**: JPEG/PNG chưa có; hiện BMP/QOI/PNM đáp ứng benchmark.
- **Interop**: `NdBridgeView` là metadata/copy, không tạo `NDArray<T>` thật của Numerics.

---

## 7. Trình xem ảnh (kế hoạch riêng, làm 2026-12-02)
Repo hiện chưa có chức năng xem ảnh trực tiếp. Xem
[`IMAGE_VIEWER_PLAN.md`](IMAGE_VIEWER_PLAN.md) cho phạm vi MVP (script
`tools\view_image.ps1`, preview HTML/PNG, overlay box, so sánh ảnh) và các
quyết định cần chốt. Không làm thay đổi source sản phẩm `.tkv`.

---

## 6. Lộ trình thực thi ngắn hạn
Bắt đầu Pha 1: audit core + viết `tests\tkv\smoke_core_invariants.tkv`; sau đó lần lượt Pha 2→3→4, mỗi pha cập nhật bảng trạng thái ở mục 1 và chạy lại gate.
