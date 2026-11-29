import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../widgets/common/bb_sheet_messenger.dart';
import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../providers/diary_provider.dart';
import '../../../../services/outbox/entry_writer.dart' show WriteResult;
import '../../../../utils/date_format_utils.dart';
import '../../../../providers/entries_provider.dart';
import '../../../../utils/logger.dart';
import '../../../../widgets/common/undo_snack.dart';
import '../../../../widgets/common/bb_button.dart';
import '../../../../widgets/common/date_time_chips.dart';
import '../../../../utils/error_copy.dart';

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

/// Deletes [entry] from its detail sheet (whose [context] it is) without
/// asking: the sheet closes, the entry leaves Home and the diary at once
/// ([EntriesNotifier.hideForDelete]) and „Eintrag gelöscht." offers
/// „Rückgängig" for five seconds (with a screen reader until it is closed,
/// [showUndoSnackOn]). Once the SnackBar has gone without it,
/// the delete is made, once ([EntriesNotifier.commitDelete]; one that waits
/// in the outbox says so, [showIfQueued]); a failure is shown and brings
/// the entry back. Everything needed later is kept now: the sheet, and
/// perhaps the diary, are gone by then.
void deleteWithUndo(BuildContext context, DiaryEntry entry) {
  final messenger = BbSheetMessenger.pageOf(context);
  final accessibleNavigation = MediaQuery.accessibleNavigationOf(context);
  final entries = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(entriesProvider.notifier);
  entries.hideForDelete(entry.type, entry.id);
  Navigator.pop(context);
  showUndoSnackOn(
    messenger,
    message: 'Eintrag gelöscht.',
    accessibleNavigation: accessibleNavigation,
    onUndo: () async => entries.restore(entry.id),
    onClosedWithoutUndo: () async {
      try {
        final result = await entries.commitDelete(entry.id);
        if (result != null && messenger.mounted) {
          showIfQueued(messenger, result);
        }
      } catch (e, st) {
        _log.error('delete of ${entry.id} failed', e, st);
        if (messenger.mounted) {
          showErrorSnackOn(messenger, ErrorCopy.actionFailed('Löschen'));
        }
      }
    },
  );
}

/// Says that an edit or delete from a detail sheet waits on the phone
/// ([ErrorCopy.savedOnPhone], a plain note, not an error: it may be online
/// and only follow a write still queued) when it does; the sheet closes
/// without other feedback. [messenger] is the page's
/// ([BbSheetMessenger.pageOf]), so the SnackBar stays once the sheet is
/// gone.
void showIfQueued(ScaffoldMessengerState messenger, WriteResult result) {
  if (result == WriteResult.queued) {
    messenger.showSnackBar(
      const SnackBar(content: Text(ErrorCopy.savedOnPhone)),
    );
  }
}

/// Reloads the diary's shown day after an edit or delete from a detail
/// sheet, and [movedTo]'s day when the entry moved there.
void refreshDiaryDays(WidgetRef ref, {DateTime? movedTo}) {
  ref.invalidate(diaryEntriesProvider(ref.read(diaryDateProvider)));
  if (movedTo != null) {
    ref.invalidate(diaryEntriesProvider(startOfDay(movedTo)));
  }
}
