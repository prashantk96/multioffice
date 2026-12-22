import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:office360/core/constants/office_fonts.dart';
import 'package:office360/core/processing/document_engine.dart';
import 'package:office360/core/processing/spreadsheet_engine.dart';
import 'package:office360/core/services/custom_font_service.dart';
import 'package:office360/core/services/file_storage_service.dart';
import 'package:office360/core/storage/local_db_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;
  late LocalDbService db;
  late FileStorageService storage;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    OfficeFonts.setCustomFonts(const []);
    OfficeFonts.customBytesLoader = null;
    tempDir = await Directory.systemTemp.createTemp('office360_fonts_test_');
    db = LocalDbService();
    await db.init(customDirectoryPath: '${tempDir.path}/hive');
    storage = FileStorageService(db);
    await storage.init(customRootPath: '${tempDir.path}/workspace');
  });

  tearDown(() async {
    OfficeFonts.setCustomFonts(const []);
    OfficeFonts.customBytesLoader = null;
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('validates TrueType and OpenType SFNT headers strictly', () {
    final ttfBytes = File('assets/fonts/Poppins-Regular.ttf').readAsBytesSync();
    expect(CustomFontService.isValidFontBytes(ttfBytes), isTrue);

    final fakeOtf = Uint8List.fromList([0x4F, 0x54, 0x54, 0x4F, 0, 1, 0, 0, 0, 0, 0, 0]);
    expect(CustomFontService.isValidFontBytes(fakeOtf), isTrue);

    final appleTrue = Uint8List.fromList([0x74, 0x72, 0x75, 0x65, 0, 1, 0, 0, 0, 0, 0, 0]);
    expect(CustomFontService.isValidFontBytes(appleTrue), isTrue);

    final garbage = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
    expect(CustomFontService.isValidFontBytes(garbage), isFalse);
    expect(CustomFontService.isValidFontBytes(Uint8List(0)), isFalse);
  });

  test('cleans imported font filenames into readable display names', () {
    expect(
      CustomFontService.cleanDisplayName('My_Brand_Font-Regular.ttf'),
      'My Brand Font',
    );
    expect(
      CustomFontService.cleanDisplayName('AcmeSans[wght].otf'),
      'AcmeSans',
    );
    expect(
      CustomFontService.cleanDisplayName('Studio-Display-Bold.ttf'),
      'Studio Display',
    );
  });

  test('imports, persists, loads bytes for PDF, exposes to Word/Excel, and deletes', () async {
    final svc = CustomFontService(db, storage);
    await svc.init(customDirectoryPath: '${tempDir.path}/custom_fonts');

    final ttfBytes = File('assets/fonts/Poppins-Regular.ttf').readAsBytesSync();
    final rec = await svc.importFontBytes(
      bytes: ttfBytes,
      originalFileName: 'My_Custom_Font-Regular.ttf',
      displayName: 'My Brand Sans',
      registerWithFlutter: false,
    );

    expect(rec.label, 'My Brand Sans');
    expect(File(rec.filePath).existsSync(), isTrue);
    expect(OfficeFonts.customFonts.length, 1);
    expect(OfficeFonts.byLabel('My Brand Sans').isCustom, isTrue);
    expect(OfficeFonts.byLabel('My Brand Sans').category, OfficeFontCategory.custom);
    expect(OfficeDocument.fontPresets.any((f) => f.label == 'My Brand Sans'), isTrue);
    expect(CellStyleData.fontFamilies.contains('My Brand Sans'), isTrue);

    // Byte loader works for PDF embedding
    final loadedBytes = await OfficeFonts.loadFontBytes('My Brand Sans');
    expect(loadedBytes, isNotNull);
    expect(loadedBytes!.length, ttfBytes.length);

    // Reload into a brand-new service instance to verify persistence
    OfficeFonts.setCustomFonts(const []);
    final reloaded = CustomFontService(db, storage);
    await reloaded.init(customDirectoryPath: '${tempDir.path}/custom_fonts');
    expect(reloaded.records.length, 1);
    expect(reloaded.records.first.label, 'My Brand Sans');
    expect(OfficeFonts.customFonts.first.label, 'My Brand Sans');

    // Duplicate label gets disambiguated automatically
    final dup = await reloaded.importFontBytes(
      bytes: ttfBytes,
      originalFileName: 'My_Custom_Font-Regular.ttf',
      displayName: 'My Brand Sans',
      registerWithFlutter: false,
    );
    expect(dup.label, 'My Brand Sans 2');

    // Delete removes disk file and registry entry
    await reloaded.deleteFont(rec.id);
    expect(File(rec.filePath).existsSync(), isFalse);
    expect(OfficeFonts.customFonts.any((f) => f.customId == rec.id), isFalse);
  });

  test('rejects unsupported extensions and corrupted bytes', () async {
    final svc = CustomFontService(db, storage);
    await svc.init(customDirectoryPath: '${tempDir.path}/custom_fonts');

    expect(
      () => svc.importFontBytes(
        bytes: Uint8List.fromList([0x00, 0x01, 0x00, 0x00, 0, 0, 0, 0, 0, 0, 0, 0]),
        originalFileName: 'notes.txt',
        registerWithFlutter: false,
      ),
      throwsA(isA<FormatException>()),
    );

    expect(
      () => svc.importFontBytes(
        bytes: Uint8List.fromList(List.filled(32, 0x41)),
        originalFileName: 'broken.ttf',
        registerWithFlutter: false,
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
