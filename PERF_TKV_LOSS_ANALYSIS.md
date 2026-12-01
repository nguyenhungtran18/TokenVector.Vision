> **Ghi chú v1.0.1:** Đây là tài liệu lịch sử/quá trình chuyển đổi. Mã nguồn C#, .csproj và .sln đã bị xoá khỏi repo; sản phẩm hiện là thuần .tkv. Các số liệu hiệu năng chính thức xem trong BENCHMARKS.md; các tham chiếu tới file .cs chỉ là đối chiếu lịch sử.

# Tại sao bản `.tkv` thua đối thủ — phân tích có số liệu

Dựa trên `BENCHMARK_LIVE_COMPETITOR.md` (đo LIVE cùng máy), IL do chính `tkvc-tv.exe` sinh ra,
và phép đo cấp phát bộ nhớ bằng `gc_allocated_bytes()` trong runtime TokenVector.

> **CẬP NHẬT 2026-11-29 — ĐÃ SỬA 2 VÒNG.**
> Vòng 1: `*_into` tái dùng buffer + inline IoU → B1 `3.15→1.67`, B3 `6.21→5.01`,
> B4 `42.7→32.5`, B5 `217.7→41.6 ms`.
> Vòng 2: hoist `List` ref + fast path 1-channel ở trilinear, tiền tính bảng offset +
> hoist data refs ở resize, early-reject ở NMS → B2 `2.69→2.40`, B3 `5.01→4.27`,
> B4 `32.5→23.2 ms`. Vòng 3 (tiền tính `areas[]` + bỏ clamp thừa trong NMS):
> B3 `4.27→3.95 ms`. B4/B5 hiện **thắng TorchVision**, B1 thắng OpenCV.
> Xem bảng cuối trong `BENCHMARK_LIVE_COMPETITOR.md`. Còn lại: `f64`/`List` + thiếu SIMD.

### 2026-11-29 — Thử thêm SIMD: kết quả cho thấy KHÔNG thể cắm trực tiếp

Đã đo các cổng SIMD mà `tkvc-tv.exe` cung cấp trên 1.000.000 phần tử (cùng máy, ms):

| Cách | Kiểu dữ liệu | Thời gian |
|---|---|---:|
| vòng lặp gán `r[i] = a[i]` | `list[f64]` | **0,60 ms** |
| `simd_add(r, a, z)` | `list[f64]` | 4,71 ms |
| `simd_dot(a, a)` | `list[f64]` | 11,69 ms |
| `f32_list_copy(d, a, n)` | `list[f32]` | 2,74 ms |
| `f32_copy_to_buf` + `f32_copy_from_buf` | native buffer + `list[f32]` | 3,88 ms |

Lý do: các wrapper SIMD của compiler (`HopL<T>`, `DotL`, memcpy) đều gọi
`List<T>.ToArray()` rồi chép kết quả ngược lại (`copy-back`). Với dữ liệu đang nằm trong
`list[f64]`/`list[f32]`, chi phí chuyển đổi **lớn hơn lợi ích vector hóa** — mọi cổng đều
chậm hơn vòng lặp scalar hiện tại.

**Kết luận/quyết định:** không wire SIMD vào kernel vì sẽ làm chậm thêm (regression). Muốn dùng
SIMD thật cần đổi kiểu lưu trữ của toàn bộ `ImageBuffer`/`Volume3DBuffer` từ `list[f64]` sang
`f32buf` native và giữ dữ liệu dạng f32 từ đầu đến cuối.

### TRIZ — các hướng đã thử trong lượt này (đều đo, không đoán)

| Nguyên lý TRIZ | Cách làm | Kết quả |
|---|---|---|
| 15 Động hóa + 1 Phân chia | `parallel_for` song song hóa theo rows | **Không dùng được**: compiler hiện tại vừa từ chối `-> "void"` (khai báo global) vừa yêu cầu `void` ở `parallel_for` (mâu thuẫn nội bộ) |
| 24 Mediator | `thread_spawn` 4 worker | 16 ms **chỉ để spawn** — chậm hơn cả kernel 2,4 ms |
| 10 Tiền hành trước | mirror f32 native của ảnh 4K, sample bằng `read_f32` | 2,75 ms/lần so với 2,40 ms hiện tại → chậm hơn |
| 2 Tách chiết | đóng gói 1000 box vào buffer f32 native rồi tính IoU | 21,5 s / 1000 lần (gấp ~5× bản scalar) |
| 1+3 Segmentation | lưới 25 ô, chỉ so ô kề | **9,9 ms** so với 3,95 ms → chi phí xây bucket lớn hơn lợi ích; đã **rollback** |

### Lỗi compiler phát hiện và đã sửa (khi thử lưới)

`outer.append(make_inner())` với hàm trả `list[i32]` bị suy thành `list[i32]` **leaf**,
nên `row = outer[0]` có dtype `i32` → `len(row)` báo sai kiểu / AccessViolation.
Đã sửa trong `D:\TokenVector\Release\compiler_bootstrap\compiler\`:

- `il_features/list_type.tkv :: find_first_append_elem_ta()` — nhận thêm `func_table`,
  lấy `TypeAnn` đầy đủ từ kiểu trả về của hàm khi value_node là `call`.
- `il_codegen.tkv :: _infer_dtype()` nhánh `'index'` — trả `ta_to_spec(elem_ta)` cho
  container lồng nhau thay vì `dtype` lá.

Rebuild self-host: `tools\vong.exe` → `IL_IDENTICAL`. Test regression mới:
`tests\nested_list_append_call_test.tkv` → **4/4 PASS**. Vision smoke **9/9 PASS**.

---

## 1. Tóm tắt nguyên nhân

| Nguyên nhân | Bằng chứng | Workload bị ảnh hưởng |
|---|---|---|
| Dùng `f64` + `List<double>` thay vì `uint8`/`f32` + mảng/pointer | IL: `callvirt ... List`1<float64>::get_Item/set_Item`; 8 byte/partial tử | B1, B2, B4, B5 |
| Gọi hàm tiện ích trong vòng lặp nóng, không được in-line | IL `vol3d_resample_trilinear_into`: **14 `get_Item` + 6 `clamp_i32` calls** trên mỗi voxel | B4 |
| Cấp phát lại output mỗi lần gọi, tăng trưởng `List` theo cấp số nhân | `gc_allocated_bytes()`: B1 **4.211 MB/call**, B5 **159.509 MB/call** | B1, B2, B5 |
| Không có SIMD / vector hóa | Mọi phép toán là scalar `f64`; OpenCV dùng AVX2, PyTorch dùng kernel C++/vector | B1, B2, B4, B5 |
| NMS O(n²) với IoU gọi qua record method | IL `nms_filter`: 22 `call/callvirt` tĩnh; mỗi cặp box gọi `iou → det_max_f/det_min_f/width/height` | B3 |
| Ghi CHW rời rạc (3 plane) | `resize_normalize_chw`: 3 `set_Item`site, ghi `d`, `d+plane`, `d+2*plane` → 3 dòng cache/pixel | B1, B2 |

---

## 2. Bằng chứng IL (đếm lời gọi trong thân hàm)

Trích từ `il_probe.il` do compiler sinh ra (`--verify-all --emit-il`):

```
resize_normalize_chw        get_Item=21   set_Item=3    calls=41
nms_filter                  get_Item=7    set_Item=1    calls=22
stack_nchw                  get_Item=12   set_Item=1    calls=36
vol3d_resample_trilinear_into  get_Item=14  set_Item=1  + clamp_i32 x6
vol3d_filter_box            vol3d_voxel_index x4
vol3d_max_pool              vol3d_voxel_index x2
buf_get                     get_Item=1  (1 callvirt/access)
```

Với output 1,048,576 voxel của B4, riêng hàm trilinear thực hiện **~14,7 triệu
`List<double>::get_Item` + ~6,3 triệu `clamp_i32` mỗi lần chạy**; nhân 30 iteration
→ ~440 triệu lời gọi managed. Đây là lý do chính B4 chậm hơn PyTorch 1,59×.

---

## 3. Bằng chứng cấp phát (GC)

Đo bằng `gc_allocated_bytes()` trước/sau 1 lần gọi:

| Kernel | Cấp phát / lần | Số lần trong benchmark | Tổng cấp phát |
|---|---:|---:|---:|
| B1 `resize_normalize_chw` (224×224×3) | 4.211 MB | 500 | **~2,1 GB** |
| B3 `nms_filter` (1000 box) | 0.049 MB | 1000 | ~49 MB (không đáng kể) |
| B5 `stack_nchw` (16×640×480×3) | 159.509 MB | 10 | **~1,6 GB** |

Giải thích: output `List<double>` được tạo bằng vòng lặp `append`, nên chi phí lưu trữ là
~2× kích thước dữ liệu do cơ chế doubling của `List<T>`; 150.528 double (1,2 MB) → ~4,2 MB
cấp phát lũy kế; 14,7 triệu double (118 MB) → ~159 MB.

→ B3 thua TorchVision **không phải do GC**, mà do thuật toán/chi phí gọi hàm.
→ B1/B5 thua một phần vì **GC churn** (hàng GB dữ liệu bị cấp phát rồi bỏ).

*(Phép đo B4 cho kết quả âm do GC chạy giữa hai lần đọc — không dùng để kết luận.)*

---

## 4. Giải thích riêng từng workload

### B1 / B2 — resize + normalize
- Ảnh nguồn uint8 (1 byte) được đưa vào `list[f64]` (8 byte) → **8× băng thông**.
- Mỗi pixel đầu ra đọc 4 mẫu × 3 kênh bằng `buf_get` (`callvirt get_Item`), rồi ghi vào 3
  plane CHW rời rạc. Trong khi OpenCV dùng kernel SIMD với mẫu uint8/int16 và ghi contiguous.
- Tuy nhiên B2 vẫn **thắng TorchVision 31×** vì ta fused 1-pass: chỉ đọc mẫu tại 224×224
  đầu ra, không resize dày đặc ảnh 4K rồi mới normalize/transpose như pipeline v2.
  → Thắng nhờ **thuật toán**, thua do **chất lượng kernel**.

### B3 — NMS
- O(n²) trên `BoxSet`; mỗi cặp gọi `iou()` → 4 helper + list indexing. TorchVision `ops.nms`
  là C++ thuần, box contiguous `float*`, sort + early break → 6,5× nhanh hơn.
- Ta thắng OpenCV 1,2× **không hẳn do thuật toán**: script Python phải marshalling 1000 box
  sang `list[list[float]]` mỗi iteration, chi phí này áp đảo. Nếu gọi C++ trực tiếp,
  OpenCV sẽ thắng hoặc ngang ngửa.

### B4 — trilinear 3D
- 8 mẫu/voxel × 1M voxel, mỗi mẫu qua `get_Item` + tính index bằng hàm → overhead lớn nhất.
- PyTorch `F.interpolate` C++ với trọng số tiền xử lý và pointer arithmetic → 1,59× nhanh hơn.

### B5 — batch
- 118 MB dữ liệu nguồn + ~159 MB output được cấp phát **mỗi lần**; bộ nhớ tăng gấp đôi,
  cache miss dày đặc; OpenCV/Torch giữ tensor uint8/float32 contiguous.

---

## 5. Hướng tối ưu (theo mức độ lợi ích)

1. **Đổi `f64` → `f32` + `f32buf`**: giảm 2× băng thông, dùng được `simd_add/simd_scale/v_load4`.
   Ước tính cải thiện B1/B4/B5 đáng kể nhất.
2. **Tái dùng output buffer** (pattern `*_into` đã có trong `vision_volume3d.tkv`): gọi
   `resize_normalize_chw_into(buf, dst)` thay vì cấp phát mới → loại ~2 GB GC churn ở B1.
3. **Gộp helper vào vòng lặp**: thay `buf_get`/`vol3d_voxel_index`/`clamp_i32` bằng biểu thức
   index trực tiếp đã hoisted (`base + x*channels + c`) → bỏ hàng chục triệu callvirt.
4. **Vector hóa NMS**: sort score trước (đã có `nms_sort_indices_by_score`), rồi tính IoU bằng
   `simd_*` trên 8 box/lần; tránh gọi method `iou()` trên từng cặp.
5. **Ghi HWC rồi transpose SIMD** thay vì scatter 3 plane trong cùng vòng lặp (đổi đúng
   trade-off: thêm 1 pass nhưng tăng locality).

---

## 6. Kết luận ngắn gọn

> `.tkv` thua không phải vì thuật toán sai (functional đã đối chiếu đúng với OpenCV),
> mà vì **đại diện dữ liệu nặng (f64/List), thiếu SIMD, cấp phát lặp và lời gọi hàm trong
> vòng lặp nóng**. Thuật toán fused 1-pass thực sự vượt trội ở 4K (thắng TorchVision 31×).
> Muốn thắng全 diện cần dùng `f32`/SIMD builtins và tái dùng buffer — compiler TokenVector
> đã có các builtins này.
