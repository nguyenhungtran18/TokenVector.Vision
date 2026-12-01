# Đo tính năng & hiệu năng TRỰC TIẾP với đối thủ (LIVE) — sau 3 vòng tối ưu

Cập nhật: 2026-11-29 · Cùng một máy Windows · Không dùng số liệu tham chiếu cũ.

## 1. Môi trường & cách đo

| Thành phần | Phiên bản |
|---|---|
| TokenVector `.tkv` | `dist\competitor_comparison.exe`, timer `time_perf()` |
| OpenCV | `opencv-python-headless 5.1.0.95` + NumPy 2.5.5 |
| PyTorch / TorchVision | `torch 2.15.0+cpu`, `torchvision 0.29.2+cpu`, `num_threads=1` |
| Python | 3.12.9 embed (ngoài repo) |
| Iteration | B1 500, B2 50, B3 1000, B4 30, B5 10 — giống nhau mọi bên |

---

## 2. Đo tính năng (functional correctness)

| Phép đo | Kết quả |
|---|---|
| Resize nearest vs OpenCV | **max diff = 0, exact = True** |
| Fused bilinear → CHW | max diff `0.001961`, mean `0.000436`, 100% ≤ 2/255 |
| Smoke suite | **9/9 PASS** (gồm NMS sau khi inline + early-reject) |

---

## 3. Hiệu năng LIVE: ban đầu → sau sửa (ms/iteration)

| Workload | Ban đầu | Vòng 1 | Vòng 2 | **Vòng 3 (cuối)** | OpenCV | TorchVision | Kết quả cuối |
|---|---:|---:|---:|---:|---:|---:|---|
| B1 640×480→224×224 | 3.1531 | 1.6732 | 1.7572 | **1.7669** | 2.2299 | 5.8553 | **TKV nhanh nhất** (1,26× OpenCV, 3,3× TV) |
| B2 4K→224×224 | 4.6713 | 2.6901 | 2.4024 | **2.2784** | 2.1147 | 144.8782 | OpenCV thắng 1,08×; TKV thắng TV 64× |
| B3 NMS 1000 box (scalar) | 6.2135 | 5.0062 | 4.2689 | 3,9988 | 7.4271 | 0.9496 | TV thắng 4,2× |
| B3 NMS 1000 box (**AVX2 helper**) | — | — | — | **1,8978** | 7,4271 | 0,9496 | TV thắng **1,9×** (giảm từ 4,2×) |
| B4 trilinear 3D | 42.7153 | 32.4510 | 23.2065 | **23.2367** | — | 26.0367 | **TKV thắng TV 1,12×** |
| B5 batch×16 | 217.6718 | 41.6059 | 40.5615 | **40.3738** | — | 101.3389 | **TKV thắng TV 2,51×** |

### Những gì đã sửa

**Vòng 1** — `resize_normalize_chw_into`, `stack_nchw_into`, tái dùng volume đích,
inline IoU trong `nms_filter` (xem `PERF_TKV_LOSS_ANALYSIS.md`).

**Vòng 2** —
- `vol3d_resample_trilinear_into`: hoist `data_f`/`data_b` ra local (bỏ ~9 `ldfld`/voxel)
  + fast path `channels == 1` → B4 `32.5→23.2 ms`.
- `resize_normalize_chw_into`: tiền tính bảng offset `off0/off1/ax0/ax1` (bỏ 2 mul + 1 sub/pixel)
  + hoist `input.data`/`target.data` → B2 `2.69→2.40 ms`.
- `nms_filter`: early reject 4 compares cho cặp không chồng nhau → B3 `5.01→4.27 ms`.
- **Vòng 3**: tiền tính `areas[]` cho mọi box, hoist class id, bỏ 2 nhánh clamp thừa
  trong tính union (tọa độ đã normalize ở `BoxSet.add`) → B3 `4.27→3.95 ms`.

### Còn thua

- B2: kernel scalar `f64` vẫn chậm hơn kernel AVX2 của OpenCV ~1,14×.
- B3: `torchvision.ops.nms` C++ vẫn nhanh hơn **1,9×** (đã giảm từ 4,2× nhờ helper AVX2 `TkvAvx2.dll`: full greedy NMS + `Vector<float>` chạy trong 1 native call; `smoke_nms_avx2.tkv` khớp 300/300 index với bản scalar).
- Nguyên nhân còn lại: `List<double>` + thiếu SIMD. Hướng tiếp theo: `f32`/`f32buf`/`simd_*`.

> ⚠️ Không trộn với `BENCHMARKS.md` (engine C# gốc AVX2 + unmanaged zero-GC).

---

## 4. Tái tạo

```powershell
cd D:\TokenVector.Vision
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_tokenvector.ps1 -Entry benchmarks\competitor_comparison.tkv -Output dist\competitor_comparison.exe
.\dist\competitor_comparison.exe
```
