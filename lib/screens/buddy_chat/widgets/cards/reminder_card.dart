import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../models/chat/chat_card.dart';
import '../../../../providers/buddy_provider.dart';
import '../../../../providers/chat_card_actions.dart';
import '../../../../repositories/notification_repository.dart';
import '../../../../router/route_names.dart';
import '../../../../utils/date_format_utils.dart';
import '../chat_link.dart';
import 'card_frame.dart';
import 'card_lines.dart';

/// The German texts of the reminder card (and the reminders page's times).
abstract final class ReminderCardCopy {
  static const heading = 'Erinnerung';
  static const save = 'Erinnern';
  static const dismiss = 'Nicht nötig';
  static const saved = 'Erinnerung gesetzt';
  static const showAll = 'Erinnerungen ansehen';
  static const dismissed = 'nicht nötig';
  static const tooLate = 'Die Zeit ist schon vorbei.';
  static const permissionNeeded =
      'Dafür brauche ich die Erlaubnis für Mitteilungen.';
  static const openSettings = 'Einstellungen öffnen';
  static const limit =
      'Du hast schon 20 offene Erinnerungen. Lösch erst eine, dann klappt es.';

  /// The instant [at] in the device's time as „heute 15:00", „morgen
  /// 08:00", else „4. Dez. 19:00", by calendar days from [now] (device
  /// wall clock).
  static String time(DateTime at, DateTime now) {
    final local = at.toLocal();
    final clock = formatTime(local);
    if (isSameDay(local, now)) return 'heute $clock';
    if (isSameDay(local, addDays(now, 1))) return 'morgen $clock';
    return '${DateFormat('d. MMM', 'de_DE').format(local)} $clock';
  }

  /// „Erinnerung · morgen 08:00".
  static String headingAt(DateTime at, DateTime now) =>
      '$heading · ${time(at, now)}';
}

/// A reminder the Belly Buddy proposes under his reply: when and what,
/// „Nicht nötig" and „Erinnern" ([ChatCardActions.saveReminder]: asks for
/// the notification permission first; denied, the card says so with a way
/// to the system settings and can be tapped again). Saved, it says
/// „Erinnerung gesetzt" with a link to the reminders page (cancelled
/// there, no undo here); dismissed, one quiet line; its time passed, „Die
/// Zeit ist schon vorbei." under the heading. Not [actionable] (the
/// reply still running), it shows its content only.
class ReminderCard extends ConsumerStatefulWidget {
  const ReminderCard({super.key, required this.card, this.actionable = true});

  final ChatCard card;
  final bool actionable;

  @override
  ConsumerState<ReminderCard> createState() => _ReminderCardState();
}

class _ReminderCardState extends ConsumerState<ReminderCard> {
  /// „Erinnern" runs.
  bool _busy = false;

  /// How the last „Erinnern" ended (null before the first, and while one
  /// runs).
  ReminderSaveResult? _last;

  ChatCard get _card => widget.card;
  ChatCardActions get _actions => ref.read(chatCardActionsProvider);

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _last = null;
    });
    final result = await _actions.saveReminder(_card);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _last = result;
    });
  }

  Future<void> _dismiss() async {
    if (_busy) return;
    await _actions.dismiss(_card);
  }

  void _openSettings() => unawaited(
    ref.read(notificationRepositoryProvider).openNotificationSettings(),
  );

  @override
  Widget build(BuildContext context) {
    final proposal = ChatProposal.tryParse(_card.kind, _card.payload);
    if (proposal is! ReminderProposal) return const SizedBox.shrink();
    final tooLate =
        _card.state != ChatCardState.proposed &&
        ref.watch(chatCardActionsProvider).isTooLate(_card);
    if (tooLate) {
      return ChatCardFrame(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ChatCardHeading(ReminderCardCopy.heading),
            Semantics(
              liveRegion: true,
              child: const ChatCardDetail(ReminderCardCopy.tooLate),
            ),
          ],
        ),
      );
    }
    if (_card.state == ChatCardState.dismissed) {
      return const ChatCardFrame(
        child: ChatCardDetail(
          '${ReminderCardCopy.heading} · ${ReminderCardCopy.dismissed}',
        ),
      );
    }
    final now = ref.watch(buddyClockProvider)();
    final proposed = _card.state == ChatCardState.proposed;
    final actionable = widget.actionable;
    final text = proposal.text;
    return ChatCardFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChatCardHeading(ReminderCardCopy.headingAt(proposal.remindAt, now)),
          ChatCardTitle(text),
          if (proposed && actionable) ...[
            ...switch (_last) {
              ReminderSaveResult.permissionDenied => [
                const ChatCardNotice(
                  ReminderCardCopy.permissionNeeded,
                  error: false,
                ),
                ChatCardButtons(
                  children: [
                    ChatCardButton(
                      label: ReminderCardCopy.openSettings,
                      onTap: _openSettings,
                    ),
                  ],
                ),
              ],
              ReminderSaveResult.limit => [
                const ChatCardNotice(ReminderCardCopy.limit, error: false),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: _RemindersLink(),
                ),
              ],
              ReminderSaveResult.failed => [
                ChatCardNotice(ChatCardCopy.reminderFailed),
              ],
              _ => const <Widget>[],
            },
            ChatCardButtons(
              children: [
                ChatCardButton(
                  label: ReminderCardCopy.dismiss,
                  semanticLabel: '${ReminderCardCopy.dismiss}: $text',
                  onTap: _busy ? null : _dismiss,
                ),
                ChatCardButton(
                  label: ReminderCardCopy.save,
                  semanticLabel: '${ReminderCardCopy.save}: $text',
                  primary: true,
                  busy: _busy,
                  onTap: _save,
                ),
              ],
            ),
          ] else if (!proposed)
            const ChatCardDoneLine(
              ReminderCardCopy.saved,
              trailing: _RemindersLink(),
            ),
        ],
      ),
    );
  }
}

/// „Erinnerungen ansehen": opens the reminders page.
class _RemindersLink extends StatelessWidget {
  const _RemindersLink();

  @override
  Widget build(BuildContext context) {
    return ChatLink(
      ReminderCardCopy.showAll,
      onTap: () => unawaited(context.push(RoutePaths.buddyReminders)),
    );
  }
}
