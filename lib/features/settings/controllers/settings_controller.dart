import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../app/themes/app_colors.dart';
import '../../../core/services/file_storage_service.dart';
import '../../../core/storage/local_db_service.dart';

/// Manages theme mode, customizable accent color, locale, dashboard layout,
/// favorite tools, hidden sections, and cache cleanup.
class SettingsController extends GetxController {
  final LocalDbService _db;
  final FileStorageService _storage;

  SettingsController(this._db, this._storage);

  static const _kThemeMode = 'theme_mode';
  static const _kAccentColor = 'accent_color';
  static const _kLocaleCode = 'locale_code';
  static const _kFavoriteTools = 'favorite_tools';
  static const _kDashboardLayout = 'dashboard_layout';
  static const _kHiddenSections = 'hidden_sections';
  static const _kAnalyticsOptIn = 'analytics_opt_in';
  static const _kAdsEnabled = 'ads_enabled';

  final Rx<ThemeMode> themeMode = ThemeMode.light.obs;
  final Rx<Color> accentColor = AppColors.primaryIndigo.obs;
  final RxString localeCode = 'en'.obs;
  final RxList<String> favoriteToolIds = <String>[
    'pdf_reader',
    'pdf_merge',
    'doc_scanner',
    'img_compress',
    'qr_tools',
    'calculators',
  ].obs;
  final RxBool isGridLayout = true.obs;
  final RxSet<String> hiddenSections = <String>{}.obs;
  final RxBool analyticsOptIn = false.obs;
  final RxBool adsEnabled = true.obs;
  final RxInt cacheBytes = 0.obs;

  @override
  void onInit() {
    super.onInit();
    _loadPrefs();
    refreshCacheSize();
  }

  void _loadPrefs() {
    final prefs = _db.prefs;
    final modeStr = prefs.getString(_kThemeMode) ?? 'light';
    themeMode.value = switch (modeStr) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    };

    final accentVal = prefs.getInt(_kAccentColor);
    if (accentVal != null) {
      accentColor.value = Color(accentVal);
    }

    localeCode.value = prefs.getString(_kLocaleCode) ?? 'en';

    final favs = prefs.getStringList(_kFavoriteTools);
    if (favs != null && favs.isNotEmpty) {
      favoriteToolIds.assignAll(favs);
    }

    isGridLayout.value = (prefs.getString(_kDashboardLayout) ?? 'grid') == 'grid';

    final hidden = prefs.getStringList(_kHiddenSections);
    if (hidden != null) {
      hiddenSections.assignAll(hidden);
    }

    analyticsOptIn.value = prefs.getBool(_kAnalyticsOptIn) ?? false;
    adsEnabled.value = prefs.getBool(_kAdsEnabled) ?? true;
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode.value = mode;
    final str = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _db.prefs.setString(_kThemeMode, str);
  }

  Future<void> setAccentColor(Color color) async {
    accentColor.value = color;
    await _db.prefs.setInt(_kAccentColor, color.toARGB32());
  }

  Future<void> setLocale(String code) async {
    localeCode.value = code;
    await _db.prefs.setString(_kLocaleCode, code);
    final locale = switch (code) {
      'hi' => const Locale('hi', 'IN'),
      'mr' => const Locale('mr', 'IN'),
      _ => const Locale('en', 'US'),
    };
    await Get.updateLocale(locale);
  }

  Locale get currentLocale => switch (localeCode.value) {
        'hi' => const Locale('hi', 'IN'),
        'mr' => const Locale('mr', 'IN'),
        _ => const Locale('en', 'US'),
      };

  Future<void> toggleFavoriteTool(String toolId) async {
    if (favoriteToolIds.contains(toolId)) {
      favoriteToolIds.remove(toolId);
    } else {
      favoriteToolIds.add(toolId);
    }
    await _db.prefs.setStringList(_kFavoriteTools, favoriteToolIds.toList());
  }

  Future<void> toggleDashboardLayout() async {
    isGridLayout.value = !isGridLayout.value;
    await _db.prefs.setString(
      _kDashboardLayout,
      isGridLayout.value ? 'grid' : 'list',
    );
  }

  Future<void> toggleSectionVisibility(String sectionId) async {
    if (hiddenSections.contains(sectionId)) {
      hiddenSections.remove(sectionId);
    } else {
      hiddenSections.add(sectionId);
    }
    await _db.prefs.setStringList(_kHiddenSections, hiddenSections.toList());
  }

  Future<void> setAnalyticsOptIn(bool value) async {
    analyticsOptIn.value = value;
    await _db.prefs.setBool(_kAnalyticsOptIn, value);
  }

  Future<void> setAdsEnabled(bool value) async {
    adsEnabled.value = value;
    await _db.prefs.setBool(_kAdsEnabled, value);
  }

  Future<void> refreshCacheSize() async {
    cacheBytes.value = await _storage.tempCacheBytes();
  }

  Future<int> clearCache() async {
    final freed = await _storage.clearTempCache();
    cacheBytes.value = 0;
    return freed;
  }
}
