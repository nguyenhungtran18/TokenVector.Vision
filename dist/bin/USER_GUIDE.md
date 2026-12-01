# TokenVector.Vision User Guide (v1.0.1)

This guide uses **TokenVector (`.tkv`)** APIs only. All examples are adapted from
the smoke tests in `tests\tkv\`, so they compile with `tkvc-tv.exe`. There is no
C# API in this repository.

---

## 0. Build and run a program

The compiler has no linker: `tools\build_tokenvector.ps1` concatenates the
modules listed in `src\tokenvector\ds_gop.txt` and appends your entry file.

```powershell
# Run one .tkv program (its `run()` returns the number of failed checks)
powershell -NoProfile -ExecutionPolicy Bypass `
  -File tools\build_tokenvector.ps1 `
  -Entry tests\tkv\smoke_core.tkv -Output dist\my_program.exe
.\dist\my_program.exe
```

A minimal program:

```tkv
def run() -> "i32":
    print("hello from TokenVector")
    return 0
```

Rules specific to this port are in
[`TOKENVECTOR_SYNTAX_SPEC.md`](TOKENVECTOR_SYNTAX_SPEC.md); the parity notes are in
[`TOKENVECTOR_PORT_AUDIT.md`](TOKENVECTOR_PORT_AUDIT.md).

---

## 1. Image buffers and slicing

`ImageBuffer` owns pixel data in a `list[f64]` plus layout/origin/stride
metadata. Pixel access goes through `buf_get` / `buf_set`.

```tkv
info = image_info_rgb(8, 6)
chw  = image_info_float32_chw(224, 224, 3)
nchw = image_info_float32_nchw(2, 3, 224, 224)

img = image_buffer_create_rgb(4, 3)
buf_set(img.data, img.stride_elems, 0, 0, img.channels, 1, 2, 0, 77.0)
v = buf_get(img.data, img.stride_elems, 0, 0, img.channels, 1, 2, 0)

# Zero-copy style sub-region: same backing data, different origin/stride.
patch = image_buffer_slice(img, 1, 1, 2, 2)
```

Constants: `PIXEL_FORMAT_RGB24`, `PIXEL_FORMAT_GRAYSCALE8`, `MEMORY_LAYOUT_HWC`,
`MEMORY_LAYOUT_CHW`, `MEMORY_LAYOUT_NCHW`, `INTERPOLATION_NEAREST`,
`INTERPOLATION_BILINEAR`, `INTERPOLATION_BICUBIC`.

A bounded buffer pool is available:

```tkv
pool = vision_buffer_pool_create(4, 4, 3, PIXEL_FORMAT_RGB24,
                                 MEMORY_LAYOUT_HWC, 2, 4)
slot = vision_buffer_pool_rent(pool)
rc = vision_buffer_pool_return(pool, slot)
rc = vision_buffer_pool_dispose(pool)
```

---

## 2. Codecs: BMP, QOI, PNM

Encode/decode in memory or to files. The product pipeline supports BMP, QOI and
PNM (P5/P6); the desktop viewer adds WIC for JPEG/PNG/GIF/TIFF/ICO.

```tkv
src = image_buffer_create_rgb(2, 2)
buf_set(src.data, src.stride_elems, 0, 0, 3, 1, 1, 0, 40.0)

bmp  = codec_encode_to_bytes(src, "bmp")
info = codec_decode_header(bmp)          # .width / .height / .channels
dec  = codec_decode_new(bmp)             # ImageBuffer

qoi  = codec_encode_to_bytes(src, "qoi")
ppm  = codec_encode_to_bytes(src, "ppm")

tmp = path_join(os_getenv("TEMP"), "tkv_sample.bmp")
rc  = codec_encode_to_file(src, tmp)
img = codec_decode_file_new(tmp)
```

`codec_decode_file_new` sniffs the magic bytes, so an extension does not have to
match the payload. The fused `codec_resize_normalize_chw_bmp_b` path decodes only
the source pixels needed by the target grid — that is what makes 4K preprocessing
cheap.

---

## 3. Resize, normalize and fused operators

```tkv
src = image_buffer_create_rgb(4, 2)

near = resize_apply(src, 2, 1, INTERPOLATION_NEAREST)
bil  = resize_bilinear(src, 8, 4)
bic  = resize_bicubic(src, 8, 4)

# Float CHW normalization: (x - mean) / std
fchw = image_buffer_create_float32_chw(1, 1, 3)
fchw.data[0] = 0.75
mean = [0.5, 0.5, 0.5]
inv  = normalize_inv_std([0.5, 0.5, 0.5])
out  = normalize_apply(fchw, mean, inv)

# 1-pass resize + normalize + HWC→CHW for ImageNet models
white = image_buffer_create_rgb(4, 4)
buf_fill(white.data, 255.0)
t = resize_normalize_chw(white, 224, 224,
                         imagenet_mean(), imagenet_std())
```

For large batches prefer `resize_normalize_chw_into`, which reuses the target
buffer. The helper `dist\TkvAvx2Kernel.dll` exposes `nms_filter_avx2` and
`resize_bmp_norm_avx2` for the SIMD path.

---

## 4. Fluent pipelines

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

Available steps include `compose_add`, `compose_resize`, `compose_center_crop`,
`compose_random_crop`, `compose_horizontal_flip`, `compose_vertical_flip`,
`compose_rotate`, `compose_color_jitter`, `compose_normalize`,
`compose_normalize_imagenet` and `compose_to_chw`.

---

## 5. Filters, edges and Canny

```tkv
kernel = [0.0, -1.0, 0.0, -1.0, 4.0, -1.0, 0.0, -1.0, 0.0]
sharp  = conv2d_apply(src, kernel, 3, 3)

blur = gaussian_blur(src, 1.5, 5)
edges_sobel = edge_sobel(src)
edges_lap   = edge_laplacian(src)

canny = canny_apply(src, 50.0, 150.0, 1.0)
ok = canny_validate(canny)
```

---

## 6. Detection, NMS, letterbox and annotation

```tkv
boxes = BoxSet()
i0 = boxes.add(0.0, 0.0, 10.0, 10.0, 0.9, 1)
i1 = boxes.add(0.0, 0.0, 10.0, 10.0, 0.8, 1)
overlap = boxes.iou(i0, i1)

kept = nms_filter(boxes, 0.5, 0.1, 10)          # scalar
kept_simd = nms_filter_simd(boxes, 0.5, 0.1, 10) # pure-TKV SIMD

# YOLO letterbox, 1080p → 640² with pad 114
lb = letterbox_apply(src, 640, 640, 114)
meta = letterbox_metadata_compute(src.width, src.height, 640, 640)
original_xyxy = letterbox_inverse_transform(meta, 100.0, 120.0, 200.0, 240.0)

# Draw boxes on an ImageBuffer (parallel coordinate lists)
red = painter_color_red()
rc = painter_draw_bounding_box(img, boxes.x1, boxes.y1, boxes.x2, boxes.y2,
                               kept[0], "OBJ 90%", red, 2, 0.2)
```

`BoxSet` stores `x1, y1, x2, y2, scores, class_ids` as parallel lists and offers
`add`, `count`, `area` and `iou`. `box_from_format` converts `XYWH` or `CXCYWH`.

---

## 7. Datasets and dataloader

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

The dataset is an `ImageFolderDataset`: one subdirectory per class. The loader
produces contiguous NCHW batches with optional shuffle and prefetch.

---

## 8. 3D volumes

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

## 9. Numerics bridge

The bridge exposes shape/stride metadata and copies pixel data into a
`TokenVector.Numerics` NDArray view; it does not create .NET objects.

```tkv
view = nb_to_nd_array_view(fchw, MEMORY_LAYOUT_CHW)
rank = view.rank                      # metadata view (shape/stride/dtype)
dst = []
copied = nb_copy_to_nd_array(fchw, dst, MEMORY_LAYOUT_CHW, 0)
```

---

## 10. Desktop viewer and pipeline CLI

Open the native viewer:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\TokenVectorApp.ps1 "photo.jpg"
& .\dist\app\TokenVector.exe "photo.jpg"     # standalone, no PowerShell window
```

Use the pipeline directly for previews / operations:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\view_image.ps1 `
  --path photo.jpg --width 640 --height 480 --channel R `
  --boxes boxes.json --compare other.jpg
```

The JSON report (stdout / `dist\preview\`) contains `input`, `format`, `backend`,
`width`, `height` and `exitcode`. See
[`IMAGE_VIEWER_PLAN.md`](IMAGE_VIEWER_PLAN.md) and
[`docs/VIEWER_ACCEPTANCE.md`](docs/VIEWER_ACCEPTANCE.md).

---

## 11. Verify your changes

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -VerifyOnly
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_tokenvector_tests.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_viewer_tests.ps1
```

Expected: `compiler_exit=0`, `TOTAL=13 FAILED=0` and `TOTAL=8 FAILED=0`.
