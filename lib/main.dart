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
import 'core/storage/local_db_service.dart';
import 'features/settings/controllers/settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final db = LocalDbService();
  await db.init();
  final storage = FileStorageService(db);
  await storage.init();
  final customFonts = CustomFontService(db, storage);
  await customFonts.init();

  Get.put<LocalDbService>(db, permanent: true);
  Get.put<FileStorageService>(storage, permanent: true);
  Get.put<CustomFontService>(customFonts, permanent: true);
  InitialBinding().dependencies();

  // Non-blocking ad SDK startup so offline launch remains instant.
  unawaited(AdService.initialize());

  runApp(const Office360App());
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
