import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/constants.dart';
import '../../../providers/buddy_provider.dart';
import '../../../utils/buddy_name.dart';
import '../../../utils/error_copy.dart';
import '../../../utils/logger.dart';
import '../../../widgets/common/bb_settings_item.dart';
import '../../me/widgets/rename_buddy_dialog.dart';

/// „Belly Buddy umbenennen" in Einstellungen, with the Buddy's current name;
/// above it a gap to the row before. Hidden (no gap either) while the Buddy
/// has no status (loading, failed, none).
///
/// Saves a new, different name from [showRenameBuddyDialog]; a failing save
/// says so and the old name stays. While a name saves, a tap does nothing:
/// a second dialog would start from the old name and race its write.
class RenameBuddyItem extends ConsumerStatefulWidget {
  const RenameBuddyItem({super.key});

  static const renameKey = Key('settings_rename_buddy');

  @override
  ConsumerState<RenameBuddyItem> createState() => _RenameBuddyItemState();
}

class _RenameBuddyItemState extends ConsumerState<RenameBuddyItem> {
  static const _log = AppLogger('RenameBuddy');

  /// The dialog is open or what was chosen there still saves.
  bool _busy = false;

  Future<void> _rename() async {
    if (_busy) return;
    _busy = true;
    try {
      await _renameOnce();
    } finally {
      _busy = false;
    }
  }

  Future<void> _renameOnce() async {
    final current = ref.read(buddyProvider).value?.state.name;
    if (current == null) return;
    final name = await showRenameBuddyDialog(context, current: current);
    if (name == null || name == current || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(buddyProvider.notifier).setName(name);
    } catch (e, st) {
      _log.error('Renaming the Buddy failed', e, st);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            BuddyNameRules.refusedAsTooLong(e)
                ? BuddyNameRules.tooManySymbols
                : ErrorCopy.actionFailed('Umbenennen'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(buddyProvider.select((b) => b.value?.state.name));
    if (name == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppConstants.spacing12),
      child: BbSettingsItem(
        key: RenameBuddyItem.renameKey,
        icon: Icons.edit_outlined,
        title: 'Belly Buddy umbenennen',
        subtitle: 'Aktuell: $name',
        onTap: _rename,
      ),
    );
  }
}
