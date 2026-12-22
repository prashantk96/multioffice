# Office360 — Platform Feature Compatibility Matrix

Legend:
- **Full** — Fully supported offline in the current phase
- **Fallback** — Supported with cross-platform fallback (e.g. file import instead of live camera)
- **Planned** — Scheduled in Phases 2–4
- **N/A** — Unsupported by platform OS / browser sandbox

| Feature | Android | iOS | Windows | macOS | Linux | Web |
|---|:---:|:---:|:---:|:---:|:---:|:---:|
| Adaptive Dashboard & Global Search | Full | Full | Full | Full | Full | Full |
| Light/Dark Theme, Accent & EN/HI/MR i18n | Full | Full | Full | Full | Full | Full |
| Local File Manager & Recycle Bin | Full | Full | Full | Full | Full | Fallback (session/memory) |
| Duplicate Detection (SHA-256) | Full | Full | Full | Full | Full | Full |
| PDF Reader (Raster, Zoom, Bookmarks, Dark Mode) | Full | Full | Full | Full | Full | Full |
| PDF Merge & Split (Pure-Dart Engine) | Full | Full | Full | Full | Full | Full |
| PDF Compress (Low/Med/High/Custom) | Full | Full | Full | Full | Full | Full |
| PDF Rotate / Watermark / Page Numbers | Full | Full | Full | Full | Full | Full |
| Image to PDF (Multi-page) | Full | Full | Full | Full | Full | Full |
| Image Resizer & Target-KB Compressor | Full | Full | Full | Full | Full | Full |
| Batch Image Optimization | Full | Full | Full | Full | Full | Full |
| Document Scanner (4-Corner Crop & Filters) | Full | Full | Fallback (import) | Fallback (import) | Fallback (import) | Fallback (import) |
| Live Camera Document Edge Detection | Planned | Planned | N/A | N/A | N/A | N/A |
| QR & Barcode Generator (PNG/SVG/PDF) | Full | Full | Full | Full | Full | Full |
| QR Live Camera Scanner | Planned | Planned | Fallback (manual/file) | Planned | Fallback (manual/file) | Planned |
| Safe ZIP Create / Extract (Anti-Zip-Slip) | Full | Full | Full | Full | Full | Full |
| Offline Notes & Notepad | Full | Full | Full | Full | Full | Full |
| Calculators (Basic, GST, EMI, SIP, Unit, Age) | Full | Full | Full | Full | Full | Full |
| Text Utilities (Count, Case, JSON, Base64, Hash) | Full | Full | Full | Full | Full | Full |
| Word / DOCX Editor + 7 Templates | Full | Full | Full | Full | Full | Full |
| Spreadsheet / XLSX Editor + Formula Engine | Full | Full | Full | Full | Full | Full |
| PDF Page Editor & Stamp Annotations | Full | Full | Full | Full | Full | Full |
| Digital Signature & E-Sign Studio | Full | Full | Full | Full | Full | Full |
| Document Converter (DOCX/XLSX/CSV/HTML/PDF/Img) | Full | Full | Full | Full | Full | Full |
| Presentation / PPTX Editor | Planned | Planned | Planned | Planned | Planned | Planned |
| On-Device Live OCR (EN / HI / MR) | Planned (adapter ready) | Planned (adapter ready) | Fallback (text workspace) | Fallback (text workspace) | Fallback (text workspace) | Fallback (text workspace) |
| Biometric App Lock & Encrypted Vault | Planned | Planned | Planned | Planned | Planned | N/A |
| Optional AI Assistant (BYO API Key) | Planned | Planned | Planned | Planned | Planned | Planned |
| Audio / Video Trimming & Compression | Planned | Planned | Planned | Planned | Planned | N/A |
