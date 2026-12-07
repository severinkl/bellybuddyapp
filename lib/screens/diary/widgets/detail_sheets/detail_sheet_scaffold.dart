import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../widgets/common/bb_sheet_messenger.dart';
import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../providers/diary_provider.dart';
import '../../../../utils/date_format_utils.dart';
import '../../../../providers/entries_provider.dart';
import '../../../../providers/outbox_provider.dart' show WriteResult;
import '../../../../utils/logger.dart';
import '../../../../widgets/common/undo_snack.dart';
import '../../../../widgets/common/bb_button.dart';
import '../../../../widgets/common/date_time_chips.dart';
import '../../../../utils/error_copy.dart';
import '../../../../utils/save_helper.dart';

class DetailSheetScaffold extends StatelessWidget {
  final String title;

  /// When the entry was logged; while editing, the edited value.
  final DateTime trackedAt;
  final ScrollController scrollController;
  final bool canEdit;
  final bool isEditing;
  final bool saving;
  final VoidCallback? onEditPressed;
  final VoidCallback? onCancelPressed;
  final VoidCallback? onSavePressed;

  /// While editing, changes [trackedAt] (date and time chips). Null: the
  /// sheet shows the date only.
  final ValueChanged<DateTime>? onTrackedAtChanged;

  /// The entry „Eintrag löschen" deletes, with „Rückgängig"
  /// ([deleteWithUndo]).
  final DiaryEntry entry;
  final Widget content;

  const DetailSheetScaffold({
    super.key,
    required this.title,
    required this.trackedAt,
    required this.scrollController,
    required this.canEdit,
    required this.isEditing,
    required this.saving,
    this.onEditPressed,
    this.onCancelPressed,
    this.onSavePressed,
    this.onTrackedAtChanged,
    required this.entry,
    required this.content,
  });

  @override
  Widget build(BuildContext context) {
    final onTrackedAtChanged = this.onTrackedAtChanged;

    return SingleChildScrollView(
      controller: scrollController,
      padding: AppConstants.paddingLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeHeading,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (canEdit && !isEditing)
                TextButton.icon(
                  icon: const Icon(Icons.edit, size: AppConstants.iconSizeSm),
                  label: const Text('Bearbeiten'),
                  style: TextButton.styleFrom(
                    minimumSize: AppConstants.minTapSize,
                  ),
                  onPressed: onEditPressed,
                ),
            ],
          ),
          AppConstants.gap4,
          if (isEditing && onTrackedAtChanged != null) ...[
            AppConstants.gap8,
            DateTimeChips(
              value: trackedAt,
              onChanged: onTrackedAtChanged,
              chipColor: AppTheme.secondary,
              showQuickTimes: false,
            ),
          ] else
            Text(
              formatDateTimeFull(trackedAt),
              style: const TextStyle(
                fontSize: AppTheme.fontSizeBody,
                color: AppTheme.mutedForeground,
              ),
            ),
          AppConstants.gap24,
          content,
          AppConstants.gap24,
          if (isEditing) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: saving ? null : onCancelPressed,
                    child: const Text('Abbrechen'),
                  ),
                ),
                const SizedBox(width: AppConstants.spacing12),
                Expanded(
                  child: BbButton(
                    label: 'Speichern',
                    isLoading: saving,
                    onPressed: onSavePressed,
                  ),
                ),
              ],
            ),
          ] else
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => deleteWithUndo(context, entry),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.destructive,
                  side: const BorderSide(color: AppTheme.destructive),
                ),
                child: const Text('Eintrag löschen'),
              ),
            ),
        ],
      ),
    );
  }
}

const _log = AppLogger('DetailSheet');

/// „Rückgängig" came after the delete was already made final.
const deleteTooLateToUndo = 'Der Eintrag ist schon gelöscht.';

/// Deletes [entry] from its detail sheet (whose [context] it is) without
/// asking: the sheet closes, the entry leaves Home and the diary at once
/// ([EntriesNotifier.hideForDelete]) and „Eintrag gelöscht." offers
/// „Rückgängig" for five seconds (with a screen reader until it is closed,
/// [showUndoSnackOn]). Once the SnackBar has gone without it,
/// the delete is made, once ([EntriesNotifier.commitDelete]; one that waits
/// in the outbox says so, [showIfQueued]); a failure is shown and brings
/// the entry back. Everything needed later is kept now: the sheet, and
/// perhaps the diary, are gone by then. Leaving the app (paused or
/// detached) or signing out while the SnackBar shows makes the delete
/// final: it is queued in the outbox ([EntriesNotifier.queuePendingDeletes])
/// and the SnackBar goes (its „Rückgängig" could bring nothing back; with a
/// screen reader it would otherwise wait without end).
void deleteWithUndo(BuildContext context, DiaryEntry entry) {
  final messenger = BbSheetMessenger.pageOf(context);
  final accessibleNavigation = MediaQuery.accessibleNavigationOf(context);
  final entries = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(entriesProvider.notifier);
  VoidCallback? hideSnack;
  entries.hideForDelete(
    entry.type,
    entry.id,
    onQueued: () => hideSnack?.call(),
  );
  Navigator.pop(context);
  hideSnack = offerDeleteUndo(
    messenger,
    accessibleNavigation: accessibleNavigation,
    entries: entries,
    restore: () => entries.restore(entry.id),
    commit: () => entries.commitDelete(entry.id),
  );
}

/// „Eintrag gelöscht." with „Rückgängig" on [messenger] for an entry
/// hidden with [EntriesNotifier.hideForDelete] ([deleteWithUndo] tells the
/// whole way). „Rückgängig" runs [restore] (false: too late, said so);
/// once the SnackBar has gone without it, [commit] makes the delete (one
/// that waits in the outbox says so, a failure is shown). Leaving the app
/// (paused or detached) meanwhile makes the delete final
/// ([EntriesNotifier.queuePendingDeletes]). Returns what takes the SnackBar
/// away while it shows: for the hide's `onQueued`, and for an undo made
/// elsewhere.
VoidCallback offerDeleteUndo(
  ScaffoldMessengerState messenger, {
  required bool accessibleNavigation,
  required EntriesNotifier entries,
  required bool Function() restore,
  required Future<WriteResult?> Function() commit,
}) {
  var showing = true;
  // Queued (the app left, the user signed out): „Rückgängig" can bring
  // nothing back any more, so its SnackBar goes. Still showing, it is the
  // current one: it was shown first.
  void hideSnack() {
    if (showing && messenger.mounted) messenger.hideCurrentSnackBar();
  }

  final onLeave = AppLifecycleListener(
    onStateChange: (state) {
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached) {
        entries.queuePendingDeletes();
      }
    },
  );
  final closed = showUndoSnackOn(
    messenger,
    message: 'Eintrag gelöscht.',
    accessibleNavigation: accessibleNavigation,
    onUndo: () async {
      // Too late (queued meanwhile): say so rather than seem undone.
      if (!restore() && messenger.mounted) {
        showErrorSnackOn(messenger, deleteTooLateToUndo);
      }
    },
    onClosedWithoutUndo: () async {
      try {
        final result = await commit();
        if (result != null && messenger.mounted) {
          showIfQueued(messenger, result);
        }
      } catch (e, st) {
        _log.error('delete failed', e, st);
        if (messenger.mounted) {
          showErrorSnackOn(messenger, ErrorCopy.actionFailed('Löschen'));
        }
      }
    },
  );
  closed.whenComplete(() {
    showing = false;
    onLeave.dispose();
  });
  return hideSnack;
}

/// Reloads the diary's shown day after an edit or delete from a detail
/// sheet, and [movedTo]'s day when the entry moved there.
void refreshDiaryDays(WidgetRef ref, {DateTime? movedTo}) {
  ref.invalidate(diaryEntriesProvider(ref.read(diaryDateProvider)));
  if (movedTo != null) {
    ref.invalidate(diaryEntriesProvider(startOfDay(movedTo)));
  }
}
