/// Shared constants for Office360.
abstract final class AppConstants {
  static const String appName = 'Office360';
  static const String appVersion = '1.0.0+1';
  static const String workspaceFolderName = 'Office360';
  static const String recycleBinFolder = '.recycle_bin';
  static const String tempFolder = '.temp';

  /// Default virtual soft quota displayed on storage indicator (2 GB).
  static const int storageSoftQuotaBytes = 2 * 1024 * 1024 * 1024;

  /// Files larger than 5 MB are flagged in the Large Files finder.
  static const int largeFileThresholdBytes = 5 * 1024 * 1024;

  /// Archive extraction safety caps to defend against zip bombs.
  static const int maxArchiveExtractBytes = 250 * 1024 * 1024; // 250 MB
  static const int maxArchiveEntryCount = 5000;
  static const double maxCompressionRatio = 100.0;

  /// Image compression target presets in KB.
  static const List<int> imageTargetKbPresets = [10, 20, 50, 100, 200, 500];

  /// Supported locales: code -> label.
  static const Map<String, String> supportedLocales = {
    'en': 'English',
    'hi': 'हिन्दी (Hindi)',
    'mr': 'मराठी (Marathi)',
  };

  /// Customizable dashboard section identifiers.
  static const Map<String, String> dashboardSections = {
    'quick_actions': 'Quick Actions',
    'favorite_tools': 'Favorite Tools',
    'pinned_docs': 'Pinned Documents',
    'continue_editing': 'Continue Editing',
    'recent_docs': 'Recently Opened',
    'storage_usage': 'Storage Usage',
    'categories': 'Categorized Tools',
  };
}
