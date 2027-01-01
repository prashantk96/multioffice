import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:office360/core/services/file_storage_service.dart';
import 'package:office360/core/storage/local_db_service.dart';
import 'package:office360/features/file_manager/controllers/file_manager_controller.dart';
import 'package:office360/features/pdf_editor/presentation/pdf_editor_dialogs.dart';
import 'package:office360/features/signature/presentation/signature_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Get.reset();
    tempDir = await Directory.systemTemp.createTemp('office360_sig_test_');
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
    'SignatureView draw box never moves horizontally or vertically while drawing',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const GetMaterialApp(home: SignatureView()));
      await tester.pumpAndSettle();

      final pad = find.byKey(const ValueKey('signature_draw_pad'));
      expect(pad, findsOneWidget);
      expect(find.text('Sign here'), findsOneWidget);
      final initialRect = tester.getRect(pad);

      // Wide horizontal drag left -> right (must NOT swipe TabBarView!).
      await tester.dragFrom(
        initialRect.centerLeft + const Offset(20, 0),
        const Offset(260, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(pad), equals(initialRect));
      expect(find.text('Sign here'), findsNothing);

      // Vertical drag top -> bottom (must NOT scroll ListView!).
      await tester.dragFrom(
        initialRect.topCenter + const Offset(0, 20),
        const Offset(0, 120),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(pad), equals(initialRect));

      // Diagonal multi-step gesture starting inside pad.
      final gesture = await tester.startGesture(
        initialRect.topLeft + const Offset(40, 40),
      );
      await gesture.moveBy(const Offset(180, 70));
      await tester.pump();
      expect(tester.getRect(pad), equals(initialRect));
      await gesture.moveBy(const Offset(-140, -50));
      await tester.pump();
      expect(tester.getRect(pad), equals(initialRect));
      await gesture.up();
      await tester.pumpAndSettle();

      // Clear restores placeholder cleanly.
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Sign here'), findsOneWidget);

      // Tab bar button still switches to Type tab cleanly.
      await tester.tap(find.text('Type'));
      await tester.pumpAndSettle();
      expect(find.text('Signature Font Style'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PDF quick signature dialog pad stays stationary while drawing and enables Insert Signature',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => PdfEditorDialogs.showQuickSignaturePad(ctx),
                  child: const Text('Open Pad'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Pad'));
      await tester.pumpAndSettle();

      final pad = find.byKey(const ValueKey('pdf_quick_sig_pad'));
      expect(pad, findsOneWidget);
      final initialRect = tester.getRect(pad);

      // Button starts disabled before any ink.
      expect(
        tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Insert Signature'),
        ).onPressed,
        isNull,
      );

      await tester.dragFrom(
        initialRect.centerLeft + const Offset(20, 0),
        const Offset(200, 50),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(pad), equals(initialRect));

      // Button becomes enabled after drawing.
      expect(
        tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Insert Signature'),
        ).onPressed,
        isNotNull,
      );

      expect(tester.takeException(), isNull);
    },
  );
}
