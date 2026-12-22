import 'package:flutter/services.dart';

enum OfficeFontCategory {
  custom('Custom'),
  sans('Sans'),
  serif('Serif'),
  display('Display'),
  mono('Mono'),
  script('Script'),
  indic('Indic');

  final String label;
  const OfficeFontCategory(this.label);
}

/// Metadata for a font family available in Office360 editors, PDF exports,
/// and typed signatures.
class OfficeFontSpec {
  final String label;
  final String flutterFamily;
  final String cssFamily;
  final String docxFont;
  final OfficeFontCategory category;
  final String? assetPath;
  final String? customId;
  final String? filePath;
  final int? sizeBytes;
  final String sampleText;

  const OfficeFontSpec({
    required this.label,
    required this.flutterFamily,
    required this.cssFamily,
    required this.docxFont,
    required this.category,
    this.assetPath,
    this.customId,
    this.filePath,
    this.sizeBytes,
    this.sampleText = 'Office360 Aa Bb 123',
  });

  bool get isBundled => assetPath != null;
  bool get isCustom => customId != null;
}

/// Shared catalog of 30 bundled offline-first fonts, classic desktop aliases,
/// and user-imported custom `.ttf`/`.otf` fonts.
abstract final class OfficeFonts {
  static final List<OfficeFontSpec> _customFonts = [];

  /// Optional resolver wired by `CustomFontService` to read raw bytes of a
  /// user-imported font for PDF export embedding.
  static Future<Uint8List?> Function(OfficeFontSpec spec)? customBytesLoader;

  /// Currently imported custom fonts (most recently added first).
  static List<OfficeFontSpec> get customFonts =>
      List.unmodifiable(_customFonts);

  /// Replaces the active custom fonts registry.
  static void setCustomFonts(Iterable<OfficeFontSpec> specs) {
    _customFonts
      ..clear()
      ..addAll(specs);
  }

  /// Adds or replaces a custom font entry at the front of the registry.
  static void registerCustomFont(OfficeFontSpec spec) {
    _customFonts.removeWhere(
      (f) =>
          (spec.customId != null && f.customId == spec.customId) ||
          f.label.toLowerCase() == spec.label.toLowerCase(),
    );
    _customFonts.insert(0, spec);
  }

  /// Removes a custom font by its stable ID.
  static void unregisterCustomFont(String customId) {
    _customFonts.removeWhere((f) => f.customId == customId);
  }

  static const List<OfficeFontSpec> builtIn = [
    // Classic system aliases (backwards compatibility)
    OfficeFontSpec(
      label: 'Sans',
      flutterFamily: 'Inter',
      cssFamily: 'Inter, system-ui, sans-serif',
      docxFont: 'Calibri',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/Inter-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Serif',
      flutterFamily: 'PT Serif',
      cssFamily: '"PT Serif", Georgia, serif',
      docxFont: 'Georgia',
      category: OfficeFontCategory.serif,
      assetPath: 'assets/fonts/PTSerif-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Monospace',
      flutterFamily: 'JetBrains Mono',
      cssFamily: '"JetBrains Mono", ui-monospace, monospace',
      docxFont: 'Consolas',
      category: OfficeFontCategory.mono,
      assetPath: 'assets/fonts/JetBrainsMono-Regular.ttf',
    ),

    // Bundled Sans-Serif fonts (11)
    OfficeFontSpec(
      label: 'Inter',
      flutterFamily: 'Inter',
      cssFamily: 'Inter, sans-serif',
      docxFont: 'Inter',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/Inter-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Roboto',
      flutterFamily: 'Roboto',
      cssFamily: 'Roboto, sans-serif',
      docxFont: 'Roboto',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/Roboto-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Open Sans',
      flutterFamily: 'Open Sans',
      cssFamily: '"Open Sans", sans-serif',
      docxFont: 'Open Sans',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/OpenSans-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Lato',
      flutterFamily: 'Lato',
      cssFamily: 'Lato, sans-serif',
      docxFont: 'Lato',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/Lato-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Poppins',
      flutterFamily: 'Poppins',
      cssFamily: 'Poppins, sans-serif',
      docxFont: 'Poppins',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/Poppins-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Montserrat',
      flutterFamily: 'Montserrat',
      cssFamily: 'Montserrat, sans-serif',
      docxFont: 'Montserrat',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/Montserrat-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Nunito',
      flutterFamily: 'Nunito',
      cssFamily: 'Nunito, sans-serif',
      docxFont: 'Nunito',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/Nunito-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Raleway',
      flutterFamily: 'Raleway',
      cssFamily: 'Raleway, sans-serif',
      docxFont: 'Raleway',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/Raleway-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Quicksand',
      flutterFamily: 'Quicksand',
      cssFamily: 'Quicksand, sans-serif',
      docxFont: 'Quicksand',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/Quicksand-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Ubuntu',
      flutterFamily: 'Ubuntu',
      cssFamily: 'Ubuntu, sans-serif',
      docxFont: 'Ubuntu',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/Ubuntu-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Space Grotesk',
      flutterFamily: 'Space Grotesk',
      cssFamily: '"Space Grotesk", sans-serif',
      docxFont: 'Space Grotesk',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/SpaceGrotesk-Regular.ttf',
    ),

    // Bundled Serif fonts (6)
    OfficeFontSpec(
      label: 'Playfair Display',
      flutterFamily: 'Playfair Display',
      cssFamily: '"Playfair Display", Georgia, serif',
      docxFont: 'Playfair Display',
      category: OfficeFontCategory.serif,
      assetPath: 'assets/fonts/PlayfairDisplay-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Lora',
      flutterFamily: 'Lora',
      cssFamily: 'Lora, Georgia, serif',
      docxFont: 'Lora',
      category: OfficeFontCategory.serif,
      assetPath: 'assets/fonts/Lora-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Libre Baskerville',
      flutterFamily: 'Libre Baskerville',
      cssFamily: '"Libre Baskerville", Georgia, serif',
      docxFont: 'Libre Baskerville',
      category: OfficeFontCategory.serif,
      assetPath: 'assets/fonts/LibreBaskerville-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'PT Serif',
      flutterFamily: 'PT Serif',
      cssFamily: '"PT Serif", Georgia, serif',
      docxFont: 'PT Serif',
      category: OfficeFontCategory.serif,
      assetPath: 'assets/fonts/PTSerif-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'EB Garamond',
      flutterFamily: 'EB Garamond',
      cssFamily: '"EB Garamond", Georgia, serif',
      docxFont: 'EB Garamond',
      category: OfficeFontCategory.serif,
      assetPath: 'assets/fonts/EBGaramond-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Cinzel',
      flutterFamily: 'Cinzel',
      cssFamily: 'Cinzel, Georgia, serif',
      docxFont: 'Cinzel',
      category: OfficeFontCategory.serif,
      assetPath: 'assets/fonts/Cinzel-Regular.ttf',
    ),

    // Display fonts (2)
    OfficeFontSpec(
      label: 'Oswald',
      flutterFamily: 'Oswald',
      cssFamily: 'Oswald, Impact, sans-serif',
      docxFont: 'Oswald',
      category: OfficeFontCategory.display,
      assetPath: 'assets/fonts/Oswald-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Bebas Neue',
      flutterFamily: 'Bebas Neue',
      cssFamily: '"Bebas Neue", Impact, sans-serif',
      docxFont: 'Bebas Neue',
      category: OfficeFontCategory.display,
      assetPath: 'assets/fonts/BebasNeue-Regular.ttf',
    ),

    // Monospace fonts (3)
    OfficeFontSpec(
      label: 'JetBrains Mono',
      flutterFamily: 'JetBrains Mono',
      cssFamily: '"JetBrains Mono", monospace',
      docxFont: 'JetBrains Mono',
      category: OfficeFontCategory.mono,
      assetPath: 'assets/fonts/JetBrainsMono-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Fira Code',
      flutterFamily: 'Fira Code',
      cssFamily: '"Fira Code", monospace',
      docxFont: 'Fira Code',
      category: OfficeFontCategory.mono,
      assetPath: 'assets/fonts/FiraCode-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Source Code Pro',
      flutterFamily: 'Source Code Pro',
      cssFamily: '"Source Code Pro", monospace',
      docxFont: 'Source Code Pro',
      category: OfficeFontCategory.mono,
      assetPath: 'assets/fonts/SourceCodePro-Regular.ttf',
    ),

    // Script, Handwriting & Signature fonts (7)
    OfficeFontSpec(
      label: 'Caveat',
      flutterFamily: 'Caveat',
      cssFamily: 'Caveat, cursive',
      docxFont: 'Caveat',
      category: OfficeFontCategory.script,
      assetPath: 'assets/fonts/Caveat-Regular.ttf',
      sampleText: 'Quick Handwritten Note',
    ),
    OfficeFontSpec(
      label: 'Dancing Script',
      flutterFamily: 'Dancing Script',
      cssFamily: '"Dancing Script", cursive',
      docxFont: 'Dancing Script',
      category: OfficeFontCategory.script,
      assetPath: 'assets/fonts/DancingScript-Regular.ttf',
      sampleText: 'Elegant Signature',
    ),
    OfficeFontSpec(
      label: 'Great Vibes',
      flutterFamily: 'Great Vibes',
      cssFamily: '"Great Vibes", cursive',
      docxFont: 'Great Vibes',
      category: OfficeFontCategory.script,
      assetPath: 'assets/fonts/GreatVibes-Regular.ttf',
      sampleText: 'Formal Signature',
    ),
    OfficeFontSpec(
      label: 'Pacifico',
      flutterFamily: 'Pacifico',
      cssFamily: 'Pacifico, cursive',
      docxFont: 'Pacifico',
      category: OfficeFontCategory.script,
      assetPath: 'assets/fonts/Pacifico-Regular.ttf',
      sampleText: 'Bold Creative Title',
    ),
    OfficeFontSpec(
      label: 'Satisfy',
      flutterFamily: 'Satisfy',
      cssFamily: 'Satisfy, cursive',
      docxFont: 'Satisfy',
      category: OfficeFontCategory.script,
      assetPath: 'assets/fonts/Satisfy-Regular.ttf',
      sampleText: 'Classic Script Sign',
    ),
    OfficeFontSpec(
      label: 'Permanent Marker',
      flutterFamily: 'Permanent Marker',
      cssFamily: '"Permanent Marker", cursive',
      docxFont: 'Permanent Marker',
      category: OfficeFontCategory.script,
      assetPath: 'assets/fonts/PermanentMarker-Regular.ttf',
      sampleText: 'Marker Headline!',
    ),
    OfficeFontSpec(
      label: 'Comic Neue',
      flutterFamily: 'Comic Neue',
      cssFamily: '"Comic Neue", cursive, sans-serif',
      docxFont: 'Comic Neue',
      category: OfficeFontCategory.script,
      assetPath: 'assets/fonts/ComicNeue-Regular.ttf',
      sampleText: 'Friendly Classroom Text',
    ),

    // Indic / Devanagari (Hindi & Marathi)
    OfficeFontSpec(
      label: 'Noto Sans Devanagari',
      flutterFamily: 'Noto Sans Devanagari',
      cssFamily: '"Noto Sans Devanagari", sans-serif',
      docxFont: 'Noto Sans Devanagari',
      category: OfficeFontCategory.indic,
      assetPath: 'assets/fonts/NotoSansDevanagari-Regular.ttf',
      sampleText: 'नमस्ते मराठी हिन्दी 123',
    ),

    // Classic desktop aliases mapped to close offline bundled equivalents
    OfficeFontSpec(
      label: 'Times',
      flutterFamily: 'EB Garamond',
      cssFamily: '"Times New Roman", serif',
      docxFont: 'Times New Roman',
      category: OfficeFontCategory.serif,
      assetPath: 'assets/fonts/EBGaramond-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Courier',
      flutterFamily: 'Source Code Pro',
      cssFamily: '"Courier New", monospace',
      docxFont: 'Courier New',
      category: OfficeFontCategory.mono,
      assetPath: 'assets/fonts/SourceCodePro-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Helvetica',
      flutterFamily: 'Open Sans',
      cssFamily: 'Helvetica, Arial, sans-serif',
      docxFont: 'Arial',
      category: OfficeFontCategory.sans,
      assetPath: 'assets/fonts/OpenSans-Regular.ttf',
    ),
    OfficeFontSpec(
      label: 'Georgia',
      flutterFamily: 'Lora',
      cssFamily: 'Georgia, serif',
      docxFont: 'Georgia',
      category: OfficeFontCategory.serif,
      assetPath: 'assets/fonts/Lora-Regular.ttf',
    ),
  ];

  /// All available fonts: user-imported custom fonts first, then built-in.
  static List<OfficeFontSpec> get all =>
      List.unmodifiable([..._customFonts, ...builtIn]);

  /// Labels list for dropdowns, spreadsheet styling, and validators.
  static List<String> get labels =>
      all.map((f) => f.label).toList(growable: false);

  /// Curated handwriting & script fonts for typed electronic signatures.
  static List<OfficeFontSpec> get signatureFonts => builtIn
      .where((f) =>
          f.label == 'Dancing Script' ||
          f.label == 'Great Vibes' ||
          f.label == 'Satisfy' ||
          f.label == 'Caveat' ||
          f.label == 'Pacifico' ||
          f.label == 'Playfair Display')
      .toList(growable: false);

  static OfficeFontSpec byLabel(String label) {
    final lower = label.trim().toLowerCase();
    for (final f in _customFonts) {
      if (f.label.toLowerCase() == lower) return f;
    }
    for (final f in builtIn) {
      if (f.label.toLowerCase() == lower) return f;
    }
    return builtIn.first;
  }

  /// Loads raw TTF/OTF bytes for PDF embedding (checks custom imported fonts
  /// first, then bundled assets).
  static Future<Uint8List?> loadFontBytes(String label) async {
    final spec = byLabel(label);
    if (spec.isCustom && customBytesLoader != null) {
      try {
        return await customBytesLoader!(spec);
      } catch (_) {
        return null;
      }
    }
    final assetPath = spec.assetPath;
    if (assetPath == null) return null;
    try {
      final data = await rootBundle.load(assetPath);
      return data.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
}
