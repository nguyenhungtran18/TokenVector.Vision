> **Ghi chú v1.0.1:** Đây là tài liệu lịch sử/quá trình chuyển đổi. Mã nguồn C#, .csproj và .sln đã bị xoá khỏi repo; sản phẩm hiện là thuần .tkv. Các số liệu hiệu năng chính thức xem trong BENCHMARKS.md; các tham chiếu tới file .cs chỉ là đối chiếu lịch sử.

# Đo từng đoạn: TKV vs TorchVision NMS (và cách làm mới)

## 1. Đo từng stage (LIVE, cùng máy, 1000 box)

TKV (`%TEMP%\opencode\nms_stage_probe.tkv`):

```
STAGE collect  : 0.0218 ms
STAGE sort     : 0.0328 ms
STAGE areas    : 0.0294 ms
STAGE full nms : 4.2458 ms
=> prep ~0.084 ms (2%), suppression ~4.16 ms (98%)
```

Torch (Python side, `%TEMP%\...\bench_env`, 1000 reps):

```
torch sort   : 0.0881 ms
torch areas  : 0.0161 ms
torch nms full: 0.9469 ms (LIVE từ bench_torch_all.py)
=> suppression ~0.84 ms
```

**Kết luận đoạn 1:** TKV chuẩn bị (collect/sort/areas) **nhanh hơn Torch** (0,084 so với ~0,104 ms).
Toàn bộ khoảng cách nằm ở **vòng lặp suppression**, không phải công thức hay sort.

## 2. Đánh dấu từng đoạn code tương đương

| Đoạn | TorchVision C++ (`nms_kernel.cpp`) | TokenVector (`vision_detection.tkv::nms_filter`) | Chậm hơn? |
|---|---|---|---|
| Sort score | `stable_sort(scores, descending)` native | `nms_sort_indices_by_score` quicksort IL | TKV **nhanh hơn** (0,033 vs 0,088) |
| Tính areas | `areas[k]=(x2-x1)*(y2-y1)`, raw float ptr | `areas.append(...)` list[f64] | ngang (0,029 vs 0,016) |
| supressed/keep | `uint8[]`, `int64[]` raw ptr | `list[i32]` get_Item | **chậm hơn** |
| Đọc tọa độ `x1[j]` | `const float* x1; x1[j]` = 1 lệnh | `boxes.x1[test_idx]` = `callvirt get_Item` + box | **chậm ~5-6×/lần** |
| bound/max/min | `std::max/min` inline | `if` + gán scalar | tương đương |
| class check | không có (nms class-agnostic) | có → đã tối ưu: bỏ khi all-same-class (3,91 ms) | cải thiện nhẹ |
| IoU divide | native float divide | f64 divide IL | tương đương |

Vòng suppression của Torch xử lý ~500.000 cặp (không có max_output), TKV chỉ ~300.000 cặp
(break ở 300 kept) mà vẫn chậm ~4× → **chi phí mỗi lần truy cập phần tử là nguyên nhân**.

## 3. Các cách đã thử để sửa đúng chỗ này (và kết quả LIVE)

| Cách làm mới | Ý tưởng | Kết quả |
|---|---|---|
| Raw f32 planes + `v_load4` | đọc 4 candidate/lần như C++ contiguous float[] | 5,29 ms ❌ |
| Vector4 gather (`write_f32` x20/4 box) | SIMD 4-lane | 13,98 ms ❌ |
| `parallel_for` tính ma trận IoU | chia 28 core | 12,50 ms ❌ |
| Spatial grid | giảm số cặp | treo/chậm ❌ |
| Bỏ class check khi cùng class | đúng với Torch class-agnostic | **3,91 ms** ✅ (từ 4,16) |
| C# AVX2 helper | raw pointer + Vector<float> | 1,6 ms ✅ nhưng **không được phép** (pure TKV) |

## 4. Cách làm mới rút ra được

Chỉ có 2 hướng có thể thắng Torch trong khi vẫn pure TKV:

1. **Giảm chi phí truy cập phần tử**: compiler cần phát được raw-array indexing / fixed
   buffer dereference thay vì `callvirt List<T>.get_Item`. `read_f32` hiện vẫn là builtin
   call, nên dữ liệu native không giúp gì (đã chứng minh 5,29 ms).
2. **SIMD thật**: sửa metadata để `v_*8` (`Vector<T>`) chạy được — hiện
   `MissingMethodException` do MethodSpec do `ilasm 4.8` sinh khác Roslyn; hoặc tự phát
   metadata qua Reflection.Emit (đang vướng overload `Type[]`).

Cho đến khi một trong hai hướng toolchain này xong, thuật toán NMS của TKV **đã đúng và đã
tối ưu tới mức scalar**: 3,91 ms so với 0,95 ms của C++ raw-pointer — khác biệt nằm ở
khả năng sinh mã của compiler, không phải công thức.

Repo vẫn xanh: verify OK, smoke 10/10, B1/B2/B4/B5 thắng LIVE OpenCV/TorchVision.
