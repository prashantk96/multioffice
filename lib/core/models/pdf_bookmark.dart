/// Persisted reading state and bookmarks for a PDF document.
class PdfState {
  final String filePath;
  final int lastPage;
  final int totalPages;
  final bool darkMode;
  final List<int> bookmarks;
  final DateTime updatedAt;

  const PdfState({
    required this.filePath,
    this.lastPage = 0,
    this.totalPages = 0,
    this.darkMode = false,
    this.bookmarks = const [],
    required this.updatedAt,
  });

  double get progress {
    if (totalPages <= 1) return 1.0;
    return ((lastPage + 1) / totalPages).clamp(0.0, 1.0);
  }

  PdfState copyWith({
    int? lastPage,
    int? totalPages,
    bool? darkMode,
    List<int>? bookmarks,
    DateTime? updatedAt,
  }) {
    return PdfState(
      filePath: filePath,
      lastPage: lastPage ?? this.lastPage,
      totalPages: totalPages ?? this.totalPages,
      darkMode: darkMode ?? this.darkMode,
      bookmarks: bookmarks ?? this.bookmarks,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'filePath': filePath,
        'lastPage': lastPage,
        'totalPages': totalPages,
        'darkMode': darkMode,
        'bookmarks': bookmarks,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory PdfState.fromMap(Map<String, dynamic> map) => PdfState(
        filePath: (map['filePath'] as String?) ?? '',
        lastPage: (map['lastPage'] as num?)?.toInt() ?? 0,
        totalPages: (map['totalPages'] as num?)?.toInt() ?? 0,
        darkMode: (map['darkMode'] as bool?) ?? false,
        bookmarks:
            (map['bookmarks'] as List?)?.map((e) => (e as num).toInt()).toList() ??
                const [],
        updatedAt: DateTime.tryParse((map['updatedAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}
