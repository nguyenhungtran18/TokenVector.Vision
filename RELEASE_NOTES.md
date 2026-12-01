# TokenVector.Vision Release Notes — v1.0.1

**Release date:** December 2026  
**Source:** 100% TokenVector (`.tkv`), 22 modules, no C# / no `.csproj` / no `.sln`  
**Build tool:** `tkvc-tv.exe` v1.0.15 (`tools\build_tokenvector.ps1`)  
**Platform:** Windows 10/11 x64 for the native viewer; `.tkv` modules are compiler-portable

---

## Summary

v1.0.1 completes the migration from the original C# engine to a pure TokenVector
implementation and ships the native Windows image viewer. It is a **breaking
release** for consumers of the old `TokenVector.Vision.dll` NuGet assembly.

---

## Added

- **Pure-TKV library:** 22 `.tkv` modules, ~320 functions, 18 records. All
  previous engine modules (buffers, codecs, transforms, filters, detection,
  datasets, Numerics bridge, volumetric 3D) are implemented in TokenVector.
- **Native image viewer:** `tools\TokenVectorApp.ps1` (WPF, PowerShell-hosted,
  no `.cs`) plus standalone launcher `dist\app\TokenVector.exe` and
  `tools\install_tokenvector_app.ps1` (icon, `.cmd` fallback, Desktop/Start Menu
  shortcuts). The launcher runs in-process as `TokenVector`, not
  `powershell.exe`, and bypasses machine `Restricted` policy internally.
- **Broad format support in the viewer:** WIC direct for PNG/JPEG/GIF/TIFF/ICO;
  pure-TKV pipeline for BMP/QOI/PNM and for channel/compare/box operations.
- **Oversized-image rendering:** 4K and 2560×1440 images are fitted and centred
  via a `Canvas` host and computed `TranslateTransform` (the old `Grid` centring
  clipped large images).
- **NuGet 1.0.1 content/tool packages** built from the repository:
  `TokenVector.Vision.1.0.1.nupkg` and
  `TokenVector.Vision.Benchmarks.1.0.1.nupkg`.
- **Hardened tests:** the packaged-exe test now clears
  `PSExecutionPolicyPreference` to simulate a real double-click, captures the
  window with `PrintWindow` (focus-independent), and verifies large-image pixels.

---

## Changed / breaking

- All `.cs`, `.csproj`, `.sln`, `.props` and `.targets` files were removed from
  the repository. `dist\bin` no longer ships a managed `TokenVector.Vision.dll`.
- **NuGet package layout changed:** `TokenVector.Vision` is now a content/tool
  package containing `.tkv` modules and native executables. There is no
  `lib/net8.0` assembly to `PackageReference` against. Use `nuget install` (or
  a local source) to obtain the sources/tools.
- **PIL fallback was removed.** `view_image.ps1` and the app now pick exactly one
  decoder per format (pure TKV for BMP/QOI/PNM, Windows WIC for PNG/JPEG/GIF/
  TIFF/ICO/WebP). Unsupported formats and decode failures return `exit_code=3`
  instead of silently trying another backend. PIL/OpenCV remain test-only tooling.
- Benchmarks are pure-TKV measurements. The old C# AVX2/zero-GC numbers were
  removed from the main README and benchmark report; historical analysis files
  are marked as such.
- Documentation was rewritten for v1.0.1 in English and Vietnamese: README,
  user guides, release notes, test report, benchmarks, syntax specification.

---

## Fixed

- Double-clicking the launcher no longer shows “running scripts is disabled”
  under `Restricted` execution policy.
- Images larger than the viewport no longer render blank or off-screen.
- The app icon PNG is loaded into memory and frozen, so it no longer locks
  `tokenvector.png` during reinstall.
- Viewer screenshot tests no longer fail spuriously when another window is in
  front (they use `PrintWindow`).

---

## Verification

| Check | Result |
|---|---|
| `tools\build_tokenvector.ps1 -VerifyOnly` | `compiler_exit=0` |
| `tools\run_tokenvector_tests.ps1` | **13 / 13 files, 599 checks, 0 fail** |
| `tools\run_viewer_tests.ps1` | **8 / 8 files, 148 checks, 0 fail** |
| Packaged `.exe`, clean environment | process `TokenVector`, real window, large-image pixels 44/44 |
| Real user photos | 228×405 JPEG and 3840×2160 JPEG open fitted/centred |

---

## Upgrade notes

1. Do not expect to compile against `TokenVector.Vision.dll`; port call sites to
   `.tkv` using [`USER_GUIDE.md`](USER_GUIDE.md).
2. Install the viewer with
   `powershell -NoProfile -ExecutionPolicy Bypass -File tools\install_tokenvector_app.ps1`.
3. Local NuGet source: `dist\nuget\`. Install with
   `nuget install TokenVector.Vision -Version 1.0.1 -Source .\dist\nuget`.
4. `TokenVector.Numerics` 1.0.1 remains a dependency from its own repository.

---

## License

MIT License. Copyright (c) 2026 TokenVector Project Team.
