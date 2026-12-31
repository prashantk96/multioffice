import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:office360/core/services/file_storage_service.dart';
import 'package:office360/core/storage/local_db_service.dart';
import 'package:office360/features/file_manager/controllers/file_manager_controller.dart';
import 'package:office360/features/pdf_editor/presentation/pdf_annotator_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Get.reset();
    tempDir = await Directory.systemTemp.createTemp('office360_pdf_editor_test_');
    final db = LocalDbService();
    await db.init(customDirectoryPath: '${tempDir.path}/hive');
    final storage = FileStorageService(db);
    await storage.init(customRootPath: '${tempDir.path}/workspace');
    Get.put<LocalDbService>(db, permanent: true);
    Get.put<FileStorageService>(storage, permanent: true);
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

  testWidgets(
    'all 13 tools stay visible above Android gesture bar and Add Text works end-to-end',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(bottom: 34, top: 24);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
      });

      await tester.pumpWidget(
        const GetMaterialApp(
          home: PdfAnnotatorView(),
        ),
      );
      await tester.pumpAndSettle();

      // Open a blank PDF page.
      await tester.tap(find.text('New Blank PDF'));
      await tester.pumpAndSettle();

      // Every single tool button must be rendered AND fully above the 34px gesture bar.
      for (final label in const [
        'Add Text',
        'Edit Text',
        'Font',
        'Image',
        'Sign',
        'Pages',
        'Select',
        'Draw',
        'Highlight',
        'Shape',
        'Stamp',
        'Redact',
        'Note',
      ]) {
        final f = find.text(label);
        expect(f, findsOneWidget, reason: 'Missing toolbar button: $label');
        final rect = tester.getRect(f);
        expect(
          rect.bottom,
          lessThanOrEqualTo(780 - 34),
          reason: '$label clipped behind bottom gesture bar ($rect)',
        );
        expect(rect.height, greaterThan(6), reason: '$label collapsed vertically');
      }

      // Add Text dialog -> type text -> Add to Page -> visible on canvas + contextual bar.
      await tester.tap(find.text('Add Text'));
      await tester.pumpAndSettle();
      expect(find.text('Add Text Box'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'Signed Contract');
      await tester.tap(find.text('Add to Page'));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      expect(find.text('Signed Contract'), findsOneWidget);
      expect(find.text('Inter'), findsOneWidget);
      await tester.drag(find.text('Inter'), const Offset(-520, 0));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      // Switch to Shape tool and verify new shapes are available.
      await tester.tap(find.text('Shape'));
      await tester.pumpAndSettle();
      expect(find.text('Rounded Box'), findsOneWidget);
      expect(find.text('Rectangle'), findsOneWidget);

      // Switch to Highlight tool and verify opacity percentage readout.
      await tester.tap(find.text('Highlight'));
      await tester.pumpAndSettle();
      expect(find.text('42%'), findsOneWidget);

      // Verify no layout exceptions occurred.
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tapping document shows Change Text option and opens inline edit box with cursor on page',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(bottom: 24, top: 24);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
      });

      await tester.pumpWidget(
        const GetMaterialApp(
          home: PdfAnnotatorView(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('New Blank PDF'));
      await tester.pumpAndSettle();

      // Tap directly on the center of the PDF page canvas.
      final viewer = find.byType(InteractiveViewer);
      expect(viewer, findsOneWidget);
      final center = tester.getCenter(viewer);
      await tester.tapAt(center);
      await tester.pumpAndSettle();

      // Floating option pill appears directly on the document.
      expect(find.text('Change Text'), findsOneWidget);
      expect(find.text('Add Text'), findsWidgets); // toolbar + floating menu

      // Select Change Text -> inline TextField with active cursor appears ON the page (no dialog).
      await tester.tap(find.text('Change Text'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final inlineField = find.byType(TextField);
      expect(inlineField, findsOneWidget);
      final tfWidget = tester.widget<TextField>(inlineField);
      expect(tfWidget.showCursor, isTrue);
      expect(find.byType(AlertDialog), findsNothing);

      // Type directly on the PDF and tap Done.
      await tester.enterText(inlineField, 'Updated On Page');
      await tester.tap(find.text('Done').first);
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNothing);
      expect(find.text('Updated On Page'), findsOneWidget);

      // Tap existing text (already selected) to re-open the inline cursor edit box!
      await tester.tap(find.text('Updated On Page'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(TextField), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Edited Again Inline');
      await tester.tap(find.text('Done').first);
      await tester.pumpAndSettle();
      expect(find.text('Edited Again Inline'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );
}
