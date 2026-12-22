import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../constants/app_constants.dart';
import '../models/file_item.dart';
import '../storage/local_db_service.dart';
import '../utils/formatters.dart';
import 'hash_service.dart';

/// Manages Office360's offline local workspace, folder hierarchy,
/// collision-safe saving, Recycle Bin, and temporary cache cleanup.
class FileStorageService {
  final LocalDbService _db;
  final Uuid _uuid = const Uuid();

  late final String rootPath;
  late final String recycleBinPath;
  late final String tempPath;

  final Map<String, Uint8List> _webMemoryFiles = {};
  bool _initialized = false;

  FileStorageService(this._db);

  Future<void> init({String? customRootPath}) async {
    if (_initialized) return;
    if (kIsWeb) {
      rootPath = '/office360';
      recycleBinPath = '$rootPath/${AppConstants.recycleBinFolder}';
      tempPath = '$rootPath/${AppConstants.tempFolder}';
      _initialized = true;
      return;
    }

    if (customRootPath != null) {
      rootPath = customRootPath;
    } else {
      final docs = await getApplicationDocumentsDirectory();
      rootPath = p.join(docs.path, AppConstants.workspaceFolderName);
    }
    recycleBinPath = p.join(rootPath, AppConstants.recycleBinFolder);
    tempPath = p.join(rootPath, AppConstants.tempFolder);

    await Directory(rootPath).create(recursive: true);
    await Directory(recycleBinPath).create(recursive: true);
    await Directory(tempPath).create(recursive: true);
    _initialized = true;
  }

  /// Generates a unique collision-safe file path inside [folder].
  Future<String> uniqueFilePath(String filename, {String folder = ''}) async {
    final safeName = Formatters.sanitizeFilename(filename);
    final ext = p.extension(safeName);
    final base = p.basenameWithoutExtension(safeName);

    if (kIsWeb) {
      final targetDir = folder.isEmpty ? rootPath : '$rootPath/$folder';
      var candidate = '$targetDir/$safeName';
      var counter = 1;
      while (_webMemoryFiles.containsKey(candidate)) {
        candidate = '$targetDir/${base}_$counter$ext';
        counter++;
      }
      return candidate;
    }

    final dirPath = folder.isEmpty ? rootPath : p.join(rootPath, folder);
    await Directory(dirPath).create(recursive: true);
    var candidate = p.join(dirPath, safeName);
    var counter = 1;
    while (await File(candidate).exists()) {
      candidate = p.join(dirPath, '${base}_$counter$ext');
      counter++;
    }
    return candidate;
  }

  /// Saves raw bytes as a new file in the workspace and indexes it in Hive.
  Future<FileItem> saveBytes({
    required Uint8List bytes,
    required String filename,
    String folder = '',
    List<String> tags = const [],
    bool isPinned = false,
  }) async {
    final targetPath = await uniqueFilePath(filename, folder: folder);
    final actualName = p.basename(targetPath);
    final ext = p.extension(actualName).toLowerCase().replaceAll('.', '');
    final now = DateTime.now();

    if (kIsWeb) {
      _webMemoryFiles[targetPath] = bytes;
    } else {
      final file = File(targetPath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    }

    final hash = await HashService.sha256Bytes(bytes);
    final mime = lookupMimeType(actualName) ?? 'application/octet-stream';

    final item = FileItem(
      id: _uuid.v4(),
      name: actualName,
      path: targetPath,
      folder: folder,
      extension: ext,
      sizeBytes: bytes.length,
      mimeType: mime,
      sha256: hash,
      isPinned: isPinned,
      tags: tags,
      createdAt: now,
      updatedAt: now,
    );
    await _db.upsertFile(item);
    return item;
  }

  /// Copies an external file into Office360's workspace and indexes it.
  Future<FileItem> importExternalFile({
    required String sourcePath,
    String folder = '',
    String? customName,
    Uint8List? bytesOverride,
  }) async {
    if (bytesOverride != null) {
      return saveBytes(
        bytes: bytesOverride,
        filename: customName ?? p.basename(sourcePath),
        folder: folder,
      );
    }
    final source = File(sourcePath);
    final bytes = await source.readAsBytes();
    return saveBytes(
      bytes: bytes,
      filename: customName ?? p.basename(sourcePath),
      folder: folder,
    );
  }

  /// Reads file bytes from local disk or web memory store.
  Future<Uint8List> readBytes(FileItem item) async {
    if (kIsWeb) {
      return _webMemoryFiles[item.path] ?? Uint8List(0);
    }
    return File(item.path).readAsBytes();
  }

  Future<bool> fileExists(FileItem item) async {
    if (kIsWeb) return _webMemoryFiles.containsKey(item.path);
    return File(item.path).exists();
  }

  /// Creates a logical and physical folder inside the workspace.
  Future<void> createFolder(String relativeFolder) async {
    final clean = _cleanRelativeFolder(relativeFolder);
    if (clean.isEmpty || kIsWeb) return;
    await Directory(p.join(rootPath, clean)).create(recursive: true);
  }

  /// Lists immediate subfolder names inside [parentFolder].
  Future<List<String>> listSubfolders(String parentFolder) async {
    if (kIsWeb) {
      final folders = <String>{};
      for (final f in _db.getAllFiles()) {
        if (f.isTrashed || f.folder.isEmpty) continue;
        if (parentFolder.isEmpty) {
          folders.add(f.folder.split('/').first);
        } else if (f.folder.startsWith('$parentFolder/')) {
          final rest = f.folder.substring(parentFolder.length + 1);
          if (rest.isNotEmpty) folders.add(rest.split('/').first);
        }
      }
      return folders.toList()..sort();
    }

    final dirPath =
        parentFolder.isEmpty ? rootPath : p.join(rootPath, parentFolder);
    final dir = Directory(dirPath);
    if (!await dir.exists()) return [];

    final result = <String>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is Directory) {
        final name = p.basename(entity.path);
        if (name == AppConstants.recycleBinFolder ||
            name == AppConstants.tempFolder) {
          continue;
        }
        result.add(name);
      }
    }
    result.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return result;
  }

  /// Renames a file safely without overwriting existing files.
  Future<FileItem> renameFile(FileItem item, String newName) async {
    final ext = item.extension.isNotEmpty ? '.${item.extension}' : '';
    var sanitized = Formatters.sanitizeFilename(newName);
    if (ext.isNotEmpty && !sanitized.toLowerCase().endsWith(ext)) {
      sanitized = '$sanitized$ext';
    }
    final targetPath = await uniqueFilePath(sanitized, folder: item.folder);
    final finalName = p.basename(targetPath);

    if (kIsWeb) {
      final data = _webMemoryFiles.remove(item.path);
      if (data != null) _webMemoryFiles[targetPath] = data;
    } else {
      final file = File(item.path);
      if (await file.exists()) {
        await file.rename(targetPath);
      }
    }

    final updated = item.copyWith(
      name: finalName,
      path: targetPath,
      updatedAt: DateTime.now(),
    );
    await _db.upsertFile(updated);
    return updated;
  }

  /// Moves a file to another workspace folder.
  Future<FileItem> moveFile(FileItem item, String targetFolder) async {
    final cleanFolder = _cleanRelativeFolder(targetFolder);
    final targetPath = await uniqueFilePath(item.name, folder: cleanFolder);
    if (kIsWeb) {
      final data = _webMemoryFiles.remove(item.path);
      if (data != null) _webMemoryFiles[targetPath] = data;
    } else {
      final file = File(item.path);
      if (await file.exists()) {
        await File(targetPath).parent.create(recursive: true);
        await file.rename(targetPath);
      }
    }
    final updated = item.copyWith(
      name: p.basename(targetPath),
      path: targetPath,
      folder: cleanFolder,
      updatedAt: DateTime.now(),
    );
    await _db.upsertFile(updated);
    return updated;
  }

  /// Duplicates a file inside [targetFolder] (defaults to current folder).
  Future<FileItem> copyFile(FileItem item, {String? targetFolder}) async {
    final bytes = await readBytes(item);
    return saveBytes(
      bytes: bytes,
      filename: item.name,
      folder: targetFolder ?? item.folder,
      tags: item.tags,
    );
  }

  /// Soft-deletes a file into the Recycle Bin.
  Future<FileItem> moveToTrash(FileItem item) async {
    final trashTarget = p.join(recycleBinPath, '${item.id}_${item.name}');
    if (kIsWeb) {
      final data = _webMemoryFiles.remove(item.path);
      if (data != null) _webMemoryFiles[trashTarget] = data;
    } else {
      final file = File(item.path);
      if (await file.exists()) {
        await Directory(recycleBinPath).create(recursive: true);
        await file.rename(trashTarget);
      }
    }

    final updated = item.copyWith(
      path: trashTarget,
      isTrashed: true,
      originalFolder: item.folder,
      trashedAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await _db.upsertFile(updated);
    return updated;
  }

  /// Restores a trashed file back to its original folder.
  Future<FileItem> restoreFromTrash(FileItem item) async {
    final destFolder = item.originalFolder ?? '';
    final targetPath = await uniqueFilePath(item.name, folder: destFolder);
    if (kIsWeb) {
      final data = _webMemoryFiles.remove(item.path);
      if (data != null) _webMemoryFiles[targetPath] = data;
    } else {
      final file = File(item.path);
      if (await file.exists()) {
        await File(targetPath).parent.create(recursive: true);
        await file.rename(targetPath);
      }
    }

    final updated = item.copyWith(
      name: p.basename(targetPath),
      path: targetPath,
      folder: destFolder,
      isTrashed: false,
      clearTrashedAt: true,
      updatedAt: DateTime.now(),
    );
    await _db.upsertFile(updated);
    return updated;
  }

  /// Permanently deletes a file from disk and database.
  Future<void> permanentlyDelete(FileItem item) async {
    if (kIsWeb) {
      _webMemoryFiles.remove(item.path);
    } else {
      final file = File(item.path);
      if (await file.exists()) {
        await file.delete();
      }
    }
    await _db.deleteFileRecord(item.id);
  }

  /// Writes a temporary file inside `.temp` and returns its path.
  Future<String> writeTempFile(String name, Uint8List bytes) async {
    final safe = '${DateTime.now().millisecondsSinceEpoch}_${Formatters.sanitizeFilename(name)}';
    final path = p.join(tempPath, safe);
    if (!kIsWeb) {
      await Directory(tempPath).create(recursive: true);
      await File(path).writeAsBytes(bytes, flush: true);
    } else {
      _webMemoryFiles[path] = bytes;
    }
    return path;
  }

  /// Returns total bytes occupied by temporary files.
  Future<int> tempCacheBytes() async {
    if (kIsWeb) return 0;
    final dir = Directory(tempPath);
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  /// Deletes temporary files inside `.temp` and returns bytes freed.
  Future<int> clearTempCache() async {
    if (kIsWeb) return 0;
    final bytes = await tempCacheBytes();
    final dir = Directory(tempPath);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    await Directory(tempPath).create(recursive: true);
    return bytes;
  }

  String _cleanRelativeFolder(String input) {
    final parts = input
        .split(RegExp(r'[\\/]'))
        .where((s) => s.trim().isNotEmpty && s != '.' && s != '..')
        .map(Formatters.sanitizeFilename)
        .toList();
    return parts.join('/');
  }
}
