import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../../features/settings/controllers/settings_controller.dart';
import '../storage/local_db_service.dart';

/// Platform-safe AdMob manager for reasonable, **reward-based** ads.
///
/// Design principles:
/// - **Zero** ads on startup and **zero** ads while typing/reading/editing.
/// - **Rewarded ads** protect high-value actions (exporting/saving edited PDFs,
///   Word/Excel exports, PDF Merge/Split/Compress, scanner PDF export, file
///   conversion, OCR export, and external file sharing).
/// - Watching **one** short rewarded ad unlocks a **15-minute Ad-Free Pass**
///   for all saves, PDF edits, exports, conversions, and shares so users are
///   never interrupted repeatedly.
/// - Subtle inline banners appear only at the bottom of Home & Tools.
/// - **Offline-first & fail-open**: if offline, unsupported platform, SDK not
///   ready, ads disabled in Settings, or ad fails to load/fill, the operation
///   proceeds immediately without locking users out of their own files.
///
/// NOTE: Uses Google's official AdMob TEST unit IDs for safe device testing.
/// Replace these unit IDs (and App IDs in AndroidManifest.xml / Info.plist)
/// with your production AdMob IDs before publishing to Play Store / App Store.
abstract final class AdService {
  static const String androidTestBannerId =
      'ca-app-pub-3940256099942544/6300978111';
  static const String iosTestBannerId =
      'ca-app-pub-3940256099942544/2934735716';
  static const String androidTestRewardedId =
      'ca-app-pub-3940256099942544/5224354917';
  static const String iosTestRewardedId =
      'ca-app-pub-3940256099942544/1712485313';

  static const String _kPassExpiresAt = 'rewarded_pass_expires_ms';
  static const Duration passDuration = Duration(minutes: 15);

  static bool _initialized = false;
  static bool _initFailed = false;
  static bool _loadingRewarded = false;
  static RewardedAd? _rewardedAd;
  static DateTime? _passExpiresAt;

  static final ValueNotifier<bool> readyNotifier = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> rewardedReadyNotifier =
      ValueNotifier<bool>(false);
  static final ValueNotifier<DateTime?> passNotifier =
      ValueNotifier<DateTime?>(null);

  /// True only on mobile platforms supported by the Google Mobile Ads SDK.
  static bool get isSupportedPlatform {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS;
  }

  static bool get isReady => _initialized && !_initFailed;
  static bool get hasRewardedAd => _rewardedAd != null;

  /// Returns true when the user currently has an active rewarded ad-free pass.
  static bool get hasActivePass {
    final exp = _passExpiresAt;
    if (exp == null) return false;
    return DateTime.now().isBefore(exp);
  }

  /// Remaining whole minutes (rounded up) on the active rewarded pass.
  static int get passRemainingMinutes {
    final exp = _passExpiresAt;
    if (exp == null) return 0;
    final diff = exp.difference(DateTime.now());
    if (diff.isNegative || diff.inSeconds == 0) return 0;
    return (diff.inSeconds / 60).ceil();
  }

  static bool get _adsEnabledByUser {
    if (!Get.isRegistered<SettingsController>()) return true;
    return Get.find<SettingsController>().adsEnabled.value;
  }

  static String? get bannerUnitId {
    if (kIsWeb) return null;
    if (Platform.isAndroid) return androidTestBannerId;
    if (Platform.isIOS) return iosTestBannerId;
    return null;
  }

  static String? get rewardedUnitId {
    if (kIsWeb) return null;
    if (Platform.isAndroid) return androidTestRewardedId;
    if (Platform.isIOS) return iosTestRewardedId;
    return null;
  }

  /// Restores any unexpired rewarded pass saved in SharedPreferences.
  static void restoreSavedPass() {
    if (!Get.isRegistered<LocalDbService>()) return;
    final ms = Get.find<LocalDbService>().prefs.getInt(_kPassExpiresAt);
    if (ms == null) return;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    if (DateTime.now().isBefore(dt)) {
      _passExpiresAt = dt;
      passNotifier.value = dt;
    } else {
      _passExpiresAt = null;
      passNotifier.value = null;
    }
  }

  /// Grants (or resets) the 15-minute ad-free rewarded pass.
  static Future<void> grantRewardedPass({Duration duration = passDuration}) async {
    final exp = DateTime.now().add(duration);
    _passExpiresAt = exp;
    passNotifier.value = exp;
    if (Get.isRegistered<LocalDbService>()) {
      await Get.find<LocalDbService>()
          .prefs
          .setInt(_kPassExpiresAt, exp.millisecondsSinceEpoch);
    }
  }

  /// Clears any active rewarded pass (used in tests or manual reset).
  @visibleForTesting
  static void clearPassForTest() {
    _passExpiresAt = null;
    passNotifier.value = null;
  }

  /// Safely initializes Google Mobile Ads and preloads one rewarded ad.
  static Future<void> initialize() async {
    restoreSavedPass();
    if (_initialized || _initFailed || !isSupportedPlatform) return;
    try {
      await MobileAds.instance.initialize();
      _initialized = true;
      readyNotifier.value = true;
      preloadRewardedAd();
    } catch (_) {
      _initFailed = true;
    }
  }

  /// Preloads a single rewarded ad in the background for instant playback.
  static void preloadRewardedAd() {
    if (!isSupportedPlatform || !_initialized || _initFailed) return;
    if (!_adsEnabledByUser || _loadingRewarded || _rewardedAd != null) return;
    final unitId = rewardedUnitId;
    if (unitId == null) return;

    _loadingRewarded = true;
    RewardedAd.load(
      adUnitId: unitId,
      request: const AdRequest(nonPersonalizedAds: true),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingRewarded = false;
          _rewardedAd = ad;
          rewardedReadyNotifier.value = true;
        },
        onAdFailedToLoad: (_) {
          _loadingRewarded = false;
          _rewardedAd = null;
          rewardedReadyNotifier.value = false;
        },
      ),
    );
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
      request: const AdRequest(nonPersonalizedAds: true),
      listener: BannerAdListener(
        onAdLoaded: onLoaded,
        onAdFailedToLoad: onFailed,
      ),
    );
    ad.load();
    return ad;
  }

  /// Guards an important operation (PDF edit/save, document export, conversion,
  /// or share) with an honest, reward-based ad dialog.
  ///
  /// Always **fails open** (returns `true`) if:
  /// - Running on desktop, web, or headless test environments
  /// - Supportive ads are disabled in Settings
  /// - User already holds an active 15-minute Rewarded Pass
  /// - Device is offline / ad SDK not ready / no rewarded ad filled
  /// - SDK fails while presenting the ad
  static Future<bool> confirmAndRunRewarded(
    BuildContext? context, {
    required String actionLabel,
  }) async {
    if (!isSupportedPlatform || !_adsEnabledByUser || hasActivePass) {
      return true;
    }
    if (!isReady) {
      return true;
    }
    final ad = _rewardedAd;
    if (ad == null) {
      preloadRewardedAd();
      return true;
    }
    final ctx = context ?? Get.context;
    if (ctx == null || !ctx.mounted) {
      return true;
    }

    final accepted = await showDialog<bool>(
      context: ctx,
      builder: (dialogCtx) {
        final scheme = Theme.of(dialogCtx).colorScheme;
        return AlertDialog(
          title: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.card_giftcard_rounded,
                  color: scheme.primary,
                  size: 21,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Unlock $actionLabel',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified_rounded, size: 15, color: Colors.green),
                    SizedBox(width: 5),
                    Text(
                      '15-Min Ad-Free Pass Included',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.green,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Watch one short video ad to complete "$actionLabel" and unlock all saves, PDF edits, conversions, and shares ad-free for the next 15 minutes.',
                style: const TextStyle(fontSize: 13.5, height: 1.38),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
              label: const Text('Watch Ad & Continue'),
            ),
          ],
        );
      },
    );

    if (accepted != true) return false;
    return _showLoadedRewardedAd(ad, actionLabel: actionLabel);
  }

  /// Directly shows a rewarded ad (e.g., from Settings → Claim 15-Min Pass).
  static Future<bool> showRewardedPassAd() async {
    if (!isSupportedPlatform || !isReady) return false;
    final ad = _rewardedAd;
    if (ad == null) {
      preloadRewardedAd();
      Get.snackbar(
        'Ad Unavailable',
        'No video ad is ready right now. Try again when online.',
      );
      return false;
    }
    return _showLoadedRewardedAd(ad, actionLabel: '15-Min Ad-Free Pass');
  }

  static Future<bool> _showLoadedRewardedAd(
    RewardedAd ad, {
    required String actionLabel,
  }) async {
    _rewardedAd = null;
    rewardedReadyNotifier.value = false;

    final completer = Completer<bool>();
    var earned = false;

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (dismissedAd) {
        dismissedAd.dispose();
        preloadRewardedAd();
        if (!completer.isCompleted) {
          completer.complete(earned);
        }
        if (!earned) {
          Get.snackbar(
            'Ad Closed Early',
            'Watch the full short ad to unlock $actionLabel.',
          );
        }
      },
      onAdFailedToShowFullScreenContent: (failedAd, _) {
        failedAd.dispose();
        preloadRewardedAd();
        // Fail open: never block the user if the ad SDK throws an error.
        if (!completer.isCompleted) {
          completer.complete(true);
        }
      },
    );

    try {
      await ad.show(
        onUserEarnedReward: (_, _) async {
          earned = true;
          await grantRewardedPass();
          Get.snackbar(
            'Pass Unlocked!',
            'All PDF edits, exports & shares are ad-free for 15 minutes.',
          );
        },
      );
    } catch (_) {
      ad.dispose();
      preloadRewardedAd();
      return true;
    }

    return completer.future;
  }
}
