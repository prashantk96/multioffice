import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../../features/settings/controllers/settings_controller.dart';
import '../services/ad_service.dart';

/// Subtle, clearly labeled inline banner ad placed only at the bottom of
/// Home Dashboard and Tools Hub. Collapses cleanly when disabled, dismissed
/// for the session, offline, or running on unsupported platforms/tests.
class InlineAdBanner extends StatefulWidget {
  final String placement;

  const InlineAdBanner({super.key, required this.placement});

  @override
  State<InlineAdBanner> createState() => _InlineAdBannerState();
}

class _InlineAdBannerState extends State<InlineAdBanner> {
  BannerAd? _bannerAd;
  bool _loaded = false;
  bool _dismissedForSession = false;

  @override
  void initState() {
    super.initState();
    AdService.readyNotifier.addListener(_onSdkReadyChanged);
    _maybeLoadAd();
  }

  void _onSdkReadyChanged() {
    if (AdService.readyNotifier.value && _bannerAd == null) {
      _maybeLoadAd();
    }
  }

  void _maybeLoadAd() {
    if (_dismissedForSession || !AdService.isSupportedPlatform || !AdService.isReady) {
      return;
    }
    if (Get.isRegistered<SettingsController>() &&
        !Get.find<SettingsController>().adsEnabled.value) {
      return;
    }
    _bannerAd?.dispose();
    _bannerAd = AdService.createBannerAd(
      onLoaded: (_) {
        if (mounted) setState(() => _loaded = true);
      },
      onFailed: (ad, _) {
        ad.dispose();
        if (mounted) {
          setState(() {
            _bannerAd = null;
            _loaded = false;
          });
        }
      },
    );
  }

  @override
  void dispose() {
    AdService.readyNotifier.removeListener(_onSdkReadyChanged);
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>()
        : null;

    Widget content() {
      if (_dismissedForSession || !_loaded || _bannerAd == null) {
        return const SizedBox.shrink();
      }
      if (settings != null && !settings.adsEnabled.value) {
        return const SizedBox.shrink();
      }
      final scheme = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'AD',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Supports free offline Office360',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _dismissedForSession = true),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Center(
                  child: SizedBox(
                    width: _bannerAd!.size.width.toDouble(),
                    height: _bannerAd!.size.height.toDouble(),
                    child: AdWidget(ad: _bannerAd!),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (settings != null) {
      return Obx(content);
    }
    return content();
  }
}
