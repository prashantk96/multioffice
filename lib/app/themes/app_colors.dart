import 'package:flutter/material.dart';

/// Brand colors, customizable accent presets, and file-type color palette.
abstract final class AppColors {
  static const Color primaryIndigo = Color(0xFF3F51B5);
  static const Color surfaceLight = Color(0xFFF6F7FB);
  static const Color cardLight = Color(0xFFFFFFFF);
  static const Color surfaceDark = Color(0xFF0F1117);
  static const Color cardDark = Color(0xFF1A1D26);

  // File-type color coding (per Office360 design specification)
  static const Color wordBlue = Color(0xFF2563EB);
  static const Color excelGreen = Color(0xFF16A34A);
  static const Color pdfRed = Color(0xFFDC2626);
  static const Color presentationOrange = Color(0xFFEA580C);
  static const Color imagePurple = Color(0xFF7C3AED);
  static const Color archiveYellow = Color(0xFFD97706);
  static const Color notesTeal = Color(0xFF0D9488);
  static const Color defaultSlate = Color(0xFF64748B);

  // Semantic accents
  static const Color success = Color(0xFF15803D);
  static const Color warning = Color(0xFFB45309);
  static const Color danger = Color(0xFFB91C1C);
  static const Color info = Color(0xFF0284C7);

  /// User-selectable accent color presets.
  static const List<AccentPreset> accentPresets = [
    AccentPreset('Indigo', Color(0xFF3F51B5)),
    AccentPreset('Royal Blue', Color(0xFF2563EB)),
    AccentPreset('Teal', Color(0xFF0D9488)),
    AccentPreset('Emerald', Color(0xFF059669)),
    AccentPreset('Violet', Color(0xFF7C3AED)),
    AccentPreset('Crimson', Color(0xFFE11D48)),
    AccentPreset('Amber', Color(0xFFD97706)),
  ];

  /// Returns the signature color for a lowercase file extension (without dot).
  static Color forExtension(String ext) {
    switch (ext.toLowerCase().replaceAll('.', '')) {
      case 'doc':
      case 'docx':
      case 'rtf':
      case 'odt':
      case 'txt':
      case 'md':
      case 'html':
        return wordBlue;
      case 'xls':
      case 'xlsx':
      case 'csv':
      case 'tsv':
      case 'ods':
        return excelGreen;
      case 'pdf':
        return pdfRed;
      case 'ppt':
      case 'pptx':
      case 'odp':
        return presentationOrange;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'bmp':
      case 'gif':
      case 'tiff':
      case 'tif':
      case 'heic':
      case 'svg':
        return imagePurple;
      case 'zip':
      case 'tar':
      case 'gz':
      case 'tgz':
      case 'rar':
      case '7z':
        return archiveYellow;
      case 'note':
      case 'json':
      case 'xml':
        return notesTeal;
      default:
        return defaultSlate;
    }
  }

  /// Returns a matching Material icon for a lowercase file extension.
  static IconData iconForExtension(String ext) {
    switch (ext.toLowerCase().replaceAll('.', '')) {
      case 'doc':
      case 'docx':
      case 'rtf':
      case 'odt':
      case 'txt':
      case 'md':
        return Icons.description_rounded;
      case 'html':
        return Icons.code_rounded;
      case 'xls':
      case 'xlsx':
      case 'csv':
      case 'tsv':
      case 'ods':
        return Icons.table_chart_rounded;
      case 'pdf':
        return Icons.picture_as_pdf_rounded;
      case 'ppt':
      case 'pptx':
      case 'odp':
        return Icons.slideshow_rounded;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'bmp':
      case 'gif':
      case 'tiff':
      case 'tif':
      case 'heic':
      case 'svg':
        return Icons.image_rounded;
      case 'zip':
      case 'tar':
      case 'gz':
      case 'tgz':
      case 'rar':
      case '7z':
        return Icons.folder_zip_rounded;
      case 'note':
        return Icons.sticky_note_2_rounded;
      default:
        return Icons.insert_drive_file_rounded;
    }
  }

  /// Human-friendly file category label.
  static String categoryForExtension(String ext) {
    switch (ext.toLowerCase().replaceAll('.', '')) {
      case 'doc':
      case 'docx':
      case 'rtf':
      case 'odt':
      case 'txt':
      case 'md':
      case 'html':
        return 'Document';
      case 'xls':
      case 'xlsx':
      case 'csv':
      case 'tsv':
      case 'ods':
        return 'Spreadsheet';
      case 'pdf':
        return 'PDF';
      case 'ppt':
      case 'pptx':
      case 'odp':
        return 'Presentation';
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'bmp':
      case 'gif':
      case 'tiff':
      case 'tif':
      case 'heic':
      case 'svg':
        return 'Image';
      case 'zip':
      case 'tar':
      case 'gz':
      case 'tgz':
      case 'rar':
      case '7z':
        return 'Archive';
      case 'note':
        return 'Note';
      default:
        return 'Other';
    }
  }
}

class AccentPreset {
  final String name;
  final Color color;

  const AccentPreset(this.name, this.color);
}
