import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, VoidCallback;
import 'package:uuid/uuid.dart';

import '../../providers/buddy_events_provider.dart';
import '../../providers/buddy_provider.dart';
import '../../providers/diary_provider.dart';
import '../../providers/entries_provider.dart';
import '../../providers/log_moment.dart';
import '../../providers/outbox_provider.dart' show WriteResult;
import '../../services/buddy/buddy_mood_logic.dart';
import '../../services/buddy/log_moment.dart';
import '../../utils/date_format_utils.dart';
import '../../utils/error_copy.dart';
import '../../utils/gut_feeling_rating.dart';
import '../../utils/logger.dart';
import '../../utils/save_helper.dart';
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
  /// [onRetry] (the tracker's own save, as if tapped again).
  Future<bool> logEntry({
    required EntryKind kind,
    required DateTime trackedAt,
    LogSentiment sentiment = LogSentiment.good,
    GutFeelingRatingLevel? gutFeeling,
    required Future<WriteResult?> Function() save,
    bool Function()? stored,
    VoidCallback? onRetry,
  }) async {
    final futureError = futureTimeError(trackedAt, DateTime.now());
    if (futureError != null) {
      showErrorSnack(context, futureError);
      return false;
    }
    logMoment = captureLogMoment(
      ref,
      kind: kind,
      trackedAt: trackedAt,
      sentiment: sentiment,
      gutFeeling: gutFeeling,
    );
    WriteResult? result;
    final saved = await saveWithFeedback(context, () async {
      result = await save();
    }, onRetry: onRetry);
    if (saved && mounted) setState(() => queued = result == WriteResult.queued);
    if (!saved || !mounted || !(stored?.call() ?? true)) return false;
    ref
        .read(buddyEventsProvider.notifier)
        .emit(
          BuddyLogEvent(
            kind,
            sentiment,
            at: ref.read(buddyClockProvider)(),
            trackedAt: trackedAt,
          ),
        );
    return true;
  }

  /// The one-tap „Alles gut": a Bauchgefühl at [trackedAt] with all four
  /// symptoms at 1 and no mood, saved like any other ([logEntry]: future-time
  /// check, Buddy event, outbox). On success an undo SnackBar shows
  /// („Rückgängig" deletes the entry again); the caller then closes itself.
  /// True when the entry is saved.
  Future<bool> logAllGood(DateTime trackedAt) async {
    final entry = GutFeelingEntry(
      id: const Uuid().v4(),
      trackedAt: trackedAt,
      bloating: 1,
      gas: 1,
      cramps: 1,
      fullness: 1,
    );
    final notifier = ref.read(entriesProvider.notifier);
    final container = ProviderScope.containerOf(context);
    final logged = await logEntry(
      kind: EntryKind.gutFeeling,
      trackedAt: trackedAt,
      sentiment: sentimentForGutFeeling(entry),
      gutFeeling: calculateGutFeelingRating(entry).level,
      save: () => notifier.addGutFeeling(entry),
      onRetry: () => logAllGood(trackedAt),
    );
    if (!logged || !mounted) return false;
    final day = startOfDay(trackedAt);
    container.invalidate(diaryEntriesProvider(day));
    // Kept now: the tracker or sheet is gone when „Rückgängig" fails, the
    // messenger (the app's) is not.
    final messenger = ScaffoldMessenger.of(context);
    showUndoSnack(
      context,
      message: savedOnPhoneNote ?? 'Bauchgefühl eingetragen.',
      onUndo: () async {
        try {
          await notifier.deleteGutFeeling(entry.id);
          container.invalidate(diaryEntriesProvider(day));
        } catch (e, st) {
          _log.error('undo of „Alles gut" failed', e, st);
          showErrorSnackOn(
            messenger,
            ErrorCopy.actionFailed('Das Rückgängigmachen'),
          );
        }
      },
    );
    return true;
  }
}
