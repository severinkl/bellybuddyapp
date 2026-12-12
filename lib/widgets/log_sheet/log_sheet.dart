import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../providers/buddy_chat_enabled_provider.dart';
import '../../router/route_names.dart';
import '../../router/tracker_routes.dart';
import '../../screens/trackers/entry_logger.dart';
import '../../services/buddy/daily_care.dart';
import '../../services/haptic_service.dart';
import '../../utils/date_format_utils.dart';
import '../buddy/need_icon.dart';
import '../common/bb_drag_handle.dart';
import '../common/bb_pill_chip.dart';
import '../common/bb_sheet_messenger.dart';
import '../common/mascot_image.dart';
import '../common/bb_bottom_sheet.dart';

/// Opens the „Eintragen" sheet for [day]: pick what to log, then its tracker
/// opens. [now] is the current moment; [suggested] is highlighted.
Future<void> showLogSheet(
  BuildContext context, {
  required DateTime day,
  required DateTime now,
  CareNeed? suggested,
}) {
  return showBbModalSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    // Its own messenger: a failed save's SnackBar shows above the scrim.
    builder: (_) => BbSheetMessenger.fitContent(
      child: LogSheet(day: day, now: now, suggested: suggested),
    ),
  );
}

class LogSheet extends ConsumerStatefulWidget {
  const LogSheet({
    super.key,
    required this.day,
    required this.now,
    this.suggested,
  });

  /// An option's button: `log_sheet_<need>`.
  static Key optionKey(CareNeed need) => ValueKey('log_sheet_${need.name}');

  /// The full-width „Notiz" row under the four options.
  static const noteOptionKey = ValueKey('log_sheet_note');

  /// The first row, while the chat is on: „Buddy erzählen".
  static const talkOptionKey = ValueKey('log_sheet_talk');

  /// The one-tap Alles-gut chip in the Bauchgefühl option (today only).
  static const allGoodChipKey = ValueKey('log_sheet_all_good');

  final DateTime day;
  final DateTime now;
  final CareNeed? suggested;

  /// Whether a sheet is on screen (counted while mounted).
  static bool get isOpen => _mounted > 0;
  static var _mounted = 0;

  @override
  ConsumerState<LogSheet> createState() => _LogSheetState();
}

class _LogSheetState extends ConsumerState<LogSheet> with EntryLogger {
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    LogSheet._mounted++;
  }

  @override
  void dispose() {
    LogSheet._mounted--;
    super.dispose();
  }

  /// „Alles gut" at the moment of the tap (the sheet may have been open a
  /// while since [LogSheet.now]); the sheet closes once it is saved (the
  /// undo SnackBar shows on the screen below).
  ///
  /// While it saves the chip spins, the options take no tap and the sheet
  /// stays (no back, no tap on the scrim): the undo SnackBar needs it until
  /// the save is done. It closes only while it is on top.
  Future<void> _allGood() async {
    if (_saving) return;
    HapticService.selection();
    // Taken now: the page's messenger for the undo SnackBar.
    _pageMessenger = BbSheetMessenger.pageOf(context);
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final logged = await logAllGood(buildTrackedAt(null), onRetry: _allGood);
    if (!mounted) return;
    setState(() => _saving = false);
    if (logged && ModalRoute.of(context)?.isCurrent == true) navigator.pop();
  }

  ScaffoldMessengerState? _pageMessenger;

  @override
  Widget build(BuildContext context) {
    final today = isSameDay(widget.day, widget.now);
    return PopScope(
      canPop: !_saving,
      // Saving, a drag on the sheet does not close it either: this takes
      // the drag from the sheet's own.
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: _saving ? (_) {} : null,
        child: _content(today),
      ),
    );
  }

  Widget _content(bool today) {
    return SingleChildScrollView(
      padding: AppConstants.paddingLg,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const BbDragHandle(),
          AppConstants.gap16,
          const Text(
            'Eintragen',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppTheme.fontSizeTitleLG,
              fontWeight: FontWeight.w700,
              color: AppTheme.foreground,
            ),
          ),
          AppConstants.gap4,
          Text(
            today
                ? 'Heute · ${formatTime(widget.now)}'
                : 'Für ${formatLogTargetDay(widget.day)}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppTheme.fontSizeBody,
              color: AppTheme.mutedForeground,
            ),
          ),
          AppConstants.gap20,
          if (ref.watch(buddyChatEnabledProvider)) ...[
            _TalkOption(
              key: LogSheet.talkOptionKey,
              onTap: _saving ? null : _openChat,
            ),
            AppConstants.gap12,
          ],
          // All four tiles equally tall, whatever the footer or text scale:
          // the intrinsic height of equally flexed rows is the tallest row's.
          IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _optionRow(CareNeed.food, CareNeed.drink, today),
                ),
                AppConstants.gap12,
                Expanded(
                  child: _optionRow(
                    CareNeed.gutFeeling,
                    CareNeed.toilet,
                    today,
                  ),
                ),
              ],
            ),
          ),
          AppConstants.gap12,
          _NoteOption(
            key: LogSheet.noteOptionKey,
            onTap: _saving ? null : () => _open(today, openNoteTracker),
          ),
        ],
      ),
    );
  }

  /// The undo SnackBar outlasts the sheet: on the page below.
  @override
  ScaffoldMessengerState pageMessenger() =>
      _pageMessenger ?? BbSheetMessenger.pageOf(context);

  Widget _optionRow(CareNeed left, CareNeed right, bool today) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _option(context, left, today),
      const SizedBox(width: AppConstants.spacing12),
      _option(context, right, today),
    ],
  );

  Widget _option(BuildContext context, CareNeed need, bool today) {
    return Expanded(
      child: _LogOption(
        key: LogSheet.optionKey(need),
        need: need,
        selected: need == widget.suggested,
        footer: need == CareNeed.gutFeeling && today
            ? _AllGoodChip(onTap: _allGood, saving: _saving)
            : null,
        onTap: _saving
            ? null
            : () => _open(
                today,
                (context, {at}) => openTracker(context, need, at: at),
              ),
      ),
    );
  }

  /// Closes the sheet, then opens the chat (pushed, so back returns to the
  /// page below with no sheet left over it).
  void _openChat() {
    HapticService.selection();
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.context.push(RoutePaths.buddyChatWith());
  }

  /// Closes the sheet and opens a tracker through [open], at the sheet's
  /// day (null from today: now).
  void _open(
    bool today,
    void Function(BuildContext context, {DateTime? at}) open,
  ) {
    HapticService.selection();
    final at = today ? null : buildTrackedAt(widget.day, now: widget.now);
    // Grab the root-level handles before the sheet's context is gone.
    final navigator = Navigator.of(context);
    navigator.pop();
    open(navigator.context, at: at);
  }
}

/// „Buddy erzählen": the full-width first row, the small Buddy with a
/// sub-line; opens the chat.
class _TalkOption extends StatelessWidget {
  const _TalkOption({super.key, required this.onTap});

  /// Null: takes no tap (a save from the sheet is running).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppConstants.radiusLg);
    return Semantics(
      button: true,
      label: 'Buddy erzählen, Einfach sagen, was war',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: AppTheme.primarySoft,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: const BorderSide(
            color: AppTheme.primary,
            width: AppConstants.borderWidthMd,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppConstants.logSheetRowHeight,
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppConstants.spacingMd,
                vertical: AppConstants.spacingSm,
              ),
              child: Row(
                children: [
                  MascotImage(
                    assetPath: AppConstants.mascotHappy,
                    width: AppConstants.discoverReliefBuddySize,
                    height: AppConstants.discoverReliefBuddySize,
                  ),
                  SizedBox(width: AppConstants.spacing12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Buddy erzählen',
                          style: TextStyle(
                            fontSize: AppTheme.fontSizeBody,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.foreground,
                          ),
                        ),
                        Text(
                          'Einfach sagen, was war',
                          style: TextStyle(
                            fontSize: AppTheme.fontSizeBody,
                            color: AppTheme.mutedForeground,
                          ),
                        ),
                      ],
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

/// „Notiz": a full-width row under the grid, styled like its options. A
/// note is no care need, so it is never the suggested one.
class _NoteOption extends StatelessWidget {
  const _NoteOption({super.key, required this.onTap});

  /// Null: takes no tap (a save from the sheet is running).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppConstants.radiusLg);
    return Semantics(
      button: true,
      child: Material(
        color: AppTheme.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: const BorderSide(
            color: AppTheme.border,
            width: AppConstants.borderWidthMd,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppConstants.logSheetRowHeight,
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppConstants.spacingMd,
                vertical: AppConstants.spacingSm,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      AppConstants.noteEntryIcon,
                      size: AppConstants.iconSizeLg,
                      color: AppTheme.noteEntry,
                    ),
                  ),
                  SizedBox(width: AppConstants.spacing12),
                  Flexible(
                    child: Text(
                      'Notiz',
                      style: TextStyle(
                        fontSize: AppTheme.fontSizeBody,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.foreground,
                      ),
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

class _LogOption extends StatelessWidget {
  const _LogOption({
    super.key,
    required this.need,
    required this.selected,
    required this.onTap,
    this.footer,
  });

  final CareNeed need;
  final bool selected;

  /// Null: takes no tap (a save from the sheet is running).
  final VoidCallback? onTap;

  /// Shown under the label, with its own tap.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppConstants.radiusLg);
    return Semantics(
      button: true,
      selected: selected,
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
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppConstants.logSheetOptionHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppConstants.spacingSm),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  NeedIcon(need, size: AppConstants.logSheetIconSize),
                  AppConstants.gap4,
                  Text(
                    need.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeBody,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.foreground,
                    ),
                  ),
                  if (footer != null) ...[AppConstants.gap8, footer!],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// „Alles gut": saves a Bauchgefühl at now with every symptom at 1.
class _AllGoodChip extends StatelessWidget {
  const _AllGoodChip({required this.onTap, required this.saving});

  final VoidCallback onTap;
  final bool saving;

  @override
  Widget build(BuildContext context) => BbPillChip(
    tapKey: LogSheet.allGoodChipKey,
    label: 'Alles gut',
    semanticLabel: 'Alles gut, Bauchgefühl jetzt eintragen',
    color: AppTheme.primary,
    bold: true,
    isLoading: saving,
    onTap: onTap,
  );
}
