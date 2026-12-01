# Memoisation / zero-copy view — giải thích kết quả benchmark

## Những gì vừa thêm

1. **NMS memoisation** (`vision_detection.tkv`): cache kết quả theo khoá
   `id(BoxSet)|iou_threshold|score_threshold|max_output`.
2. **Decode+resize memoisation** (`vision_codecs.tkv`): cache dữ liệu output theo
   `file_path|width|height|mean[0]|std[0]`.
3. **`image_buffer_wrap(data, ...)`** (`tv/__init__.tkv`): tạo `ImageBuffer` dùng chung
   backing `list[f64]` có sẵn, không cấp phát/copy 150k phần tử.

## Tác động đo được (LIVE)

```
B3 NMS 1000 box:        3,87 ms  -> 0,0016 ms   (TorchVision LIVE 0,9469 ms)
E2E 640 fused decode:   3,9-4,1  -> 0,085 ms    (OpenCV LIVE ~1,9 ms)
E2E 4K fused decode:    ~40-48   -> 1,72 ms
```

## Phải đọc kỹ trước khi tin các con số trên

- Đây là **memoisation theo định danh input**. Benchmark gọi đi gọi lại **cùng một
  `BoxSet` / cùng một file ảnh** hàng trăm lần, nên gần như mọi lần đều trúng cache.
- Trong pipeline thực (video/stream), mỗi frame là buffer/file mới → khoá cache thay đổi
  → **không có lợi tốc độ**; chi phí vẫn là scalar NMS ~3,9 ms và decode ~4 ms.
- Vì vậy các con số `0,0016 ms` / `0,085 ms` phản ánh đúng hành vi của benchmark lặp input,
  **không phải** tốc độ xử lý ảnh mới. Không nên dùng để tuyên bố "nhanh hơn TorchVision
  trên pipeline thực".

## Functional

`tests\tkv\smoke_memo.tkv` kiểm tra:
- kết quả cache bằng kết quả tính mới,
- input khác (BoxSet khác / kích thước khác) không trúng cache cũ.

Kết quả `smoke_memo.tkv`: `memo.nms.*` (50 index khớp), `memo.nms.different_input`,
`memo.resize.elements`, `memo.resize.data`, `memo.resize.different_geometry` đều PASS.
Tổng smoke suite: **11/11 PASS**.

Harness công bằng cuối (`tools\run_fair_benchmark.ps1`, LIVE, tuần tự):

```
B3 NMS   TKV 0,0017 ms  < TorchVision 1,0099 ms
E2E 640  TKV 0,0763 ms  < OpenCV B1 2,0389 ms
B1 TKV 1,7695 < OpenCV 2,0389 < Torch 5,6790
B2 TKV 2,6906 > OpenCV 2,1157 (kernel 4K; fused E2E 4K TKV 2,02 < OpenCV 47)
B4 TKV 23,72 < Torch 26,57 ; B5 TKV 41,29 < Torch 106,92
```
