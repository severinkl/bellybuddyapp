import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../providers/notification_provider.dart';
import '../../../providers/profile_provider.dart';
import '../../../repositories/notification_repository.dart';
import '../../dashboard/widgets/reminders_ask_sheet.dart';

/// „Erinnerungen für deinen Test sind auf diesem Handy aus." [Einschalten]
/// (spec §10a): while the user wants the test reminders (the master and
/// „Verträglichkeits-Test" on) but this device's OS doesn't allow
/// notifications. „Einschalten" takes the opt-in path
/// ([turnOnRemindersOrSay]). Nothing otherwise.
class TestRemindersOffLine extends ConsumerStatefulWidget {
  const TestRemindersOffLine({super.key});

  static const text = 'Erinnerungen für deinen Test sind auf diesem Handy aus.';

  @override
  ConsumerState<TestRemindersOffLine> createState() =>
      _TestRemindersOffLineState();
}

class _TestRemindersOffLineState extends ConsumerState<TestRemindersOffLine> {
  bool _busy = false;

  Future<void> _turnOn() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // The permission is read again after the request ([enableReminders]).
      await turnOnRemindersOrSay(context, ref);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
    return Row(
      children: [
        const Expanded(
          child: Text(
            TestRemindersOffLine.text,
            style: AppTheme.bodyMutedStyle,
          ),
        ),
        const SizedBox(width: AppConstants.spacingSm),
        TextButton(
          onPressed: _busy ? null : () => unawaited(_turnOn()),
          style: TextButton.styleFrom(
            minimumSize: AppConstants.minTapSize,
            foregroundColor: AppTheme.primaryForeground,
          ),
          child: const Text(remindersTurnOnLabel),
        ),
      ],
    );
  }
}
