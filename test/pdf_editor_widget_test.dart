import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:office360/core/processing/pdf_editor_engine.dart';
import 'package:office360/core/processing/pdf_engine.dart';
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
    'tapping a PDF word opens pre-filled inline cursor editor like Microsoft Word (no popup menu)',
    (tester) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(bottom: 24, top: 24);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
      });

      final pdfBytes = await PdfEngine.textToPdf(
        title: 'Monthly Invoice',
        body: 'Total Contract Amount',
      );
      final words = PdfEditorEngine.extractPositionedWords(pdfBytes)[0]!;
      final contractWord = words.firstWhere((w) => w.text == 'Contract');
      final totalWord = words.firstWhere((w) => w.text == 'Total');

      await tester.pumpWidget(
        GetMaterialApp(
          home: PdfAnnotatorView(
            initialBytes: pdfBytes,
            initialFileName: 'Invoice.pdf',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Hint banner explains direct tap-on-word editing.
      expect(find.textContaining('Tap any word on the PDF'), findsOneWidget);

      // Compute exact screen coordinate of the word "Contract" inside the page canvas.
      final aspectBox = find.byType(ClipRRect).first;
      final pageRect = tester.getRect(aspectBox);
      Offset wordCenter(PdfWordRun w) => Offset(
            pageRect.left + (w.x + w.w * 0.5) * pageRect.width,
            pageRect.top + (w.y + w.h * 0.5) * pageRect.height,
          );

      // 1. Tap directly on the word "Contract".
      await tester.tapAt(wordCenter(contractWord));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // NO black popup menu, NO AlertDialog!
      expect(find.text('Change Text'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);

      // Inline TextField opens IMMEDIATELY pre-filled with "Contract" and blinking cursor!
      final inlineField = find.byType(TextField);
      expect(inlineField, findsOneWidget);
      final tfWidget = tester.widget<TextField>(inlineField);
      expect(tfWidget.showCursor, isTrue);
      expect(tfWidget.controller!.text, 'Contract');

      // 2. Simulate editing characters directly ("Contract" -> "Agreement") & tap Done.
      await tester.enterText(inlineField, 'Agreement');
      await tester.tap(find.text('Done').first);
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNothing);
      expect(find.text('Agreement'), findsOneWidget);

      // 3. Re-tap "Agreement" directly to verify instant re-editing.
      await tester.tap(find.text('Agreement'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Agreement');
      await tester.enterText(find.byType(TextField), 'Deal');
      await tester.tap(find.text('Done').first);
      await tester.pumpAndSettle();
      expect(find.text('Deal'), findsOneWidget);

      // 4. Tap "Total" and backspace/clear completely -> cover patch remains on page.
      await tester.tapAt(wordCenter(totalWord));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Total');
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text('Done').first);
      await tester.pumpAndSettle();
      expect(find.byType(ColoredBox), findsWidgets);

      expect(tester.takeException(), isNull);
    },
  );
}
