import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/avoided_food.dart';
import '../../../providers/avoided_foods_provider.dart';
import '../../../services/insights/test_copy.dart';
import '../../../utils/error_copy.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/bb_icon_tap.dart';
import '../../registration/widgets/step_field_label.dart';
import 'avoid_picker_sheet.dart';

/// „Meide ich gerade" (spec §9): what the user chose to leave out for now,
/// newest first, each row „Zwiebel · seit 28. Nov" (+ „ · nach deinem
/// Test") with an × („Zwiebel nicht mehr meiden"), and „Etwas hinzufügen"
/// ([showAvoidPicker]). Nothing at all while the list is not open
/// ([avoidListAvailableProvider]). Never part of „Unverträglichkeiten".
///
/// On the Muster page with its own label and a top gap ([inCard] false);
/// in Profil inside a settings card that carries the title ([inCard]).
class AvoidListSection extends ConsumerWidget {
  const AvoidListSection({super.key, this.inCard = false});

  final bool inCard;

  static const addKey = Key('avoid_list_add');
  static const retryKey = Key('avoid_list_retry');
  static Key removeKey(String id) => ValueKey('avoid_list_remove_$id');

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await showAvoidPicker(context);
    // The section's ref is gone once it left the tree.
    if (picked == null || !context.mounted) return;
    final ok = await ref.read(avoidedFoodsProvider.notifier).avoid(picked);
    if (!ok && context.mounted && ref.read(avoidListAvailableProvider)) {
      showErrorSnackOn(messenger, ErrorCopy.generic);
    }
  }

  /// Also the snack's retry, which may come after the section left the
  /// tree (its [ref] is gone then).
  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    AvoidedFood f,
  ) async {
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(avoidedFoodsProvider.notifier).stopAvoiding(f.id);
    if (!ok && context.mounted && ref.read(avoidListAvailableProvider)) {
      showErrorSnackOn(
        messenger,
        ErrorCopy.generic,
        onRetry: () => unawaited(_remove(context, ref, f)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(avoidListAvailableProvider)) return const SizedBox.shrink();
    final state = ref.watch(avoidedFoodsProvider);
    final list = state.value ?? const <AvoidedFood>[];
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.hasError && !state.isLoading) ...[
          Text(
            ErrorCopy.loadFailed('Deine Liste'),
            style: AppTheme.bodyMutedStyle,
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: retryKey,
              onPressed: () => ref.invalidate(avoidedFoodsProvider),
              style: TextButton.styleFrom(minimumSize: AppConstants.minTapSize),
              child: const Text(ErrorCopy.retry),
            ),
          ),
        ],
        for (final f in avoidListLoaded(state) ? list : const <AvoidedFood>[])
          _AvoidRow(food: f, onRemove: () => _remove(context, ref, f)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: addKey,
            onPressed: () => _add(context, ref),
            style: TextButton.styleFrom(minimumSize: AppConstants.minTapSize),
            icon: const Icon(Icons.add),
            label: const Text(TestCopy.avoidAdd),
          ),
        ),
      ],
    );
    if (inCard) return content;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppConstants.gap24,
        const StepFieldLabel(TestCopy.avoidListTitle),
        AppConstants.gap8,
        BbCard(child: content),
      ],
    );
  }
}

class _AvoidRow extends StatelessWidget {
  const _AvoidRow({required this.food, required this.onRemove});

  final AvoidedFood food;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final name = food.subject.name;
    return Row(
      children: [
        Expanded(
          child: Text(
            TestCopy.avoidRow(
              name,
              // A real instant (`created_at`), not a wall-clock entry time.
              food.createdAt.toLocal(),
              fromTest: food.source == AvoidSource.test,
            ),
            style: AppTheme.bodyStyle,
          ),
        ),
        // Not stored yet: no id to remove by; the × comes once it is.
        if (food.isPending)
          const SizedBox.square(
            dimension: AppConstants.minTapTarget,
            child: Icon(
              Icons.schedule,
              size: AppConstants.iconSizeSm,
              color: AppTheme.mutedForeground,
            ),
          )
        else
          BbIconTap(
            tapKey: AvoidListSection.removeKey(food.id),
            icon: Icons.close,
            semanticLabel: TestCopy.stopAvoidingSemantics(name),
            onTap: onRemove,
          ),
      ],
    );
  }
}
