import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../providers/notification_provider.dart';
import '../../../providers/profile_provider.dart';
import '../../../repositories/notification_repository.dart';
import '../../dashboard/widgets/reminders_turn_on_button.dart';

/// „Erinnerungen für deinen Test sind auf diesem Handy aus." [Einschalten]
/// (spec §10a): while the user wants the test reminders (the master and
/// „Verträglichkeits-Test" on) but this device's OS doesn't allow
/// notifications. „Einschalten" takes the opt-in path
/// ([RemindersTurnOnButton]). Nothing otherwise.
class TestRemindersOffLine extends ConsumerWidget {
  const TestRemindersOffLine({super.key});

  static const text = 'Erinnerungen für deinen Test sind auf diesem Handy aus.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wanted = ref.watch(
      profileProvider.select((s) {
        final p = s.value;
        return p != null && p.notificationsEnabled && p.testReminders;
      }),
    );
    if (!wanted) return const SizedBox.shrink();
    final permission = ref.watch(notificationPermissionProvider).value;
    if (permission == null || permission == NotificationPermission.granted) {
      return const SizedBox.shrink();
    }
    return const Row(
      children: [
        Expanded(
          child: Text(
            TestRemindersOffLine.text,
            style: AppTheme.bodyMutedStyle,
          ),
        ),
        SizedBox(width: AppConstants.spacingSm),
        RemindersTurnOnButton(),
      ],
    );
  }
}
