import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:office360/app/bindings/initial_binding.dart';
import 'package:office360/core/services/file_storage_service.dart';
import 'package:office360/core/storage/local_db_service.dart';
import 'package:office360/features/dashboard/presentation/tools_hub_view.dart';
import 'package:office360/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    Get.reset();
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('office360_widget_test_');

    final db = LocalDbService();
    await db.init(customDirectoryPath: '${tempDir.path}/hive');
    final storage = FileStorageService(db);
    await storage.init(customRootPath: '${tempDir.path}/workspace');

    Get.put<LocalDbService>(db, permanent: true);
    Get.put<FileStorageService>(storage, permanent: true);
    InitialBinding().dependencies();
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

  testWidgets('Office360 renders dashboard and switches navigation tabs', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const Office360App());
    await tester.pumpAndSettle();

    expect(find.text('Office360'), findsWidgets);
    expect(find.text('Core Suite'), findsOneWidget);
    expect(find.text('Word'), findsWidgets);
    expect(find.text('Excel'), findsWidgets);
    expect(find.text('PDF'), findsWidgets);
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.text('Favorite Tools'), findsOneWidget);

    // Switch to Tools tab
    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    expect(find.text('Featured Suite'), findsOneWidget);
    expect(find.text('PDF Tools'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Document Scanner'),
      250,
      scrollable: find
          .descendant(
            of: find.byType(ToolsHubView),
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            ),
          )
          .first,
    );
    expect(find.text('Document Scanner'), findsWidgets);

    // Switch to Files tab
    await tester.tap(find.text('Files'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Import File'), findsWidgets);
    expect(find.textContaining('Recent'), findsWidgets);
    expect(find.textContaining('Saved & Exported'), findsWidgets);

    // Switch to Settings tab
    await tester.tap(find.text('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Theme Mode'), findsOneWidget);
    expect(find.text('Light'), findsWidgets);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('Auto'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Privacy & Offline Mode'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Privacy & Offline Mode'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Reward-Based & Minimal Ads'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Reward-Based & Minimal Ads'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('15-Min Ad-Free Export Pass'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('15-Min Ad-Free Export Pass'), findsOneWidget);
  });
}
