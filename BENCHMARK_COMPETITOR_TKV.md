# Benchmark so sánh đối thủ — bản TokenVector `.tkv`

Ngày đo: 2026-11-29 · Máy hiện tại (Windows, .NET 10) · Không có Python/PyTorch/TorchVision được cài đặt.

## Phương pháp

Không thể chạy đối thủ trực tiếp từ `.tkv` (không có CPython/torch trên máy này). Vì vậy:

- **TokenVector `.tkv`**: đo **trực tiếp** bằng `time_perf()` trong
  `benchmarks\competitor_comparison.tkv` (cùng 5 workload như benchmark gốc).
- **TorchVision / PyTorch**: số liệu **tham chiếu** lấy từ `BENCHMARKS.md` mục 2
  (đo trước đó với PyTorch 2.14 / TorchVision 0.29 trên Windows 11, 28 core).
- Batch: đối thủ đo ở N=128, bản `.tkv` đo N=16 (giới hạn bộ nhớ `list[f64]`),
  nên số đối thủ được **chia tuyến tính 8** và ghi rõ `ESTIMATED`.

`Reference / TKV > 1` = `.tkv` nhanh hơn tham chiếu; `< 1` = `.tkv` chậm hơn.

## Kết quả đo thực tế

| Workload | TorchVision (tham chiếu) | TokenVector `.tkv` (LIVE) | Reference / TKV |
|---|---:|---:|---:|
| B1 640×480 → 224×224 CHW ImageNet | 2.0770 ms | **3.1998 ms** | 0.65× (chậm hơn) |
| B2 3840×2160 → 224×224 CHW | 20.1240 ms | **4.6494 ms** | **4.33× (nhanh hơn)** |
| B3 NMS 1.000 boxes | 0.9982 ms | **6.1192 ms** | 0.16× (chậm hơn) |
| B4 trilinear 128×256×256 → 64×128×128 | 3.9500 ms | **41.4928 ms** | 0.10× (chậm hơn) |
| B5 batch N=16 (ref ước lượng từ N=128) | 25.6825 ms | **208.9595 ms** | 0.12× (chậm hơn) |

## Giải thích

- Bản `.tkv` là port **thuần TokenVector**: dữ liệu là `list[f64]` được quản lý
  bởi GC và các kernel chạy **scalar** (không có AVX2/FMA, không có bộ đệm
  unmanaged zero-GC của engine C# gốc). Vì các con số đối thủ trong
  `BENCHMARKS.md` là so với engine C# tối ưu, phần lớn workload `.tkv` chậm hơn
  là kết quả **dự kiến**, không phải lỗi.
- B2 nhanh hơn vì bộ lọc resize của đối thủ phải xử lý toàn bộ ảnh 4K, trong
  khi kernel fused của `.tkv` chỉ lấy mẫu tại các tọa độ đầu ra 224×224.
- Đây **không** phải phép đo đối thủ trực tiếp: để có head-to-head thật cần
  chạy script Python gốc trên máy có PyTorch/TorchVision và đối chiếu với cột
  LIVE ở trên.

## Lệnh tái tạo

```powershell
cd D:\TokenVector.Vision
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -Entry benchmarks\competitor_comparison.tkv -Output dist\competitor_comparison.exe
.\dist\competitor_comparison.exe
```
