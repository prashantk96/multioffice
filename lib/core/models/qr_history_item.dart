/// Record stored when a user generates or records a QR/barcode item.
class QrHistoryItem {
  final String id;
  final String type;
  final String label;
  final String payload;
  final bool isGenerated;
  final DateTime createdAt;

  const QrHistoryItem({
    required this.id,
    required this.type,
    required this.label,
    required this.payload,
    required this.isGenerated,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'type': type,
        'label': label,
        'payload': payload,
        'isGenerated': isGenerated,
        'createdAt': createdAt.toIso8601String(),
      };

  factory QrHistoryItem.fromMap(Map<String, dynamic> map) => QrHistoryItem(
        id: map['id'] as String,
        type: (map['type'] as String?) ?? 'text',
        label: (map['label'] as String?) ?? '',
        payload: (map['payload'] as String?) ?? '',
        isGenerated: (map['isGenerated'] as bool?) ?? true,
        createdAt: DateTime.tryParse((map['createdAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}
