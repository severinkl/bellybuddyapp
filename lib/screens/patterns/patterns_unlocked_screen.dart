import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/constants.dart';
import '../../models/insights.dart';
import '../../providers/insights_provider.dart';
import '../../providers/patterns_access_provider.dart';
import '../../router/navigation_extensions.dart';
import '../../router/route_names.dart';
import '../../services/insights/insight_copy.dart';
import '../../services/plus/plus_copy.dart';
import '../../widgets/buddy/buddy_actions.dart';
import '../../widgets/buddy/buddy_controller.dart';
import '../../widgets/buddy/buddy_pose.dart';
import '../../widgets/buddy/buddy_stage.dart';
import '../../widgets/common/bb_success_overlay.dart';

/// „Muster frei!": the full-screen celebration of day 7, pushed by the Buddy
/// when the patterns unlock. The button replaces it with the Muster page; a
/// tap elsewhere goes back (Home when nothing is below). Honest about what
/// is there: while nothing stands out yet ([NothingYetPick]) it celebrates
/// day 7 and the first overview, not Muster. While the Muster are locked
/// (the first patterns came after journey day 14) the line says one
/// observation is free ([PlusCopy.patternsUnlockedLine]); the Muster page
/// then shows it and offers Plus.
class PatternsUnlockedScreen extends ConsumerStatefulWidget {
  const PatternsUnlockedScreen({super.key});

  static const openKey = Key('patterns_unlocked_open');
  static const title = 'Muster frei!';
  static const line =
      '7 Tage und 3× Bauchgefühl: Ich hab mir deine Einträge angeschaut. '
      'Deine Muster-Seite ist jetzt frei.';

  /// Day 7 without a finding yet (W1).
  static const overviewTitle = 'Tag 7 geschafft!';
  static const overviewLine =
      '7 Tage und 3× Bauchgefühl: Deine erste Übersicht ist da. Was mir '
      'auffällt, zeig ich dir, sobald ich genug gute und schwere Tage '
      'vergleichen kann.';
  static const overviewOpen = 'Übersicht ansehen';

  @override
  ConsumerState<PatternsUnlockedScreen> createState() =>
      _PatternsUnlockedScreenState();
}

class _PatternsUnlockedScreenState
    extends ConsumerState<PatternsUnlockedScreen> {
  final _buddy = BuddyController(mood: BuddyMood.inLove);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Reduced motion: a still Buddy.
    if (!MediaQuery.disableAnimationsOf(context)) {
      _buddy.play(BuddyAction.celebrate);
    }
  }

  @override
  void dispose() {
    _buddy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(patternsLockedProvider);
    // Unknown (loading): as with a finding, the page then shows what is.
    final overview = ref.watch(
      insightsProvider.select((s) => s.value?.pick is NothingYetPick),
    );
    final String sub;
    if (locked) {
      sub = overview
          ? PlusCopy.overviewUnlockedLine
          : PlusCopy.patternsUnlockedLine;
    } else {
      sub = overview
          ? PatternsUnlockedScreen.overviewLine
          : PatternsUnlockedScreen.line;
    }
    return Scaffold(
      body: BbSuccessOverlay(
        message: overview
            ? PatternsUnlockedScreen.overviewTitle
            : PatternsUnlockedScreen.title,
        subMessage: sub,
        illustration: ConstrainedBox(
          constraints: const BoxConstraints(
            maxHeight: AppConstants.patternsUnlockedBuddyHeight,
          ),
          child: BuddyStage(controller: _buddy, bubbleHeight: 0),
        ),
        actions: [
          // The overlay's own pill, like the other celebrations: a button of
          // the page's green inside it read as a thick pale ring.
          BbPillAction(
            key: PatternsUnlockedScreen.openKey,
            onTap: () => context.pushReplacement(RoutePaths.patterns),
            child: Text(
              overview
                  ? PatternsUnlockedScreen.overviewOpen
                  : InsightCopy.openPatterns,
              textAlign: TextAlign.center,
            ),
          ),
        ],
        // Back, or Home when nothing is below (a deep link, restored
        // state).
        onDismissed: context.popOrGoDashboard,
      ),
    );
  }
}
