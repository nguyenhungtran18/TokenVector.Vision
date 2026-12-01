# Hướng dẫn Sử dụng TokenVector.Vision (v1.0.1)

Tài liệu này chỉ dùng API **TokenVector (`.tkv`)**. Mọi ví dụ đều được rút từ
smoke test trong `tests\tkv\`, nên biên dịch được bằng `tkvc-tv.exe`. Repo không
còn API C#.

---

## 0. Build và chạy một chương trình

Compiler không có linker: `tools\build_tokenvector.ps1` nối các module trong
`src\tokenvector\ds_gop.txt` rồi thêm file entry của bạn.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File tools\build_tokenvector.ps1 `
  -Entry tests\tkv\smoke_core.tkv -Output dist\my_program.exe
.\dist\my_program.exe
```

Chương trình tối thiểu:

```tkv
def run() -> "i32":
    print("hello from TokenVector")
    return 0
```

Quy tắc riêng của bản port xem
[`TOKENVECTOR_SYNTAX_SPEC_VI.md`](TOKENVECTOR_SYNTAX_SPEC_VI.md); đối chiếu tính
năng xem [`TOKENVECTOR_PORT_AUDIT.md`](TOKENVECTOR_PORT_AUDIT.md).

---

## 1. Buffer ảnh và slice

`ImageBuffer` chứa dữ liệu pixel trong `list[f64]` kèm metadata
layout/origin/stride. Truy cập pixel qua `buf_get` / `buf_set`.

```tkv
info = image_info_rgb(8, 6)
chw  = image_info_float32_chw(224, 224, 3)
nchw = image_info_float32_nchw(2, 3, 224, 224)

img = image_buffer_create_rgb(4, 3)
buf_set(img.data, img.stride_elems, 0, 0, img.channels, 1, 2, 0, 77.0)
v = buf_get(img.data, img.stride_elems, 0, 0, img.channels, 1, 2, 0)

patch = image_buffer_slice(img, 1, 1, 2, 2)
```

Hằng số: `PIXEL_FORMAT_RGB24`, `PIXEL_FORMAT_GRAYSCALE8`, `MEMORY_LAYOUT_HWC`,
`MEMORY_LAYOUT_CHW`, `MEMORY_LAYOUT_NCHW`, `INTERPOLATION_NEAREST`,
`INTERPOLATION_BILINEAR`, `INTERPOLATION_BICUBIC`.

Pool buffer có giới hạn:

```tkv
pool = vision_buffer_pool_create(4, 4, 3, PIXEL_FORMAT_RGB24,
                                 MEMORY_LAYOUT_HWC, 2, 4)
slot = vision_buffer_pool_rent(pool)
rc = vision_buffer_pool_return(pool, slot)
rc = vision_buffer_pool_dispose(pool)
```

---

## 2. Codec: BMP, QOI, PNM

Pipeline sản phẩm hỗ trợ BMP, QOI, PNM (P5/P6); viewer desktop dùng thêm WIC cho
JPEG/PNG/GIF/TIFF/ICO.

```tkv
src = image_buffer_create_rgb(2, 2)
buf_set(src.data, src.stride_elems, 0, 0, 3, 1, 1, 0, 40.0)

bmp  = codec_encode_to_bytes(src, "bmp")
info = codec_decode_header(bmp)
dec  = codec_decode_new(bmp)

qoi = codec_encode_to_bytes(src, "qoi")
ppm = codec_encode_to_bytes(src, "ppm")

tmp = path_join(os_getenv("TEMP"), "tkv_sample.bmp")
rc = codec_encode_to_file(src, tmp)
img = codec_decode_file_new(tmp)
```

`codec_decode_file_new` nhận diện bằng magic byte. Đường fused
`codec_resize_normalize_chw_bmp_b` chỉ đọc pixel nguồn cần cho lưới đích — đó là
lý do xử lý 4K vẫn nhanh.

---

## 3. Resize, normalize, toán tử fused

```tkv
src = image_buffer_create_rgb(4, 2)

near = resize_apply(src, 2, 1, INTERPOLATION_NEAREST)
bil = resize_bilinear(src, 8, 4)
bic = resize_bicubic(src, 8, 4)

fchw = image_buffer_create_float32_chw(1, 1, 3)
fchw.data[0] = 0.75
mean = [0.5, 0.5, 0.5]
inv = normalize_inv_std([0.5, 0.5, 0.5])
out = normalize_apply(fchw, mean, inv)

white = image_buffer_create_rgb(4, 4)
buf_fill(white.data, 255.0)
t = resize_normalize_chw(white, 224, 224,
                         imagenet_mean(), imagenet_std())
```

Cho batch lớn dùng `resize_normalize_chw_into` để tái dùng buffer đích. DLL helper
`dist\TkvAvx2Kernel.dll` cung cấp `nms_filter_avx2` và `resize_bmp_norm_avx2`.

---

## 4. Pipeline

```tkv
pipe = compose_create()
pipe = compose_resize(pipe, 256, 256, INTERPOLATION_BILINEAR)
pipe = compose_center_crop(pipe, 224, 224)
pipe = compose_color_jitter(pipe, 0.1, 0.2, 0.1)
pipe = compose_normalize_imagenet(pipe)
pipe = compose_to_chw(pipe)

n = compose_transform_count(pipe)   # 5
result = compose_execute(pipe, src)
```

Các bước có sẵn: `compose_add`, `compose_resize`, `compose_center_crop`,
`compose_random_crop`, `compose_horizontal_flip`, `compose_vertical_flip`,
`compose_rotate`, `compose_color_jitter`, `compose_normalize`,
`compose_normalize_imagenet`, `compose_to_chw`.

---

## 5. Filter, edge, Canny

```tkv
kernel = [0.0, -1.0, 0.0, -1.0, 4.0, -1.0, 0.0, -1.0, 0.0]
sharp = conv2d_apply(src, kernel, 3, 3)

blur = gaussian_blur(src, 1.5, 5)
sobel = edge_sobel(src)
lap = edge_laplacian(src)

canny = canny_apply(src, 50.0, 150.0, 1.0)
```

---

## 6. Detection, NMS, letterbox, vẽ annotation

```tkv
boxes = BoxSet()
i0 = boxes.add(0.0, 0.0, 10.0, 10.0, 0.9, 1)
i1 = boxes.add(0.0, 0.0, 10.0, 10.0, 0.8, 1)
overlap = boxes.iou(i0, i1)

kept = nms_filter(boxes, 0.5, 0.1, 10)
kept_simd = nms_filter_simd(boxes, 0.5, 0.1, 10)

lb = letterbox_apply(src, 640, 640, 114)
meta = letterbox_metadata_compute(src.width, src.height, 640, 640)
xyxy_goc = letterbox_inverse_transform(meta, 100.0, 120.0, 200.0, 240.0)

red = painter_color_red()
rc = painter_draw_bounding_box(img, boxes.x1, boxes.y1, boxes.x2, boxes.y2,
                               kept[0], "OBJ 90%", red, 2, 0.2)
```

`BoxSet` lưu `x1, y1, x2, y2, scores, class_ids` dạng parallel list, có `add`,
`count`, `area`, `iou`. `box_from_format` đổi giữa `XYWH` và `CXCYWH`.

---

## 7. Dataset và DataLoader

```tkv
ds = dataset_create("data/images", TRANSFORM_NONE, 0, 0)
n = dataset_count(ds)
classes = len(ds.classes)

loader = loader_create(ds, 16, 1, 0, 2, 224, 224, 42)
while loader_has_next(loader):
    batch = loader_take_batch(loader)
    # batch.images (NCHW), batch.labels, batch.batch_size
loader_dispose(loader)
```

Dataset dạng ImageFolder: mỗi thư mục con là một class. Loader xuất batch NCHW
liên tục, có shuffle/prefetch.

---

## 8. Volume 3D

```tkv
vol = vol3d_create_float32(128, 256, 256, 1)
vox = vol3d_get(vol, 1, 2, 3, 0)
vol3d_set(vol, 1, 2, 3, 0, vox + 1.0)

small = vol3d_resample_trilinear(vol, 64, 128, 128)
smooth = vol3d_filter_box(small)
pooled = vol3d_max_pool(smooth)
slice2d = vol3d_get_slice(small, 0)
```

---

## 9. Cầu nối Numerics

Bridge cung cấp metadata shape/stride và chép pixel sang NDArray view; không tạo
đối tượng .NET.

```tkv
view = nb_to_nd_array_view(fchw, MEMORY_LAYOUT_CHW)
rank = view.rank
dst = []
copied = nb_copy_to_nd_array(fchw, dst, MEMORY_LAYOUT_CHW, 0)
```

---

## 10. Viewer desktop và CLI pipeline

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\TokenVectorApp.ps1 "photo.jpg"
& .\dist\app\TokenVector.exe "photo.jpg"     # độc lập, không cửa sổ PowerShell
```

Pipeline cho preview/ops:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\view_image.ps1 `
  --path photo.jpg --width 640 --height 480 --channel R `
  --boxes boxes.json --compare other.jpg
```

JSON report có `input`, `format`, `backend`, `width`, `height`, `exitcode`. Xem
[`IMAGE_VIEWER_PLAN.md`](IMAGE_VIEWER_PLAN.md) và
[`docs/VIEWER_ACCEPTANCE.md`](docs/VIEWER_ACCEPTANCE.md).

---

## 11. Kiểm chứng thay đổi

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -VerifyOnly
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_tokenvector_tests.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_viewer_tests.ps1
```

Kỳ vọng: `compiler_exit=0`, `TOTAL=13 FAILED=0`, `TOTAL=8 FAILED=0`.
