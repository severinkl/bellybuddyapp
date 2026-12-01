import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart'
    show
        MediaQuery,
        ModalRoute,
        ScaffoldMessenger,
        ScaffoldMessengerState,
        VoidCallback;
import 'package:uuid/uuid.dart';

import '../../providers/buddy_events_provider.dart';
import '../../providers/buddy_provider.dart';
import '../../providers/entries_provider.dart';
import '../../providers/log_moment.dart';
import '../../providers/outbox_provider.dart' show WriteResult;
import '../../providers/streak_celebration_provider.dart';
import '../../router/navigation_extensions.dart';
import '../../services/buddy/buddy_mood_logic.dart';
import '../../services/buddy/log_moment.dart';
import '../../services/buddy/streak_celebration.dart';
import '../../utils/date_format_utils.dart';
import '../../utils/error_copy.dart';
import '../../utils/gut_feeling_rating.dart';
import '../../utils/logger.dart';
import '../../utils/save_helper.dart';
import '../../widgets/buddy/log_success.dart';
import '../../widgets/common/discard_guard.dart' show confirmDiscard;
import '../../widgets/common/undo_snack.dart';
import '../../models/gut_feeling_entry.dart';

const _log = AppLogger('EntryLogger');

/// A tracker that logs new entries: [logEntry] captures what an entry does
/// ([logMoment], which its success page shows), saves it and tells the
/// Buddy.
mixin EntryLogger<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// What the latest new entry does, captured right before its write, as
  /// Home showed the needs then ([captureLogMoment]).
  LogMoment? logMoment;

  /// Whether the latest new entry waits in the outbox instead of being on
  /// the server; its success page then says so ([savedOnPhoneNote]).
  bool queued = false;

  /// The Buddy event of the latest new entry ([logEntry]), which
  /// [offerUndo] takes back.
  BuddyLogEvent? loggedEvent;

  /// The streak celebration the latest new entry offered (today's first),
  /// which [offerUndo] revokes; null when it offered none.
  StreakCelebration? offeredCelebration;

  /// The messenger the undo SnackBar shows on ([offerUndo]), which outlasts
  /// the tracker; a sheet with its own messenger returns the page's.
  ScaffoldMessengerState pageMessenger() => ScaffoldMessenger.of(context);

  /// The success sub-line to show: null (the page's own) unless the entry
  /// waits on the phone.
  String? get savedOnPhoneNote => queued ? ErrorCopy.savedOnPhone : null;

  /// Logs a new entry of [kind] at [trackedAt] (a Bauchgefühl felt
  /// [gutFeeling]): captures its [logMoment], runs [save] (a failure shows
  /// the error SnackBar, see [saveWithFeedback]) and, once the entry is
  /// stored ([stored]; by default when [save] succeeded) and the tracker
  /// still shows, tells the Buddy ([BuddyLogEvent], at the app's clock).
  /// True when it did. An entry more than a few minutes ahead of now is
  /// refused with an error SnackBar ([futureTimeError]) before anything
  /// happens. A failed save's SnackBar offers „Nochmal", which runs
  /// [onRetry] (the tracker's own save, as if tapped again). A meal's
  /// [buddyLine] (its analysis') is what the success page's Buddy says.
  Future<bool> logEntry({
    required EntryKind kind,
    required DateTime trackedAt,
    LogSentiment sentiment = LogSentiment.good,
    GutFeelingRatingLevel? gutFeeling,
    String? buddyLine,
    required Future<WriteResult?> Function() save,
    bool Function()? stored,
    VoidCallback? onRetry,
  }) async {
    final futureError = futureTimeError(trackedAt, DateTime.now());
    if (futureError != null) {
      showErrorSnack(context, futureError);
      return false;
    }
    offeredCelebration = null;
    logMoment = captureLogMoment(
      ref,
      kind: kind,
      trackedAt: trackedAt,
      sentiment: sentiment,
      gutFeeling: gutFeeling,
      buddyLine: buddyLine,
    );
    WriteResult? result;
    final saved = await saveWithFeedback(context, () async {
      result = await save();
    }, onRetry: onRetry);
    if (saved && mounted) setState(() => queued = result == WriteResult.queued);
    if (!saved || !mounted || !(stored?.call() ?? true)) return false;
    final now = ref.read(buddyClockProvider)();
    final event = loggedEvent = BuddyLogEvent(
      kind,
      sentiment,
      at: now,
      trackedAt: trackedAt,
    );
    ref.read(buddyEventsProvider.notifier).emit(event);
    _offerCelebration(now, sentiment);
    return true;
  }

  /// Today's first counting entry ([LogMoment.ignitesDay]) queues the
  /// streak celebration; the app's gate shows it once the tracker has
  /// closed. Also for an entry that waits in the outbox.
  void _offerCelebration(DateTime now, LogSentiment sentiment) {
    final day = logMoment?.ignitesDay;
    if (day == null) return;
    final today = startOfDay(now);
    final week = ref.read(buddyProvider).value?.weekDays ?? const {};
    final celebration = offeredCelebration = StreakCelebration(
      day: day,
      today: today,
      weekBefore: {
        for (final d in week)
          if (startOfDay(d) != today) startOfDay(d),
      },
      calm: sentiment == LogSentiment.bad,
    );
    unawaited(ref.read(streakCelebrationProvider.notifier).offer(celebration));
  }

  /// After a one-tap save of a new entry ([logEntry]) whose tracker or
  /// sheet closes now: shows [message] (or that it waits on the phone,
  /// [savedOnPhoneNote]) with „Rückgängig" ([showUndoSnackOn]), which takes
  /// the entry back. Its Buddy event is withdrawn first
  /// ([BuddyEventsNotifier.withdraw]: Home does not thank for it), and the
  /// streak celebration it started is revoked
  /// ([StreakCelebrationNotifier.revoke]), then
  /// [delete] removes it (a delete reloads the Buddy: today may no longer
  /// count, and the diary day); a failure shows an error
  /// SnackBar. [what] names the entry in the log. Everything is kept now:
  /// the tracker or sheet is gone by then, the messenger (the app's) is not.
  void offerUndo({
    required String message,
    required Future<void> Function() delete,
    required String what,
  }) {
    final events = ref.read(buddyEventsProvider.notifier);
    final celebrations = ref.read(streakCelebrationProvider.notifier);
    final celebration = offeredCelebration;
    final event = loggedEvent;
    final messenger = pageMessenger();
    showUndoSnackOn(
      messenger,
      message: savedOnPhoneNote ?? message,
      accessibleNavigation: MediaQuery.accessibleNavigationOf(context),
      onUndo: () async {
        if (event != null) events.withdraw(event);
        // The day no longer counts: its celebration goes (also while it
        // shows), and the day's next first entry celebrates.
        if (celebration != null) celebrations.revoke(celebration);
        try {
          await delete();
        } catch (e, st) {
          _log.error('undo of $what failed', e, st);
          showErrorSnackOn(
            messenger,
            ErrorCopy.actionFailed('Das Rückgängigmachen'),
          );
        }
      },
    );
  }

  /// Logs the new Bauchgefühl [entry] ([logEntry]: its sentiment and rating
  /// go with it); a failed save's „Nochmal" runs [onRetry]. True when it did.
  Future<bool> logGutFeeling(
    GutFeelingEntry entry, {
    required VoidCallback onRetry,
  }) => logEntry(
    kind: EntryKind.gutFeeling,
    trackedAt: entry.trackedAt,
    sentiment: sentimentForGutFeeling(entry),
    gutFeeling: calculateGutFeelingRating(entry).level,
    save: () => ref.read(entriesProvider.notifier).addGutFeeling(entry),
    onRetry: onRetry,
  );

  /// The success page of the latest new entry, of [kind] ([LogSuccess]: what
  /// it did, [logMoment], and whether it waits on the phone); a meal's
  /// photo is [foodImageBytes].
  LogSuccess logSuccess(EntryKind kind, {Uint8List? foodImageBytes}) =>
      LogSuccess(
        kind: kind,
        moment: logMoment,
        savedOnPhoneNote: savedOnPhoneNote,
        foodImageBytes: foodImageBytes,
      );

  /// The one-tap „Alles gut": a Bauchgefühl at [trackedAt] with all four
  /// symptoms at 1 and no mood, saved like any other ([logEntry]: future-time
  /// check, Buddy event, outbox). On success an undo SnackBar shows
  /// („Rückgängig" deletes the entry again); the caller then closes itself.
  /// True when the entry is saved. A failed save's „Nochmal" runs [onRetry]:
  /// the caller's own „Alles gut", so a retry that succeeds closes like a
  /// first success.
  Future<bool> logAllGood(
    DateTime trackedAt, {
    required VoidCallback onRetry,
  }) async {
    final entry = GutFeelingEntry(
      id: const Uuid().v4(),
      trackedAt: trackedAt,
      bloating: 1,
      gas: 1,
      cramps: 1,
      fullness: 1,
    );
    final notifier = ref.read(entriesProvider.notifier);
    final logged = await logGutFeeling(entry, onRetry: onRetry);
    if (!logged || !mounted) return false;
    offerUndo(
      message: 'Bauchgefühl eingetragen.',
      delete: () => notifier.deleteGutFeeling(entry.id),
      what: '„Alles gut"',
    );
    return true;
  }

  /// A one-tap log that closes the tracker (the meal's „Nochmal"):
  /// nothing while [busy]; with changes made ([dirty]) it first asks
  /// whether to drop them ([confirmDiscard]) and checks [busy] again after.
  /// [confirmed] (a retry of a confirmed tap) does not ask again. Then
  /// [setSaving] (true) shows the tap's progress and [log] runs, told
  /// whether the form is being dropped (its retry passes that on as
  /// [confirmed]). Logged, [onClosing] marks the tracker as closing and it
  /// closes; otherwise, or when another page is on top by then (closing
  /// would pop that one), [setSaving] (false).
  Future<void> logOneTapAndClose({
    required bool confirmed,
    required bool Function() busy,
    required bool Function() dirty,
    required void Function(bool saving) setSaving,
    required Future<bool> Function(bool discarding) log,
    required VoidCallback onClosing,
  }) async {
    if (!mounted || busy()) return;
    final discarding = confirmed || dirty();
    if (!confirmed && discarding) {
      if (!await confirmDiscard(context) || !mounted) return;
      if (busy()) return;
    }
    setSaving(true);
    final logged = await log(discarding);
    if (!mounted) return;
    // Another page came on top meanwhile: closing would pop that one. The
    // tracker stays (its undo SnackBar shows) and is usable again.
    if (!logged || ModalRoute.of(context)?.isCurrent == false) {
      return setSaving(false);
    }
    onClosing();
    context.popOrGoDashboard();
  }
}
