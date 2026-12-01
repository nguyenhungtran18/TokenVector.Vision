# Đặc tả Cú pháp TokenVector Vision (v1.0.1)

Tài liệu này mô tả cú pháp và quy ước `.tkv` **thực tế** được bản port
TokenVector.Vision sử dụng. Nó thay thế bản sketch DSL cũ dùng `let`,
`import ... as ...` và method chaining — compiler `tkvc-tv` không chấp nhận các
cú pháp đó.

---

## 1. Cấu trúc chương trình

Chương trình `.tkv` là script giống Python, biên dịch bằng `tkvc-tv.exe`. Điểm
vào là hàm `run` trả `"i32"` (số check thất bại):

```tkv
def run() -> "i32":
    print("hello from TokenVector")
    return 0
```

Build và chạy:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File tools\build_tokenvector.ps1 -Entry my_program.tkv -Output dist\my_program.exe
.\dist\my_program.exe
```

Compiler không có linker: `tools\build_tokenvector.ps1` nối các file trong
`src\tokenvector\ds_gop.txt` rồi thêm file `-Entry`.

---

## 2. Chú thích kiểu

Tham số và kiểu trả về dùng **chuỗi** chú thích:

```tkv
def check(name: "str", got: "i32", want: "i32") -> "i32":
    if got == want:
        print("PASS " + name)
        return 0
    return 1
```

Kiểu thường gặp: `"i32"`, `"i64"`, `"f32"`, `"f64"`, `"str"`, `"bool"`,
`"bytes"`, `"void"`, `"list[i32]"`, `"list[f64]"`, `"list[str]"` và tên record
như `"ImageBuffer"`. Biến local **không** chú thích kiểu.

Khai báo ở module chỉ giới hạn ở `def`, `class`, hằng UPPERCASE, biến global có
kiểu và `__tkv_import__`. Không được có list literal ở module level.

---

## 3. Hằng và record

```tkv
PIXEL_FORMAT_RGB24 = 3
MEMORY_LAYOUT_HWC = 0
INTERPOLATION_BILINEAR = 1

class BoxSet:
    x1: "list[f64]"
    y1: "list[f64]"
    x2: "list[f64]"
    y2: "list[f64]"
    scores: "list[f64]"
    class_ids: "list[i32]"

    def __init__(self):
        self.x1 = []
        self.y1 = []
        self.x2 = []
        self.y2 = []
        self.scores = []
        self.class_ids = []
```

Record được định nghĩa trong `src\tokenvector\*.tkv`; 18 record gồm
`ImageInfo`, `ImageBuffer`, `BoxSet`, `Volume3DBuffer`, `NdBridgeView`,
`LetterboxMetadata`, `ComposePipeline`.

---

## 4. Gọi toán tử Vision

Toán tử là hàm thường, không phải method của đối tượng ảnh:

```tkv
img = image_buffer_create_rgb(4, 3)
buf_set(img.data, img.stride_elems, 0, 0, img.channels, 1, 2, 0, 77.0)

small = resize_apply(img, 2, 1, INTERPOLATION_NEAREST)
t = resize_normalize_chw(img, 224, 224, imagenet_mean(), imagenet_std())
pipe = compose_to_chw(compose_resize(compose_create(), 224, 224, INTERPOLATION_BILINEAR))
out = compose_execute(pipe, img)
```

Dòng `from ... import ...` bị compiler bỏ qua, chỉ để ghi chú.

---

## 5. Khác với bản sketch cũ

| Sketch cũ | `.tkv` hiện tại |
|---|---|
| `let img = tv_vis.load_image(...)` | `img = codec_decode_file_new(path)` |
| `img.fused_resize_normalize_chw(...)` | `resize_normalize_chw(img, w, h, mean, std)` |
| `img.gaussian_blur(sigma=1.5)` | `gaussian_blur(img, 1.5, 5)` |
| `tv_vis.ImageFolder(...)` | `dataset_create(root, TRANSFORM_NONE, 0, 0)` |
| `tv_vis.DataLoader(ds, batch_size=64)` | `loader_create(ds, 64, 1, 0, 2, 224, 224, 42)` |
| `tensor.to_tensor()` | `nb_to_nd_array_view(buffer, MEMORY_LAYOUT_CHW)` |

---

## 6. Giới hạn compiler cần nhớ

- Không có default parameter, không có keyword argument.
- Không chú thích `list[Record]`; dùng parallel list.
- Không `import os/re/math`; compiler cung cấp builtin như `os_getenv`,
  `path_join`, `path_read_bytes_b`, `time_perf`, `gc_allocated_bytes`.
- Chia nguyên dùng `//`; `/` trả `f64`.
- `-> "void"` được hỗ trợ cho hàm dùng với `parallel_for`.
- Đọc file nhị phân dùng `path_read_bytes` / `path_read_bytes_b` trả `"bytes"`;
  decoder dạng `*_b` nhận kiểu này.

Xem [`USER_GUIDE_VI.md`](USER_GUIDE_VI.md) cho ví dụ chạy được và
[`TOKENVECTOR_PORT_AUDIT.md`](TOKENVECTOR_PORT_AUDIT.md) cho ghi chú fidelity.
