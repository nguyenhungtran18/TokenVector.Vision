> **Ghi chú v1.0.1:** Đây là tài liệu lịch sử/quá trình chuyển đổi. Mã nguồn C#, .csproj và .sln đã bị xoá khỏi repo; sản phẩm hiện là thuần .tkv. Các số liệu hiệu năng chính thức xem trong BENCHMARKS.md; các tham chiếu tới file .cs chỉ là đối chiếu lịch sử.

# Rà soát từng bước trong `nms_filter`: bước nào thừa / tốn thời gian

## 1. Đo phân bổ thời gian (LIVE, 1000 box)

Từ `STAGE_PROFILING_NMS.md`:

```
collect   0,0218 ms  (0,5%)
sort      0,0328 ms  (0,8%)
areas     0,0294 ms  (0,7%)
suppress  4,16   ms  (98%)
```

→ Chỉ đáng rà soát vòng suppression; các bước chuẩn bị không đáng kể.

## 2. Đánh dấu từng lệnh trong vòng suppression

| # | Lệnh | Có thừa? | Ghi chú |
|---|---|---|---|
| 1 | `if suppressed[j] != 0: continue` | **Không** | phải bỏ box đã bị suppress |
| 2 | `test_idx = candidates[j]` | **Không** | ánh xạ thứ tự score → index gốc |
| 3 | `if c_class != boxes.class_ids[test_idx]` | **Đã tối ưu** | thay bằng cờ `all_same_class` tính 1 lần (đúng `ops.nms` class-agnostic) → -0,25 ms |
| 4 | `tx1,ty1,tx2,ty2 = boxes.x*[test_idx]` | **Không nhưng tốn** | 4 lần `callvirt List<double>.get_Item` — đây là chi phí lớn nhất |
| 5 | `if tx1 > cx2 or tx2 < cx1 ...: continue` | **Không** | early reject, cần thiết |
| 6 | `ix1/iy1/ix2/iy2` + 4 nhánh `if` | **Không** | chính là max/min |
| 7 | `if iw < 0: iw = 0` và `if ih < 0: ih = 0` | **CÓ — ĐÃ BỎ** | sau bước 5 thì `ix2>=ix1`, `iy2>=iy1` → không thể âm |
| 8 | `if intersection <= 0: continue` | **CÓ — ĐÃ GỘP** | gộp thành `if intersection > 0:` |
| 9 | `if union > 0:` | **CÓ — ĐÃ BỎ** | areas ≥ 0 và inter ≤ min(area) → union ≥ 0; box suy biến đã loại ở bước 5 |
| 10 | `intersection / union >= iou_threshold` | **Không** | phép so sánh cuối |

## 3. Kết quả sau khi bỏ các bước thừa

```
trước: 3,9555 ms
sau:   3,8452 ms   (cùng input, LIVE)
```
Functional: smoke `10/10 PASS` (box/iou/nms không đổi).

Các bước thừa chỉ chiếm ~0,11 ms (3%). Phần còn lại 3,8 ms nằm ở bước 4 —
**truy cập phần tử `List<double>`**, không phải logic thừa.

## 4. Cách làm mới rút ra

Không còn bước nào có thể bỏ mà không đổi kết quả. Để giảm tiếp phải đổi **cách truy cập**:

- TorchVision C++: `x1[j]` = raw pointer dereference (1 lệnh CPU).
- TKV: `boxes.x1[test_idx]` = `callvirt get_Item` (bounds check + method call) trên `double` 8 byte.

Đã thử 5 cách thay thế (raw f32 planes + `v_load4`, `f32x4` gather, `parallel_for`
IoU matrix, spatial grid, class-check skip) — cách cuối cùng thắng 0,25 ms, các cách kia
chậm hơn 5–13 ms vì mỗi builtin vẫn là một lời gọi.

Kết luận: tối ưu mức thuật toán đã cạn; cần sửa compiler để phát raw-array indexing hoặc
SIMD metadata đúng thì mới thắng được TorchVision 0,95 ms.
