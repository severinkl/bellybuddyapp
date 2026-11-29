import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../providers/profile_provider.dart';
import '../../../router/route_names.dart';
import 'reminders_ask_sheet.dart';

/// „Einschalten" ([turnOnRemindersOrSay]), one at a time. With
/// [openCentreWhenOff] and notifications switched off in the app (the
/// master or every type) it opens the notification centre instead, where
/// they are switched on (R-T5-23). [builder] draws it in place of the
/// default text button ([onTurnOn] ignores taps while one runs).
class RemindersTurnOnButton extends ConsumerStatefulWidget {
  const RemindersTurnOnButton({
    super.key,
    this.openCentreWhenOff = false,
    this.builder,
  });

  final bool openCentreWhenOff;
  final Widget Function(BuildContext context, VoidCallback onTurnOn)? builder;

  @override
  ConsumerState<RemindersTurnOnButton> createState() =>
      _RemindersTurnOnButtonState();
}

class _RemindersTurnOnButtonState extends ConsumerState<RemindersTurnOnButton> {
  bool _busy = false;

  Future<void> _turnOn() async {
    if (_busy) return;
    if (widget.openCentreWhenOff &&
        ref.read(profileProvider).value?.anyNotificationOn == false) {
      unawaited(context.push(RoutePaths.settingsNotifications));
      return;
    }
    setState(() => _busy = true);
    try {
      // The permission is read again after the request ([enableReminders]).
      await turnOnRemindersOrSay(context, ref);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onTurnOn() => unawaited(_turnOn());

  @override
  Widget build(BuildContext context) {
    final builder = widget.builder;
    if (builder != null) return builder(context, _onTurnOn);
    return TextButton(
      onPressed: _busy ? null : _onTurnOn,
      style: TextButton.styleFrom(
        minimumSize: AppConstants.minTapSize,
        foregroundColor: AppTheme.primaryForeground,
      ),
      child: const Text(remindersTurnOnLabel),
    );
  }
}
