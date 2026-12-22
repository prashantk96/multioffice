import 'package:path/path.dart' as p;

/// Metadata record for a file indexed in Office360's offline workspace.
class FileItem {
  final String id;
  final String name;
  final String path;
  final String folder;
  final String extension;
  final int sizeBytes;
  final String mimeType;
  final String? sha256;
  final bool isPinned;
  final bool isFavorite;
  final bool isTrashed;
  final String? originalFolder;
  final DateTime? trashedAt;
  final List<String> tags;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastOpenedAt;

  const FileItem({
    required this.id,
    required this.name,
    required this.path,
    required this.folder,
    required this.extension,
    required this.sizeBytes,
    required this.mimeType,
    this.sha256,
    this.isPinned = false,
    this.isFavorite = false,
    this.isTrashed = false,
    this.originalFolder,
    this.trashedAt,
    this.tags = const [],
    required this.createdAt,
    required this.updatedAt,
    this.lastOpenedAt,
  });

  bool get isPdf => extension == 'pdf';
  bool get isImage => const {
        'jpg',
        'jpeg',
        'png',
        'webp',
        'bmp',
        'gif',
        'tif',
        'tiff',
      }.contains(extension);
  bool get isArchive => const {'zip', 'tar', 'gz', 'tgz'}.contains(extension);
  bool get isTextLike => const {
        'txt',
        'md',
        'json',
        'xml',
        'csv',
        'tsv',
        'html',
        'log',
      }.contains(extension);

  String get nameWithoutExtension => p.basenameWithoutExtension(name);

  FileItem copyWith({
    String? id,
    String? name,
    String? path,
    String? folder,
    String? extension,
    int? sizeBytes,
    String? mimeType,
    String? sha256,
    bool? isPinned,
    bool? isFavorite,
    bool? isTrashed,
    String? originalFolder,
    DateTime? trashedAt,
    List<String>? tags,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastOpenedAt,
    bool clearTrashedAt = false,
  }) {
    return FileItem(
      id: id ?? this.id,
      name: name ?? this.name,
      path: path ?? this.path,
      folder: folder ?? this.folder,
      extension: extension ?? this.extension,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      mimeType: mimeType ?? this.mimeType,
      sha256: sha256 ?? this.sha256,
      isPinned: isPinned ?? this.isPinned,
      isFavorite: isFavorite ?? this.isFavorite,
      isTrashed: isTrashed ?? this.isTrashed,
      originalFolder: originalFolder ?? this.originalFolder,
      trashedAt: clearTrashedAt ? null : (trashedAt ?? this.trashedAt),
      tags: tags ?? this.tags,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'path': path,
        'folder': folder,
        'extension': extension,
        'sizeBytes': sizeBytes,
        'mimeType': mimeType,
        'sha256': sha256,
        'isPinned': isPinned,
        'isFavorite': isFavorite,
        'isTrashed': isTrashed,
        'originalFolder': originalFolder,
        'trashedAt': trashedAt?.toIso8601String(),
        'tags': tags,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'lastOpenedAt': lastOpenedAt?.toIso8601String(),
      };

  factory FileItem.fromMap(Map<String, dynamic> map) => FileItem(
        id: map['id'] as String,
        name: map['name'] as String,
        path: map['path'] as String,
        folder: (map['folder'] as String?) ?? '',
        extension: (map['extension'] as String?) ?? '',
        sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
        mimeType: (map['mimeType'] as String?) ?? 'application/octet-stream',
        sha256: map['sha256'] as String?,
        isPinned: (map['isPinned'] as bool?) ?? false,
        isFavorite: (map['isFavorite'] as bool?) ?? false,
        isTrashed: (map['isTrashed'] as bool?) ?? false,
        originalFolder: map['originalFolder'] as String?,
        trashedAt: map['trashedAt'] != null
            ? DateTime.tryParse(map['trashedAt'] as String)
            : null,
        tags: (map['tags'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        createdAt: DateTime.tryParse((map['createdAt'] as String?) ?? '') ??
            DateTime.now(),
        updatedAt: DateTime.tryParse((map['updatedAt'] as String?) ?? '') ??
            DateTime.now(),
        lastOpenedAt: map['lastOpenedAt'] != null
            ? DateTime.tryParse(map['lastOpenedAt'] as String)
            : null,
      );
}
