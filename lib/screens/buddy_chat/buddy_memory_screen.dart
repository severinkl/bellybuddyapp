import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../models/chat/buddy_memory.dart';
import '../../providers/buddy_memory_provider.dart';
import '../../utils/error_copy.dart';
import '../../widgets/common/bb_async_state.dart';
import '../../widgets/common/bb_button.dart';
import '../../widgets/common/bb_card.dart';
import '../../widgets/common/bb_icon_tap.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/mascot_image.dart';

/// „Was Buddy über mich weiß“: the facts the Belly Buddy remembers
/// ([buddyMemoryProvider], loaded each time the page opens), newest first,
/// each deletable, and „Alles löschen“ with a confirmation while there is
/// at least one.
class BuddyMemoryScreen extends ConsumerWidget {
  const BuddyMemoryScreen({super.key});

  static const title = 'Was Buddy über mich weiß';
  static const intro =
      'Das merke ich mir, damit ich dich besser verstehe. Du kannst alles '
      'löschen.';
  static const empty = 'Noch nichts. Erzähl mir ruhig von dir.';
  static const deleteAll = 'Alles löschen';
  static const deleteAllBody =
      'Soll der Belly Buddy alles vergessen, was er sich über dich gemerkt '
      'hat?';
  static const deleteAllKey = Key('memory_delete_all');
  static Key deleteKey(String id) => Key('memory_delete_$id');

  /// The delete control's name: it names the fact.
  static String deleteLabel(String fact) => 'Löschen: $fact';

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    BuddyMemory memory,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(buddyMemoryProvider.notifier).delete(memory.id);
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(ErrorCopy.actionFailed('Löschen'))),
      );
    }
  }

  Future<void> _deleteAll(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(buddyMemoryProvider.notifier);
    final confirmed = await showConfirmDialog(
      context,
      title: deleteAll,
      body: deleteAllBody,
      cancelLabel: 'Abbrechen',
      confirmLabel: 'Löschen',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await notifier.deleteAll();
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(ErrorCopy.actionFailed('Löschen'))),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memories = ref.watch(buddyMemoryProvider);
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        title: const Text(title),
      ),
      body: SafeArea(
        top: false,
        child: switch (memories) {
          AsyncData(:final value) when value.isEmpty => const _Empty(),
          AsyncData(:final value) => ListView(
            padding: AppConstants.paddingMd,
            children: [
              const Text(
                intro,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeBody,
                  height: AppTheme.lineHeightBody,
                  color: AppTheme.mutedForeground,
                ),
              ),
              AppConstants.gap16,
              for (final memory in value) ...[
                _Fact(
                  key: ValueKey(memory.id),
                  memory: memory,
                  onDelete: () => unawaited(_delete(context, ref, memory)),
                ),
                AppConstants.gap8,
              ],
              AppConstants.gap16,
              BbButton(
                tapKey: deleteAllKey,
                label: deleteAll,
                isOutlined: true,
                isDestructive: true,
                onPressed: () => unawaited(_deleteAll(context, ref)),
              ),
            ],
          ),
          AsyncError() when !memories.isLoading => BbErrorState(
            message: ErrorCopy.loadFailed('Die Liste'),
            onRetry: () =>
                unawaited(ref.read(buddyMemoryProvider.notifier).reload()),
          ),
          _ => const BbLoadingState(),
        },
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({super.key, required this.memory, required this.onDelete});

  final BuddyMemory memory;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return BbCard(
      child: Row(
        children: [
          Expanded(
            child: Text(
              memory.fact,
              style: const TextStyle(
                fontSize: AppTheme.fontSizeBodyLG,
                height: AppTheme.lineHeightBody,
                color: AppTheme.foreground,
              ),
            ),
          ),
          const SizedBox(width: AppConstants.spacingSm),
          BbIconTap(
            tapKey: BuddyMemoryScreen.deleteKey(memory.id),
            icon: Icons.delete_outline,
            semanticLabel: BuddyMemoryScreen.deleteLabel(memory.fact),
            color: AppTheme.destructive,
            onTap: onDelete,
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: AppConstants.paddingLg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MascotImage(
              assetPath: AppConstants.mascotHappy,
              width: AppConstants.mascotSizeMd,
              height: AppConstants.mascotSizeMd,
            ),
            AppConstants.gap16,
            Semantics(
              liveRegion: true,
              child: const Text(
                BuddyMemoryScreen.empty,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeBodyLG,
                  height: AppTheme.lineHeightBody,
                  color: AppTheme.mutedForeground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
