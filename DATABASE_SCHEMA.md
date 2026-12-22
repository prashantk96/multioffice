# Office360 — Local Database Schema (Offline-First)

Office360 persists metadata locally using **Hive CE** boxes (cross-platform pure Dart, zero native driver breakage across Android, iOS, Windows, macOS, Linux, and Web) and **SharedPreferences** for lightweight UI preferences. All models serialize cleanly to JSON maps so migration to SQLite/Drift or optional cloud sync requires only a repository swap.

## 1. Hive CE Boxes

### `files_meta` — Document & File Index
Key: `id` (UUID v4)

| Field | Type | Description |
|---|---|---|
| `id` | `String` | Unique document identifier |
| `name` | `String` | Display filename with extension |
| `path` | `String` | Absolute local filesystem path (or virtual key on web) |
| `folder` | `String` | Logical folder relative to Office360 workspace |
| `extension` | `String` | Lowercase extension without dot (`pdf`, `jpg`, `docx`, etc.) |
| `sizeBytes` | `int` | Cached file size in bytes |
| `mimeType` | `String` | Detected MIME type |
| `sha256` | `String?` | Optional content hash for duplicate detection |
| `isPinned` | `bool` | Pinned to dashboard |
| `isFavorite` | `bool` | Marked as favorite |
| `isTrashed` | `bool` | Soft-deleted to Recycle Bin |
| `originalFolder` | `String?` | Folder prior to trash for restore |
| `trashedAt` | `String?` | ISO-8601 timestamp when moved to Recycle Bin |
| `tags` | `List<String>` | User-defined tags |
| `createdAt` | `String` | ISO-8601 creation timestamp |
| `updatedAt` | `String` | ISO-8601 last modification timestamp |
| `lastOpenedAt` | `String?` | ISO-8601 last opened timestamp |

### `pdf_state` — Reading Progress & Bookmarks
Key: `filePath` (or SHA-256 hash when available)

| Field | Type | Description |
|---|---|---|
| `filePath` | `String` | PDF path identifier |
| `lastPage` | `int` | Zero-indexed last-read page |
| `totalPages` | `int` | Total page count |
| `darkMode` | `bool` | Inverted dark reading preference |
| `bookmarks` | `List<int>` | Saved page indices |
| `updatedAt` | `String` | ISO-8601 timestamp |

### `qr_history` — QR & Barcode History
Key: `id` (UUID v4)

| Field | Type | Description |
|---|---|---|
| `id` | `String` | Unique record ID |
| `type` | `String` | `url`, `text`, `wifi`, `vcard`, `email`, `phone`, `whatsapp`, `upi`, `barcode` |
| `label` | `String` | Human-readable summary |
| `payload` | `String` | Encoded QR/barcode payload |
| `isGenerated` | `bool` | `true` if generated, `false` if scanned/imported |
| `createdAt` | `String` | ISO-8601 timestamp |

### `notes` — Offline Notes & Checklists
Key: `id` (UUID v4)

| Field | Type | Description |
|---|---|---|
| `id` | `String` | Unique note ID |
| `title` | `String` | Note heading |
| `content` | `String` | Plain/markdown body text |
| `colorHex` | `int` | Label color |
| `isPinned` | `bool` | Pinned to top |
| `category` | `String` | General, Work, Personal, Study, Meeting |
| `updatedAt` | `String` | ISO-8601 timestamp |

### `processing_history` — File Optimization & Job History
Key: `id` (UUID v4)

| Field | Type | Description |
|---|---|---|
| `id` | `String` | Unique job ID |
| `toolId` | `String` | Tool identifier (`pdf_compress`, `image_compress`, etc.) |
| `inputName` | `String` | Source filename |
| `outputPath` | `String` | Generated artifact path |
| `originalBytes` | `int` | Input size |
| `outputBytes` | `int` | Output size |
| `status` | `String` | `completed`, `failed`, `cancelled` |
| `message` | `String?` | Summary or error message |
| `createdAt` | `String` | ISO-8601 timestamp |

## 2. SharedPreferences Keys

| Key | Type | Default | Description |
|---|---|---|---|
| `theme_mode` | `String` | `system` | `light`, `dark`, `system` |
| `accent_color` | `int` | `0xFF3F51B5` | Custom Material 3 seed accent |
| `locale_code` | `String` | `en` | `en`, `hi`, `mr` |
| `favorite_tools` | `List<String>` | `['pdf_reader', 'pdf_merge', 'doc_scanner', 'img_compress', 'qr_tools']` | Dashboard pinned tool IDs |
| `dashboard_layout` | `String` | `grid` | `grid` or `list` |
| `hidden_sections` | `List<String>` | `[]` | Dashboard sections hidden by user |
| `analytics_opt_in` | `bool` | `false` | Strictly opt-in (off by default) |
