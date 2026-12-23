import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:office360/core/services/ad_service.dart';
import 'package:office360/core/services/file_storage_service.dart';
import 'package:office360/core/storage/local_db_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;
  late LocalDbService db;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Get.reset();
    SharedPreferences.setMockInitialValues({});
    AdService.clearPassForTest();

    tempDir = await Directory.systemTemp.createTemp('office360_ads_test_');
    db = LocalDbService();
    await db.init(customDirectoryPath: '${tempDir.path}/hive');
    final storage = FileStorageService(db);
    await storage.init(customRootPath: '${tempDir.path}/workspace');
    Get.put<LocalDbService>(db, permanent: true);
    Get.put<FileStorageService>(storage, permanent: true);
  });

  tearDown(() async {
    AdService.clearPassForTest();
    await db.close();
    Get.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('fails open on unsupported/offline environments so files are never locked', () async {
    final allowed = await AdService.confirmAndRunRewarded(
      null,
      actionLabel: 'Save Edited PDF',
    );
    expect(allowed, isTrue);
  });

  test('grants, persists, restores, and expires the 15-minute rewarded pass', () async {
    expect(AdService.hasActivePass, isFalse);
    expect(AdService.passRemainingMinutes, 0);

    await AdService.grantRewardedPass();
    expect(AdService.hasActivePass, isTrue);
    expect(AdService.passRemainingMinutes, inInclusiveRange(14, 15));

    // Simulate app restart and restore from SharedPreferences
    AdService.clearPassForTest();
    expect(AdService.hasActivePass, isFalse);
    AdService.restoreSavedPass();
    expect(AdService.hasActivePass, isTrue);

    // Expired pass clears cleanly
    await AdService.grantRewardedPass(
      duration: const Duration(milliseconds: -500),
    );
    AdService.restoreSavedPass();
    expect(AdService.hasActivePass, isFalse);
    expect(AdService.passRemainingMinutes, 0);
  });
}
