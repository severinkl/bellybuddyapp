import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../providers/notification_provider.dart';
import '../../../services/buddy/buddy_copy.dart';
import '../../../utils/logger.dart';
import '../../../widgets/buddy/buddy_ask_sheet.dart';
import '../../../utils/error_copy.dart';
import 'notification_opt_in_sheet.dart';

/// The answers to the Buddy's device ask ([DeviceOptInSheet]).
enum DeviceOptInAnswer {
  /// „Einschalten".
  turnOn,

  /// „Nicht auf diesem Handy".
  notHere,
}

/// The Buddy's ask on a device without the OS permission
/// ([DeviceOptInSheet]), over the bottom bar. Null when dismissed.
Future<DeviceOptInAnswer?> showDeviceOptInSheet(BuildContext context) =>
    showBuddySheet<DeviceOptInAnswer>(
      context,
      builder: (_) => const DeviceOptInSheet(),
    );

/// The Buddy's light ask ([BuddyCopy.deviceOptInAsk], with why below
/// him, [BuddyCopy.deviceOptInBody]): „Einschalten" or „Nicht auf diesem
/// Handy".
class DeviceOptInSheet extends StatelessWidget {
  const DeviceOptInSheet({super.key});

  static const turnOnKey = Key('device_opt_in_turn_on');
  static const notHereKey = Key('device_opt_in_not_here');

  /// The second answer's label.
  static const notHere = 'Nicht auf diesem Handy';

  @override
  Widget build(BuildContext context) {
    return BuddyAskSheet(
      line: BuddyCopy.deviceOptInAsk,
      actions: BuddySheetActions(
        primaryKey: turnOnKey,
        primary: remindersTurnOnLabel,
        onPrimary: () => Navigator.pop(context, DeviceOptInAnswer.turnOn),
        secondaryKey: notHereKey,
        secondary: notHere,
        onSecondary: () => Navigator.pop(context, DeviceOptInAnswer.notHere),
      ),
      child: const BuddySheetText(BuddyCopy.deviceOptInBody),
    );
  }
}

/// What the first run's SnackBar says when the OS dialog was declined.
const notificationOptInDeclined =
    'Du kannst Benachrichtigungen jederzeit in den Einstellungen aktivieren.';

/// The Buddy's ask for notifications that is due ([reminderAskProvider];
/// his cue on Home, [context] and [ref] the hero's). The first run
/// ([ReminderAsk.optIn]): the opt-in ([NotificationOptInSheet]);
/// „Aktivieren" turns them on ([enableReminders]), ✕ or a dismissal
/// postpones them ([postponeReminders], nothing on the server). On a device
/// without the permission ([ReminderAsk.device]): the device ask ([DeviceOptInSheet]), counted as one ask
/// ([recordReminderAsk]) as it opens; „Einschalten" turns them on
/// ([turnOnRemindersOrSay]), „Nicht auf diesem Handy" ends his asks on this
/// device ([declineRemindersOnDevice], nothing on the server). No ask
/// known (none due, or not loaded): no sheet. Returns whether they are on
/// on this device now. Never throws.
Future<bool> askForNotifications(BuildContext context, WidgetRef ref) =>
    switch (ref.read(reminderAskProvider).value) {
      ReminderAsk.optIn => _offerOptIn(context, ref),
      ReminderAsk.device => _askOnDevice(context, ref),
      null => Future.value(false),
    };

Future<bool> _offerOptIn(BuildContext context, WidgetRef ref) async {
  final activate = await showNotificationOptInSheet(context);
  if (!context.mounted) return false;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    if (!activate) {
      await postponeReminders(ref);
      return false;
    }
    final granted = await enableReminders(ref);
    if (!granted) {
      messenger?.showSnackBar(
        const SnackBar(content: Text(notificationOptInDeclined)),
      );
    }
    return granted;
  } catch (e, st) {
    _log.error('answering the notification opt-in failed', e, st);
    if (activate) {
      messenger?.showSnackBar(
        const SnackBar(content: Text(remindersTurnOnFailure)),
      );
    }
    return false;
  }
}

Future<bool> _askOnDevice(BuildContext context, WidgetRef ref) async {
  unawaited(
    recordReminderAsk(ref).catchError(
      (Object e, StackTrace st) =>
          _log.error('recording the reminder ask failed', e, st),
    ),
  );
  final answer = await showDeviceOptInSheet(context);
  if (!context.mounted) return false;
  switch (answer) {
    case DeviceOptInAnswer.turnOn:
      return await turnOnRemindersOrSay(context, ref) == RemindersTurnOn.on;
    case DeviceOptInAnswer.notHere:
      try {
        await declineRemindersOnDevice(ref);
      } catch (e, st) {
        _log.error('declining reminders on this device failed', e, st);
      }
      return false;
    case null:
      return false;
  }
}

/// The label of the action that turns reminders on (the Buddy's ask,
/// Ich's row).
const remindersTurnOnLabel = 'Einschalten';

/// What a SnackBar says when „Einschalten" got nowhere.
const remindersTurnOnFailure = ErrorCopy.generic;

const _log = AppLogger('RemindersTurnOn');

/// „Einschalten" ([turnOnReminders]): when nothing happened (no profile
/// yet, the settings didn't open, saving failed) a SnackBar on [context]'s
/// messenger says so. Never throws.
Future<RemindersTurnOn> turnOnRemindersOrSay(
  BuildContext context,
  WidgetRef ref,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var outcome = RemindersTurnOn.failed;
  try {
    outcome = await turnOnReminders(ref);
  } catch (e, st) {
    _log.error('turning the reminders on failed', e, st);
  }
  if (outcome == RemindersTurnOn.failed) {
    messenger?.showSnackBar(
      const SnackBar(content: Text(remindersTurnOnFailure)),
    );
  }
  return outcome;
}
