import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:office360/core/services/file_storage_service.dart';
import 'package:office360/core/storage/local_db_service.dart';
import 'package:office360/core/widgets/marquee_text.dart';
import 'package:office360/features/file_manager/controllers/file_manager_controller.dart';

void main() {
  group('MarqueeText', () {
    testWidgets('stays static when text fits within available width', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                child: MarqueeText('Short Name'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Short Name'), findsOneWidget);
      expect(find.byType(ShaderMask), findsNothing);
    });

    testWidgets('activates marquee scrolling with edge fade when text overflows', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 72,
                child: MarqueeText(
                  'Very_Long_Exported_Document_Name_2026.pdf',
                  pauseDuration: Duration(milliseconds: 100),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Very_Long_Exported_Document_Name_2026.pdf'), findsOneWidget);
      expect(find.byType(ShaderMask), findsOneWidget);

      // Unmount mid-animation/pause to ensure timers dispose cleanly with zero leaks.
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('respects reduce-motion accessibility setting', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: SizedBox(
                width: 60,
                child: MarqueeText('Long_Filename_That_Overflows.pdf'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ShaderMask), findsNothing);
    });
  });

  group('FileManagerController saved, exported & recent lists', () {
    late Directory tmpDir;
    late LocalDbService db;
    late FileStorageService storage;
    late FileManagerController ctrl;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      tmpDir = await Directory.systemTemp.createTemp('office360_recent_test_');
      db = LocalDbService();
      await db.init(customDirectoryPath: tmpDir.path);
      storage = FileStorageService(db);
      await storage.init(customRootPath: '${tmpDir.path}/files');
      ctrl = FileManagerController(db, storage);
    });

    tearDown(() async {
      await db.close();
      if (tmpDir.existsSync()) {
        await tmpDir.delete(recursive: true);
      }
    });

    test('saveGeneratedFile appears immediately in recentWorkedFiles and savedAndExportedFiles', () async {
      // Seed a sample guide (should NOT clutter Saved & Exported).
      final sample = await storage.saveBytes(
        bytes: Uint8List.fromList([1, 2, 3]),
        filename: 'Welcome_to_Office360.pdf',
        folder: 'Documents',
        tags: const ['guide', 'sample'],
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Save an exported image from Background Remover.
      final exported = await ctrl.saveGeneratedFile(
        bytes: Uint8List.fromList([4, 5, 6, 7]),
        filename: 'BgRemoved_portrait_white.png',
        folder: 'Background Remover',
        tags: const ['image', 'background-removed'],
      );

      expect(exported.lastOpenedAt, isNotNull);
      expect(exported.tags, contains('saved'));

      // Recently Worked shows newest activity first across ALL folders.
      expect(ctrl.recentWorkedFiles.first.id, exported.id);
      expect(ctrl.recentWorkedFiles.length, 2);

      // Saved & Exported includes the Background Remover export and excludes the sample guide.
      expect(ctrl.savedAndExportedFiles.map((f) => f.id), [exported.id]);
      expect(ctrl.savedAndExportedFiles.any((f) => f.id == sample.id), isFalse);

      // Switching filterView exposes both flat lists across all subfolders.
      ctrl.filterView.value = FileFilterView.exported;
      expect(ctrl.visibleFiles.map((f) => f.name), ['BgRemoved_portrait_white.png']);

      ctrl.filterView.value = FileFilterView.recent;
      expect(ctrl.visibleFiles.first.name, 'BgRemoved_portrait_white.png');
    });
  });
}
