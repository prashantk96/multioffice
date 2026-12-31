import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:get/get.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/pdf_engine.dart';
import '../../../core/services/file_storage_service.dart';
import '../../../core/storage/local_db_service.dart';

enum FileSortField {
  date('Date'),
  name('Name'),
  size('Size'),
  type('Type');

  final String label;
  const FileSortField(this.label);
}

enum FileFilterView {
  all('All Files'),
  recent('Recent'),
  exported('Saved & Exported'),
  favorites('Favorites'),
  pinned('Pinned'),
  duplicates('Duplicates'),
  large('Large Files'),
  trash('Recycle Bin');

  final String label;
  const FileFilterView(this.label);
}

/// Controller for Office360's offline File Manager, powering folder browsing,
/// import, rename, batch rename, copy/move, Recycle Bin, duplicate detection,
/// storage breakdown, saved/exported library, and dashboard recents.
class FileManagerController extends GetxController {
  final LocalDbService _db;
  final FileStorageService _storage;

  FileManagerController(this._db, this._storage);

  final RxList<FileItem> allFiles = <FileItem>[].obs;
  final RxList<String> subfolders = <String>[].obs;
  final RxString currentFolder = ''.obs;
  final RxString searchQuery = ''.obs;
  final Rx<FileSortField> sortField = FileSortField.date.obs;
  final RxBool sortAscending = false.obs;
  final Rx<FileFilterView> filterView = FileFilterView.all.obs;
  final RxSet<String> selectedIds = <String>{}.obs;
  final RxBool isGridView = false.obs;
  final RxBool isBusy = false.obs;

  static const Set<String> _savedExportTags = {
    'saved',
    'exported',
    'generated',
    'background-removed',
    'edited',
    'scanned',
    'signed',
    'merged',
    'split',
    'compressed',
    'watermarked',
    'converted',
    'word',
    'spreadsheet',
    'note',
    'qr',
    'barcode',
    'archive',
  };

  @override
  void onInit() {
    super.onInit();
    refreshFiles();
    _seedWelcomeGuideIfEmpty();
  }

  Future<void> _seedWelcomeGuideIfEmpty() async {
    final existing = _db.getAllFiles();
    if (existing.isNotEmpty) return;
    try {
      final welcomeBytes = await PdfEngine.createWelcomePdf();
      final item = await _storage.saveBytes(
        bytes: welcomeBytes,
        filename: 'Welcome_to_Office360.pdf',
        folder: 'Documents',
        tags: const ['guide', 'sample'],
        isPinned: true,
      );
      await _db.upsertFile(item.copyWith(lastOpenedAt: DateTime.now()));
      await refreshFiles();
    } catch (_) {
      // Non-fatal in constrained test environments.
    }
  }

  Future<void> refreshFiles() async {
    allFiles.assignAll(_db.getAllFiles());
    subfolders.assignAll(await _storage.listSubfolders(currentFolder.value));
  }

  /// Active (non-trashed) files.
  List<FileItem> get activeFiles =>
      allFiles.where((f) => !f.isTrashed).toList(growable: false);

  /// Trashed files in Recycle Bin.
  List<FileItem> get trashedFiles =>
      allFiles.where((f) => f.isTrashed).toList(growable: false);

  List<FileItem> get pinnedFiles =>
      activeFiles.where((f) => f.isPinned).toList(growable: false);

  static DateTime _lastActivityOf(FileItem f) {
    var best = f.updatedAt;
    if (f.createdAt.isAfter(best)) best = f.createdAt;
    final opened = f.lastOpenedAt;
    if (opened != null && opened.isAfter(best)) best = opened;
    return best;
  }

  /// All files recently opened, edited, saved, or exported — newest activity first.
  List<FileItem> get recentWorkedFiles {
    final list = activeFiles.toList();
    list.sort((a, b) => _lastActivityOf(b).compareTo(_lastActivityOf(a)));
    return list;
  }

  /// Files saved or exported by Office360 tools (excludes sample welcome guide).
  List<FileItem> get savedAndExportedFiles {
    final list = activeFiles.where((f) {
      if (f.tags.contains('sample')) return false;
      if (f.tags.any(_savedExportTags.contains)) return true;
      return f.folder.isNotEmpty;
    }).toList();
    list.sort((a, b) => _lastActivityOf(b).compareTo(_lastActivityOf(a)));
    return list;
  }

  List<FileItem> get recentOpenedFiles => recentWorkedFiles;

  List<FileItem> get recentCreatedFiles {
    final list = activeFiles.toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  int get totalUsedBytes =>
      activeFiles.fold<int>(0, (sum, f) => sum + f.sizeBytes);

  /// Category byte breakdown for Storage Usage visualization.
  Map<String, int> get storageByCategory {
    final map = <String, int>{};
    for (final f in activeFiles) {
      final key = f.isPdf
          ? 'PDF'
          : f.isImage
              ? 'Images'
              : f.isArchive
                  ? 'Archives'
                  : f.isTextLike
                      ? 'Docs & Notes'
                      : 'Other';
      map[key] = (map[key] ?? 0) + f.sizeBytes;
    }
    return map;
  }

  /// Returns IDs of files whose SHA-256 content matches at least one other file.
  Set<String> get duplicateIds {
    final byHash = <String, List<FileItem>>{};
    for (final f in activeFiles) {
      final h = f.sha256;
      if (h == null || h.isEmpty) continue;
      byHash.putIfAbsent(h, () => []).add(f);
    }
    final dups = <String>{};
    for (final group in byHash.values) {
      if (group.length > 1) {
        for (final f in group) {
          dups.add(f.id);
        }
      }
    }
    return dups;
  }

  List<FileItem> get visibleFiles {
    Iterable<FileItem> items;
    switch (filterView.value) {
      case FileFilterView.trash:
        items = trashedFiles;
      case FileFilterView.recent:
        items = recentWorkedFiles;
      case FileFilterView.exported:
        items = savedAndExportedFiles;
      case FileFilterView.favorites:
        items = activeFiles.where((f) => f.isFavorite);
      case FileFilterView.pinned:
        items = activeFiles.where((f) => f.isPinned);
      case FileFilterView.duplicates:
        final ids = duplicateIds;
        items = activeFiles.where((f) => ids.contains(f.id));
      case FileFilterView.large:
        items = activeFiles.where(
          (f) => f.sizeBytes >= AppConstants.largeFileThresholdBytes,
        );
      case FileFilterView.all:
        final q = searchQuery.value.trim();
        items = q.isNotEmpty
            ? activeFiles
            : activeFiles.where((f) => f.folder == currentFolder.value);
    }

    final q = searchQuery.value.trim().toLowerCase();
    var list = items.where((f) {
      if (q.isEmpty) return true;
      return f.name.toLowerCase().contains(q) ||
          f.extension.toLowerCase().contains(q) ||
          f.tags.any((t) => t.toLowerCase().contains(q));
    }).toList();

    list.sort((a, b) {
      int cmp;
      switch (sortField.value) {
        case FileSortField.name:
          cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case FileSortField.size:
          cmp = a.sizeBytes.compareTo(b.sizeBytes);
        case FileSortField.type:
          cmp = a.extension.compareTo(b.extension);
        case FileSortField.date:
          cmp = _lastActivityOf(a).compareTo(_lastActivityOf(b));
      }
      return sortAscending.value ? cmp : -cmp;
    });
    return list;
  }

  Future<void> openFolder(String folder) async {
    filterView.value = FileFilterView.all;
    currentFolder.value = folder;
    selectedIds.clear();
    subfolders.assignAll(await _storage.listSubfolders(folder));
  }

  Future<void> navigateUp() async {
    final cur = currentFolder.value;
    if (cur.isEmpty) return;
    final parts = cur.split('/');
    parts.removeLast();
    await openFolder(parts.join('/'));
  }

  Future<void> createFolder(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final path =
        currentFolder.value.isEmpty ? clean : '${currentFolder.value}/$clean';
    await _storage.createFolder(path);
    await refreshFiles();
  }

  Future<List<FileItem>> importFiles({List<String>? allowedExtensions}) async {
    final files = await FilePicker.pickFiles(
      type: allowedExtensions == null ? FileType.any : FileType.custom,
      allowedExtensions: allowedExtensions,
      dialogTitle: 'Import Files into Office360',
    );
    if (files.isEmpty) return const [];

    isBusy.value = true;
    final imported = <FileItem>[];
    try {
      for (final pf in files) {
        Uint8List? bytes;
        try {
          bytes = await pf.readAsBytes();
        } catch (_) {}
        if (bytes != null) {
          imported.add(
            await _storage.saveBytes(
              bytes: bytes,
              filename: pf.name,
              folder: currentFolder.value,
            ),
          );
        } else if (pf.path != null) {
          imported.add(
            await _storage.importExternalFile(
              sourcePath: pf.path!,
              folder: currentFolder.value,
              customName: pf.name,
            ),
          );
        }
      }
      await refreshFiles();
    } finally {
      isBusy.value = false;
    }
    return imported;
  }

  Future<FileItem> saveGeneratedFile({
    required Uint8List bytes,
    required String filename,
    String folder = 'Exports',
    List<String> tags = const [],
  }) async {
    final mergedTags = <String>{...tags, 'saved'}.toList(growable: false);
    final saved = await _storage.saveBytes(
      bytes: bytes,
      filename: filename,
      folder: folder,
      tags: mergedTags,
    );
    final stamped = saved.copyWith(lastOpenedAt: DateTime.now());
    await _db.upsertFile(stamped);
    await refreshFiles();
    return stamped;
  }

  Future<Uint8List> readFileBytes(FileItem item) => _storage.readBytes(item);

  Future<void> markOpened(FileItem item) async {
    final updated = item.copyWith(lastOpenedAt: DateTime.now());
    await _db.upsertFile(updated);
    await refreshFiles();
  }

  Future<void> toggleFavorite(FileItem item) async {
    await _db.upsertFile(item.copyWith(isFavorite: !item.isFavorite));
    await refreshFiles();
  }

  Future<void> togglePin(FileItem item) async {
    await _db.upsertFile(item.copyWith(isPinned: !item.isPinned));
    await refreshFiles();
  }

  Future<void> updateTags(FileItem item, List<String> tags) async {
    await _db.upsertFile(item.copyWith(tags: tags));
    await refreshFiles();
  }

  Future<void> rename(FileItem item, String newName) async {
    await _storage.renameFile(item, newName);
    await refreshFiles();
  }

  Future<void> batchRename(String prefix) async {
    final cleanPrefix = prefix.trim();
    if (cleanPrefix.isEmpty || selectedIds.isEmpty) return;
    final targets =
        allFiles.where((f) => selectedIds.contains(f.id) && !f.isTrashed).toList();
    var idx = 1;
    for (final item in targets) {
      await _storage.renameFile(
        item,
        '${cleanPrefix}_${idx.toString().padLeft(2, '0')}',
      );
      idx++;
    }
    selectedIds.clear();
    await refreshFiles();
  }

  Future<void> duplicate(FileItem item) async {
    await _storage.copyFile(item);
    await refreshFiles();
  }

  Future<void> moveToFolder(FileItem item, String folder) async {
    await _storage.moveFile(item, folder);
    await refreshFiles();
  }

  Future<void> moveToTrash(FileItem item) async {
    await _storage.moveToTrash(item);
    selectedIds.remove(item.id);
    await refreshFiles();
  }

  Future<void> moveSelectedToTrash() async {
    final targets =
        allFiles.where((f) => selectedIds.contains(f.id) && !f.isTrashed).toList();
    for (final item in targets) {
      await _storage.moveToTrash(item);
    }
    selectedIds.clear();
    await refreshFiles();
  }

  Future<void> restore(FileItem item) async {
    await _storage.restoreFromTrash(item);
    await refreshFiles();
  }

  Future<void> deletePermanently(FileItem item) async {
    await _storage.permanentlyDelete(item);
    selectedIds.remove(item.id);
    await refreshFiles();
  }

  Future<void> emptyRecycleBin() async {
    for (final item in trashedFiles.toList()) {
      await _storage.permanentlyDelete(item);
    }
    await refreshFiles();
  }

  void toggleSelection(String id) {
    if (selectedIds.contains(id)) {
      selectedIds.remove(id);
    } else {
      selectedIds.add(id);
    }
  }

  void clearSelection() => selectedIds.clear();

  /// Opens a file in the appropriate built-in viewer/tool.
  Future<void> openFile(FileItem item) async {
    await markOpened(item);
    if (item.isPdf) {
      await Get.toNamed('/pdf-reader', arguments: {'file': item});
    } else if (const {'docx', 'rtf', 'html', 'htm', 'md'}.contains(item.extension)) {
      await Get.toNamed('/word-editor', arguments: {'file': item});
    } else if (const {'xlsx', 'csv', 'tsv'}.contains(item.extension)) {
      await Get.toNamed('/spreadsheet-editor', arguments: {'file': item});
    } else if (item.isImage) {
      await Get.toNamed('/image-tools', arguments: {'file': item, 'tab': 1});
    } else if (item.isArchive) {
      await Get.toNamed('/archive-tools', arguments: {'file': item});
    } else if (item.isTextLike) {
      await Get.toNamed('/text-tools', arguments: {'file': item});
    } else {
      Get.snackbar(
        item.name,
        'Use Share or Open With for .${item.extension.toUpperCase()} files.',
      );
    }
  }
}
