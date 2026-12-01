# Ghi chú Phát hành TokenVector.Vision — v1.0.1

**Ngày phát hành:** Tháng 12, 2026  
**Nguồn:** 100% TokenVector (`.tkv`), 22 module, không C# / không `.csproj` / không `.sln`  
**Công cụ build:** `tkvc-tv.exe` v1.0.15 (`tools\build_tokenvector.ps1`)  
**Nền tảng:** Windows 10/11 x64 cho ứng dụng native; module `.tkv` phụ thuộc compiler

---

## Tóm tắt

v1.0.1 hoàn tất chuyển đổi từ engine C# sang implementation thuần TokenVector và
phát hành ứng dụng xem ảnh native trên Windows. Đây là phiên bản **breaking** với
người dùng DLL `TokenVector.Vision.dll` của bản cũ.

---

## Thêm mới

- **Thư viện thuần TKV:** 22 module `.tkv`, ~320 hàm, 18 record. Toàn bộ module
  cũ (buffer, codec, transform, filter, detection, dataset, Numerics bridge,
  volume 3D) đã có bản TokenVector.
- **Ứng dụng xem ảnh native:** `tools\TokenVectorApp.ps1` (WPF, host PowerShell,
  không `.cs`) cùng launcher độc lập `dist\app\TokenVector.exe` và
  `tools\install_tokenvector_app.ps1` (icon, fallback `.cmd`, shortcut Desktop /
  Start Menu). Launcher chạy ngay trong tiến trình `TokenVector`, không phải
  `powershell.exe`, và tự bypass policy `Restricted` của máy.
- **Hỗ trợ định dạng rộng trong viewer:** WIC trực tiếp cho PNG/JPEG/GIF/TIFF/ICO;
  pipeline thuần TKV cho BMP/QOI/PNM và các thao tác channel/compare/box.
- **Render ảnh lớn:** ảnh 4K và 2560×1440 được fit và canh giữa qua host `Canvas`
  + `TranslateTransform` tính toán (cách căn giữa bằng `Grid` cũ cắt ảnh lớn).
- **Gói NuGet 1.0.1 dạng content/tool** đóng gói từ repo:
  `TokenVector.Vision.1.0.1.nupkg` và
  `TokenVector.Vision.Benchmarks.1.0.1.nupkg`.
- **Test chặt chẽ hơn:** test `.exe` xoá `PSExecutionPolicyPreference` để mô phỏng
  double-click thật, chụp cửa sổ bằng `PrintWindow` (không phụ thuộc focus) và
  kiểm tra pixel của ảnh lớn.

---

## Thay đổi / breaking

- Mọi file `.cs`, `.csproj`, `.sln`, `.props`, `.targets` đã bị xoá khỏi repo.
  `dist\bin` không còn phát hành assembly managed `TokenVector.Vision.dll`.
- **Layout gói NuGet thay đổi:** `TokenVector.Vision` giờ là content/tool package
  chứa source `.tkv` và executable native. Không còn `lib/net8.0` để
  `PackageReference`; dùng `nuget install` (hoặc local source) để lấy source/tool.
- **Đã bỏ fallback PIL.** `view_image.ps1` và app giờ chọn đúng **một** decoder
  cho mỗi định dạng (pure TKV cho BMP/QOI/PNM, Windows WIC cho PNG/JPEG/GIF/
  TIFF/ICO/WebP). Định dạng không hỗ trợ hoặc decode lỗi trả `exit_code=3`, không
  âm thầm thử backend khác. PIL/OpenCV chỉ còn là tooling test.
- Benchmark giờ là số đo thuần TKV. Số C# AVX2/zero-GC cũ bị loại khỏi README và
  báo cáo benchmark chính; các file phân tích lịch sử được ghi rõ là historical.
- Tài liệu được viết lại cho v1.0.1 ở cả tiếng Anh và tiếng Việt: README, hướng
  dẫn sử dụng, release notes, báo cáo test, benchmark, đặc tả cú pháp.

---

## Đã sửa

- Double-click launcher không còn hộp thoại “running scripts is disabled” khi
  máy để ExecutionPolicy `Restricted`.
- Ảnh lớn hơn cửa sổ không còn bị trống hoặc vẽ lệch góc.
- Icon PNG được nạp vào bộ nhớ và `Freeze`, không còn khoá `tokenvector.png` khi
  cài lại.
- Test chụp viewer không còn đỏ oan khi cửa sổ khác đang foreground (dùng
  `PrintWindow`).

---

## Kiểm chứng

| Kiểm tra | Kết quả |
|---|---|
| `tools\build_tokenvector.ps1 -VerifyOnly` | `compiler_exit=0` |
| `tools\run_tokenvector_tests.ps1` | **13 / 13 file, 599 check, 0 fail** |
| `tools\run_viewer_tests.ps1` | **8 / 8 file, 148 check, 0 fail** |
| `.exe` đóng gói, môi trường sạch | process `TokenVector`, cửa sổ thật, pixel ảnh lớn 44/44 |
| Ảnh người dùng thật | JPEG 228×405 và JPEG 3840×2160 mở đúng, fit/canh giữa |

---

## Ghi chú nâng cấp

1. Đừng kỳ vọng biên dịch qua `TokenVector.Vision.dll`; chuyển call site sang
   `.tkv` theo [`USER_GUIDE_VI.md`](USER_GUIDE_VI.md).
2. Cài viewer bằng
   `powershell -NoProfile -ExecutionPolicy Bypass -File tools\install_tokenvector_app.ps1`.
3. NuGet source cục bộ: `dist\nuget\`. Cài bằng
   `nuget install TokenVector.Vision -Version 1.0.1 -Source .\dist\nuget`.
4. `TokenVector.Numerics` 1.0.1 vẫn là dependency từ repo riêng.

---

## Giấy phép

MIT License. Copyright (c) 2026 TokenVector Project Team.
