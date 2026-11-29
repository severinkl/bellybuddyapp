import '../../models/diary_entry.dart';

enum OutboxOp { upsert, update, delete }

/// One queued write for a diary entry. Plain immutable value.
class OutboxItem {
  /// Entry id (client UUID).
  final String id;
  final DiaryEntryType type;
  final OutboxOp op;
  final Map<String, dynamic> row;

  /// Absolute path of the photo file stored with the item, if any.
  final String? photoPath;
  final DateTime queuedAt;
  final int attempts;

  const OutboxItem({
    required this.id,
    required this.type,
    required this.op,
    required this.row,
    required this.queuedAt,
    this.photoPath,
    this.attempts = 0,
  });

  OutboxItem copyWith({
    DiaryEntryType? type,
    OutboxOp? op,
    Map<String, dynamic>? row,
    String? photoPath,
    DateTime? queuedAt,
    int? attempts,
  }) => OutboxItem(
    id: id,
    type: type ?? this.type,
    op: op ?? this.op,
    row: row ?? this.row,
    photoPath: photoPath ?? this.photoPath,
    queuedAt: queuedAt ?? this.queuedAt,
    attempts: attempts ?? this.attempts,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'op': op.name,
    'row': row,
    'photoPath': photoPath,
    'queuedAt': queuedAt.toUtc().toIso8601String(),
    'attempts': attempts,
  };

  factory OutboxItem.fromJson(Map<String, dynamic> json) => OutboxItem(
    id: json['id'] as String,
    type: DiaryEntryType.values.byName(json['type'] as String),
    op: OutboxOp.values.byName(json['op'] as String),
    row: Map<String, dynamic>.from(json['row'] as Map),
    photoPath: json['photoPath'] as String?,
    queuedAt: DateTime.parse(json['queuedAt'] as String),
    attempts: json['attempts'] as int? ?? 0,
  );
}
