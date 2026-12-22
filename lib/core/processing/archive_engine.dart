import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import '../constants/app_constants.dart';
import '../errors/app_exceptions.dart';

class ArchiveEntryInfo {
  final String name;
  final int sizeBytes;
  final int compressedBytes;
  final bool isDirectory;

  const ArchiveEntryInfo({
    required this.name,
    required this.sizeBytes,
    required this.compressedBytes,
    required this.isDirectory,
  });
}

/// Safe ZIP/TAR/GZIP archive utility protecting against path traversal
/// (Zip-Slip) and archive bomb decompression attacks.
abstract final class ArchiveEngine {
  static Uint8List createZip(Map<String, Uint8List> files) {
    if (files.isEmpty) {
      throw const InvalidFileException('Add at least one file to create a ZIP.');
    }
    final archive = Archive();
    for (final entry in files.entries) {
      final safeName = _sanitizeEntryName(entry.key);
      archive.addFile(ArchiveFile.bytes(safeName, entry.value));
    }
    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  static List<ArchiveEntryInfo> inspectArchive(Uint8List bytes, String filename) {
    final archive = _decodeArchive(bytes, filename);
    _assertSafeEntryCount(archive);
    return archive.files
        .map(
          (f) => ArchiveEntryInfo(
            name: f.name,
            sizeBytes: f.size,
            compressedBytes: f.rawContent?.length ?? f.size,
            isDirectory: !f.isFile,
          ),
        )
        .toList(growable: false);
  }

  /// Extracts all (or selected) files into memory after validating against
  /// Zip-Slip path traversal and zip-bomb thresholds.
  static Map<String, Uint8List> extractSafe(
    Uint8List bytes,
    String filename, {
    Set<String>? selectedEntries,
  }) {
    final archive = _decodeArchive(bytes, filename);
    _assertSafeEntryCount(archive);

    final out = <String, Uint8List>{};
    var totalExtracted = 0;

    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (selectedEntries != null && !selectedEntries.contains(file.name)) {
        continue;
      }

      // 1. Path traversal / Zip-Slip guard
      _assertSafePath(file.name);

      // 2. Zip-bomb ratio & cumulative size guard
      final declaredCompressed = file.rawContent?.length ?? bytes.length;
      if (declaredCompressed > 0 &&
          file.size / declaredCompressed > AppConstants.maxCompressionRatio) {
        throw UnsafeArchiveException(
          'Rejected suspicious entry "${file.name}" (compression ratio exceeds safe limit).',
        );
      }

      final content = file.content;
      totalExtracted += content.length;
      if (totalExtracted > AppConstants.maxArchiveExtractBytes) {
        throw const UnsafeArchiveException(
          'Archive exceeds maximum safe extraction limit (250 MB).',
        );
      }

      out[_sanitizeEntryName(file.name)] = Uint8List.fromList(content);
    }

    return out;
  }

  static Archive _decodeArchive(Uint8List bytes, String filename) {
    final lower = filename.toLowerCase();
    try {
      if (lower.endsWith('.tar.gz') || lower.endsWith('.tgz')) {
        final tarBytes = const GZipDecoder().decodeBytes(bytes);
        return TarDecoder().decodeBytes(tarBytes);
      } else if (lower.endsWith('.tar')) {
        return TarDecoder().decodeBytes(bytes);
      } else if (lower.endsWith('.gz')) {
        final decoded = const GZipDecoder().decodeBytes(bytes);
        final out = Archive();
        out.addFile(ArchiveFile.bytes(p.basenameWithoutExtension(filename), decoded));
        return out;
      }
      return ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw InvalidFileException(
        'Could not open archive "$filename". It may be corrupted or unsupported.',
        cause: e,
      );
    }
  }

  static void _assertSafeEntryCount(Archive archive) {
    if (archive.files.length > AppConstants.maxArchiveEntryCount) {
      throw const UnsafeArchiveException(
        'Archive contains too many entries to safely extract.',
      );
    }
  }

  static void _assertSafePath(String entryName) {
    final normalized = entryName.replaceAll('\\', '/');
    if (normalized.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:').hasMatch(normalized)) {
      throw UnsafeArchiveException(
        'Blocked unsafe absolute path in archive: "$entryName".',
      );
    }
    final segments = normalized.split('/');
    if (segments.any((s) => s == '..')) {
      throw UnsafeArchiveException(
        'Blocked path traversal attempt in archive: "$entryName".',
      );
    }
  }

  static String _sanitizeEntryName(String raw) {
    final parts = raw
        .replaceAll('\\', '/')
        .split('/')
        .where((s) => s.isNotEmpty && s != '.' && s != '..')
        .toList();
    return parts.isEmpty ? 'file' : parts.join('/');
  }
}
