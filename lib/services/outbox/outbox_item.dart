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

  /// File extension of the photo (e.g. `jpg`), for its upload.
  final String? photoExt;
  final DateTime queuedAt;
  final int attempts;

  /// For an insert: it was sent once and failed on the network, so it may
  /// have reached the server (the answer lost). A delete then has to be
  /// sent instead of cancelling the insert.
  final bool tried;

  const OutboxItem({
    required this.id,
    required this.type,
    required this.op,
    required this.row,
    required this.queuedAt,
    this.photoPath,
    this.photoExt,
    this.attempts = 0,
    this.tried = false,
  });

  OutboxItem copyWith({
    DiaryEntryType? type,
    OutboxOp? op,
    Map<String, dynamic>? row,
    String? photoPath,
    String? photoExt,
    DateTime? queuedAt,
    int? attempts,
    bool? tried,
  }) => OutboxItem(
    id: id,
    type: type ?? this.type,
    op: op ?? this.op,
    row: row ?? this.row,
    photoPath: photoPath ?? this.photoPath,
    photoExt: photoExt ?? this.photoExt,
    queuedAt: queuedAt ?? this.queuedAt,
    attempts: attempts ?? this.attempts,
    tried: tried ?? this.tried,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'op': op.name,
    'row': row,
    'photoPath': photoPath,
    'photoExt': photoExt,
    'queuedAt': queuedAt.toUtc().toIso8601String(),
    'attempts': attempts,
    'tried': tried,
  };

  factory OutboxItem.fromJson(Map<String, dynamic> json) => OutboxItem(
    id: json['id'] as String,
    type: DiaryEntryType.values.byName(json['type'] as String),
    op: OutboxOp.values.byName(json['op'] as String),
    row: Map<String, dynamic>.from(json['row'] as Map),
    photoPath: json['photoPath'] as String?,
    photoExt: json['photoExt'] as String?,
    queuedAt: DateTime.parse(json['queuedAt'] as String),
    attempts: json['attempts'] as int? ?? 0,
    tried: json['tried'] as bool? ?? false,
  );
}
