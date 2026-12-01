# Đối thủ Vision cho TokenVector.Vision (v1.0.1)

Cập nhật: tháng 12, 2026. Nguồn: tài liệu chính thức của từng đối thủ và các
phép đo LIVE trong repo. TokenVector.Vision hiện là **thuần `.tkv`**; mọi con số
benchmark trong repo đều là số đo của bản `.tkv`, không phải của engine C# cũ.

---

## 1. Tiêu chí chọn đối thủ

TokenVector.Vision cạnh tranh ở 6 điểm: (1) resize/normalize/chuẩn bị tensor CHW,
(2) xử lý 4K/stream, (3) NMS, (4) resample 3D, (5) batch dataloader,
(6) filter/annotation. Đối thủ phải chạm ít nhất một trong các điểm đó.

---

## 2. Bảng đối thủ theo nhóm

| Đối thủ | Nhóm | Điểm mạnh | Workload so được | Ghi chú |
|---|---|---|---|---|
| **TorchVision `transforms.v2`** | Deep-learning preprocessing | Chuẩn công nghiệp, tensor-first, CHW/NCHW, `ToDtype(scale=True)`, `Normalize` | B1, B2, B5 | Đối thủ LIVE chính, đo cùng máy |
| **NVIDIA DALI** | Data loading GPU | `fn.resize`, `fn.crop_mirror_normalize`, `fn.stack`, decoder GPU, prefetch, 3D | B1, B2, B5, B4 | Cần GPU NVIDIA; throughput batch rất mạnh |
| **OpenCV 5.x** | CV tổng quát | `cv::resize`, `cv::dnn::NMSBoxes`, SIMD/IPP | B1, B2, B3, filter | Có cả CPU/CUDA tùy build |
| **libvips** | Ảnh tiết kiệm bộ nhớ | demand-driven, đa luồng ngang, ~300 ops | B1, B2 | Mạnh cho 4K; không có NMS/tensor CHW chuyên dụng |
| **SixLabors.ImageSharp** | .NET managed | fully managed, SIMD, codec BMP/PNG/JPEG/WebP | B1, B2, codec | Đối thủ ngoài hệ sinh thái TKV |
| **SkiaSharp** | .NET ↔ Skia | 2D rendering native Skia | Drawing / painter | So được phần box/text, không phải tensor |
| **Albumentations** | Augmentation CPU | nhiều augmentation, dùng với OpenCV | B1, filter | Python-only |
| **Kornia / Kornia CUDA** | differentiable CV | GPU tensor ops, augmentation | B3, B4 | Cần PyTorch |
| **PyTorch `F.interpolate`** | 3D resample | trilinear/nearest/area, CUDA | B4 | Đối thủ B4 trong benchmark |
| **MONAI / TorchIO / SimpleITK** | 3D y tế | resample/volume chuyên sâu | B4 | Ngách của `Volume3D*` |
| **TensorRT / mmcv / torchvision.ops** | NMS | NMS tối ưu GPU/C++ | B3 | `torchvision.ops.nms` là baseline B3 |

---

## 3. Xếp hạng đối thủ đáng đo nhất

1. **TorchVision v2** — baseline có số LIVE trong
   [`BENCHMARKS.md`](BENCHMARKS.md).
2. **NVIDIA DALI** — đại diện cho pipeline tối ưu GPU + prefetch; nếu TKV thua
   ở đây thì không nên quảng cáo “nhanh nhất”.
3. **OpenCV 5.x** — phủ resize lẫn NMS, dễ cài trên Windows.
4. **libvips** — đối thủ xử lý 4K tốn ít RAM.
5. **ImageSharp + SkiaSharp** — đối thủ codec/annotation ngoài hệ TKV.

---

## 4. Ánh xạ workload → API đối thủ

| Workload TokenVector | TorchVision | DALI | OpenCV | libvips |
|---|---|---|---|---|
| `resize_normalize_chw` (B1) | `v2.Compose([ToDtype(float32, scale=True), Resize((224,224)), Normalize(...)])` | `fn.resize` + `fn.crop_mirror_normalize` | `cv.resize` + `convertTo` + split/merge | `im.resize(224/640, ...)` + linear |
| 4K (B2) | pipeline trên, input `3x2160x3840` | `fn.decoders.image` + `fn.resize` (mixed) | `cv.resize` | `vips.thumbnail` (streaming) |
| NMS (B3) | `torchvision.ops.nms(boxes, scores, 0.5)` | — | `cv.dnn.NMSBoxes(boxes, scores, 0.25, 0.5)` | — |
| Trilinear 3D (B4) | `F.interpolate(vol, size=(64,128,128), mode="trilinear")` | `fn.resize(resize_z=64, resize_x=128, resize_y=128)` | `cv.resize` từng lát | `vips.resize` (2.5D) |
| Batch (B5) | `v2.Compose(...)` trên `Nx3xHxW` + DataLoader | `fn.stack` + prefetch | `cv.resize` song song | thread pool của vips |

---

## 5. Cách đo head-to-head đúng

1. Cùng máy, cùng warm-up (~10 lần), cùng số iteration, cùng input, cùng đơn vị
   ms/FPS.
2. Đo riêng từng bước (decode / resize / normalize / transpose) **và** pipeline
   fused, nếu không sẽ so sai kiến trúc 1-pass của TKV.
3. Ghi rõ backend: scalar / SIMD / GPU / native wrapper; ghi rõ quản lý bộ nhớ.
4. Chạy `benchmarks\competitor_comparison.tkv` để lấy cột **LIVE** của TKV, sau
   đó điền số đối thủ đo được vào `BENCHMARK_COMPETITOR_TKV.md`.
5. Không dùng input trùng lặp/cache để làm đẹp số

> **Lưu ý quan trọng:** các số cũ trong tài liệu lịch sử có thể thuộc về engine
> C# đã xoá. Chỉ dùng bảng trong [`BENCHMARKS.md`](BENCHMARKS.md),
> [`PURE_TKV_SIMD_RESULTS.md`](PURE_TKV_SIMD_RESULTS.md) và
> [`BENCHMARK_E2E.md`](BENCHMARK_E2E.md) khi nói về hiệu năng v1.0.1.

---

## 6. Cài đặt gợi ý khi cần đo thật

```powershell
# Python + TorchVision (B1/B2/B3/B4/B5)
pip install torch torchvision numpy

# NVIDIA DALI (GPU)
pip install nvidia-dali-cuda120

# OpenCV (B1/B2/B3)
pip install opencv-python-headless

# 3D y tế (B4)
pip install monai SimpleITK
```

Khung đo có sẵn: `benchmarks\competitor_comparison.tkv` và
`benchmarks\torchvision_benchmark.tkv`. Tooling Python chỉ nằm ngoài sản phẩm.

---

## 7. References

- TorchVision transforms v2: https://docs.pytorch.org/vision/stable/transforms.html
- NVIDIA DALI: https://docs.nvidia.com/deeplearning/dali/user-guide/docs/
- OpenCV: https://github.com/opencv/opencv — https://docs.opencv.org/5.x/
- libvips: https://www.libvips.org/
- ImageSharp: https://github.com/SixLabors/ImageSharp
- SkiaSharp: https://github.com/mono/SkiaSharp
