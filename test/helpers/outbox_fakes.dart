import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/outbox/entry_writer.dart';
import 'package:belly_buddy/services/outbox/meal_draft.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';

/// A server for the outbox tests: entry rows by table and id, with the
/// semantics the app relies on. An insert is an upsert ignoring duplicates
/// (the id kept; with `overwrite` merging into the row), an update of a missing row changes nothing, a delete
/// removes the row. Every call is recorded; [offline] fails every call with
/// a [SocketException] as without network (a failed host lookup), [nextErrors] fails the next calls in order.
class FakeEntryServer implements EntryRepository {
  /// table → id → row.
  final Map<String, Map<String, Map<String, dynamic>>> tables = {};

  /// Every write call, e.g. `insert meal_entries m1`.
  final List<String> calls = [];

  bool offline = false;
  final List<Object> nextErrors = [];

  /// When true, the next insert stores the row and then fails with a
  /// [TimeoutException] (the answer got lost).
  bool landThenTimeOut = false;

  /// While set, every write waits for it before it runs.
  Completer<void>? hold;

  /// Completes once a write is waiting on [hold].
  final held = Completer<void>();

  Map<String, dynamic>? row(String table, String id) => tables[table]?[id];
  int rowCount(String table) => tables[table]?.length ?? 0;

  Future<void> _gate(String call) async {
    calls.add(call);
    final h = hold;
    if (h != null) {
      if (!held.isCompleted) held.complete();
      await h.future;
    }
    if (offline) throw const SocketException('Failed host lookup: core');
    if (nextErrors.isNotEmpty) throw nextErrors.removeAt(0);
  }

  @override
  Future<void> insertEntry(
    String table,
    Map<String, dynamic> data, {
    required String userId,
    bool overwrite = false,
  }) async {
    final id = data['id'] as String;
    await _gate('insert $table $id');
    final rows = tables.putIfAbsent(table, () => {});
    final row = {...data, 'user_id': userId};
    if (overwrite) {
      rows[id] = {...?rows[id], ...row};
    } else {
      rows.putIfAbsent(id, () => row);
    }
    if (landThenTimeOut) {
      landThenTimeOut = false;
      throw TimeoutException('lost answer');
    }
  }

  @override
  Future<void> updateEntry(
    String table,
    String id,
    Map<String, dynamic> data,
  ) async {
    await _gate('update $table $id');
    final existing = tables[table]?[id];
    if (existing == null) return;
    tables[table]![id] = {
      ...existing,
      ...Map.of(data)..removeWhere((k, _) => k == 'id' || k == 'user_id'),
    };
  }

  @override
  Future<void> deleteByType(String type, String id) async {
    final table = entryTableFor[type]!;
    await _gate('delete $table $id');
    tables[table]?.remove(id);
  }

  @override
  Future<void> deleteEntry(String table, String id) async {
    await _gate('delete $table $id');
    tables[table]?.remove(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Photo uploads for the outbox tests: returns `<userId>/<n>.<ext>`.
class FakePhotoUploads {
  bool offline = false;

  /// What [offline] throws; a failed host lookup by default.
  Object? offlineError;
  final List<({String userId, Uint8List bytes, String extension})> uploads = [];

  /// While set, every upload waits for it (after taking the bytes).
  Completer<void>? hold;

  /// Completes once an upload is waiting on [hold].
  final held = Completer<void>();

  Future<String> call(String userId, Uint8List bytes, String extension) async {
    final h = hold;
    if (h != null) {
      if (!held.isCompleted) held.complete();
      await h.future;
    }
    if (offline) {
      throw offlineError ?? const SocketException('Failed host lookup: core');
    }
    uploads.add((userId: userId, bytes: bytes, extension: extension));
    return '$userId/${uploads.length}.$extension';
  }
}

/// A writer for widget tests (no disk): every write counts as waiting in
/// the outbox ([WriteResult.queued]) and nothing is sent.
class QueuedEntryWriter implements EntryWriter {
  @override
  Future<WriteResult> upsert(
    DiaryEntryType type,
    Map<String, dynamic> row, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
  }) async => WriteResult.queued;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The signed-in user's queued items without a device: starts with
/// [_initial]; [push] replaces them, as a write that queued or a flush
/// would.
class FakePendingOutbox extends PendingOutboxNotifier {
  FakePendingOutbox([this._initial = const []]);

  final List<OutboxItem> _initial;

  @override
  List<OutboxItem> build() => _initial;

  @override
  Future<void> refresh() async {}

  void push(List<OutboxItem> items) => state = items;
}

/// A meal draft store without a device: keeps the draft in memory.
class FakeMealDraftStore implements MealDraftStore {
  FakeMealDraftStore([this.kept]);

  MealTrackerState? kept;
  int saves = 0;
  int clears = 0;

  @override
  Future<void> save(MealTrackerState s) async {
    saves++;
    kept = s;
  }

  @override
  Future<MealTrackerState?> load() async => kept;

  @override
  Future<void> clear() async {
    clears++;
    kept = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
