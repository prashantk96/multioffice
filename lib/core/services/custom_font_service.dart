import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import '../constants/office_fonts.dart';
import '../storage/local_db_service.dart';
import '../utils/formatters.dart';
import 'file_storage_service.dart';

/// Persisted metadata for a user-imported `.ttf` or `.otf` font.
class CustomFontRecord {
  final String id;
  final String label;
  final String flutterFamily;
  final String fileName;
  final String filePath;
  final int sizeBytes;
  final DateTime addedAt;

  const CustomFontRecord({
    required this.id,
    required this.label,
    required this.flutterFamily,
    required this.fileName,
    required this.filePath,
    required this.sizeBytes,
    required this.addedAt,
  });

  OfficeFontSpec toSpec() => OfficeFontSpec(
        label: label,
        flutterFamily: flutterFamily,
        cssFamily: '"$label", sans-serif',
        docxFont: label,
        category: OfficeFontCategory.custom,
        customId: id,
        filePath: filePath,
        sizeBytes: sizeBytes,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'label': label,
        'flutterFamily': flutterFamily,
        'fileName': fileName,
        'filePath': filePath,
        'sizeBytes': sizeBytes,
        'addedAt': addedAt.toIso8601String(),
      };

  factory CustomFontRecord.fromMap(Map<String, dynamic> map) => CustomFontRecord(
        id: map['id'] as String,
        label: map['label'] as String,
        flutterFamily: map['flutterFamily'] as String,
        fileName: (map['fileName'] as String?) ?? '${map['label']}.ttf',
        filePath: map['filePath'] as String,
        sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
        addedAt: DateTime.tryParse((map['addedAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}

/// Manages importing, validating, storing, runtime-loading (`FontLoader`),
/// persisting, and deleting user-supplied `.ttf` / `.otf` fonts fully offline.
class CustomFontService extends GetxService {
  static const String _prefsKey = 'office360_custom_fonts_v1';
  static const int maxFontSizeBytes = 25 * 1024 * 1024; // 25 MB safety limit
  static const Set<String> supportedExtensions = {'ttf', 'otf'};

  final LocalDbService _db;
  final FileStorageService _storage;
  final Uuid _uuid = const Uuid();
  final Map<String, Uint8List> _webMemoryFonts = {};

  final RxList<CustomFontRecord> records = <CustomFontRecord>[].obs;
  late final String _fontsDirPath;
  bool _initialized = false;

  CustomFontService(this._db, this._storage);

  /// Validates that raw bytes begin with a genuine TrueType (`0x00010000`,
  /// `true`) or OpenType/CFF (`OTTO`) SFNT header and fit safe size bounds.
  static bool isValidFontBytes(Uint8List bytes) {
    if (bytes.length < 12 || bytes.length > maxFontSizeBytes) return false;
    final b0 = bytes[0];
    final b1 = bytes[1];
    final b2 = bytes[2];
    final b3 = bytes[3];
    // TrueType 1.0 (0x00010000)
    if (b0 == 0x00 && b1 == 0x01 && b2 == 0x00 && b3 == 0x00) return true;
    // OpenType CFF ("OTTO")
    if (b0 == 0x4F && b1 == 0x54 && b2 == 0x54 && b3 == 0x4F) return true;
    // Apple TrueType ("true")
    if (b0 == 0x74 && b1 == 0x72 && b2 == 0x75 && b3 == 0x65) return true;
    return false;
  }

  /// Derives a friendly display name from a font filename
  /// (e.g. `Playfair_Display-Regular.ttf` -> `Playfair Display`).
  static String cleanDisplayName(String filename) {
    var base = p.basenameWithoutExtension(filename).trim();
    base = base.replaceAll(
      RegExp(r'\[[^\]]*\]'),
      '',
    );
    base = base.replaceAll(
      RegExp(
        r'[-_\s]+(regular|bold|italic|medium|semibold|light|thin|black|variable|vf|webfont|web)$',
        caseSensitive: false,
      ),
      '',
    );
    base = base.replaceAll(RegExp(r'[_-]+'), ' ');
    base = base.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    return base.isEmpty ? 'Custom Font' : base;
  }

  /// Initializes the local fonts directory, wires PDF byte loading into
  /// [OfficeFonts], and re-registers all previously imported fonts.
  Future<void> init({String? customDirectoryPath}) async {
    if (_initialized) return;
    _fontsDirPath = customDirectoryPath ??
        p.join(_storage.rootPath, '.custom_fonts');

    if (!kIsWeb) {
      await Directory(_fontsDirPath).create(recursive: true);
    }

    OfficeFonts.customBytesLoader = _readFontBytesForSpec;

    final rawList = _db.prefs.getString(_prefsKey);
    final loaded = <CustomFontRecord>[];
    if (rawList != null && rawList.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawList) as List<dynamic>;
        for (final entry in decoded) {
          final rec = CustomFontRecord.fromMap(entry as Map<String, dynamic>);
          if (kIsWeb) {
            if (_webMemoryFonts.containsKey(rec.id)) {
              loaded.add(rec);
            }
          } else {
            final file = File(rec.filePath);
            if (await file.exists()) {
              final bytes = await file.readAsBytes();
              if (isValidFontBytes(bytes)) {
                await _loadIntoFlutter(rec.flutterFamily, bytes);
                loaded.add(rec);
              }
            }
          }
        }
      } catch (_) {
        // Ignore corrupt preference entry without crashing startup.
      }
    }

    records.assignAll(loaded);
    _syncRegistry();
    _initialized = true;
  }

  /// Imports raw `.ttf` / `.otf` font bytes, persists them offline, registers
  /// them with Flutter's `FontLoader`, and exposes them in [OfficeFonts].
  Future<CustomFontRecord> importFontBytes({
    required Uint8List bytes,
    required String originalFileName,
    String? displayName,
    bool registerWithFlutter = true,
  }) async {
    final ext = p.extension(originalFileName).toLowerCase().replaceAll('.', '');
    if (ext.isNotEmpty && !supportedExtensions.contains(ext)) {
      throw FormatException(
        'Unsupported font file ".$ext". Please select a .ttf or .otf file.',
      );
    }
    if (!isValidFontBytes(bytes)) {
      throw const FormatException(
        'Invalid or corrupted font file. Only valid TrueType (.ttf) and OpenType (.otf) fonts are supported.',
      );
    }

    final rawLabel = (displayName?.trim().isNotEmpty == true)
        ? displayName!.trim()
        : cleanDisplayName(originalFileName);
    final label = _ensureUniqueLabel(rawLabel);
    final id = _uuid.v4().substring(0, 8);
    // Unique Flutter family name avoids cache collisions if user replaces a font.
    final flutterFamily = 'Custom_$id';
    final safeExt = ext == 'otf' ? 'otf' : 'ttf';
    final safeFile =
        '${Formatters.sanitizeFilename(label)}_$id.$safeExt';
    final destPath = p.join(_fontsDirPath, safeFile);

    if (kIsWeb) {
      _webMemoryFonts[id] = bytes;
    } else {
      await Directory(_fontsDirPath).create(recursive: true);
      await File(destPath).writeAsBytes(bytes, flush: true);
    }

    if (registerWithFlutter) {
      await _loadIntoFlutter(flutterFamily, bytes);
    }

    final record = CustomFontRecord(
      id: id,
      label: label,
      flutterFamily: flutterFamily,
      fileName: originalFileName,
      filePath: destPath,
      sizeBytes: bytes.length,
      addedAt: DateTime.now(),
    );

    records.insert(0, record);
    await _persist();
    _syncRegistry();
    return record;
  }

  /// Removes a previously imported custom font from disk and [OfficeFonts].
  Future<void> deleteFont(String id) async {
    final idx = records.indexWhere((r) => r.id == id);
    if (idx == -1) return;
    final rec = records.removeAt(idx);
    _webMemoryFonts.remove(id);
    if (!kIsWeb) {
      final f = File(rec.filePath);
      if (await f.exists()) {
        await f.delete();
      }
    }
    await _persist();
    _syncRegistry();
  }

  /// Returns raw font bytes for PDF export embedding.
  Future<Uint8List?> readFontBytes(String id) async {
    if (kIsWeb) return _webMemoryFonts[id];
    final rec = records.firstWhereOrNull((r) => r.id == id);
    if (rec == null) return null;
    final file = File(rec.filePath);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  Future<Uint8List?> _readFontBytesForSpec(OfficeFontSpec spec) async {
    final id = spec.customId;
    if (id != null) {
      final bytes = await readFontBytes(id);
      if (bytes != null) return bytes;
    }
    final path = spec.filePath;
    if (!kIsWeb && path != null && await File(path).exists()) {
      return File(path).readAsBytes();
    }
    return null;
  }

  Future<void> _loadIntoFlutter(String family, Uint8List bytes) async {
    try {
      final loader = FontLoader(family)
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
    } catch (_) {
      // Non-fatal in headless test environments without font engine bindings.
    }
  }

  String _ensureUniqueLabel(String base) {
    final existing = OfficeFonts.all.map((f) => f.label.toLowerCase()).toSet();
    if (!existing.contains(base.toLowerCase())) return base;
    var n = 2;
    while (existing.contains('$base $n'.toLowerCase())) {
      n++;
    }
    return '$base $n';
  }

  void _syncRegistry() {
    OfficeFonts.setCustomFonts(records.map((r) => r.toSpec()));
  }

  Future<void> _persist() async {
    await _db.prefs.setString(
      _prefsKey,
      jsonEncode(records.map((r) => r.toMap()).toList()),
    );
  }
}
