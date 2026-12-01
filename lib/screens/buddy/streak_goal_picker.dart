import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../services/haptic_service.dart';
import '../../widgets/buddy/buddy.dart';
import '../../widgets/buddy/buddy_ask_sheet.dart';
import '../../widgets/common/bb_button.dart';

const List<int> kStreakGoalOptions = [7, 14, 30, 50, 100];

const Map<int, String> kStreakGoalLabels = {
  7: 'Guter Start',
  14: 'Stark',
  30: 'Legendär',
  50: 'Unaufhaltsam',
  100: 'Bauch-Legende',
};

/// One line per goal under its day count.
const Map<int, String> kStreakGoalHints = {
  7: 'Eine Woche zum Reinkommen',
  14: 'Zwei Wochen am Stück',
  30: 'Ein ganzer Monat',
  50: 'Für echte Durchhalter',
  100: 'Das ganz große Ziel',
};

/// The goal the Buddy recommends among [choices].
const int kStreakGoalTip = 14;

/// Every goal option above [currentStreak] (none once all are passed).
List<int> streakGoalChoices(int currentStreak) =>
    kStreakGoalOptions.where((g) => g > currentStreak).toList();

/// The Buddy's tip among [choices]: [kStreakGoalTip] while it is open,
/// else the nearest goal; null without choices.
int? recommendedStreakGoal(List<int> choices) {
  if (choices.isEmpty) return null;
  return choices.firstWhere(
    (g) => g >= kStreakGoalTip,
    orElse: () => choices.last,
  );
}

/// The goal shown as selected among [choices]: [goal] while it is one of
/// them, else the Buddy's tip; null without choices.
int? streakGoalSelection(List<int> choices, int? goal) =>
    choices.contains(goal) ? goal : recommendedStreakGoal(choices);

/// The goals above [currentStreak] as a single choice, each with its
/// one-liner and label: [selected] is checked and ringed, the Buddy's tip
/// ([recommendedStreakGoal]) badged. A tap only selects ([onChanged]); the
/// caller confirms. Without [onChanged] the rows don't react.
class StreakGoalPicker extends StatelessWidget {
  const StreakGoalPicker({
    super.key,
    required this.currentStreak,
    required this.selected,
    required this.onChanged,
  });

  /// A goal's row: `streak_goal_<days>`.
  static Key goalKey(int goal) => ValueKey('streak_goal_$goal');

  final int currentStreak;
  final int? selected;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final choices = streakGoalChoices(currentStreak);
    final tip = recommendedStreakGoal(choices);
    final onChanged = this.onChanged;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final goal in choices) ...[
          _GoalRow(
            key: goalKey(goal),
            goal: goal,
            tip: goal == tip,
            selected: goal == selected,
            onTap: onChanged == null ? null : () => onChanged(goal),
          ),
          if (goal != choices.last) AppConstants.gap8,
        ],
      ],
    );
  }
}

class _GoalRow extends StatelessWidget {
  const _GoalRow({
    super.key,
    required this.goal,
    required this.tip,
    required this.selected,
    required this.onTap,
  });

  final int goal;
  final bool tip;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppConstants.radiusPill);
    final onTap = this.onTap;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: Material(
        color: selected ? AppTheme.primarySoft : AppTheme.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? AppTheme.primary : AppTheme.border,
            width: selected
                ? AppConstants.borderWidthLg
                : AppConstants.borderWidthMd,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap == null
              ? null
              : () {
                  HapticService.selection();
                  onTap();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppConstants.streakGoalRowHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppConstants.spacingMd,
                vertical: AppConstants.spacingSm,
              ),
              child: Row(
                children: [
                  Icon(
                    selected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: AppConstants.iconSizeMd,
                    color: selected
                        ? AppTheme.primary
                        : AppTheme.mutedForeground,
                  ),
                  const SizedBox(width: AppConstants.spacing12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$goal Tage',
                          style: const TextStyle(
                            fontSize: AppTheme.fontSizeSubtitle,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.foreground,
                          ),
                        ),
                        Text(
                          kStreakGoalHints[goal] ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppTheme.fontSizeCaption,
                            color: AppTheme.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppConstants.spacingSm),
                  if (tip) ...[
                    const _TipBadge(),
                    const SizedBox(width: AppConstants.spacing6),
                  ],
                  Text(
                    kStreakGoalLabels[goal] ?? '',
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeBody,
                      color: AppTheme.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TipBadge extends StatelessWidget {
  const _TipBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppConstants.spacingSm,
      vertical: AppConstants.spacing2,
    ),
    decoration: BoxDecoration(
      color: AppTheme.primary,
      borderRadius: BorderRadius.circular(AppConstants.radiusFull),
    ),
    child: const Text(
      'Mein Tipp',
      style: TextStyle(
        fontSize: AppTheme.fontSizeSM,
        fontWeight: FontWeight.w700,
        color: AppTheme.primaryForeground,
      ),
    ),
  );
}

/// The goal list ([StreakGoalPicker]) with „Ziel festlegen" below:
/// [initialGoal] starts selected while it is still open, else the Buddy's
/// tip; a tap selects, the button hands the selected goal to [onConfirmed].
class StreakGoalChooser extends StatefulWidget {
  const StreakGoalChooser({
    super.key,
    required this.currentStreak,
    required this.onConfirmed,
    this.initialGoal,
  });

  static const confirmKey = Key('streak_goal_confirm');

  /// „Später" in the goal sheet ([showStreakGoalSheet]).
  static const laterKey = Key('streak_goal_later');

  final int currentStreak;
  final int? initialGoal;
  final ValueChanged<int> onConfirmed;

  @override
  State<StreakGoalChooser> createState() => _StreakGoalChooserState();
}

class _StreakGoalChooserState extends State<StreakGoalChooser> {
  late int? _goal = widget.initialGoal;

  @override
  Widget build(BuildContext context) {
    final selected = streakGoalSelection(
      streakGoalChoices(widget.currentStreak),
      _goal,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StreakGoalPicker(
          currentStreak: widget.currentStreak,
          selected: selected,
          onChanged: (g) => setState(() => _goal = g),
        ),
        AppConstants.gap16,
        _ConfirmGoalButton(selected: selected, onConfirmed: widget.onConfirmed),
      ],
    );
  }
}

/// „Ziel festlegen": hands [selected] to [onConfirmed]; disabled without.
class _ConfirmGoalButton extends StatelessWidget {
  const _ConfirmGoalButton({required this.selected, required this.onConfirmed});

  final int? selected;
  final ValueChanged<int> onConfirmed;

  @override
  Widget build(BuildContext context) {
    final selected = this.selected;
    return BbButton(
      tapKey: StreakGoalChooser.confirmKey,
      label: 'Ziel festlegen',
      onPressed: selected == null ? null : () => onConfirmed(selected),
    );
  }
}

/// Modal sheet with the Buddy (his bubble asks [title]) and the goal list
/// to choose from ([StreakGoalPicker], the Buddy's tip selected). Its
/// buttons are pinned to the sheet's bottom, so only the list scrolls:
/// „Ziel festlegen" and, with [laterLabel] („Später"), a text button that
/// closes it without a goal. Returns the chosen goal, or null when
/// dismissed or skipped.
Future<int?> showStreakGoalSheet(
  BuildContext context, {
  required int currentStreak,
  required String title,
  String? laterLabel,
}) => showBuddySheet<int>(
  context,
  builder: (context) => _StreakGoalSheet(
    currentStreak: currentStreak,
    title: title,
    laterLabel: laterLabel,
  ),
);

class _StreakGoalSheet extends StatefulWidget {
  const _StreakGoalSheet({
    required this.currentStreak,
    required this.title,
    required this.laterLabel,
  });

  final int currentStreak;
  final String title;
  final String? laterLabel;

  @override
  State<_StreakGoalSheet> createState() => _StreakGoalSheetState();
}

class _StreakGoalSheetState extends State<_StreakGoalSheet> {
  int? _goal;

  @override
  Widget build(BuildContext context) {
    final selected = streakGoalSelection(
      streakGoalChoices(widget.currentStreak),
      _goal,
    );
    final later = widget.laterLabel;
    return BuddyAskSheet(
      line: widget.title,
      mood: BuddyMood.inLove,
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ConfirmGoalButton(
            selected: selected,
            onConfirmed: (g) => Navigator.pop(context, g),
          ),
          if (later != null) ...[
            AppConstants.gap8,
            TextButton(
              key: StreakGoalChooser.laterKey,
              onPressed: () => Navigator.pop(context),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.mutedForeground,
              ),
              child: Text(later),
            ),
          ],
        ],
      ),
      child: StreakGoalPicker(
        currentStreak: widget.currentStreak,
        selected: selected,
        onChanged: (g) => setState(() => _goal = g),
      ),
    );
  }
}
