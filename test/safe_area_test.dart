import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:office360/core/services/file_storage_service.dart';
import 'package:office360/core/storage/local_db_service.dart';
import 'package:office360/features/archive_tools/presentation/archive_tools_view.dart';
import 'package:office360/features/calculators/presentation/calculators_view.dart';
import 'package:office360/features/dashboard/presentation/adaptive_shell_view.dart';
import 'package:office360/features/dashboard/presentation/global_search_view.dart';
import 'package:office360/features/file_converter/presentation/file_converter_view.dart';
import 'package:office360/features/file_manager/controllers/file_manager_controller.dart';
import 'package:office360/features/image_tools/presentation/image_tools_view.dart';
import 'package:office360/features/notes/presentation/notes_view.dart';
import 'package:office360/features/ocr/presentation/ocr_view.dart';
import 'package:office360/features/pdf_tools/presentation/pdf_tools_view.dart';
import 'package:office360/features/qr_barcode/presentation/qr_barcode_view.dart';
import 'package:office360/features/settings/controllers/settings_controller.dart';
import 'package:office360/features/text_tools/presentation/text_tools_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Get.reset();
    tempDir = await Directory.systemTemp.createTemp('office360_safearea_test_');
    final db = LocalDbService();
    await db.init(customDirectoryPath: '${tempDir.path}/hive');
    final storage = FileStorageService(db);
    await storage.init(customRootPath: '${tempDir.path}/workspace');
    Get.put<LocalDbService>(db, permanent: true);
    Get.put<FileStorageService>(storage, permanent: true);
    Get.put<SettingsController>(SettingsController(db, storage), permanent: true);
    Get.put<FileManagerController>(
      FileManagerController(db, storage),
      permanent: true,
    );
  });

  tearDown(() async {
    if (Get.isRegistered<LocalDbService>()) {
      await Get.find<LocalDbService>().close();
    }
    Get.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  final screens = <(String, Widget Function())>[
    ('ArchiveToolsView', () => const ArchiveToolsView()),
    ('CalculatorsView', () => const CalculatorsView()),
    ('GlobalSearchView', () => const GlobalSearchView()),
    ('FileConverterView', () => const FileConverterView()),
    ('ImageToolsView', () => const ImageToolsView()),
    ('NotesView', () => const NotesView()),
    ('OcrView', () => const OcrView()),
    ('PdfToolsView', () => const PdfToolsView()),
    ('QrBarcodeView', () => const QrBarcodeView()),
    ('TextToolsView', () => const TextToolsView()),
  ];

  for (final (name, builder) in screens) {
    testWidgets('$name respects bottom and landscape SafeArea insets', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(
        top: 44,
        bottom: 34,
        left: 20,
        right: 20,
      );
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
      });

      await tester.pumpWidget(GetMaterialApp(home: builder()));
      await tester.pump(const Duration(milliseconds: 250));

      final safeFinder = find.descendant(
        of: find.byType(Scaffold),
        matching: find.byType(SafeArea),
      );
      expect(safeFinder, findsWidgets, reason: '$name should include SafeArea');

      final safe = tester.widget<SafeArea>(safeFinder.first);
      expect(safe.bottom, isTrue, reason: '$name must protect bottom inset');
      expect(safe.left, isTrue, reason: '$name must protect left inset');
      expect(safe.right, isTrue, reason: '$name must protect right inset');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('AdaptiveShellView wide tablet layout wraps NavigationRail & content in SafeArea', (tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(
      top: 24,
      bottom: 24,
      left: 28,
      right: 28,
    );
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
    });

    await tester.pumpWidget(const GetMaterialApp(home: AdaptiveShellView()));
    await tester.pump(const Duration(milliseconds: 300));

    final railFinder = find.byType(NavigationRail);
    expect(railFinder, findsOneWidget);
    final railRect = tester.getRect(railFinder);
    expect(railRect.left, greaterThanOrEqualTo(28.0));
    expect(railRect.top, greaterThanOrEqualTo(24.0));
    expect(tester.takeException(), isNull);
  });
}
