/// Offline note or checklist item.
class NoteItem {
  final String id;
  final String title;
  final String content;
  final int colorHex;
  final bool isPinned;
  final String category;
  final DateTime updatedAt;

  const NoteItem({
    required this.id,
    required this.title,
    required this.content,
    required this.colorHex,
    this.isPinned = false,
    this.category = 'General',
    required this.updatedAt,
  });

  NoteItem copyWith({
    String? title,
    String? content,
    int? colorHex,
    bool? isPinned,
    String? category,
    DateTime? updatedAt,
  }) {
    return NoteItem(
      id: id,
      title: title ?? this.title,
      content: content ?? this.content,
      colorHex: colorHex ?? this.colorHex,
      isPinned: isPinned ?? this.isPinned,
      category: category ?? this.category,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'content': content,
        'colorHex': colorHex,
        'isPinned': isPinned,
        'category': category,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory NoteItem.fromMap(Map<String, dynamic> map) => NoteItem(
        id: map['id'] as String,
        title: (map['title'] as String?) ?? '',
        content: (map['content'] as String?) ?? '',
        colorHex: (map['colorHex'] as num?)?.toInt() ?? 0xFF0D9488,
        isPinned: (map['isPinned'] as bool?) ?? false,
        category: (map['category'] as String?) ?? 'General',
        updatedAt: DateTime.tryParse((map['updatedAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}
