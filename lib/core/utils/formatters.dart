import 'package:intl/intl.dart';

/// Display formatting utilities for file sizes, dates, savings, and currencies.
abstract final class Formatters {
  static String fileSize(int bytes) {
    if (bytes < 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String percentSaved(int originalBytes, int outputBytes) {
    if (originalBytes <= 0) return '0%';
    final saved = ((originalBytes - outputBytes) / originalBytes) * 100.0;
    if (saved >= 0) {
      return '${saved.toStringAsFixed(1)}% smaller';
    }
    return '${saved.abs().toStringAsFixed(1)}% larger';
  }

  static String relativeDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM d, y').format(date);
  }

  static String fullDateTime(DateTime date) {
    return DateFormat('MMM d, y • HH:mm').format(date);
  }

  static String sanitizeFilename(String input) {
    final cleaned = input.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
    return cleaned.isEmpty ? 'untitled' : cleaned;
  }

  static String currency(double value, {String symbol = '₹'}) {
    final fmt = NumberFormat.currency(symbol: symbol, decimalDigits: 2);
    return fmt.format(value);
  }
}
