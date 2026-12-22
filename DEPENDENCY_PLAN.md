# Office360 — Dependency Plan & Licensing

All core dependencies are open-source and verified against **Flutter 3.50.0 / Dart 3.14.0**.

## 1. Active Production Dependencies (Phase 1+)

| Package | Version | License | Purpose |
|---|---|---|---|
| `get` | `^4.7.3` | MIT | State management, dependency injection, routing, localization |
| `hive_ce` | `^2.26.1` | Apache-2.0 | Pure-Dart offline NoSQL local database (cross-platform incl. Web/Linux) |
| `shared_preferences` | `^2.5.6` | BSD-3-Clause | Lightweight settings, theme, accent, language & dashboard prefs |
| `path_provider` | `^2.1.7` | BSD-3-Clause | Platform app documents, cache & temporary directories |
| `path` | `^1.9.1` | BSD-3-Clause | Cross-platform path manipulation |
| `file_picker` | `^13.6.3` | MIT | Native file import dialogs across Android, iOS, Desktop, Web |
| `share_plus` | `^13.3.1` | BSD-3-Clause | Native share sheets for files and text |
| `pdf` | `^3.14.0` | Apache-2.0 | Pure-Dart PDF generation (Image-to-PDF, Scanned PDF, Notes/QR PDF, reports) |
| `printing` | `^6.0.0` | Apache-2.0 | Cross-platform PDF rasterization (thumbnails/reader), print & share |
| `image` | `^4.13.1` | Apache-2.0 | Pure-Dart image decoding, resizing, target-KB compression, filters, warp |
| `archive` | `^4.7.1` | Apache-2.0 | Pure-Dart ZIP/TAR/GZIP archive creation and safe extraction |
| `crypto` | `^3.0.8` | BSD-3-Clause | SHA-256 checksums for duplicate detection and file verification |
| `qr_flutter` | `^4.1.0` | BSD-3-Clause | High-resolution QR code rendering and PNG byte export |
| `barcode` | `^2.2.9` | Apache-2.0 | Pure-Dart vector barcode generation (Code128, EAN-13, UPC, QR SVG) |
| `intl` | `^0.20.3` | BSD-3-Clause | Locale-aware dates, numbers, and currency formatting |
| `uuid` | `^4.7.0` | MIT | RFC-4122 unique identifiers for records & history |
| `url_launcher` | `^6.3.3` | BSD-3-Clause | User-confirmed opening of scanned URLs, email, phone & UPI intents |

## 2. Planned Open-Source Packages (Phases 2–4)

| Module | Candidate Package | License | Notes |
|---|---|---|---|
| Camera Document Scanner | `camera` / `cunning_document_scanner` | BSD-3 / MIT | Native edge detection on Android/iOS; gallery fallback on desktop/web |
| On-Device OCR | `google_mlkit_text_recognition` | Apache-2.0 | Android/iOS only; Devanagari (Hindi/Marathi) & Latin models |
| QR Live Camera | `mobile_scanner` | BSD-3-Clause | Android, iOS, macOS, Web |
| OpenCV Edge/Warp | `opencv_dart` | Apache-2.0 | Optional native FFI binding for advanced document contour detection |
| Word/Rich Text | `flutter_quill` + custom OOXML parser | MIT | Rich text editing + DOCX XML round-trip |
| Spreadsheet Storage | `excel` / `csv` | MIT | Pure-Dart XLSX/CSV read/write |
| Biometric Lock | `local_auth` | BSD-3-Clause | Android/iOS/macOS/Windows |
| Encrypted Vault | `cryptography` + `flutter_secure_storage` | Apache-2.0 / BSD-3 | AES-256-GCM encrypted file vault |
| Local Reminders | `flutter_local_notifications` | BSD-3-Clause | Scheduled offline reminders |
| Optional Cloud | `firebase_core`, `firebase_auth`, `cloud_firestore` | Apache-2.0 | Strictly opt-in; never required for offline tools |
| Audio/Video | `ffmpeg_kit_flutter_new` | LGPL/GPL | Verify codec licensing before distribution |

## 3. Commercial SDK Notes (Avoided by Default)

Office360 prioritizes free, open-source engines and **does not** require paid SDKs for core functionality. For enterprise upgrades requiring fidelity beyond open-source libraries, the following commercial SDKs are documented as optional adapters only:

- **Syncfusion Flutter PDF / XlsIO**: Commercial license required for revenue/team sizes outside Community License eligibility. *Alternative used*: pure-Dart `pdf` + custom `PdfEngine` + `printing`.
- **PSPDFKit / Nutrient / Apryse**: Enterprise licenses for full existing-PDF text reflow editing and cryptographic PDF/A signing.
- **Aspose / LibreOffice Server**: Server-side DOC/PPTX/XLSX high-fidelity layout conversion (requires user opt-in if remote).
