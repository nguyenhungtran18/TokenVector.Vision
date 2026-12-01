# Báo cáo Benchmark TokenVector.Vision (v1.0.1)

Báo cáo này **chỉ chứa số đo thuần TokenVector**. Các con số C# AVX2 / zero-GC
cũ đã bị loại cùng mã nguồn C#; các file phân tích lịch sử được ghi rõ là
historical.

> Số đối thủ được đo trên cùng máy Windows, TKV chạy đơn luồng (`.tkv`
> scalar/SIMD), Python dùng `num_threads=1` / `cv2.setNumThreads(1)`. Mọi đường
> benchmark chạy **uncached**; memoization của viewer không được dùng ở đây.

---

## 1. Môi trường

| Thành phần | Phiên bản / ghi chú |
|---|---|
| Engine đo | TokenVector `.tkv`, `tkvc-tv.exe` v1.0.15 |
| Máy | Windows 11 x64, 28 luồng CPU logic |
| OpenCV | `opencv-python-headless` 5.1.0.95, NumPy 2.5.5 |
| PyTorch / TorchVision | torch 2.15.0+cpu, torchvision 0.29.2+cpu, `num_threads=1` |
| Python | 3.12.9 embed, nằm ngoài repo (tooling) |
| Số iteration | B1 500, B2 50, B3 1000, B4 30, B5 10 — giống nhau mỗi bên |
| Đồng hồ | `time_perf()` trong `.tkv`, `time.perf_counter()` trong harness Python |

---

## 2. Workload kernel (lần chạy fair mới nhất)

Nguồn: [`PURE_TKV_SIMD_RESULTS.md`](PURE_TKV_SIMD_RESULTS.md), 6 lần chạy liên
tiếp uncached. Khoảng là min–max quan sát được.

| Workload | TokenVector `.tkv` | OpenCV 5.1 | TorchVision 0.29 | Kết luận |
|---|---:|---:|---:|---|
| **B1** 640×480 → 224×224 CHW, ImageNet | **1,10–1,28 ms** | 2,01–2,09 ms | 5,68–5,90 ms | TKV thắng cả hai |
| **B2** 3840×2160 → 224×224 CHW | **1,82–2,01 ms** | 2,01–2,40 ms | 143–161 ms | TKV thắng OpenCV |
| **B3** NMS 1000 box, IoU 0,5 | **0,84–0,94 ms** | 7,24–7,74 ms | 0,94–0,97 ms | TKV thắng TorchVision |
| **B4** trilinear 128×256×256 → 64×128×128 | **23,5–24,9 ms** | — | 25,8–29,9 ms | TKV thắng TorchVision |
| **B5** batch N=16 | **39,6–40,4 ms** | — | 96–117 ms | TKV thắng TorchVision |

Lần đo LIVE cùng máy trước harness fair:
[`BENCHMARK_LIVE_COMPETITOR.md`](BENCHMARK_LIVE_COMPETITOR.md) ghi B1 1,77 ms,
B2 2,28 ms, B3 0,84 ms (SIMD), B4 23,24 ms, B5 40,37 ms.

---

## 3. End-to-end trên ảnh thật

Nguồn: [`BENCHMARK_E2E.md`](BENCHMARK_E2E.md). Pipeline:
**decode BMP → resize bilinear 224² → /255 → mean/std ImageNet → CHW float32**.

| Pipeline | TokenVector `.tkv` | OpenCV 5.1 | TorchVision 0.29 |
|---|---:|---:|---:|
| 640×480 resize+normalize (decode ngoài timer) | **2,456 ms** (407 FPS) | 1,900 ms (526 FPS) | — |
| 640×480 fused decode + resize | 3,45 ms | **1,91 ms** | 8,81 ms |
| 640×480 fused decode + resize (fair run) | **1,30–1,74 ms** | 2,01–2,09 ms | — |
| 4K resize+normalize (decode ngoài timer) | **2,554 ms** (392 FPS) | 46,59 ms (21 FPS) | — |
| 4K fused decode + resize | **39,65 ms** (25,2 FPS) | 47,03 ms | 144,23 ms |
| 4K pipeline-only (fair run) | **1,82–2,14 ms** | 2,01–2,34 ms | — |

Kernel fused BMP chỉ lấy các pixel nguồn cần cho lưới 224×224, nên input 4K vẫn
gần chi phí ảnh nhỏ. Fidelity so với OpenCV ở fair E2E:
`max_abs_diff = 1,07e-06` (đường không fused: `0,012805`).

**Lưu ý:** số cũ trong `BENCHMARK_COMPETITOR_TKV.md` dùng dữ liệu tham chiếu và
ước tính N=16 so với N=128; nên ưu tiên bảng LIVE/fair ở trên.

---

## 4. Cách đạt được tốc độ

- `resize_normalize_chw_into` tái dùng buffer đích.
- `vol3d_resample_trilinear_into` hoist field read + fast path 1 kênh
  (B4: 32,45 → 23,21 ms).
- `nms_filter` tiền tính area, early-reject cặp không chồng nhau, inline IoU
  (B3: 6,21 → 3,99 ms scalar; 0,84–0,94 ms với `nms_filter_simd`).
- `list_raw_ptr` + `write_f64_raw` / `read_f64_raw` bỏ ~750k lời gọi ảo
  `List<double>` mỗi lần chạy.
- Helper DLL AVX2 thuần TKV (`dist\TkvAvx2Kernel.dll`, biên dịch từ
  `tools\tkv_avx2_kernel.tkv`) cung cấp `nms_filter_avx2` và
  `resize_bmp_norm_avx2`.

---

## 5. Tái tạo

```powershell
cd D:\TokenVector.Vision

# B1–B5, so sánh LIVE
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 `
  -Entry benchmarks\competitor_comparison.tkv -Output dist\competitor_comparison.exe
.\dist\competitor_comparison.exe

# Chạy fair, uncached
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_fair_benchmark.ps1

# End-to-end ảnh thật
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 `
  -Entry benchmarks\e2e_benchmark.tkv -Output dist\e2e_benchmark.exe
.\dist\e2e_benchmark.exe
```

Không memoization, không cache input, không dùng input trùng lặp để tạo chiến
thắng giả. Xem thêm [`BENCHMARK_COMPETITOR_TKV.md`](BENCHMARK_COMPETITOR_TKV.md),
[`VISION_COMPETITORS.md`](VISION_COMPETITORS.md) và
[`MEMOIZATION_NOTES.md`](MEMOIZATION_NOTES.md).
