import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import '../../app/routes/app_routes.dart';
import '../../features/file_manager/controllers/file_manager_controller.dart';
import 'file_storage_service.dart';

/// Metadata for an external file passed to Office360 via Android "Open with" /
/// "Share to" intents or iOS "Open In" document URLs.
class OpenWithPayload {
  final String path;
  final String name;
  final String? mimeType;

  const OpenWithPayload({
    required this.path,
    required this.name,
    this.mimeType,
  });

  factory OpenWithPayload.fromMap(Map<Object?, Object?> map) {
    final path = (map['path'] as String? ?? '').trim();
    final rawName = (map['name'] as String? ?? '').trim();
    final name = rawName.isNotEmpty ? p.basename(rawName) : p.basename(path);
    final mime = (map['mimeType'] as String?)?.trim();
    return OpenWithPayload(
      path: path,
      name: name.isEmpty ? 'Imported_File' : name,
      mimeType: (mime != null && mime.isNotEmpty) ? mime : null,
    );
  }
}

/// Human-readable summary of a file group handled by Office360.
class DefaultAppCategory {
  final String toolName;
  final String extensions;
  final int colorHex;

  const DefaultAppCategory({
    required this.toolName,
    required this.extensions,
    required this.colorHex,
  });
}

/// Bridges Android (`ACTION_VIEW` / `ACTION_SEND`) and iOS (`openURL`) file
/// launches into Office360's offline workspace and routes straight into the
/// matching editor/viewer.
abstract final class OpenWithService {
  static const MethodChannel _methodChannel =
      MethodChannel('com.office360/open_with');
  static const EventChannel _eventChannel =
      EventChannel('com.office360/open_with_events');

  /// Single source of truth for all file types registered in AndroidManifest /
  /// handled by [resolveRouteForFile].
  static const List<DefaultAppCategory> supportedCategories = [
    DefaultAppCategory(
      toolName: 'PDF Reader & Editor',
      extensions: 'PDF',
      colorHex: 0xFFDC2626,
    ),
    DefaultAppCategory(
      toolName: 'Word Document Editor',
      extensions: 'DOCX, RTF, TXT, MD, HTML',
      colorHex: 0xFF2563EB,
    ),
    DefaultAppCategory(
      toolName: 'Spreadsheet Editor',
      extensions: 'XLSX, XLSM, CSV, TSV',
      colorHex: 0xFF16A34A,
    ),
    DefaultAppCategory(
      toolName: 'Image Tools & BG Remover',
      extensions: 'JPG, PNG, WebP, BMP, TIFF, HEIC',
      colorHex: 0xFF7C3AED,
    ),
    DefaultAppCategory(
      toolName: 'ZIP & Archive Tools',
      extensions: 'ZIP, TAR, GZ, TGZ',
      colorHex: 0xFFCA8A04,
    ),
    DefaultAppCategory(
      toolName: 'Text Utilities',
      extensions: 'JSON, XML, LOG',
      colorHex: 0xFFEA580C,
    ),
  ];

  static StreamSubscription<dynamic>? _subscription;
  static bool _initialized = false;
  static bool _handling = false;
  static String? _lastHandledKey;

  /// Opens Android's "Open by default" settings page for Office360 (falling
  /// back to App Info). Returns `true` if the system screen launched.
  static Future<bool> openDefaultAppSettings() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok =
          await _methodChannel.invokeMethod<bool>('openDefaultAppSettings');
      return ok ?? false;
    } catch (e) {
      debugPrint('OpenWithService settings launch warning: $e');
      return false;
    }
  }

  /// Pure-Dart resolver mapping a file name (extension-first) and optional
  /// MIME type to the best Office360 route. Returns `null` if unsupported.
  static String? resolveRouteForFile(String fileName, {String? mimeType}) {
    final ext = p.extension(fileName).toLowerCase().replaceAll('.', '');
    switch (ext) {
      case 'pdf':
        return AppRoutes.pdfReader;
      case 'docx':
      case 'rtf':
      case 'html':
      case 'htm':
      case 'md':
      case 'markdown':
      case 'txt':
        return AppRoutes.wordEditor;
      case 'xlsx':
      case 'xlsm':
      case 'csv':
      case 'tsv':
        return AppRoutes.spreadsheetEditor;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'bmp':
      case 'tif':
      case 'tiff':
      case 'heic':
      case 'heif':
        return AppRoutes.imageTools;
      case 'zip':
      case 'tar':
      case 'gz':
      case 'tgz':
        return AppRoutes.archiveTools;
      case 'json':
      case 'xml':
      case 'log':
        return AppRoutes.textTools;
    }

    final mime = (mimeType ?? '').toLowerCase().split(';').first.trim();
    if (mime == 'application/pdf') return AppRoutes.pdfReader;
    if (mime ==
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document' ||
        mime == 'application/rtf' ||
        mime == 'text/rtf' ||
        mime == 'text/html' ||
        mime == 'text/markdown' ||
        mime == 'text/x-markdown' ||
        mime == 'text/plain') {
      return AppRoutes.wordEditor;
    }
    if (mime ==
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' ||
        mime == 'application/vnd.ms-excel.sheet.macroenabled.12' ||
        mime == 'text/csv' ||
        mime == 'text/comma-separated-values' ||
        mime == 'application/csv' ||
        mime == 'text/tab-separated-values') {
      return AppRoutes.spreadsheetEditor;
    }
    if (mime.startsWith('image/')) return AppRoutes.imageTools;
    if (mime == 'application/zip' ||
        mime == 'application/x-zip-compressed' ||
        mime == 'application/x-tar' ||
        mime == 'application/gzip' ||
        mime == 'application/x-gzip') {
      return AppRoutes.archiveTools;
    }
    if (mime == 'application/json' ||
        mime == 'text/xml' ||
        mime == 'application/xml') {
      return AppRoutes.textTools;
    }
    return null;
  }

  /// Registers the native channel listeners and processes any cold-start file
  /// intent. Safe to call after the first frame; no-op on web/desktop/tests.
  static Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    if (!Platform.isAndroid && !Platform.isIOS) return;
    _initialized = true;

    _subscription = _eventChannel.receiveBroadcastStream().listen(
      (dynamic event) {
        if (event is Map) {
          unawaited(handleIncomingPayload(OpenWithPayload.fromMap(event)));
        }
      },
      onError: (Object err) {
        debugPrint('OpenWithService stream warning: $err');
      },
    );

    try {
      final raw =
          await _methodChannel.invokeMapMethod<Object?, Object?>('getInitialFile');
      if (raw != null && raw.isNotEmpty) {
        await handleIncomingPayload(OpenWithPayload.fromMap(raw));
      }
    } catch (e) {
      debugPrint('OpenWithService initial file warning: $e');
    }
  }

  /// Imports an external file into Office360's local workspace and navigates
  /// to the matching viewer/editor.
  static Future<void> handleIncomingPayload(OpenWithPayload payload) async {
    if (payload.path.isEmpty || _handling) return;
    final key = '${payload.path}|${payload.name}';
    if (_lastHandledKey == key) return;

    _handling = true;
    _lastHandledKey = key;
    final src = File(payload.path);
    try {
      if (!await src.exists()) {
        Get.snackbar(
          'Open Failed',
          'Could not read "${payload.name}" from the source app.',
        );
        return;
      }

      final route = resolveRouteForFile(
        payload.name,
        mimeType: payload.mimeType,
      );
      if (route == null) {
        Get.snackbar(
          'Unsupported File Type',
          '"${payload.name}" is not directly editable in Office360 yet.',
        );
        return;
      }

      final bytes = await src.readAsBytes();
      final storage = Get.find<FileStorageService>();
      final item = await storage.saveBytes(
        bytes: bytes,
        filename: payload.name,
        tags: const ['Opened'],
      );

      if (Get.isRegistered<FileManagerController>()) {
        await Get.find<FileManagerController>().refreshFiles();
      }

      await Get.toNamed(route, arguments: {'file': item});
    } catch (e) {
      Get.snackbar('Open Failed', 'Unable to open "${payload.name}": $e');
    } finally {
      _handling = false;
      // Allow re-opening a different or re-sent file with the same temp name.
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (_lastHandledKey == key) _lastHandledKey = null;
      });
      // Clean up temporary cache copy created by our native bridge / iOS Inbox.
      try {
        final norm = payload.path.replaceAll('\\', '/');
        if ((norm.contains('/open_with/') || norm.contains('/Inbox/')) &&
            await src.exists()) {
          await src.delete();
        }
      } catch (_) {
        // Non-critical cache cleanup.
      }
    }
  }

  /// Disposes the active event subscription (primarily for tests/teardown).
  static Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    _initialized = false;
  }
}
