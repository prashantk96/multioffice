import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ad_service.dart';

/// Cross-platform share & safe external link launcher with explicit user confirmation.
abstract final class ShareService {
  static Future<void> shareFile(
    String filePath, {
    String? text,
    BuildContext? context,
  }) async {
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Share File',
    );
    if (!allowed) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(filePath)],
        text: text,
      ),
    );
  }

  static Future<void> shareText(
    String text, {
    String? subject,
    BuildContext? context,
  }) async {
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Share Text',
    );
    if (!allowed) return;
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: subject,
      ),
    );
  }

  /// Prompts the user before launching external links, email, phone, or UPI intents.
  static Future<void> confirmAndLaunchUri(
    BuildContext context,
    String rawPayload, {
    String? actionLabel,
  }) async {
    final uri = Uri.tryParse(rawPayload);
    if (uri == null) return;

    final isPayment = rawPayload.toLowerCase().startsWith('upi:');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              isPayment ? Icons.payments_rounded : Icons.open_in_new_rounded,
              color: isPayment ? Colors.orange : Theme.of(ctx).colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isPayment ? 'Confirm Payment Link' : 'Open External Action',
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isPayment
                  ? 'You are about to open a UPI payment link. Verify the recipient and amount before proceeding:'
                  : 'You are about to open the following link outside Office360:',
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                rawPayload,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(actionLabel ?? (isPayment ? 'Open UPI App' : 'Open')),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
