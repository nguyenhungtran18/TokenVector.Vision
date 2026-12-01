> **Ghi chú v1.0.1:** Đây là tài liệu lịch sử/quá trình chuyển đổi. Mã nguồn C#, .csproj và .sln đã bị xoá khỏi repo; sản phẩm hiện là thuần .tkv. Các số liệu hiệu năng chính thức xem trong BENCHMARKS.md; các tham chiếu tới file .cs chỉ là đối chiếu lịch sử.

# So sánh IL: helper C# AVX2 vs helper thuần TokenVector

Ngày: 2026-11-29 · Công cụ so sánh: `%TEMP%\opencode\IlInspect.exe` (C# reflection đọc IL, decode opcode, resolve token lời gọi). Dump trực tiếp 2 file `dist\TkvAvx2.dll` và `dist\TkvAvx2Kernel.dll`.

---

## 1. Bảng so sánh

| | **C# DLL** (`TkvAvx2.dll`) | **DLL thuần TokenVector** (`TkvAvx2Kernel.dll`) |
|---|---|---|
| Kích thước | 6.144 byte | 186.368 byte |
| Assembly refs | `mscorlib`, `System.Numerics.Vectors` | `mscorlib`, `System.Core`, `System`, `System.Numerics`, `TkvAvx2Kernel` (self-ref do pragma) |
| Type | 1: `TkvAvx2.Kernels` | ~25: `ImageInfo`, `ImageBuffer`, `BoxSet`, `TkvInt`, `TkvStr`, `TkvSlice`, …, `TkvAvx2Kernel` |
| IL NMS | `NmsAvx2(...)`: **592 byte**, 26 lời gọi | `avx2_nms_impl(...)`: **3.807 byte**, 81 lời gọi |
| IL Resize | `ResizeBmpNormAvx2(...)`: **1.018 byte**, 33 lời gọi | `avx2_resize_impl(...)`: **2.256 byte**, 80 lời gọi |
| Lời gọi vector | `System.Numerics.Vector.Max`, `.Min`, `Vector<float>.op_Multiply`, `.op_Addition` | **không có** — chỉ `List<T>.Add`, `TkvInt.AddSlow` |
| Hiệu năng NMS 1000 box | **1,90 ms** | 23,4 ms |
| E2E 4K resize | **24,4 ms** | 40,6 ms |
| E2E 640 resize | **4,98 ms** | 8,85 ms |

## 2. Trích kết quả dump

```
========== dist\TkvAvx2.dll ==========
Assembly: TkvAvx2, Version=0.0.0.0
Refs: mscorlib, System.Numerics.Vectors
TYPE TkvAvx2.Kernels
  METHOD NmsAvx2(...) IL=592 bytes, calls=26
    vector-ish calls: System.Math.Min | System.Numerics.Vector.Max |
      System.Numerics.Vector.Min | Vector`1[Single].op_Multiply |
      Vector`1[Single].op_Addition
  METHOD ResizeBmpNormAvx2(...) IL=1018 bytes, calls=33
    vector-ish calls: System.Math.Min | System.Math.Max |
      Vector`1[Single].op_Multiply | Vector`1[Single].op_Addition

========== dist\TkvAvx2Kernel.dll ==========
Assembly: TkvAvx2Kernel, Version=0.0.0.0
Refs: mscorlib, System.Core, System, System.Numerics, TkvAvx2Kernel
TYPE TkvAvx2Kernel
  METHOD avx2_nms_impl(...) IL=3807 bytes, calls=81
    vector-ish calls: List`1[TkvInt].Add | TkvInt.AddSlow
  METHOD avx2_resize_impl(...) IL=2256 bytes, calls=80
    vector-ish calls: List`1[Double].Add | List`1[Int32].Add | TkvInt.AddSlow
```

## 3. Kết luận

- **C# DLL sinh IL có intrinsic vector thật**: các lời gọi `Vector.Max/Min/op_Multiply/op_Addition` được JIT dịch thành lệnh SIMD (AVX2/SSE) trên `Vector<float>`. Đó là lý do nó nhanh hơn 6–12×.
- **DLL thuần TokenVector không có lệnh vector nào** trong IL: dù hàm có tên `avx2_*`, thân hàm là vòng lặp scalar dùng `read_f32`/`write_f32`, `List<T>.Add` và `TkvInt.AddSlow`. Nó là một **module biên dịch riêng bằng TokenVector**, không phải SIMD phần cứng.
- DLL thuần TokenVector cũng kéo theo **toàn bộ thư viện + runtime helper** (186 KB so với 6 KB) vì build script nối tất cả module vào trước khi emit IL.
- Functional của cả hai đều đúng (`smoke_nms_avx2.tkv` 300/300, resize max diff `0,012805` so với OpenCV); khác biệt chỉ là tốc độ.

## 4. Phân tích tiếp: vì sao DLL thuần TKV chưa có lời gọi Vector giống C#

Đã thử thêm builtin `v_add8/v_sub8/v_mul8/v_div8/v_max8/v_min8/v_fill8` vào
`compiler_bootstrap/compiler/il_features/vector4_type.tkv` để phát IL gọi
`System.Numerics.Vector<float>` trực tiếp từ `.tkv`.

Kết quả trung gian (đều có log):

1. **Cú pháp IL**: ban đầu ilasm 4.8 báo `syntax error at token '<'` ở dòng `call`.
   Nguyên nhân: phải đặt tiền tố `valuetype` trước **cả kiểu khai báo** trước `::`:

   ```
   call valuetype [System.Numerics.Vectors]System.Numerics.Vector`1<float32>
        valuetype [System.Numerics.Vectors]System.Numerics.Vector`1<float32>::Max(...)
   ```

   Và `Vector.Max/Min` là static generic method trên class **không generic**
   `System.Numerics.Vector`, nên phải emit:

   ```
   call valuetype [..]Vector`1<float32> class [..]System.Numerics.Vector::Max<float32>(...)
   ```

   Một file `.il` thử nghiệm với cú pháp này assemble **thành công** (`Operation completed successfully`).

2. **Runtime**: dù IL đúng, khi chạy thì:
   - alias `[System.Numerics]` → `TypeLoadException: could not load Vector`1 from System.Numerics v4.0`
   - đổi sang `[System.Numerics.Vectors]` + DLL本地 4.1.2.0 → `MissingMethodException: Vector.Max(...)`
   - đổi sang GAC 4.0.0.0 → `TypeLoadException: Vector`1 không tồn tại`
   - GAC 4.0.0.0 chỉ là façade; bản 4.1.2.0 thì C# helper chạy được nhưng token
     lời gọi do compiler tự sinh không khớp runtime.

### 4.1 Bằng chứng ở mức token (dùng `CallDump.exe`)

DLL C# (chạy được):

```
NmsAvx2: tok=0x2B000001
  System.Numerics.Vector`1[Single] Max[Single](Vector<float>, Vector<float>)
  decl=System.Numerics.Vectors, Version=4.1.2.0, PublicKeyToken=b03f5f7f11d50a3a
  generic=True  token=06000087
NmsAvx2: tok=0x0A00000B op_Multiply(...) token=06000033
NmsAvx2: tok=0x0A00000C op_Addition(...)  token=06000031
```

IL do compiler TokenVector sinh ra (dù đã đúng cú pháp text):

```
resolve fail 0x2B000001 MissingMethodException   (Vector.Max)
resolve fail 0x0A0000B4 MissingMethodException   (op_Multiply)
```

Ngay cả hai file `.il` **viết tay nhỏ nhất** (dùng `valuetype ... Vector`1<float32>`
và `!0` / `<float32>`) assemble thành công bằng ilasm 4.8 nhưng khi load thì
`ResolveMethod` cũng trả `MissingMethodException` cho cùng token đó.

→ Kết luận cuối: không phải cú pháp text, cũng không chỉ là binding. `ilasm 4.8`
tạo **MemberRef/MethodSpec metadata khác với Roslyn** cho các method trên generic
type `Vector<T>`; CLR không resolve được token do TokenVector (hoặc IL viết tay)
phát ra. Đây là giới hạn của đường emit IL hiện tại. Để DLL thuần TokenVector có
IL *và token* giống C# cần một trong các hướng:

- sinh metadata bằng Roslyn/C# (tức quay lại helper C#), hoặc
- thay ilasm 4.8 bằng ilasm của .NET 10 và emit assembly ref `System.Runtime`, hoặc
- tự phát metadata trực tiếp thay vì đi qua văn bản IL.

Các builtin `v_*8` đã được thêm vào compiler (self-host vẫn `IL_IDENTICAL`) nhưng
không được dùng bởi code đang chạy; DLL thuần TKV hiện tại vẫn là bản scalar.

### 4.2 Thử "tự phát metadata" trực tiếp từ `.tkv`

Đã thử một prototype dùng `System.Reflection.Emit` qua `__tkv_extern_class__`/
`__tkv_extern_method__` (`%TEMP%\opencode\emit_probe.tkv`) để dựng assembly mà
không đi qua IL text. Kết quả:

- Khai báo extern class cho `AssemblyName`, `AssemblyBuilder`, `ModuleBuilder`,
  `TypeBuilder`, `MethodBuilder`, `ILGenerator`, `AppDomain` **biên dịch được**.
- Chạy thì lỗi ngay:
  `MissingMethodException: AppDomain.DefineDynamicAssembly(AssemblyName, Int32)`.
  Lý do: tham số thật là **enum `AssemblyBuilderAccess`**, nhưng extern method
  chỉ nhận dtype vô hướng (`i32`), nên compiler phát签名 `Int32` → CLR không
  tìm thấy method.
- Các bước tiếp theo cũng bị chặn tương tự: `TypeAttributes`, `MethodAttributes`,
  `OpCode` đều là **struct/enum value type**; `__tkv_extern_method__` chỉ nhận
  `bool/f32/f64/i32/i64/object/str/type` hoặc handle class, không nhận enum/struct
  và không có cách đọc static field như `OpCodes.Add`.

### 4.3 Đã mở rộng compiler: dtype `struct:`

Đã thêm vào compiler (`VONG` rebuild, `IL_IDENTICAL`):

- `il_extern_dtype.tkv`: `_EXTERN_STRUCT_DTYPE_RE`, `_extern_struct_il()`,
  `_extern_il_type_text()` trả `valuetype [asm]Full`, `_tokenvector_facing_dtype()`
  map `struct:` → `object`.
- `tkv_compile.tkv`: import regex mới, `_is_valid_extern_dtype()` chấp nhận `struct:`.
- `il_codegen.tkv`: `_compile_extern_object_arg()` emit `unbox.any valuetype ...` cho
  đối số `struct:`.

Và phát hiện compiler **đã có sẵn** `enum:<assembly>:<FullName>` từ Phase 9c — chỉ
cần dùng đúng namespace (`System.Reflection.TypeAttributes`, không phải
`System.Reflection.Emit.TypeAttributes`). Prototype `emit_probe.tkv` với các enum
đó đã chạy tới `metadata objects created` thành công.

Tuy nhiên khi đưa `struct:mscorlib:System.Reflection.Emit.OpCode` vào
`ILGenerator.Emit(...)`, compile dừng ở lỗi khác:

```
il_codegen: List phan tu kieu 'struct:mscorlib:System.Reflection.Emit.OpCode'
khong hop le - phai la dtype vo huong (f32/f64/i32/i64/str) ...
```

### 4.4 Đã xử lý luôn `struct:` trong `list_type.tkv`

Thêm vào `il_list_elem_ilstr()` (trước nhánh raise):

```
if dtype.startswith('struct:'):
    return il_extern_dtype._extern_struct_il(dtype)
```

Rebuild self-host `IL_IDENTICAL`. Prototype `emit_probe2.tkv` giờ **compile được**
(đã qua lỗi "List phan tu kieu struct..."). Khi chạy thì tiếp tục vướng các overload
khác của Reflection.Emit: `DefineMethod` cần đúng `(string, MethodAttributes,
CallingConventions, Type, Type[])`; compiler đã map `TypeObj` → `System.Type`, nhưng
helper `Type[]` tự viết (`TkvTypeArray.One`) lại bị gọi nhầm overload do bridge
không phân biệt được `Type` và `Type[]` qua dtype `TypeObj`.

→ `struct:` đã được xử lý đúng trong compiler; phần còn lại là khó khăn khi đóng
gói **nhiều overload có cùng tên/kiểu handle gần giống nhau** của Reflection.Emit.
Không còn lỗi compiler ở bước struct nữa. Repo vẫn xanh (verify OK, smoke 10/10).

## 5. Tái tạo

```powershell
& 'C:\Users\Admin\AppData\Local\Temp\opencode\IlInspect.exe' `
  'D:\TokenVector.Vision\dist\TkvAvx2.dll' `
  'D:\TokenVector.Vision\dist\TkvAvx2Kernel.dll'
```
