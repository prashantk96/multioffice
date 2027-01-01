import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../app/themes/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/office_fonts.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/services/custom_font_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/default_app_prompt.dart';
import '../../../core/widgets/font_picker_sheet.dart';
import '../../../core/widgets/section_header.dart';
import '../controllers/settings_controller.dart';
import '../../../core/widgets/marquee_text.dart';

/// Settings screen for theme, accent color, EN/HI/MR language, dashboard
/// sections, cache management, privacy controls, and app info.
class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<SettingsController>();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text('nav_settings'.tr)),
      body: Obx(
        () => ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            // Branding banner
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.layers_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Office360',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            'v${AppConstants.appVersion} • Free Offline Tier',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'offline_badge'.tr,
                        style: const TextStyle(
                          color: AppColors.success,
                          fontWeight: FontWeight.w700,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),

            SectionHeader(title: 'settings_appearance'.tr),
            Card(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: LayoutBuilder(
                      builder: (ctx, constraints) {
                        final modeLabel = switch (ctrl.themeMode.value) {
                          ThemeMode.light => 'Light',
                          ThemeMode.dark => 'Dark',
                          ThemeMode.system => 'Auto',
                        };
                        final selector = SegmentedButton<ThemeMode>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: ThemeMode.light,
                              icon: Icon(Icons.light_mode_rounded, size: 17),
                              label: Text('Light', maxLines: 1, softWrap: false),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              icon: Icon(Icons.dark_mode_rounded, size: 17),
                              label: Text('Dark', maxLines: 1, softWrap: false),
                            ),
                            ButtonSegment(
                              value: ThemeMode.system,
                              icon: Icon(Icons.auto_mode_rounded, size: 17),
                              label: Text('Auto', maxLines: 1, softWrap: false),
                            ),
                          ],
                          selected: {ctrl.themeMode.value},
                          onSelectionChanged: (s) => ctrl.setThemeMode(s.first),
                        );

                        if (constraints.maxWidth >= 500) {
                          return Row(
                            children: [
                              const Icon(Icons.brightness_6_rounded),
                              const SizedBox(width: 12),
                              Expanded(
                                child: MarqueeText(
                                  'settings_theme'.tr,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              selector,
                            ],
                          );
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.brightness_6_rounded),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: MarqueeText(
                                    'settings_theme'.tr,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    modeLabel,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(width: double.infinity, child: selector),
                          ],
                        );
                      },
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'settings_accent'.tr,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: AppColors.accentPresets.map((preset) {
                            final selected = ctrl.accentColor.value.toARGB32() ==
                                preset.color.toARGB32();
                            return InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => ctrl.setAccentColor(preset.color),
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: preset.color,
                                  shape: BoxShape.circle,
                                  border: selected
                                      ? Border.all(
                                          color: scheme.onSurface,
                                          width: 3,
                                        )
                                      : null,
                                ),
                                child: selected
                                    ? const Icon(
                                        Icons.check_rounded,
                                        color: Colors.white,
                                        size: 18,
                                      )
                                    : null,
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            SectionHeader(title: 'settings_language'.tr),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: AppConstants.supportedLocales.entries.map((entry) {
                    return ChoiceChip(
                      label: Text(entry.value),
                      selected: ctrl.localeCode.value == entry.key,
                      onSelected: (_) => ctrl.setLocale(entry.key),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: 18),

            const SectionHeader(title: 'Fonts'),
            Builder(
              builder: (ctx) {
                final fontSvc = Get.isRegistered<CustomFontService>()
                    ? Get.find<CustomFontService>()
                    : null;
                final importedCount = fontSvc?.records.length ?? 0;
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.font_download_rounded),
                    title: const Text('Manage & Import Fonts'),
                    subtitle: Text(
                      '${OfficeFonts.builtIn.length} built-in • $importedCount imported (.ttf / .otf)',
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () => FontPickerSheet.show(
                        ctx,
                        selectedFont: 'Inter',
                        title: 'Manage Fonts',
                        autoSelectOnImport: false,
                      ),
                      child: const Text('Import'),
                    ),
                    onTap: () => FontPickerSheet.show(
                      ctx,
                      selectedFont: 'Inter',
                      title: 'Manage Fonts',
                      autoSelectOnImport: false,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 18),

            const SectionHeader(title: 'Default App & Open With'),
            Card(
              child: ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: const Text('Set Office360 as Default'),
                subtitle: const Text(
                  'Open PDF, Word, Excel, Images, ZIP & text files directly in Office360',
                ),
                trailing: FilledButton.tonal(
                  onPressed: () => DefaultAppPrompt.show(context),
                  child: const Text('Set Up'),
                ),
                onTap: () => DefaultAppPrompt.show(context),
              ),
            ),
            const SizedBox(height: 18),

            SectionHeader(title: 'settings_dashboard'.tr),
            Card(
              child: Column(
                children: AppConstants.dashboardSections.entries.map((entry) {
                  return SwitchListTile(
                    title: Text(entry.value),
                    value: !ctrl.hiddenSections.contains(entry.key),
                    onChanged: (_) => ctrl.toggleSectionVisibility(entry.key),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 18),

            SectionHeader(title: 'settings_storage'.tr),
            Card(
              child: ListTile(
                leading: const Icon(Icons.cleaning_services_rounded),
                title: Text('clear_cache'.tr),
                subtitle: Text(
                  'Temporary cache: ${Formatters.fileSize(ctrl.cacheBytes.value)}',
                ),
                trailing: OutlinedButton(
                  onPressed: () async {
                    final freed = await ctrl.clearCache();
                    Get.snackbar(
                      'Cache Cleared',
                      'Freed ${Formatters.fileSize(freed)} of temporary files.',
                    );
                  },
                  child: const Text('Clear'),
                ),
              ),
            ),
            const SizedBox(height: 18),

            SectionHeader(title: 'settings_privacy'.tr),
            Card(
              child: Column(
                children: [
                  const ListTile(
                    leading: Icon(Icons.shield_rounded, color: AppColors.success),
                    title: Text('No Mandatory Account or Uploads'),
                    subtitle: Text(
                      'All PDF, image, scanner, archive, note, and QR processing stays on your device.',
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Anonymous Analytics (Optional)'),
                    subtitle: const Text('Disabled by default. Zero document data is ever sent.'),
                    value: ctrl.analyticsOptIn.value,
                    onChanged: ctrl.setAnalyticsOptIn,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Reward-Based & Minimal Ads'),
                    subtitle: const Text(
                      'Optional rewarded ads unlock 15 min ad-free exports, PDF edits & shares. Subtle bottom banners on Home & Tools only.',
                    ),
                    value: ctrl.adsEnabled.value,
                    onChanged: ctrl.setAdsEnabled,
                  ),
                  if (ctrl.adsEnabled.value) ...[
                    const Divider(height: 1),
                    ValueListenableBuilder<DateTime?>(
                      valueListenable: AdService.passNotifier,
                      builder: (ctx, _, _) {
                        final active = AdService.hasActivePass;
                        final mins = AdService.passRemainingMinutes;
                        return ListTile(
                          leading: Icon(
                            active
                                ? Icons.verified_rounded
                                : Icons.card_giftcard_rounded,
                            color: active
                                ? AppColors.success
                                : Theme.of(ctx).colorScheme.primary,
                          ),
                          title: Text(
                            active
                                ? 'Ad-Free Pass Active ($mins min left)'
                                : '15-Min Ad-Free Export Pass',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            active
                                ? 'All PDF edits, exports, conversions & shares are unlocked.'
                                : 'Watch one short ad to unlock all saves, PDF edits & shares.',
                          ),
                          trailing: active
                              ? const Icon(
                                  Icons.check_circle_rounded,
                                  color: AppColors.success,
                                )
                              : FilledButton.tonal(
                                  onPressed: AdService.isReady
                                      ? () => AdService.showRewardedPassAd()
                                      : null,
                                  child: const Text('Watch Ad'),
                                ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
