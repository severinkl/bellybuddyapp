import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../config/constants.dart';
import '../models/drink.dart';
import '../models/drink_entry.dart';
import '../providers/core_providers.dart';
import '../repositories/drink_repository.dart';
import '../services/drink_service.dart' show RecentDrinks;
import '../services/outbox/outbox_item.dart';
import '../utils/date_format_utils.dart';
import '../utils/drink_helpers.dart';
import '../utils/logger.dart';
import '../utils/wall_clock.dart';
import 'diary_provider.dart';
import 'entries_provider.dart';
import 'outbox_provider.dart' show WriteResult, pendingOutboxProvider;

class DrinkTrackerState {
  final List<Drink> allDrinks;
  final List<Drink> quickDrinks;
  final List<Drink> suggestions;
  final Drink? selectedDrink;
  final int? selectedAmount;
  final String customAmount;
  final bool isLoading;

  /// Loading the drinks failed and there is nothing to show instead.
  final bool loadFailed;
  final bool isSaving;
  final bool showSuccess;

  /// The ml drunk on [trackedAt]'s day (without the drink being entered),
  /// with the drinks of the day waiting in the outbox.
  final int dayTotal;

  /// The drink and amount of the user's latest entry; null without one.
  final LastDrink? lastDrink;

  /// The drink search is open.
  final bool isSearchOpen;

  /// What the search field starts with when it opens next (a chat
  /// proposal's new drink); the field takes it
  /// ([DrinkTrackerNotifier.takeSearchSeed]).
  final String? searchSeed;
  final DateTime trackedAt;

  /// The note on the drink about to be saved; null for none.
  final String? notes;

  DrinkTrackerState({
    this.allDrinks = const [],
    this.quickDrinks = const [],
    this.suggestions = const [],
    this.selectedDrink,
    this.selectedAmount,
    this.customAmount = '',
    this.isLoading = true,
    this.loadFailed = false,
    this.isSaving = false,
    this.showSuccess = false,
    this.dayTotal = 0,
    this.lastDrink,
    this.isSearchOpen = false,
    this.searchSeed,
    DateTime? trackedAt,
    this.notes,
  }) : trackedAt = trackedAt ?? DateTime.now();

  static const _unset = Object();

  DrinkTrackerState copyWith({
    List<Drink>? allDrinks,
    List<Drink>? quickDrinks,
    List<Drink>? suggestions,
    Object? selectedDrink = _unset,
    Object? selectedAmount = _unset,
    String? customAmount,
    bool? isLoading,
    bool? loadFailed,
    bool? isSaving,
    bool? showSuccess,
    int? dayTotal,
    Object? lastDrink = _unset,
    bool? isSearchOpen,
    Object? searchSeed = _unset,
    DateTime? trackedAt,
    Object? notes = _unset,
  }) {
    return DrinkTrackerState(
      allDrinks: allDrinks ?? this.allDrinks,
      quickDrinks: quickDrinks ?? this.quickDrinks,
      suggestions: suggestions ?? this.suggestions,
      selectedDrink: identical(selectedDrink, _unset)
          ? this.selectedDrink
          : selectedDrink as Drink?,
      selectedAmount: identical(selectedAmount, _unset)
          ? this.selectedAmount
          : selectedAmount as int?,
      customAmount: customAmount ?? this.customAmount,
      isLoading: isLoading ?? this.isLoading,
      loadFailed: loadFailed ?? this.loadFailed,
      isSaving: isSaving ?? this.isSaving,
      showSuccess: showSuccess ?? this.showSuccess,
      dayTotal: dayTotal ?? this.dayTotal,
      lastDrink: identical(lastDrink, _unset)
          ? this.lastDrink
          : lastDrink as LastDrink?,
      isSearchOpen: isSearchOpen ?? this.isSearchOpen,
      searchSeed: identical(searchSeed, _unset)
          ? this.searchSeed
          : searchSeed as String?,
      trackedAt: trackedAt ?? this.trackedAt,
      notes: identical(notes, _unset) ? this.notes : notes as String?,
    );
  }
}

class DrinkTrackerNotifier extends Notifier<DrinkTrackerState> {
  static const _log = AppLogger('DrinkTracker');

  /// Drink id → the amount (ml) it was entered with last, for the drinks
  /// of the user's recent entries as loaded last ([loadDrinks]); others are
  /// looked up ([_preselectAmount]).
  Map<String, int?> _lastAmounts = const {};

  /// The server's drinks of [_serverDay] as fetched last: id → ml.
  Map<String, int> _serverAmounts = const {};
  DateTime? _serverDay;

  /// Starts afresh for each user: another account (signed in after a
  /// sign-out) never sees the last one's own drinks or amounts.
  @override
  DrinkTrackerState build() {
    ref.watch(currentUserIdProvider);
    _lastAmounts = const {};
    _serverAmounts = const {};
    _serverDay = null;
    _amountIsPreselected = false;
    return DrinkTrackerState(trackedAt: DateTime.now());
  }

  /// Reset to fresh state at [trackedAt] (default: now) — call when
  /// opening the tracker screen. The search is closed, without suggestions.
  void reset({DateTime? trackedAt}) {
    _amountIsPreselected = false;
    _savedEntryId = null;
    state = DrinkTrackerState(trackedAt: trackedAt ?? DateTime.now());
  }

  /// The id of the drink entry stored last ([save], [saveLast]); null
  /// before one, and after [reset].
  String? get savedEntryId => _savedEntryId;
  String? _savedEntryId;

  /// Selects the drink [drinkId] of the loaded drinks with [amountMl] (a
  /// Belly Buddy chat proposal): chosen, as if by the user. A drink not
  /// among them selects nothing; an amount the form refuses selects none.
  ///
  /// A proposal's new drink (no [drinkId], named [newDrinkName]) is the
  /// drink of that name if the list has one by now; else the search opens
  /// on the name ([DrinkTrackerState.searchSeed]), where the user adds it,
  /// and the amount stands. Drinks that failed to load choose nothing:
  /// no search shows the seed, which must not reach a later search.
  void choose(String? drinkId, int amountMl, {String? newDrinkName}) {
    if (state.loadFailed) return;
    final drinks = state.allDrinks;
    final drink = drinkId != null
        ? drinks.where((d) => d.id == drinkId).firstOrNull
        : newDrinkName != null
        ? DrinkHelpers.named(newDrinkName, drinks)
        : null;
    if (drink != null) {
      state = state.copyWith(
        selectedDrink: drink,
        suggestions: [],
        isSearchOpen: false,
      );
    } else if (drinkId == null && newDrinkName != null) {
      state = state.copyWith(
        suggestions: DrinkHelpers.search(newDrinkName, drinks),
        isSearchOpen: true,
        searchSeed: newDrinkName.trim(),
      );
    } else {
      return;
    }
    final valid = DrinkHelpers.isValidAmount(amountMl);
    // An amount no vessel holds shows in the „Andere Menge" field.
    final isVessel = DrinkVessel.values.any((v) => v.ml == amountMl);
    _setAmount(
      valid ? amountMl : null,
      preselected: false,
      customAmount: valid && !isVessel ? '$amountMl' : '',
    );
  }

  Future<void> loadDrinks() async {
    try {
      final drinkRepo = ref.read(drinkRepositoryProvider);
      final userId = ref.read(currentUserIdProvider);
      if (userId == null) {
        // Signed out: no history, no last entry.
        final drinks = await drinkRepo.fetchAll();
        _lastAmounts = const {};
        state = state.copyWith(
          allDrinks: drinks,
          quickDrinks: drinks.take(AppConstants.drinkFallbackCount).toList(),
          lastDrink: null,
          isLoading: false,
          loadFailed: false,
        );
        return;
      }
      final (drinks, recent, lastEntry) = await (
        drinkRepo.fetchAll(),
        _fetchRecent(drinkRepo, userId),
        _fetchLastEntry(drinkRepo, userId),
      ).wait;
      // Signed out meanwhile: not for the next user.
      if (!ref.mounted || ref.read(currentUserIdProvider) != userId) return;
      _lastAmounts = recent.lastAmounts;
      state = state.copyWith(
        allDrinks: drinks,
        quickDrinks: DrinkHelpers.buildQuickDrinks(drinks, recent.ids),
        lastDrink: _resolveLast(lastEntry, drinks),
        isLoading: false,
        loadFailed: false,
      );
    } catch (e, st) {
      _log.error('failed to load drinks', e, st);
      // Drinks already on screen stay; only an empty screen shows the error.
      state = state.copyWith(
        isLoading: false,
        loadFailed: state.allDrinks.isEmpty,
      );
    }
  }

  /// Loads the drinks again after a failure („Nochmal versuchen").
  Future<void> retryLoad() {
    state = state.copyWith(isLoading: true, loadFailed: false);
    return loadDrinks();
  }

  /// [entry]'s drink in [drinks] and its amount; null without an entry, for
  /// an unknown drink or an amount the form would refuse.
  static LastDrink? _resolveLast(DrinkEntry? entry, List<Drink> drinks) {
    if (entry == null || !DrinkHelpers.isValidAmount(entry.amountMl)) {
      return null;
    }
    final drink = drinks.where((d) => d.id == entry.drinkId).firstOrNull;
    return drink == null ? null : (drink: drink, amountMl: entry.amountMl);
  }

  /// The recently drunk drinks; none when the fetch fails (the catalogue
  /// and the starter tiles still show).
  Future<RecentDrinks> _fetchRecent(DrinkRepository repo, String userId) async {
    try {
      return await repo.fetchRecentDrinks(userId);
    } catch (e, st) {
      _log.error('failed to load recent drinks', e, st);
      return (ids: const <String>[], lastAmounts: const <String, int?>{});
    }
  }

  /// The latest entry; null when there is none or the fetch fails (the rest
  /// of the screen loads without the one-tap row).
  Future<DrinkEntry?> _fetchLastEntry(
    DrinkRepository repo,
    String userId,
  ) async {
    try {
      return await repo.fetchLastEntry(userId);
    } catch (e, st) {
      _log.error('failed to load the last drink', e, st);
      return null;
    }
  }

  /// Loads [DrinkTrackerState.dayTotal] for [DrinkTrackerState.trackedAt]'s
  /// day: the server's drinks, without those deleted from the diary (still
  /// open to „Rückgängig", [hiddenEntryIdsProvider]) or waiting to be
  /// deleted in the outbox, with the day's drinks waiting in the outbox.
  /// When the fetch fails, the server's drinks fetched last for the day
  /// count (none: 0). A result for a day the entry has since moved away
  /// from is dropped.
  Future<void> loadDayTotal() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) {
      _log.debug('loadDayTotal: no user');
      return;
    }
    final day = startOfDay(state.trackedAt);
    Map<String, int>? fetched;
    try {
      fetched = await ref
          .read(drinkRepositoryProvider)
          .fetchDayAmounts(userId, day);
    } catch (e, st) {
      _log.error('failed to load the day total', e, st);
    }
    if (!ref.mounted || startOfDay(state.trackedAt) != day) return;
    if (fetched != null) {
      _serverAmounts = fetched;
      _serverDay = day;
    }
    final pending = [
      for (final i in ref.read(pendingOutboxProvider))
        if (i.type == DiaryEntryType.drink) i,
    ];
    final deleting = {
      ...ref.read(hiddenEntryIdsProvider),
      for (final i in pending)
        if (i.op == OutboxOp.delete) i.id,
    };
    var server = 0;
    if (_serverDay == day) {
      for (final MapEntry(key: id, value: ml) in _serverAmounts.entries) {
        if (!deleting.contains(id)) server += ml;
      }
    }
    state = state.copyWith(
      dayTotal: server + _queuedMl(day, pending, deleting),
    );
  }

  /// The ml queued in the outbox that the server's total of [day] (wall
  /// clock) does not hold yet: new drinks of the day (minus the server's
  /// copy of one whose insert was tried and reached it), and edits of drinks:
  /// the new amount if the entry is now on the day, minus what the server's
  /// total of the day holds of it (its server amount, [_serverAmounts], when
  /// it is among the server's drinks of [day]; else nothing). Not the edit's
  /// display snapshot: after two edits the outbox keeps the newest, the
  /// entry as the first edit left it, not as the server has it. A field the
  /// edit leaves alone comes from the server copy, else the snapshot; an
  /// edit without either counts nothing. A drink in [deleting] (hidden or
  /// queued for delete: left out of the server's drinks instead) counts
  /// nothing. [pending] are the drinks in the outbox.
  int _queuedMl(DateTime day, List<OutboxItem> pending, Set<String> deleting) {
    bool onDay(Object? trackedAt) {
      if (trackedAt is! String) return false;
      try {
        return startOfDay(wallClockFromWire(trackedAt)) == day;
      } on FormatException {
        return false; // Unreadable time: not counted.
      }
    }

    final Map<String, int> serverOfDay = _serverDay == day
        ? _serverAmounts
        : const {};
    var total = 0;
    for (final item in pending) {
      if (deleting.contains(item.id)) continue;
      switch (item.op) {
        case OutboxOp.upsert:
          // A tried insert may be on the server already: its server copy
          // is replaced, not added to.
          final serverMl = serverOfDay[item.id];
          if (serverMl != null) total -= serverMl;
          final amount = item.row['amount_ml'];
          if (amount is int && onDay(item.row['tracked_at'])) total += amount;
        case OutboxOp.update:
          final serverMl = serverOfDay[item.id];
          final was = item.display;
          final oldAmount = serverMl ?? was['amount_ml'];
          if (oldAmount is! int) continue;
          final newAmount = switch (item.row['amount_ml']) {
            final int ml => ml,
            _ => oldAmount,
          };
          if (serverMl != null) total -= serverMl;
          final movedTo = item.row['tracked_at'];
          final nowOnDay = movedTo != null
              ? onDay(movedTo)
              : serverMl != null || onDay(was['tracked_at']);
          if (nowOnDay) total += newAmount;
        case OutboxOp.delete:
          // In [deleting]: skipped above.
          break;
      }
    }
    return total;
  }

  void searchDrinks(String query) {
    final results = DrinkHelpers.search(query, state.allDrinks);
    state = state.copyWith(suggestions: results);
  }

  void setNotes(String? notes) => state = state.copyWith(notes: notes);

  void openSearch() => state = state.copyWith(isSearchOpen: true);

  /// The search field's start text, once: [DrinkTrackerState.searchSeed],
  /// which is gone afterwards.
  String? takeSearchSeed() {
    final seed = state.searchSeed;
    if (seed != null) state = state.copyWith(searchSeed: null);
    return seed;
  }

  /// Also drops a [DrinkTrackerState.searchSeed] not taken yet.
  void closeSearch() => state = state.copyWith(
    isSearchOpen: false,
    suggestions: [],
    searchSeed: null,
  );

  /// Selects [drink] (a second tap deselects it) and, when it is selected,
  /// preselects its amount: see [_preselectAmount]. Completes with it.
  Future<void> toggleDrink(Drink drink) {
    if (state.selectedDrink?.id == drink.id) {
      _setAmount(
        null,
        preselected: false,
        on: state.copyWith(
          selectedDrink: null,
          suggestions: [],
          isSearchOpen: false,
          notes: null,
        ),
      );
      return Future.value();
    }
    state = state.copyWith(
      selectedDrink: drink,
      suggestions: [],
      isSearchOpen: false,
    );
    return _preselectAmount(drink);
  }

  /// Selects [drink] as picked in the search, which closes: never
  /// deselects. The drink already selected keeps the chosen amount; another
  /// one gets its amount preselected ([_preselectAmount]).
  Future<void> selectDrink(Drink drink) {
    final changed = state.selectedDrink?.id != drink.id;
    state = state.copyWith(
      selectedDrink: drink,
      suggestions: [],
      isSearchOpen: false,
    );
    return changed ? _preselectAmount(drink) : Future.value();
  }

  /// Whether [DrinkTrackerState.selectedAmount] was set by
  /// [_preselectAmount] and not chosen by the user.
  bool _amountIsPreselected = false;

  /// Sets the amount to [ml] (null: none) with [customAmount] in the field,
  /// [preselected] by the tracker or chosen by the user, on [on] (default:
  /// the current state) in one update.
  void _setAmount(
    int? ml, {
    required bool preselected,
    String customAmount = '',
    DrinkTrackerState? on,
  }) {
    _amountIsPreselected = preselected;
    state = (on ?? state).copyWith(
      selectedAmount: ml,
      customAmount: customAmount,
    );
  }

  /// The amount to preselect: [last] (the drink's latest amount) when the
  /// form takes it, else [AppConstants.drinkGlassMl].
  static int _preselectionOf(int? last) =>
      last != null && DrinkHelpers.isValidAmount(last)
      ? last
      : AppConstants.drinkGlassMl;

  /// Selects the amount [drink] was entered with last, or
  /// [AppConstants.drinkGlassMl] (never entered, signed out, the lookup
  /// failed or its amount is one the form would refuse). An amount the user
  /// chose stays; so does the state when the selection moved on meanwhile.
  /// Only the server's entries count, not the drinks waiting in the outbox
  /// (as with [DrinkTrackerState.lastDrink]). A drink of the recent entries
  /// ([_lastAmounts]) needs no lookup.
  Future<void> _preselectAmount(Drink drink) async {
    bool canSet() =>
        ref.mounted &&
        state.selectedDrink?.id == drink.id &&
        (state.selectedAmount == null || _amountIsPreselected);
    if (!canSet()) return;
    int? last;
    final userId = ref.read(currentUserIdProvider);
    if (_lastAmounts.containsKey(drink.id)) {
      last = _lastAmounts[drink.id];
    } else if (userId != null) {
      try {
        last = await ref
            .read(drinkRepositoryProvider)
            .fetchLastAmountFor(userId, drink.id);
      } catch (e, st) {
        _log.error('failed to load the last amount', e, st);
      }
    }
    if (!canSet()) return;
    final ml = _preselectionOf(last);
    // An amount no vessel holds shows in the „Andere Menge" field.
    final isVessel = DrinkVessel.values.any((v) => v.ml == ml);
    _setAmount(ml, preselected: true, customAmount: isVessel ? '' : '$ml');
  }

  void clearSelection() => _setAmount(
    null,
    preselected: false,
    on: state.copyWith(selectedDrink: null, notes: null),
  );

  void selectAmount(int amount) => _setAmount(amount, preselected: false);

  void setCustomAmount(String value) => _setAmount(
    DrinkHelpers.parseAmount(value),
    preselected: false,
    customAmount: value,
  );

  /// Sets the entry's time; another day loads that day's total.
  void setTrackedAt(DateTime dt) {
    final dayChanged = !isSameDay(dt, state.trackedAt);
    state = state.copyWith(trackedAt: dt);
    if (dayChanged) loadDayTotal();
  }

  /// Adds an own drink and selects it. A name equal (trimmed, ignoring
  /// case) to an own archived drink restores that drink instead: the server
  /// allows one own drink per name. Returns the drink, null without a user
  /// (nothing was created); a failed write throws.
  Future<Drink?> createDrink(String name) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return null;
    final newDrink = await ref
        .read(drinkRepositoryProvider)
        .addOwnDrink(name, userId: userId);
    final updatedAll = [...state.allDrinks, newDrink]
      ..sort((a, b) => a.name.compareTo(b.name));
    state = state.copyWith(
      allDrinks: updatedAll,
      selectedDrink: newDrink,
      suggestions: [],
      isSearchOpen: false,
    );
    // A drink without entries (or just restored): the glass.
    final keepsAmount = state.selectedAmount != null && !_amountIsPreselected;
    if (!keepsAmount) _setAmount(_preselectionOf(null), preselected: true);
    return newDrink;
  }

  /// Takes an own [drink] off the lists; its entries stay in the diary.
  Future<void> archiveDrink(Drink drink) async {
    try {
      await ref.read(drinkRepositoryProvider).archiveDrink(drink.id);
    } catch (e, st) {
      _log.error('failed to archive drink', e, st);
      rethrow;
    }
    bool keep(Drink d) => d.id != drink.id;
    final wasLast = state.lastDrink?.drink.id == drink.id;
    state = state.copyWith(
      allDrinks: state.allDrinks.where(keep).toList(),
      quickDrinks: state.quickDrinks.where(keep).toList(),
      suggestions: state.suggestions.where(keep).toList(),
      lastDrink: wasLast ? null : state.lastDrink,
    );
    if (state.selectedDrink?.id == drink.id) {
      clearSelection();
    }
  }

  /// Puts an archived [drink] back on the lists (the snackbar's „Rückgängig").
  Future<void> restoreDrink(Drink drink) async {
    try {
      await ref.read(drinkRepositoryProvider).restoreDrink(drink.id);
    } catch (e, st) {
      _log.error('failed to restore drink', e, st);
      rethrow;
    }
    await loadDrinks();
  }

  /// Stores the last drink and its amount at [DrinkTrackerState.trackedAt]
  /// (as entry [id], when given); the selection stays untouched.
  /// Null when there is no last drink.
  Future<WriteResult?> saveLast({String? id}) async {
    final last = state.lastDrink;
    if (last == null) return null;
    return _store(last.drink, last.amountMl, notes: null, id: id);
  }

  /// Stores the chosen drink (as entry [id], when given). Null when no
  /// drink and amount is chosen.
  Future<WriteResult?> save({String? id}) async {
    final drink = state.selectedDrink;
    final amount = state.selectedAmount;
    if (drink == null || amount == null) return null;
    return _store(drink, amount, notes: state.notes, id: id);
  }

  Future<WriteResult> _store(
    Drink drink,
    int amountMl, {
    required String? notes,
    String? id,
  }) async {
    state = state.copyWith(isSaving: true);
    try {
      final entry = DrinkEntry(
        id: id ?? const Uuid().v4(),
        trackedAt: state.trackedAt,
        drinkId: drink.id,
        drinkName: drink.name,
        amountMl: amountMl,
        notes: notes,
      );
      final result = await ref
          .read(entriesProvider.notifier)
          .addDrinkEntry(entry);
      _savedEntryId = entry.id;
      await loadDayTotal();

      state = state.copyWith(isSaving: false, showSuccess: true);
      return result;
    } catch (e) {
      state = state.copyWith(isSaving: false);
      rethrow;
    }
  }
}

final drinkTrackerProvider =
    NotifierProvider<DrinkTrackerNotifier, DrinkTrackerState>(
      DrinkTrackerNotifier.new,
    );
