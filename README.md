# Office360

**Office360** is a privacy-first, offline-first, cross-platform all-in-one office and productivity application built with **Flutter**, **Dart**, **GetX**, and **Material Design 3**.

> Every essential utility runs completely on-device without mandatory sign-in or paid APIs.

## Key Features (Implemented in Current Milestone)

- **Adaptive Dashboard**: Global file & tool search, quick actions, favorite tools, continue editing, pinned documents, recently opened/created lists, storage usage breakdown by category, grid/list layout toggle, customizable sections, and `NavigationBar` / `NavigationRail` adaptation.
- **Offline File Manager**: Local folders, file import, rename, duplicate, move, multi-select batch rename/delete, Recycle Bin with restore & permanent delete, tags, favorites, SHA-256 duplicate detection, large file finder, and file metadata inspector.
- **PDF Reader**: Lazy page rasterization & caching, pinch-to-zoom, vertical/horizontal reading modes, dark reading mode, page thumbnails, reading progress bar, remembered last-read page, persisted bookmarks, full-screen reading, print & share.
- **PDF Utility Toolbox**: Pure-Dart vector-preserving **Merge PDF**, **Split PDF** (range extraction), **Compress PDF** (Low/Medium/High quality + lossless stream recompression with original vs compressed savings), **Image to PDF**, and **Watermark / Page Numbers / Rotate**.
- **Document Scanner**: Multi-page import, interactive draggable **4-corner perspective crop**, real on-device enhancement filters (Original, Auto Enhance, Magic Color, Clean Doc, Grayscale, B&W, High Contrast), brightness/contrast adjustments, rotate, and multi-page PDF/JPG export.
- **Image Resizer & Target-KB Compressor**: Resize by px, %, aspect fit, crop-to-fit, fit-with-padding, presets (Passport, Signature, HD, Square), binary-search compression to exact KB targets (10/20/50/100/200/500 KB or custom), batch processing, and quality warnings.
- **QR & Barcode Tools**: Generate Website, Text, Wi-Fi, UPI Payment, Email, Phone, WhatsApp, and Contact (vCard) QR codes plus Code128/Code39/EAN-13 barcodes; export PNG, PDF, or vector SVG; persistent history; confirmation dialog before opening external/payment links.
- **Safe ZIP & Archive Tools**: Create ZIP archives and preview/extract ZIP, TAR, and GZIP with strict **Zip-Slip path traversal** and **zip-bomb** guards.
- **Offline Notes & Notepad**: Color labels, categories, pin-to-top, search, and TXT/PDF export.
- **Calculators**: GST, EMI, SIP, Age, and Unit Converter displaying formulas used.
- **Text Utilities**: Word/character/sentence/reading-time counters, case transforms, trim spaces, remove duplicates, sort lines, JSON formatter/validator, Base64, URL encode, SHA-256/MD5 hashes, and secure password generator.
- **Localization & Theming**: English, Hindi, and Marathi (`en`, `hi`, `mr`), Material Design 3 light/dark/system themes, and 7 customizable accent colors.

## Documentation

- [ARCHITECTURE.md](ARCHITECTURE.md) — Clean Architecture, module layout, and navigation diagram
- [DEPENDENCY_PLAN.md](DEPENDENCY_PLAN.md) — Open-source dependencies, licenses & commercial SDK notes
- [PLATFORM_COMPATIBILITY.md](PLATFORM_COMPATIBILITY.md) — Feature support matrix across Android, iOS, Windows, macOS, Linux & Web
- [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) — Hive CE boxes & SharedPreferences schema
- [DEVELOPMENT_STATUS.md](DEVELOPMENT_STATUS.md) — Roadmap & module verification tracker

## Getting Started

```bash
# 1. Verify Flutter toolchain (tested on Flutter 3.50.0 / Dart 3.14.0)
flutter --version

# 2. Install packages
flutter pub get

# 3. Static analysis
flutter analyze

# 4. Run unit & widget tests
flutter test

# 5. Run on connected device / desktop / web
flutter run -d chrome      # Web
flutter run -d linux       # Linux desktop
flutter run -d android     # Android
flutter run -d ios         # iOS
```

## Release Builds

```bash
flutter build apk --release          # Android APK
flutter build appbundle --release    # Android Play Store Bundle
flutter build ipa --release          # iOS (on macOS with Xcode)
flutter build web --release          # Web
flutter build linux --release        # Linux desktop
flutter build windows --release      # Windows desktop
flutter build macos --release        # macOS desktop
```
