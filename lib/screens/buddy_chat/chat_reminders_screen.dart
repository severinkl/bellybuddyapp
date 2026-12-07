import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../models/chat/chat_reminder.dart';
import '../../providers/buddy_provider.dart';
import '../../providers/chat_reminders_provider.dart';
import '../../utils/error_copy.dart';
import '../../utils/reduced_motion.dart';
import '../../widgets/common/bb_async_state.dart';
import '../../widgets/common/bb_card.dart';
import '../../widgets/common/bb_icon_tap.dart';
import '../../widgets/common/mascot_image.dart';
import 'widgets/cards/reminder_card.dart';

/// „Erinnerungen“: the open reminders set through the Belly Buddy
/// ([chatRemindersProvider], loaded again each time the page opens),
/// soonest first, those still ahead (one that fires leaves the page),
/// each with its time and text and a control to cancel it (optimistic: it
/// leaves the list at once and comes back when the call fails).
class ChatRemindersScreen extends ConsumerStatefulWidget {
  const ChatRemindersScreen({super.key});

  static const title = 'Erinnerungen';
  static const empty = 'Keine offenen Erinnerungen.';
  static const emptyHint = 'Bitte mich im Chat darum, dann erinnere ich dich.';
  static const loading = 'Die Erinnerungen werden geladen';
  static Key cancelKey(String id) => Key('reminder_cancel_$id');

  /// The cancel control's name: it names the reminder.
  static String cancelLabel(String text) => 'Erinnerung löschen: $text';

  @override
  ConsumerState<ChatRemindersScreen> createState() =>
      _ChatRemindersScreenState();
}

class _ChatRemindersScreenState extends ConsumerState<ChatRemindersScreen> {
  ChatRemindersNotifier get _reminders =>
      ref.read(chatRemindersProvider.notifier);

  /// Rebuilds the page when the next reminder on show comes due.
  Timer? _due;

  @override
  void initState() {
    super.initState();
    // Not while the tree builds: load() changes the provider at once.
    scheduleMicrotask(() {
      if (mounted) unawaited(_reminders.load());
    });
  }

  @override
  void dispose() {
    _due?.cancel();
    super.dispose();
  }

  /// The reminders of [all] still ahead of [now] (a reminder that fired
  /// leaves the page at once); the page rebuilds when the first of them
  /// comes due.
  List<ChatReminder> _ahead(List<ChatReminder> all, DateTime now) {
    final ahead = [
      for (final r in all)
        if (r.remindAt.isAfter(now)) r,
    ];
    _due?.cancel();
    _due = ahead.isEmpty
        ? null
        : Timer(ahead.first.remindAt.difference(now), () {
            if (mounted) setState(() {});
          });
    return ahead;
  }

  Future<void> _cancel(ChatReminder reminder) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _reminders.cancel(reminder.id);
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(ErrorCopy.actionFailed('Das Löschen'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final reminders = ref.watch(chatRemindersProvider);
    final now = ref.watch(buddyClockProvider)();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        title: const Text(ChatRemindersScreen.title),
      ),
      body: SafeArea(
        top: false,
        child: switch (reminders) {
          AsyncError() when !reminders.isLoading => BbErrorState(
            message: ErrorCopy.loadFailed('Die Erinnerungen', plural: true),
            onRetry: () => unawaited(_reminders.load()),
          ),
          AsyncValue(:final value?) => switch (_ahead(value, now)) {
            final ahead when ahead.isEmpty => const _Empty(),
            final ahead => ListView(
              padding: AppConstants.paddingMd,
              children: [
                for (final reminder in ahead) ...[
                  _Row(
                    key: ValueKey(reminder.id),
                    reminder: reminder,
                    now: now,
                    onCancel: () => unawaited(_cancel(reminder)),
                  ),
                  AppConstants.gap8,
                ],
              ],
            ),
          },
          _ => const _Skeleton(),
        },
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.reminder,
    required this.now,
    required this.onCancel,
  });

  final ChatReminder reminder;
  final DateTime now;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return BbCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ReminderCardCopy.time(reminder.remindAt, now),
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeCaption,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText,
                  ),
                ),
                Text(
                  reminder.text,
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeBodyLG,
                    height: AppTheme.lineHeightBody,
                    color: AppTheme.foreground,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppConstants.spacingSm),
          BbIconTap(
            tapKey: ChatRemindersScreen.cancelKey(reminder.id),
            icon: Icons.close,
            semanticLabel: ChatRemindersScreen.cancelLabel(reminder.text),
            color: AppTheme.mutedForeground,
            onTap: onCancel,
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
      child: SingleChildScrollView(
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
                ChatRemindersScreen.empty,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeBodyLG,
                  fontWeight: FontWeight.w600,
                  height: AppTheme.lineHeightBody,
                  color: AppTheme.foreground,
                ),
              ),
            ),
            AppConstants.gap8,
            const Text(
              ChatRemindersScreen.emptyHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontSizeBody,
                height: AppTheme.lineHeightBody,
                color: AppTheme.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The list while it loads: row outlines shimmering (still under reduced
/// motion), announced as loading.
class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    final rows = ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: AppConstants.paddingMd,
      children: [
        for (var i = 0; i < 3; i++) ...[
          Container(
            height: AppConstants.reminderSkeletonRowHeight,
            decoration: BoxDecoration(
              color: AppTheme.muted,
              borderRadius: BorderRadius.circular(AppConstants.radiusMd),
            ),
          ),
          AppConstants.gap8,
        ],
      ],
    );
    return Semantics(
      label: ChatRemindersScreen.loading,
      liveRegion: true,
      child: ExcludeSemantics(
        child: ReducedMotion.of(context)
            ? rows
            : Shimmer.fromColors(
                baseColor: AppTheme.muted,
                highlightColor: AppTheme.card,
                child: rows,
              ),
      ),
    );
  }
}
