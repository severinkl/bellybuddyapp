import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/meal_entry.dart';
import '../models/toilet_entry.dart';
import '../models/gut_feeling_entry.dart';
import '../models/diary_entry.dart';
import '../models/drink_entry.dart';
import '../models/note_entry.dart';
import '../providers/buddy_provider.dart';
import '../providers/core_providers.dart';
import '../providers/outbox_provider.dart';
import '../repositories/entry_repository.dart';
import '../services/entry_query_service.dart';
import '../services/outbox/entry_writer.dart';
import '../services/outbox/outbox.dart';
import '../services/outbox/outbox_item.dart';
import '../services/outbox/pending_merge.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import '../utils/wall_clock.dart';

/// The entries of one local day ([day]); Home's care ring and meters
/// show them.
class EntriesState {
  final List<MealEntry> meals;
  final List<ToiletEntry> toiletEntries;
  final List<GutFeelingEntry> gutFeelings;
  final List<DrinkEntry> drinks;

  /// The day's notes; no care meter or streak counts them.
  final List<NoteEntry> notes;
  final bool isLoading;
  final Object? error;

  /// The latest meal, drink and Bauchgefühl before [day]; the Buddy's
  /// meters reach back over midnight with them.
  final LatestEntries latestBefore;

  /// The local day (its midnight) loaded last, set as its load starts;
  /// null until the first load.
  final DateTime? day;

  const EntriesState({
    this.meals = const [],
    this.toiletEntries = const [],
    this.gutFeelings = const [],
    this.drinks = const [],
    this.notes = const [],
    this.isLoading = false,
    this.error,
    this.latestBefore = const LatestEntries(),
    this.day,
  });

  EntriesState copyWith({
    List<MealEntry>? meals,
    List<ToiletEntry>? toiletEntries,
    List<GutFeelingEntry>? gutFeelings,
    List<DrinkEntry>? drinks,
    List<NoteEntry>? notes,
    bool? isLoading,
    Object? error,
    LatestEntries? latestBefore,
    DateTime? day,
  }) {
    return EntriesState(
      meals: meals ?? this.meals,
      toiletEntries: toiletEntries ?? this.toiletEntries,
      gutFeelings: gutFeelings ?? this.gutFeelings,
      drinks: drinks ?? this.drinks,
      notes: notes ?? this.notes,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      latestBefore: latestBefore ?? this.latestBefore,
      day: day ?? this.day,
    );
  }
}

/// The entries of one day. Every write through it reloads that day, so the
/// state stays current whoever wrote (a tracker, the diary), and raises
/// [entriesRevisionProvider]. The day's entries include the writes waiting
/// in the outbox ([mergePending]); a change of the outbox merges them again
/// over the day loaded last, without fetching it again. What the outbox
/// sent ([outboxSentProvider]) is folded into the day as loaded, so it
/// stays in view until the next load brings it from the server.
class EntriesNotifier extends Notifier<EntriesState> {
  static const _log = AppLogger('EntriesNotifier');

  /// Counts loads (and resets); only the latest load publishes its result.
  int _load = 0;

  /// The day whose [EntriesState.latestBefore] the state holds; null while
  /// it holds none (none loaded yet, or the query failed for another day).
  DateTime? _latestDay;

  /// Whether the state's [EntriesState.latestBefore] is known to be
  /// current; false after a failed query, a write that may have changed
  /// it, or a pull to refresh, so the next load fetches it again.
  bool _latestCurrent = false;

  /// The server's entries of [_serverDay], as loaded last (none when its
  /// load failed); null before.
  EntryQueryResult? _server;
  DateTime? _serverDay;

  /// The deletes waiting on their „Rückgängig" ([hideForDelete]), by entry
  /// id, with the user who made them and that user's outbox (so they can
  /// still be queued once this notifier, or the user's session, is gone).
  final Map<String, _PendingDelete> _pendingDeletes = {};

  @override
  EntriesState build() {
    _load++;
    _forgetLatest();
    _forgetServer();
    ref.onDispose(_queuePendingDeletes);
    ref.listen(currentUserIdProvider, (previous, next) {
      if (previous != next) _queuePendingDeletes();
    });
    ref.listen(hiddenEntryIdsProvider, (_, _) => _remerge());
    ref.listen(pendingOutboxProvider, (previous, next) {
      if ((previous?.isEmpty ?? true) && next.isEmpty) return;
      _remerge();
    });
    ref.listen(outboxSentProvider, (_, sent) {
      final server = _server;
      if (server == null) return;
      _server = mergePending(server, sent, _serverDay!);
      _remerge();
    });
    return const EntriesState();
  }

  void _forgetServer() {
    _server = null;
    _serverDay = null;
  }

  /// The state with [_server]'s entries and the outbox's writes for its
  /// day; the other fields as in [EntriesState.copyWith] ([error] is not
  /// kept unless passed).
  EntriesState _withMerged({
    bool? isLoading,
    Object? error,
    LatestEntries? latestBefore,
  }) {
    final merged = mergePending(
      _server!,
      ref.read(pendingOutboxProvider),
      _serverDay!,
    ).without(ref.read(hiddenEntryIdsProvider));
    return state.copyWith(
      meals: merged.meals,
      toiletEntries: merged.toiletEntries,
      gutFeelings: merged.gutFeelings,
      drinks: merged.drinks,
      notes: merged.notes,
      isLoading: isLoading,
      error: error,
      latestBefore: latestBefore,
    );
  }

  void _remerge() {
    if (_server == null || _serverDay != state.day) return;
    state = _withMerged(error: state.error);
  }

  void _forgetLatest() {
    _latestDay = null;
    _latestCurrent = false;
  }

  /// Loads the entries of [date]'s local day ([EntriesState.day]). A load
  /// started meanwhile supersedes this one. The latest entries before the
  /// day are fetched again only when they can have changed: for another
  /// day, after a write that may change them or a failed query, or with
  /// [refreshLatest] (pull to refresh). When that query fails, the same
  /// day's stay; another day's are dropped.
  Future<void> loadEntries(DateTime date, {bool refreshLatest = false}) async {
    final load = ++_load;
    final day = startOfDay(date);
    if (refreshLatest) _latestCurrent = false;
    state = state.copyWith(isLoading: true, error: null, day: day);
    try {
      final userId = ref.read(currentUserIdProvider);
      if (userId == null) {
        _log.debug('loadEntries: no user');
        return;
      }

      final repo = ref.read(entryRepositoryProvider);
      // Both start now. The day's error is the load's error, so the pair is
      // not awaited as one ((a, b).wait would wrap it).
      final dayFuture = repo.fetchForDate(
        userId: userId,
        date: date,
        ordered: true,
      );
      final latestFuture = _latestCurrent && _latestDay == day
          ? null
          : _fetchLatestBefore(repo, userId, day);
      final result = await dayFuture;
      final fetched = await latestFuture;
      if (!_isLatest(load)) return;

      // Null keeps the state's.
      LatestEntries? latestBefore;
      if (fetched != null) {
        latestBefore = fetched;
        _latestDay = day;
        _latestCurrent = true;
      } else if (latestFuture != null) {
        // The query failed: tried again with the next load.
        _latestCurrent = false;
        if (_latestDay != day) {
          _latestDay = null;
          latestBefore = const LatestEntries();
        }
      }
      _server = result;
      _serverDay = day;
      state = _withMerged(latestBefore: latestBefore, isLoading: false);
    } catch (e, st) {
      _log.error('loadEntries failed for $date', e, st);
      if (_isLatest(load)) {
        // The outbox's writes for the day show without the server's; a day
        // loaded before keeps what it had.
        if (_serverDay != day) {
          _server = EntryQueryResult.empty;
          _serverDay = day;
        }
        state = _withMerged(isLoading: false, error: e);
      }
      rethrow;
    }
  }

  /// The latest entries before [before]; a failing query gives null, so
  /// the day itself still loads.
  Future<LatestEntries?> _fetchLatestBefore(
    EntryRepository repo,
    String userId,
    DateTime before,
  ) async {
    try {
      return await repo.fetchLatestBefore(userId: userId, before: before);
    } catch (_) {
      // Logged by the query service.
      return null;
    }
  }

  bool _isLatest(int load) => ref.mounted && load == _load;

  /// Runs [write] through the [EntryWriter] (sent, or queued in the
  /// outbox), announces it ([entriesRevisionProvider]), then reloads the
  /// loaded day in the background so the state shows it. Before the first
  /// load there is nothing to reload.
  ///
  /// With [refreshesBuddy] (an edit, a move or a delete) a loaded Buddy
  /// reloads too: the write can change his streak or whether today counts
  /// (today's only entry deleted). An insert needs none of it; a tracker's
  /// log event already refreshes him. Such a write, or one that [movesLatest]
  /// (an insert dated before the loaded day), also fetches the latest
  /// entries before the day again.
  ///
  /// [touched]: the entry and the day it is dated on now, for
  /// [EntriesRevision.touched].
  ///
  /// A note is no care log: it changes neither the Buddy nor the latest
  /// entries before the day, so its writes refresh neither.
  Future<WriteResult> _write(
    DiaryEntryType type,
    Future<WriteResult> Function(EntryWriter writer) write, {
    required EntriesTouch touched,
    bool refreshesBuddy = false,
    bool movesLatest = false,
  }) async {
    final result = await write(ref.read(entryWriterProvider));
    if (!ref.mounted) return result;
    final careLog = type != DiaryEntryType.note;
    _announce(
      refreshesBuddy: refreshesBuddy && careLog,
      movesLatest: movesLatest && careLog,
      meals: type == DiaryEntryType.meal,
      touched: touched,
    );
    return result;
  }

  /// [meals]: the write may have changed a meal ([mealsRevisionProvider]).
  /// [touched]: null when the write's entries are not known (the outbox's
  /// replay): any day may have changed.
  void _announce({
    required bool refreshesBuddy,
    required bool movesLatest,
    required bool meals,
    EntriesTouch? touched,
  }) {
    if (refreshesBuddy || movesLatest) _latestCurrent = false;
    ref.read(entriesRevisionProvider.notifier)._bump(touched);
    if (meals) ref.read(mealsRevisionProvider.notifier)._bump(touched);
    if (refreshesBuddy && ref.read(buddyProvider.exists)) {
      unawaited(ref.read(buddyProvider.notifier).reload());
    }
    final day = state.day;
    // A failing reload is logged by loadEntries; the write itself is done.
    if (day != null) loadEntries(day).ignore();
  }

  /// The outbox sent queued writes: announced as an edit (any of them can
  /// be one, of a meal too).
  void announceReplayed() =>
      _announce(refreshesBuddy: true, movesLatest: false, meals: true);

  /// [display] as in [EntryWriter.upsert]: only shown while it waits.
  Future<WriteResult> _insert(
    DiaryEntryType type,
    Map<String, dynamic> data, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
    Map<String, dynamic> display = const {},
  }) {
    final day = state.day;
    final trackedAt = data['tracked_at'];
    return _write(
      type,
      touched: _touch(data['id'], data),
      (w) => w.upsert(
        type,
        data,
        photo: photo,
        photoExt: photoExt,
        onUploaded: onUploaded,
        display: display,
      ),
      movesLatest:
          day != null &&
          trackedAt is String &&
          wallClockFromWire(trackedAt).isBefore(day),
    );
  }

  /// [display]: the whole entry as it is (or was before [data]), so a
  /// queued edit shows on a day the server has no copy for (a move there);
  /// only shown while it waits ([EntryWriter.update]).
  Future<WriteResult> _update(
    DiaryEntryType type,
    String id,
    Map<String, dynamic> data, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
    Map<String, dynamic> display = const {},
  }) => _write(
    type,
    touched: _touch(id, data),
    (w) => w.update(
      type,
      id,
      data,
      photo: photo,
      photoExt: photoExt,
      onUploaded: onUploaded,
      display: display,
    ),
    refreshesBuddy: true,
  );

  Future<WriteResult> _delete(DiaryEntryType type, String id) => _write(
    type,
    (w) => w.delete(type, id),
    touched: (ids: {id}, days: const {}),
    refreshesBuddy: true,
  );

  /// Entry [id] (none when not a String), on the local day of [data]'s
  /// `tracked_at` (none when it has none).
  static EntriesTouch _touch(Object? id, Map<String, dynamic> data) {
    final trackedAt = data['tracked_at'];
    final at = trackedAt is String ? wallClockFromWire(trackedAt) : null;
    return (
      ids: {if (id is String) id},
      days: {if (at != null) DateTime(at.year, at.month, at.day)},
    );
  }

  // -- Meal CRUD --

  /// A [photo] (file extension [photoExt]) is uploaded with the write and
  /// replaces the meal's `imageUrl`; [onUploaded] gets the stored URL when
  /// the upload happened now (not when the photo waits in the outbox).
  Future<WriteResult> addMeal(
    MealEntry meal, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
  }) => _insert(
    DiaryEntryType.meal,
    meal.toJson(),
    photo: photo,
    photoExt: photoExt,
    onUploaded: onUploaded,
  );

  Future<WriteResult> updateMeal(
    MealEntry meal, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
  }) => _update(
    DiaryEntryType.meal,
    meal.id,
    meal.toJson(),
    photo: photo,
    photoExt: photoExt,
    onUploaded: onUploaded,
    display: meal.toJson(),
  );

  Future<WriteResult> deleteMeal(String id) => _delete(DiaryEntryType.meal, id);

  // -- Toilet CRUD --

  Future<WriteResult> addToiletEntry(ToiletEntry entry) =>
      _insert(DiaryEntryType.toilet, entry.toJson());

  Future<WriteResult> updateToiletEntry(ToiletEntry entry) => _update(
    DiaryEntryType.toilet,
    entry.id,
    entry.toJson(),
    display: entry.toJson(),
  );

  Future<WriteResult> deleteToiletEntry(String id) =>
      _delete(DiaryEntryType.toilet, id);

  // -- Gut feeling CRUD --

  Future<WriteResult> addGutFeeling(GutFeelingEntry entry) =>
      _insert(DiaryEntryType.gutFeeling, entry.toJson());

  Future<WriteResult> updateGutFeeling(GutFeelingEntry entry) => _update(
    DiaryEntryType.gutFeeling,
    entry.id,
    entry.toJson(),
    display: entry.toJson(),
  );

  Future<WriteResult> deleteGutFeeling(String id) =>
      _delete(DiaryEntryType.gutFeeling, id);

  // -- Drink CRUD --

  Future<WriteResult> addDrinkEntry(DrinkEntry entry) => _insert(
    DiaryEntryType.drink,
    {'id': entry.id, ...entry.toInsertJson()},
    display: _drinkDisplay(entry),
  );

  Future<WriteResult> updateDrinkEntry(DrinkEntry entry) => _update(
    DiaryEntryType.drink,
    entry.id,
    entry.toInsertJson(),
    display: _drinkDisplay(entry),
  );

  /// [entry] as a row with its drink's name joined as the server does
  /// (`drinks: {name}`): a queued drink shows with its name.
  static Map<String, dynamic> _drinkDisplay(DrinkEntry entry) => {
    'id': entry.id,
    'user_id': entry.userId,
    ...entry.toInsertJson(),
    'drinks': {'name': entry.drinkName},
  };

  Future<WriteResult> deleteDrinkEntry(String id) =>
      _delete(DiaryEntryType.drink, id);

  // -- Note CRUD --

  Future<WriteResult> addNote(NoteEntry note) =>
      _insert(DiaryEntryType.note, {'id': note.id, ..._noteFields(note)});

  Future<WriteResult> updateNote(NoteEntry note) => _update(
    DiaryEntryType.note,
    note.id,
    _noteFields(note),
    display: note.toJson(),
  );

  /// What the app writes of a note besides its keys: `text` and
  /// `tracked_at` (the server sets `created_at`).
  static Map<String, dynamic> _noteFields(NoteEntry note) => {
    'text': note.text,
    ..._trackedAtJson(note.trackedAt),
  };

  Future<WriteResult> deleteNote(String id) => _delete(DiaryEntryType.note, id);

  // -- Generic delete by type (used by diary) --

  Future<WriteResult> deleteByType(String type, String id) =>
      _delete(DiaryEntryType.values.byName(type), id);

  // -- Delete with „Rückgängig" (diary detail sheets) --

  /// Takes entry [id] out of view at once: Home's day, the diary and
  /// whatever derives from them leave it out ([hiddenEntryIdsProvider])
  /// through reloads and day swipes, until [commitDelete] deletes it or
  /// [restore] brings it back. Should the user change (sign out) or this
  /// notifier go away first, the delete is queued in the user's outbox
  /// ([_queuePendingDeletes]).
  ///
  /// [onQueued] runs when the delete is queued that way (its „Rückgängig"
  /// can no longer bring it back: the caller takes it away).
  void hideForDelete(
    DiaryEntryType type,
    String id, {
    void Function()? onQueued,
  }) {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    _pendingDeletes[id] = (
      type: type,
      userId: userId,
      onQueued: onQueued,
      // Resolved now, while the user is signed in; none: kept.
      outbox: ref
          .read(outboxProvider.future)
          .then<Outbox?>((o) => o, onError: (Object _) => null),
    );
    ref.read(hiddenEntryIdsProvider.notifier)._hide(id);
  }

  /// Deletes the entry hidden by [hideForDelete], once: null when none is
  /// pending for [id] (already deleted, restored, or never hidden). A
  /// deleted entry stays hidden, as a copy loaded before may still hold
  /// it. A failure brings it back and is rethrown.
  ///
  /// Another user signed in meanwhile (this notifier not rebuilt yet): it
  /// is queued in its own user's outbox instead ([_queueDelete]), null.
  Future<WriteResult?> commitDelete(String id) async {
    final pending = _pendingDeletes.remove(id);
    if (pending == null) return null;
    if (!ref.mounted || ref.read(currentUserIdProvider) != pending.userId) {
      unawaited(_queueDelete(id, pending));
      return null;
    }
    try {
      return await _delete(pending.type, id);
    } catch (_) {
      if (ref.mounted) ref.read(hiddenEntryIdsProvider.notifier)._show(id);
      rethrow;
    }
  }

  /// Whether entry [id] is hidden by [hideForDelete] and its delete not
  /// made yet: its „Rückgängig" may still bring it back.
  bool isDeletePending(String id) => _pendingDeletes.containsKey(id);

  /// Brings back the entry hidden by [hideForDelete] without deleting it
  /// („Rückgängig"). False when it is not pending any more (deleted, or
  /// queued as the user changed or the app was left): nothing comes back.
  bool restore(String id) {
    if (_pendingDeletes.remove(id) == null) return false;
    ref.read(hiddenEntryIdsProvider.notifier)._show(id);
    return true;
  }

  /// Makes the deletes still waiting on their „Rückgängig" final, as the
  /// app is left (paused or detached: it may not come back): queued in
  /// their user's outbox like on sign-out ([_queuePendingDeletes]), each
  /// once; a later [commitDelete] or [restore] of them does nothing.
  void queuePendingDeletes() => _queuePendingDeletes();

  /// Queues the deletes still waiting on their „Rückgängig" in their
  /// user's outbox, as the user changes (signs out) or this notifier goes
  /// away: the session, and so the writer, may be gone already, and no ref
  /// may be used during a dispose. The outbox sends them with that user's
  /// next flush (back online, or the next sign-in); a delete of an insert
  /// that never left the phone cancels it ([Outbox.add]). This skips
  /// [_announce] on purpose: the user's views are being dropped, and the
  /// runner announces what it sends ([announceReplayed]). Without an
  /// outbox (none on the device) the entry is kept; it shows again, as the
  /// hidden ids reset with the user ([hiddenEntryIdsProvider]).
  void _queuePendingDeletes() {
    final pending = Map.of(_pendingDeletes);
    _pendingDeletes.clear();
    for (final MapEntry(key: id, value: p) in pending.entries) {
      unawaited(_queueDelete(id, p));
      p.onQueued?.call();
    }
  }

  static Future<void> _queueDelete(String id, _PendingDelete p) async {
    try {
      final outbox = await p.outbox;
      if (outbox == null || outbox.userId != p.userId) {
        _log.warn('pending delete kept: no outbox');
        return;
      }
      await outbox.add(
        OutboxItem(
          id: id,
          type: p.type,
          op: OutboxOp.delete,
          row: const {},
          queuedAt: DateTime.now().toUtc(),
        ),
      );
    } catch (e, st) {
      _log.error('pending delete of $id not queued', e, st);
    }
  }

  // -- Typed update by ID (used by diary detail sheets) --
  // A non-null [trackedAt] moves the entry to that date and time. [current]
  // is the entry as shown before the edit: a queued edit shows with it on
  // a day the server has no copy for (moved there).

  Future<WriteResult> updateGutFeelingById(
    String id, {
    required int bloating,
    required int gas,
    required int cramps,
    required int fullness,
    int? stress,
    int? happiness,
    int? energy,
    int? focus,
    int? bodyFeel,
    String? notes,
    DateTime? trackedAt,
    GutFeelingEntry? current,
  }) => _update(DiaryEntryType.gutFeeling, id, {
    'bloating': bloating,
    'gas': gas,
    'cramps': cramps,
    'fullness': fullness,
    'stress': stress,
    'happiness': happiness,
    'energy': energy,
    'focus': focus,
    'body_feel': bodyFeel,
    'notes': notes,
    ..._trackedAtJson(trackedAt),
  }, display: current?.toJson() ?? const {});

  Future<WriteResult> updateToiletById(
    String id, {
    required int stoolType,
    String? notes,
    DateTime? trackedAt,
    ToiletEntry? current,
  }) => _update(DiaryEntryType.toilet, id, {
    'stool_type': stoolType,
    'notes': notes,
    ..._trackedAtJson(trackedAt),
  }, display: current?.toJson() ?? const {});

  /// A non-null [drinkId] changes the entry's drink; [drinkName] is that
  /// drink's name, so a queued edit shows the new drink at once (the
  /// display snapshot of [current] otherwise keeps the old name).
  Future<WriteResult> updateDrinkById(
    String id, {
    required int amountMl,
    String? drinkId,
    String? drinkName,
    String? notes,
    DateTime? trackedAt,
    DrinkEntry? current,
  }) => _update(
    DiaryEntryType.drink,
    id,
    {
      'amount_ml': amountMl,
      'drink_id': ?drinkId,
      'notes': notes,
      ..._trackedAtJson(trackedAt),
    },
    display: current == null
        ? const {}
        : _drinkDisplay(
            drinkId == null || drinkId == current.drinkId
                ? current
                : current.copyWith(
                    drinkId: drinkId,
                    drinkName: drinkName ?? current.drinkName,
                  ),
          ),
  );

  /// `tracked_at` as the entry models write it, or nothing for null.
  static Map<String, dynamic> _trackedAtJson(DateTime? trackedAt) => {
    if (trackedAt != null) 'tracked_at': wallClockToWire(trackedAt),
  };

  void reset() {
    _load++;
    _forgetLatest();
    _forgetServer();
    state = const EntriesState();
  }
}

typedef _PendingDelete = ({
  DiaryEntryType type,
  String userId,
  Future<Outbox?> outbox,
  void Function()? onQueued,
});

final entriesProvider = NotifierProvider<EntriesNotifier, EntriesState>(
  EntriesNotifier.new,
);

/// The ids of entries deleted from a diary sheet and not to be shown
/// ([EntriesNotifier.hideForDelete]): those whose „Rückgängig" is still
/// open, and those deleted since (a copy loaded before may still hold
/// them). Home's day and the diary leave them out. Reset when the user
/// changes, so nothing stays out of view across a sign-out and back in.
///
/// A delete queued in the outbox stays hidden for the session: should the
/// outbox drop it (the server refuses it, the queue is cleared), the entry
/// stays out of view until the next sign-in or launch.
final hiddenEntryIdsProvider = NotifierProvider<HiddenEntryIds, Set<String>>(
  HiddenEntryIds.new,
);

/// The set behind [hiddenEntryIdsProvider]; only [EntriesNotifier] changes
/// it.
class HiddenEntryIds extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(currentUserIdProvider);
    return const {};
  }

  void _hide(String id) => state = {...state, id};

  void _show(String id) => state = {...state}..remove(id);
}

/// The entry-write signal: rises by one after every entry write that went
/// through [EntriesNotifier] (insert, update, delete of any kind: a
/// tracker's log, a meal edit or moved date, a diary edit or delete), once
/// the write is done. A failed write leaves it alone; loads never change it.
///
/// Whatever is computed from the user's entries beyond the day
/// [entriesProvider] holds (the insights) listens to it to recompute after
/// any write, whoever made it:
///
/// ```dart
/// ref.listen(entriesRevisionProvider, (_, _) => unawaited(refresh()));
/// ```
///
/// Only the value's change means something; it starts at 0 each session.
/// What the write touched is [EntriesRevision.touched], for a view of one
/// day that refetches only when the write concerns it.
final entriesRevisionProvider = NotifierProvider<EntriesRevision, int>(
  EntriesRevision.new,
);

/// The count behind [entriesRevisionProvider]; only [EntriesNotifier]
/// raises it.
class EntriesRevision extends Notifier<int> {
  EntriesTouch? _touched;

  @override
  int build() {
    _touched = null;
    return 0;
  }

  /// What the latest write touched: its entries' ids and the local days
  /// they are dated on now (a moved entry's old day is the one showing its
  /// id). Null: not known (sent from the outbox), any day may have changed.
  EntriesTouch? get touched => _touched;

  void _bump(EntriesTouch? touched) {
    _touched = touched;
    state++;
  }
}

/// [entriesRevisionProvider] for meal writes only (and the outbox's
/// replays, which may hold one): what reads the user's meals beyond the
/// loaded day (a group test's chips) is fetched again after it, not after
/// every Bauchgefühl, drink or toilet entry.
final mealsRevisionProvider = NotifierProvider<EntriesRevision, int>(
  EntriesRevision.new,
);

/// What an entry write touched ([EntriesRevision.touched]).
typedef EntriesTouch = ({Set<String> ids, Set<DateTime> days});
