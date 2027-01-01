import 'package:flutter/material.dart';
import '../../app/routes/app_routes.dart';
import '../../app/themes/app_colors.dart';
import '../models/tool_item.dart';

/// Central registry of all genuinely implemented, executable tools in Office360.
/// Every entry maps directly to a working route & tab mode — zero dummy items.
abstract final class ToolCatalog {
  static const List<ToolItem> all = [
    // PDF Tools
    ToolItem(
      id: 'pdf_reader',
      title: 'PDF Reader',
      subtitle: 'Read, zoom, bookmark & dark mode',
      icon: Icons.picture_as_pdf_rounded,
      color: AppColors.pdfRed,
      category: ToolCategory.pdf,
      route: AppRoutes.pdfReader,
      keywords: ['pdf', 'view', 'read', 'bookmark', 'print'],
    ),
    ToolItem(
      id: 'pdf_merge',
      title: 'Merge PDF',
      subtitle: 'Combine multiple PDFs into one',
      icon: Icons.call_merge_rounded,
      color: AppColors.pdfRed,
      category: ToolCategory.pdf,
      route: AppRoutes.pdfTools,
      arguments: {'tab': 0},
      keywords: ['pdf', 'merge', 'combine', 'join'],
    ),
    ToolItem(
      id: 'pdf_split',
      title: 'Split PDF',
      subtitle: 'Extract ranges or individual pages',
      icon: Icons.call_split_rounded,
      color: AppColors.pdfRed,
      category: ToolCategory.pdf,
      route: AppRoutes.pdfTools,
      arguments: {'tab': 1},
      keywords: ['pdf', 'split', 'extract', 'pages'],
    ),
    ToolItem(
      id: 'pdf_compress',
      title: 'Compress PDF',
      subtitle: 'Reduce size with quality presets',
      icon: Icons.compress_rounded,
      color: AppColors.pdfRed,
      category: ToolCategory.pdf,
      route: AppRoutes.pdfTools,
      arguments: {'tab': 2},
      keywords: ['pdf', 'compress', 'reduce', 'size', 'optimize'],
    ),
    ToolItem(
      id: 'image_to_pdf',
      title: 'Image to PDF',
      subtitle: 'Convert JPG/PNG images to PDF',
      icon: Icons.add_photo_alternate_rounded,
      color: AppColors.pdfRed,
      category: ToolCategory.pdf,
      route: AppRoutes.pdfTools,
      arguments: {'tab': 3},
      keywords: ['jpg', 'png', 'image', 'pdf', 'convert'],
    ),
    ToolItem(
      id: 'pdf_watermark',
      title: 'Watermark & Pages',
      subtitle: 'Add watermark, page numbers & rotate',
      icon: Icons.branding_watermark_rounded,
      color: AppColors.pdfRed,
      category: ToolCategory.pdf,
      route: AppRoutes.pdfTools,
      arguments: {'tab': 4},
      keywords: ['pdf', 'watermark', 'rotate', 'page numbers'],
    ),

    // Scan & Capture
    ToolItem(
      id: 'doc_scanner',
      title: 'Document Scanner',
      subtitle: '4-corner crop, enhance & multi-page PDF',
      icon: Icons.document_scanner_rounded,
      color: AppColors.primaryIndigo,
      category: ToolCategory.scan,
      route: AppRoutes.documentScanner,
      keywords: ['scan', 'document', 'receipt', 'id card', 'crop', 'filter'],
    ),
    ToolItem(
      id: 'qr_scanner',
      title: 'QR & Barcode Scanner',
      subtitle: 'Scan Website, UPI, Wi-Fi, Contact & Barcodes',
      icon: Icons.qr_code_scanner_rounded,
      color: AppColors.wordBlue,
      category: ToolCategory.scan,
      route: AppRoutes.qrBarcode,
      arguments: {'tab': 0},
      keywords: ['qr', 'scan', 'scanner', 'barcode', 'upi', 'wifi', 'camera'],
    ),

    // Image Tools
    ToolItem(
      id: 'img_resize',
      title: 'Image Resizer',
      subtitle: 'Resize by px, %, aspect & presets',
      icon: Icons.photo_size_select_large_rounded,
      color: AppColors.imagePurple,
      category: ToolCategory.image,
      route: AppRoutes.imageTools,
      arguments: {'tab': 0},
      keywords: ['image', 'resize', 'dimensions', 'crop', 'passport'],
    ),
    ToolItem(
      id: 'img_compress',
      title: 'Image Compressor',
      subtitle: 'Target 10 KB to 500 KB or custom size',
      icon: Icons.high_quality_rounded,
      color: AppColors.imagePurple,
      category: ToolCategory.image,
      route: AppRoutes.imageTools,
      arguments: {'tab': 1},
      keywords: ['image', 'compress', 'kb', 'size', 'optimize', 'exam'],
    ),
    ToolItem(
      id: 'bg_remover',
      title: 'Background Remover',
      subtitle: 'Remove bg & add colors, landscapes, rooms',
      icon: Icons.auto_fix_high_rounded,
      color: AppColors.imagePurple,
      category: ToolCategory.image,
      route: AppRoutes.backgroundRemover,
      keywords: [
        'background',
        'remover',
        'remove bg',
        'cutout',
        'transparent',
        'white',
        'red',
        'green',
        'landscape',
        'apartment',
        'passport',
      ],
    ),

    // QR & Barcode
    ToolItem(
      id: 'qr_tools',
      title: 'QR & Barcode Maker',
      subtitle: 'Generate URL, Wi-Fi, UPI, Contact & Code128',
      icon: Icons.qr_code_2_rounded,
      color: AppColors.wordBlue,
      category: ToolCategory.utilities,
      route: AppRoutes.qrBarcode,
      arguments: {'tab': 1},
      keywords: ['qr', 'barcode', 'upi', 'wifi', 'vcard', 'generator', 'maker'],
    ),

    // Archives
    ToolItem(
      id: 'archive_tools',
      title: 'ZIP & Archives',
      subtitle: 'Create & safely extract ZIP files',
      icon: Icons.folder_zip_rounded,
      color: AppColors.archiveYellow,
      category: ToolCategory.archive,
      route: AppRoutes.archiveTools,
      keywords: ['zip', 'tar', 'gzip', 'extract', 'compress', 'archive'],
    ),

    // Productivity
    ToolItem(
      id: 'notes',
      title: 'Notes & Notepad',
      subtitle: 'Offline notes with color labels & PDF export',
      icon: Icons.sticky_note_2_rounded,
      color: AppColors.notesTeal,
      category: ToolCategory.productivity,
      route: AppRoutes.notes,
      keywords: ['notes', 'notepad', 'checklist', 'memo', 'write'],
    ),

    // Phase 2 — Document Productivity
    ToolItem(
      id: 'word_editor',
      title: 'Word Editor',
      subtitle: 'DOCX, MD, HTML, RTF, templates & PDF',
      icon: Icons.description_rounded,
      color: AppColors.wordBlue,
      category: ToolCategory.productivity,
      route: AppRoutes.wordEditor,
      keywords: ['word', 'docx', 'document', 'resume', 'letter', 'invoice'],
    ),
    ToolItem(
      id: 'spreadsheet_editor',
      title: 'Spreadsheet Editor',
      subtitle: 'XLSX/CSV, 27+ formulas & 7 templates',
      icon: Icons.table_chart_rounded,
      color: AppColors.excelGreen,
      category: ToolCategory.productivity,
      route: AppRoutes.spreadsheetEditor,
      keywords: ['excel', 'xlsx', 'csv', 'sheet', 'sum', 'vlookup', 'budget'],
    ),
    ToolItem(
      id: 'pdf_editor',
      title: 'PDF Editor',
      subtitle: 'Reorder, delete, blank page, stamp & rotate',
      icon: Icons.edit_document,
      color: AppColors.pdfRed,
      category: ToolCategory.pdf,
      route: AppRoutes.pdfEditor,
      keywords: ['pdf', 'edit', 'annotate', 'stamp', 'reorder', 'pages'],
    ),
    ToolItem(
      id: 'signature',
      title: 'Signature & E-Sign',
      subtitle: 'Draw, type, remove bg & signed PDF',
      icon: Icons.draw_rounded,
      color: AppColors.primaryIndigo,
      category: ToolCategory.productivity,
      route: AppRoutes.signature,
      keywords: ['signature', 'esign', 'sign', 'draw', 'png', 'pdf'],
    ),
    ToolItem(
      id: 'file_converter',
      title: 'File Converter',
      subtitle: 'DOCX, XLSX, CSV, HTML, MD, PDF & Images',
      icon: Icons.swap_horiz_rounded,
      color: AppColors.presentationOrange,
      category: ToolCategory.utilities,
      route: AppRoutes.fileConverter,
      keywords: ['convert', 'docx', 'xlsx', 'csv', 'pdf', 'jpg', 'png'],
    ),
    ToolItem(
      id: 'ocr_tools',
      title: 'OCR & Text Extract',
      subtitle: 'EN / HI / MR adapter & export TXT/DOCX/PDF',
      icon: Icons.document_scanner_outlined,
      color: AppColors.notesTeal,
      category: ToolCategory.scan,
      route: AppRoutes.ocr,
      keywords: ['ocr', 'text', 'extract', 'hindi', 'marathi', 'english'],
    ),

    // Utilities
    ToolItem(
      id: 'calculators',
      title: 'Calculators',
      subtitle: 'Basic, GST, EMI, SIP, Age & Unit tools',
      icon: Icons.calculate_rounded,
      color: AppColors.excelGreen,
      category: ToolCategory.utilities,
      route: AppRoutes.calculators,
      keywords: ['calculator', 'gst', 'emi', 'sip', 'interest', 'age', 'unit'],
    ),
    ToolItem(
      id: 'text_tools',
      title: 'Text Utilities',
      subtitle: 'Word count, case, JSON, Base64 & password',
      icon: Icons.text_fields_rounded,
      color: AppColors.presentationOrange,
      category: ToolCategory.utilities,
      route: AppRoutes.textTools,
      keywords: ['text', 'word count', 'json', 'base64', 'password', 'hash'],
    ),
  ];

  static ToolItem? findById(String id) {
    for (final tool in all) {
      if (tool.id == id) return tool;
    }
    return null;
  }

  static List<ToolItem> byCategory(ToolCategory category) {
    return all.where((t) => t.category == category).toList(growable: false);
  }

  static List<ToolItem> search(String query) {
    return all.where((t) => t.matches(query)).toList(growable: false);
  }
}
