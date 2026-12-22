import 'package:get/get.dart';
import '../../core/services/custom_font_service.dart';
import '../../core/services/file_storage_service.dart';
import '../../core/storage/local_db_service.dart';
import '../../features/file_manager/controllers/file_manager_controller.dart';
import '../../features/settings/controllers/settings_controller.dart';

/// Registers singleton services and core controllers into GetX DI container.
class InitialBinding extends Bindings {
  @override
  void dependencies() {
    final db = Get.find<LocalDbService>();
    final storage = Get.find<FileStorageService>();
    if (!Get.isRegistered<CustomFontService>()) {
      Get.put<CustomFontService>(CustomFontService(db, storage), permanent: true);
    }
    if (!Get.isRegistered<SettingsController>()) {
      Get.put(SettingsController(db, storage), permanent: true);
    }
    if (!Get.isRegistered<FileManagerController>()) {
      Get.put(FileManagerController(db, storage), permanent: true);
    }
  }
}
