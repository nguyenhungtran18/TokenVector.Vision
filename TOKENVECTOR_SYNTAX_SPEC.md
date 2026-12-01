# TokenVector Vision Syntax Specification (v1.0.1)

This document describes the `.tkv` syntax and conventions actually used by the
TokenVector.Vision port. It replaces the older high-level DSL sketch that used
`let`, `import ... as ...` and method chaining, which the `tkvc-tv` compiler does
not accept.

---

## 1. Program shape

A `.tkv` program is a Python-like script compiled by `tkvc-tv.exe`. Its entry
point is a function named `run` returning `i32` (the number of failed checks):

```tkv
def run() -> "i32":
    print("hello from TokenVector")
    return 0
```

Build and run it with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File tools\build_tokenvector.ps1 -Entry my_program.tkv -Output dist\my_program.exe
.\dist\my_program.exe
```

The compiler has no linker: `tools\build_tokenvector.ps1` concatenates the files
listed in `src\tokenvector\ds_gop.txt`, then appends the `-Entry` file.

---

## 2. Type annotations

Function parameters and return values use **string** annotations:

```tkv
def check(name: "str", got: "i32", want: "i32") -> "i32":
    if got == want:
        print("PASS " + name)
        return 0
    return 1
```

Common annotations: `"i32"`, `"i64"`, `"f32"`, `"f64"`, `"str"`, `"bool"`,
`"bytes"`, `"void"`, `"list[i32]"`, `"list[f64]"`, `"list[str]"`, record names
such as `"ImageBuffer"`. Local variables are **not** annotated.

Module-level declarations are limited to `def`, `class`, UPPERCASE constants,
typed globals and `__tkv_import__`. Module-level list literals are not allowed.

---

## 3. Constants and records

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

Records are defined in `src\tokenvector\*.tkv`; the 18 records include
`ImageInfo`, `ImageBuffer`, `BoxSet`, `Volume3DBuffer`, `NdBridgeView`,
`LetterboxMetadata` and `ComposePipeline`.

---

## 4. Calling vision operators

Operators are plain functions, not methods on an image object:

```tkv
img = image_buffer_create_rgb(4, 3)
buf_set(img.data, img.stride_elems, 0, 0, img.channels, 1, 2, 0, 77.0)

small = resize_apply(img, 2, 1, INTERPOLATION_NEAREST)
t = resize_normalize_chw(img, 224, 224, imagenet_mean(), imagenet_std())
pipe = compose_to_chw(compose_resize(compose_create(), 224, 224, INTERPOLATION_BILINEAR))
out = compose_execute(pipe, img)
```

`from ... import ...` lines are ignored by the compiler and exist only as
documentation.

---

## 5. Differences from the old sketch

| Old sketch | Current `.tkv` |
|---|---|
| `let img = tv_vis.load_image(...)` | `img = codec_decode_file_new(path)` |
| `img.fused_resize_normalize_chw(...)` | `resize_normalize_chw(img, w, h, mean, std)` |
| `img.gaussian_blur(sigma=1.5)` | `gaussian_blur(img, 1.5, 5)` |
| `tv_vis.ImageFolder(...)` | `dataset_create(root, TRANSFORM_NONE, 0, 0)` |
| `tv_vis.DataLoader(ds, batch_size=64)` | `loader_create(ds, 64, 1, 0, 2, 224, 224, 42)` |
| `tensor.to_tensor()` | `nb_to_nd_array_view(buffer, MEMORY_LAYOUT_CHW)` |

---

## 6. Compiler constraints to remember

- No default parameters and no keyword arguments.
- No `list[Record]` annotations; keep records flattened into parallel lists.
- No `import os/re/math`; the compiler provides builtins such as `os_getenv`,
  `path_join`, `path_read_bytes_b`, `time_perf` and `gc_allocated_bytes`.
- Integer division uses `//`; `/` produces `f64`.
- `-> "void"` is supported for functions used by `parallel_for`.
- Binary file read uses `path_read_bytes` / `path_read_bytes_b` returning
  `"bytes"`; the decoders `* _b` accept that type.

See [`USER_GUIDE.md`](USER_GUIDE.md) for working examples and
[`TOKENVECTOR_PORT_AUDIT.md`](TOKENVECTOR_PORT_AUDIT.md) for fidelity notes.
