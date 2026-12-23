import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'app/bindings/initial_binding.dart';
import 'app/localization/app_translations.dart';
import 'app/routes/app_pages.dart';
import 'app/routes/app_routes.dart';
import 'app/themes/app_theme.dart';
import 'core/services/ad_service.dart';
import 'core/services/custom_font_service.dart';
import 'core/services/file_storage_service.dart';
import 'core/services/open_with_service.dart';
import 'core/storage/local_db_service.dart';
import 'features/settings/controllers/settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final db = LocalDbService();
  try {
    await db.init();
  } catch (e) {
    debugPrint('LocalDbService init warning: $e');
  }
  final storage = FileStorageService(db);
  try {
    await storage.init();
  } catch (e) {
    debugPrint('FileStorageService init warning: $e');
  }
  final customFonts = CustomFontService(db, storage);
  try {
    await customFonts.init();
  } catch (e) {
    debugPrint('CustomFontService init warning: $e');
  }

  Get.put<LocalDbService>(db, permanent: true);
  Get.put<FileStorageService>(storage, permanent: true);
  Get.put<CustomFontService>(customFonts, permanent: true);
  InitialBinding().dependencies();

  runApp(const Office360App());

  // Initialize AdMob strictly after the first frame so MainActivity is ready
  // and offline app launch stays instant.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(AdService.initialize());
    unawaited(OpenWithService.initialize());
  });
}

class Office360App extends StatelessWidget {
  const Office360App({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<SettingsController>();
    return Obx(
      () => GetMaterialApp(
        title: 'Office360',
        debugShowCheckedModeBanner: false,
        translations: AppTranslations(),
        locale: settings.currentLocale,
        fallbackLocale: const Locale('en', 'US'),
        theme: AppTheme.light(settings.accentColor.value),
        darkTheme: AppTheme.dark(settings.accentColor.value),
        themeMode: settings.themeMode.value,
        initialRoute: AppRoutes.shell,
        getPages: AppPages.pages,
        defaultTransition: Transition.cupertino,
      ),
    );
  }
}
