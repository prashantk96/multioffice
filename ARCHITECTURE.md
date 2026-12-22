# Office360 — System Architecture

Office360 is an offline-first, cross-platform office and productivity application built with **Flutter**, **Dart**, **GetX**, and **Material Design 3**, organized around a modular feature-first Clean Architecture.

## 1. Architectural Principles

1. **Offline-First & Privacy-Preserving**: All essential document, PDF, image, scanner, archive, and QR utilities execute locally on device with zero mandatory login or cloud uploads.
2. **Feature-First Clean Architecture**: Every module owns its `data/`, `domain/`, `presentation/`, `controllers/`, and `bindings/` layers, communicating with shared processing engines through interfaces in `lib/core/`.
3. **Isolate-Offloaded Heavy Processing**: Image resizing/compression, document enhancement filters, PDF generation, and SHA-256 checksums run in background isolates via `compute()` / `Isolate.run()` so the UI remains responsive at 60/120 fps.
4. **Adaptive Cross-Platform Shell**: Compact viewports (< 700 dp) use a Material 3 bottom `NavigationBar` (`Home`, `Files`, `Create`, `Tools`, `Settings`); tablet and desktop viewports (≥ 700 dp) automatically adapt to a `NavigationRail` with expanded labels on wide screens (≥ 1100 dp).
5. **No Dummy Controls**: Every visible tool card and action routes to an executable, tested screen or explicitly reports platform unavailability via the compatibility matrix.

## 2. Directory Structure

```text
lib/
├── main.dart
├── app/
│   ├── routes/
│   │   ├── app_pages.dart          # GetPage route definitions & lazy bindings
│   │   └── app_routes.dart         # Typed route constants
│   ├── bindings/
│   │   └── initial_binding.dart    # Core singleton services & controllers
│   ├── themes/
│   │   ├── app_colors.dart         # Brand, accent presets & file-type colors
│   │   └── app_theme.dart          # Material 3 light/dark ThemeData factory
│   └── localization/
│       └── app_translations.dart   # English (en), Hindi (hi), Marathi (mr)
├── core/
│   ├── constants/
│   │   ├── app_constants.dart      # App metadata, limits, file extensions
│   │   └── tool_catalog.dart       # Registry of all tools, categories & metadata
│   ├── errors/
│   │   └── app_exceptions.dart     # Typed domain & processing exceptions
│   ├── models/
│   │   ├── file_item.dart          # Local file metadata, tags, favorite, recycle state
│   │   ├── pdf_bookmark.dart       # Reading progress & bookmarks
│   │   ├── qr_history_item.dart    # Generated/scanned QR & barcode log
│   │   └── tool_item.dart          # Tool descriptor for search & dashboard
│   ├── processing/
│   │   ├── pdf_engine.dart         # Pure-Dart PDF parser/writer + pdf pkg engine
│   │   ├── image_engine.dart       # Isolate-safe resize, target-KB compress & filters
│   │   └── archive_engine.dart     # Safe ZIP/TAR/GZIP engine (path traversal guard)
│   ├── services/
│   │   ├── file_storage_service.dart   # App sandbox workspace, recycle bin, cache
│   │   ├── hash_service.dart           # SHA-256 duplicate & integrity hashing
│   │   └── share_service.dart          # Cross-platform share & open URL confirmation
│   ├── storage/
│   │   └── local_db_service.dart   # Offline Hive CE + SharedPreferences persistence
│   ├── utils/
│   │   └── formatters.dart         # File size, date, percentage & duration helpers
│   └── widgets/
│       ├── adaptive_scaffold.dart  # Responsive NavigationBar / NavigationRail shell
│       ├── create_action_sheet.dart# Quick-create bottom sheet / dialog
│       ├── empty_state_view.dart   # Consistent empty state & error banners
│       ├── file_type_badge.dart    # Color-coded file type icon badge
│       └── section_header.dart     # Reusable dashboard/tool section header
└── features/
    ├── dashboard/                  # Home dashboard, global search, customization
    ├── file_manager/               # Local files, folders, recycle bin, duplicates
    ├── pdf_reader/                 # High-perf PDF viewer, bookmarks, dark mode
    ├── pdf_tools/                  # Merge, split, compress, image-to-PDF, rotate, watermark
    ├── image_tools/                # Resize, target-KB compress, batch optimization
    ├── document_scanner/           # Multi-page scan, 4-corner crop, enhance filters
    ├── qr_barcode/                 # QR & barcode generator, history, safe actions
    ├── notes/                      # Offline notes & notepad (Phase 2 foundation)
    ├── calculators/                # Everyday & financial calculators (Phase 2)
    ├── text_tools/                 # Word count, case, Base64, JSON, password gen
    ├── archive_tools/              # ZIP create/extract with security guards
    └── settings/                   # Theme, accent, language, dashboard, storage
```

Planned feature modules for Phases 2–4 plug into the exact same structure: `word_editor/`, `spreadsheet_editor/`, `presentation_editor/`, `pdf_editor/`, `ocr/`, `file_converter/`, `image_editor/`, `application_photo_tools/`, `signature/`, `task_manager/`, `business_tools/`, `media_tools/`, `ai_assistant/`, `batch_processing/`.

## 3. Navigation & State Flow

```mermaid
flowchart TD
    Main["main.dart"] --> Init["InitialBinding (Hive CE, FileStorage, Settings, FileRepo)"]
    Init --> Shell["AdaptiveShellView (Home / Files / Create / Tools / Settings)"]
    Shell --> Dashboard["DashboardController"]
    Shell --> FileManager["FileManagerController"]
    Shell --> CreateSheet["Create Quick-Action Menu"]
    Shell --> ToolsHub["Tools Catalog View"]
    Shell --> Settings["SettingsController"]

    Dashboard --> GlobalSearch["Global File & Tool Search"]
    CreateSheet --> Scanner["DocumentScannerView"]
    CreateSheet --> ImgToPdf["PdfToolsView (Image to PDF)"]
    CreateSheet --> Notes["NotesView"]
    CreateSheet --> QrTool["QrBarcodeView"]

    FileManager --> PdfReader["PdfReaderView"]
    ToolsHub --> PdfTools["PdfToolsView"]
    ToolsHub --> ImageTools["ImageToolsView"]
    ToolsHub --> Scanner
    ToolsHub --> QrTool
    ToolsHub --> ArchiveTools["ArchiveToolsView"]
    ToolsHub --> Notes
    ToolsHub --> Calculators["CalculatorsView"]
    ToolsHub --> TextTools["TextToolsView"]
```

## 4. Isolate & Processing Pipeline

- Heavy operations accept **transferable primitives** (`Uint8List`, `String` file paths, immutable option objects) so they execute cleanly inside `Isolate.run()` / `compute()`.
- Every output file is validated (non-empty, expected magic header bytes such as `%PDF-` or valid image decoding) before being indexed in `FileStorageService`.
- Original user files are never overwritten without explicit confirmation; outputs are saved with unique collision-safe filenames (`name_compressed.jpg`, `merged_20261222_...pdf`).
