import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Platform-safe AdMob manager for reasonable, non-intrusive ads.
///
/// Policy:
/// - **Zero** ads on startup.
/// - **Zero** ads inside document/spreadsheet/PDF editors, reader, or scanner.
/// - Only anchored inline banners at the bottom of Home Dashboard and Tools Hub.
/// - Gracefully disabled on web, desktop, offline devices, and headless tests.
///
/// NOTE: Uses Google's official AdMob TEST unit IDs for safe device testing.
/// Replace the unit IDs below (and App IDs in AndroidManifest.xml / Info.plist)
/// with your production AdMob IDs before publishing to Play Store / App Store.
abstract final class AdService {
  static const String androidTestBannerId =
      'ca-app-pub-3940256099942544/6300978111';
  static const String iosTestBannerId =
      'ca-app-pub-3940256099942544/2934735716';

  static bool _initialized = false;
  static bool _initFailed = false;
  static final ValueNotifier<bool> readyNotifier = ValueNotifier<bool>(false);

  /// True only on mobile platforms supported by the Google Mobile Ads SDK.
  static bool get isSupportedPlatform {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS;
  }

  static bool get isReady => _initialized && !_initFailed;

  /// Returns the platform banner ad unit ID, or null if unsupported.
  static String? get bannerUnitId {
    if (kIsWeb) return null;
    if (Platform.isAndroid) return androidTestBannerId;
    if (Platform.isIOS) return iosTestBannerId;
    return null;
  }

  /// Safely initializes Google Mobile Ads without blocking offline startup.
  static Future<void> initialize() async {
    if (_initialized || _initFailed || !isSupportedPlatform) return;
    try {
      await MobileAds.instance.initialize();
      _initialized = true;
      readyNotifier.value = true;
    } catch (_) {
      _initFailed = true;
    }
  }

  /// Creates and loads a standard banner ad when SDK is ready.
  static BannerAd? createBannerAd({
    required void Function(Ad ad) onLoaded,
    required void Function(Ad ad, LoadAdError error) onFailed,
  }) {
    if (!isSupportedPlatform || !_initialized || _initFailed) return null;
    final unitId = bannerUnitId;
    if (unitId == null) return null;

    final ad = BannerAd(
      adUnitId: unitId,
      size: AdSize.banner,
      request: const AdRequest(
        // Respect privacy-first positioning with non-personalized requests
        // until an explicit UMP consent flow is configured.
        nonPersonalizedAds: true,
      ),
      listener: BannerAdListener(
        onAdLoaded: onLoaded,
        onAdFailedToLoad: onFailed,
      ),
    );
    ad.load();
    return ad;
  }
}
