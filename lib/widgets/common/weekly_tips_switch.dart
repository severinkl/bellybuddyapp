import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../providers/plus_provider.dart';
import '../../providers/profile_provider.dart';
import '../../router/navigation_extensions.dart';
import '../../services/plus/plus_copy.dart';
import '../../utils/error_copy.dart';
import '../../utils/logger.dart';

/// The „Wöchentliche Tipps" opt-in, with what it sends. It controls whether
/// the tips are made, not whether a push arrives. Shows nothing while the
/// profile is unknown. While Belly Buddy Plus is locked it shows the stored
/// value with „Mit Belly Buddy Plus": turning it on opens `/plus` without
/// writing, turning it off still saves false (R19: withdrawing consent to
/// send entries to the AI never needs a purchase).
class WeeklyTipsSwitch extends ConsumerStatefulWidget {
  const WeeklyTipsSwitch({super.key});

  static const title = 'Wöchentliche Tipps';
  static const subline = 'Jeden Montag 2–3 Tipps';
  static const sentence =
      'Dafür schicke ich deine Einträge der letzten Wochen, die Muster daraus, '
      'deine Tests, die Alternativen, die nicht zu dir passen, was du gerade '
      'meidest, deine Altersgruppe und dein Geschlecht und deine Bewertungen '
      'meiner Tipps an unseren KI-Dienst.';
  static final failure = ErrorCopy.actionFailed('Speichern');
  static const switchKey = Key('weekly_tips_switch');

  @override
  ConsumerState<WeeklyTipsSwitch> createState() => _WeeklyTipsSwitchState();
}

class _WeeklyTipsSwitchState extends ConsumerState<WeeklyTipsSwitch> {
  static const _log = AppLogger('WeeklyTipsSwitch');
  bool _saving = false;

  Future<void> _set(bool enabled) async {
    if (_saving) return;
    _saving = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(profileProvider.notifier).setWeeklyTips(enabled);
    } catch (e, st) {
      _log.error('saving the weekly tips failed', e, st);
      if (messenger != null) {
        showErrorSnackOn(messenger, WeeklyTipsSwitch.failure);
      }
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(weeklyTipsEnabledProvider);
    if (enabled == null) return const SizedBox.shrink();
    final plusLocked = ref.watch(plusLockedProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: WeeklyTipsSwitch.switchKey,
          title: const Text(WeeklyTipsSwitch.title),
          subtitle: Text(
            plusLocked ? PlusCopy.weeklyTipsSubline : WeeklyTipsSwitch.subline,
          ),
          value: enabled,
          activeThumbColor: AppTheme.primary,
          contentPadding: EdgeInsets.zero,
          onChanged: (on) => plusLocked && on ? context.openPlus() : _set(on),
        ),
        const Text(
          WeeklyTipsSwitch.sentence,
          style: AppTheme.captionMutedStyle,
        ),
      ],
    );
  }
}
