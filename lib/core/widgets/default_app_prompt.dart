import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/open_with_service.dart';

/// Modal prompt guiding users to make Office360 their default app for all
/// supported document, spreadsheet, PDF, image, archive, and text formats.
abstract final class DefaultAppPrompt {
  static const String _dismissedKey = 'default_app_prompt_dismissed';
  static bool _checkedThisSession = false;

  static Future<bool> isDismissed() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_dismissedKey) ?? false;
  }

  static Future<void> setDismissed(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_dismissedKey, value);
  }

  /// Shows the setup prompt once on Android/iOS launch unless dismissed.
  static Future<void> maybeShowOnce(BuildContext context) async {
    if (_checkedThisSession || kIsWeb) return;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!Platform.isAndroid) return;
    _checkedThisSession = true;

    final dismissed = await isDismissed();
    if (dismissed || !context.mounted) return;
    await show(context, showDontAskAgain: true);
  }

  /// Opens the Default App & Open With setup bottom sheet.
  static Future<void> show(
    BuildContext context, {
    bool showDontAskAgain = false,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return FractionallySizedBox(
          heightFactor: 0.86,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.open_in_new_rounded,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Set Office360 as Default',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Open all supported files directly with Office360',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Android requires your confirmation before changing default apps:\n'
                          '1. Tap "Open Default Settings" below.\n'
                          '2. Tap "Open by default" and enable Office360.\n'
                          '3. When opening a PDF, Word, Excel, image, or ZIP file, choose Office360 and tap "Always".',
                          style: TextStyle(fontSize: 12.5, height: 1.45),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Supported Tools & File Types',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...OpenWithService.supportedCategories.map(
                        (cat) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Card(
                            margin: EdgeInsets.zero,
                            child: ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                backgroundColor:
                                    Color(cat.colorHex).withValues(alpha: 0.14),
                                child: Icon(
                                  Icons.check_circle_outline_rounded,
                                  color: Color(cat.colorHex),
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                cat.toolName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Text(
                                cat.extensions,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () async {
                            final opened =
                                await OpenWithService.openDefaultAppSettings();
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (!opened && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Open your device Settings → Apps → Office360 → Open by default.',
                                  ),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.settings_rounded, size: 18),
                          label: const Text('Open Default Settings'),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (showDontAskAgain)
                            Expanded(
                              child: TextButton(
                                onPressed: () async {
                                  await setDismissed(true);
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                },
                                child: const Text("Don't Ask Again"),
                              ),
                            ),
                          Expanded(
                            child: TextButton(
                              onPressed: () => Navigator.of(ctx).pop(),
                              child: const Text('Not Now'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
