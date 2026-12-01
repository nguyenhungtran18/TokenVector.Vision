> **Ghi chú v1.0.1:** Đây là tài liệu lịch sử/quá trình chuyển đổi. Mã nguồn C#, .csproj và .sln đã bị xoá khỏi repo; sản phẩm hiện là thuần .tkv. Các số liệu hiệu năng chính thức xem trong BENCHMARKS.md; các tham chiếu tới file .cs chỉ là đối chiếu lịch sử.

# Phân tích ngược TorchVision NMS để áp dụng cho TokenVector

Nguồn: `torchvision/ops/boxes.py` (cài trong `%TEMP%\opencode\bench_env`) và
`torchvision/csrc/ops/cpu/nms_kernel.cpp` (GitHub chính thức).

## 1. Công thức/kernel thật của TorchVision

`torchvision.ops.nms(boxes, scores, iou_threshold)` chỉ là lớp mỏng:

```python
return torch.ops.torchvision.nms(boxes, scores, iou_threshold)
```

Toàn bộ thuật toán nằm ở C++ `nms_kernel_impl<scalar_t>`:

```
x1,y1,x2,y2 = 4 cột contiguous của tensor float32 [N,4]
order = stable_sort(scores, descending=True)
areas[k] = (x2[k]-x1[k]) * (y2[k]-y1[k])

for _i in 0..N-1:
    i = order[_i]
    if suppressed[i]: continue
    keep.append(i)
    ix1,iy1,ix2,iy2,iarea = x1[i],y1[i],x2[i],y2[i],areas[i]
    for _j in _i+1..N-1:
        j = order[_j]
        if suppressed[j]: continue
        xx1 = max(ix1, x1[j]); yy1 = max(iy1, y1[j])
        xx2 = min(ix2, x2[j]); yy2 = min(iy2, y2[j])
        w = max(0, xx2-xx1); h = max(0, yy2-yy1)
        inter = w*h
        ovr = inter / (iarea + areas[j] - inter)
        if ovr > iou_threshold: suppressed[j] = 1
```

**Điểm mấu chốt: kernel này KHÔNG dùng SIMD/AVX2.** Nó là vòng lặp scalar C++ thuần.
Nó nhanh vì:
1. **Raw pointer** `const_data_ptr<float>()`, `x1[j]` là 1 lệnh CPU, không có bounds-check hay method call.
2. **float32 contiguous** (4 byte/partial tử) thay vì `list[f64]` (8 byte + box).
3. **suppressed** là mảng `uint8`, **areas** là mảng float tính sẵn 1 lần.
4. Không rẽ nhánh class-id (Torch `nms` không class-aware).
5. So sánh `>` (strict) thay vì `>=`.

## 2. Những gì TKV đã áp dụng được

| Kỹ thuật Torch | TKV hiện tại | Trạng thái |
|---|---|---|
| sort score 1 lần | `nms_sort_indices_by_score` quicksort | ✅ có |
| precompute `areas[]` | `areas` list[f64] tính 1 lần | ✅ có |
| early reject `suppressed[j]` | có | ✅ có |
| bound check 4 compares | có | ✅ có |
| raw float32 planes | thử `alloc_bytes` + `write_f32` + `v_load4` | ❌ 5,29 ms (chậm hơn scalar) |
| Vector4 4-lane | thử `v4_max/v4_min` + gather | ❌ 13,98 ms |
| parallel IoU matrix | thử `parallel_for` | ❌ 12,50 ms |
| spatial grid | thử 2 lần (nested list + flat) | ❌ treo/chậm |

## 3. Vì sao copy cấu trúc Torch không đủ

Dù TKV đã tạo đúng raw planes float32 và đọc 4 candidate/lần bằng `v_load4` (1 `ldobj
Vector4`), tổng chi phí vẫn cao hơn scalar list:

- `write_f32` để điền 5 plane × 1000 box = 5.000 lời gọi native helper ở mỗi lần chạy.
- `read_f32`/`v_load4` đều là **builtin call**, không phải raw pointer dereference như C++.
- Mỗi phép `v4_max`/`v4_min` là 1 BCL method call (`Vector4::Max`) → chi phí gọi lớn hơn lợi ích SIMD 4-lane.
- `f32x4` broadcast và `float()` conversion tạo thêm call.

Kết quả đo thực tế (LIVE, cùng máy):
```
scalar list[f64]      3,99 ms   <- bản tốt nhất
raw planes + Vector4  5,29 ms
Vector4 gather       13,98 ms
parallel IoU matrix  12,50 ms
TorchVision C++       0,95 ms
```

## 4. Kết luận & hướng còn lại

Thuật toán của TorchVision **đã được TKV tái tạo đúng** (functional khớp, smoke 10/10).
Khoảng cách ~4× không đến từ công thức mà đến từ **khả năng truy cập bộ nhớ**: C++ dùng
raw pointer trên `float32[]` contiguous, còn TokenVector phát IL với `List<double>.get_Item`
+ native-helper call cho mỗi lần đọc.

Để thu hẹp cần thay đổi toolchain (không phải thuật toán):
- phát được raw array indexing / fixed-buffer dereference trong IL (hiện `read_f32` là call), hoặc
- sửa metadata để builtin `v_*8` (`Vector<T>`) chạy được — hiện `MissingMethodException` do
  MethodSpec do `ilasm 4.8` sinh ra khác Roslyn, hoặc
- tự phát metadata qua Reflection.Emit đầy đủ `Type[]`/OpCode overload (đang dở).

Đây là điểm nghẽn kiến trúc; không thể giải bằng thêm vài dòng tối ưu vòng lặp.
