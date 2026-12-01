import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../router/route_names.dart';
import '../../../services/insights/insight_copy.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/countdown_boxes.dart';
import '../../registration/widgets/step_field_label.dart';
import 'journey_dots.dart';

/// Home's card on what the Buddy learns about the user's gut; a tap opens
/// the Muster page (once: a double tap doesn't push it twice).
///
/// - Locked, for a user on the first-patterns [journey]: the Buddy's line,
///   the 7 [JourneyDots] and the day and Bauchgefühl counters, then the
///   [journeyReward] below them, as its own button.
/// - Locked, otherwise: „Muster in N Tagen", how much is left until the
///   first patterns, and the countdown boxes (one per day). Hidden while
///   [journey] is still undecided (null).
/// - Unlocked, the insights' [Insights.pick]: the top „Fällt mir auf" item,
///   else what was often there on good days, else nothing yet; each with
///   „kein Befund". While the Muster are locked this pick is the free taste,
///   with [more] under it.
///
/// Shows only [AsyncData]: while loading, after a failure, and while the
/// next user's insights load (the state then still holds the previous
/// user's value) the card is hidden.
class InsightCard extends StatelessWidget {
  const InsightCard({
    super.key,
    required this.insights,
    this.journey,
    this.journeyReward,
    this.pick,
    this.nextSteps,
    this.more,
  });

  static const cardKey = Key('insight_card');

  final AsyncValue<Insights> insights;

  /// Whether this user sees the journey while locked; null: undecided.
  final bool? journey;

  /// The journey's reward line: below the counters, its own button (a tap
  /// on it doesn't open Muster), reaching the card's edges with its own
  /// padding.
  final Widget? journeyReward;

  /// The unlocked card's pick with what was learned; null: [Insights.pick].
  final InsightPick? pick;

  /// Under an unlocked card, outside „Muster ansehen": where its finding
  /// leads ([Testen] [Alternativen]); none when null.
  final Widget? nextSteps;

  /// Under an unlocked card's [nextSteps] while the Muster are locked: what
  /// Belly Buddy Plus holds beside it („+ 2 weitere …").
  final Widget? more;

  static const _padding = EdgeInsets.fromLTRB(
    AppConstants.spacingMd,
    AppConstants.spacing14,
    AppConstants.spacingMd,
    AppConstants.spacingMd,
  );

  static const _stepsPadding = EdgeInsets.fromLTRB(
    AppConstants.spacingMd,
    0,
    AppConstants.spacingMd,
    AppConstants.spacingMd,
  );

  @override
  Widget build(BuildContext context) {
    final value = switch (insights) {
      AsyncData(:final value) => value,
      _ => null,
    };
    if (value == null || (!value.unlocked && journey == null)) {
      return const SizedBox.shrink();
    }
    void open() {
      final router = GoRouter.of(context);
      // Already on top: the second tap of a double tap, both before the
      // next frame (e.g. a slow one), so before the page covered the card.
      if (router.state.uri.path == RoutePaths.patterns) return;
      router.push(RoutePaths.patterns);
    }

    // „Muster ansehen", as one button with what it holds.
    Widget patternsButton(Widget child) => MergeSemantics(
      child: Semantics(
        button: true,
        label: InsightCopy.openPatterns,
        onTap: open,
        child: child,
      ),
    );

    // [content], padded, tapped like the button above, which speaks for it.
    Widget tappable(Widget content, BorderRadius radius) => InkWell(
      onTap: open,
      excludeFromSemantics: true,
      borderRadius: radius,
      child: Padding(padding: _padding, child: content),
    );

    Widget card(Widget child) => BbCard(
      key: cardKey,
      color: AppTheme.beige,
      showBorder: false,
      radius: AppConstants.radiusRound,
      padding: EdgeInsets.zero,
      child: child,
    );

    const round = BorderRadius.all(Radius.circular(AppConstants.radiusRound));
    if (value.unlocked || journey != true) {
      // Unlocked, its next steps below it, outside „Muster ansehen".
      final steps = value.unlocked ? nextSteps : null;
      final plus = value.unlocked ? more : null;
      return card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            patternsButton(
              tappable(
                value.unlocked ? _Unlocked(pick ?? value.pick) : _Locked(value),
                steps == null && plus == null
                    ? round
                    : const BorderRadius.vertical(
                        top: Radius.circular(AppConstants.radiusRound),
                      ),
              ),
            ),
            if (steps != null) Padding(padding: _stepsPadding, child: steps),
            ?plus,
          ],
        ),
      );
    }
    final reward = journeyReward;
    return card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          patternsButton(
            tappable(
              _Journey(value),
              reward == null
                  ? round
                  : const BorderRadius.vertical(
                      top: Radius.circular(AppConstants.radiusRound),
                    ),
            ),
          ),
          // Its own button, outside „Muster ansehen".
          ?reward,
        ],
      ),
    );
  }
}

/// The header with the link to the Muster page, the Buddy's [line], then
/// [below] it.
class _Content extends StatelessWidget {
  const _Content({
    required this.title,
    required this.line,
    required this.below,
    this.locked = false,
  });

  final String title;
  final String line;
  final List<Widget> below;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (locked) ...[
              const Icon(
                Icons.lock_outline,
                size: AppConstants.iconSizeXs,
                color: AppTheme.mutedForeground,
              ),
              const SizedBox(width: AppConstants.spacing6),
            ],
            Expanded(
              child: Text(
                title.toUpperCase(),
                semanticsLabel: title,
                style: StepFieldLabel.style,
              ),
            ),
            const SizedBox(width: AppConstants.spacingSm),
            // The card's button label („Muster ansehen") says it.
            ExcludeSemantics(
              child: Text(
                InsightCopy.patternsLink.toUpperCase(),
                style: StepFieldLabel.style,
              ),
            ),
          ],
        ),
        AppConstants.gap8,
        Text(
          line,
          style: const TextStyle(
            fontSize: AppTheme.fontSizeSubtitleLG,
            fontWeight: FontWeight.w700,
            height: AppTheme.lineHeightSnug,
            color: AppTheme.foreground,
          ),
        ),
        ...below,
      ],
    );
  }
}

/// How much is left until the first patterns, over the countdown boxes.
class _Locked extends StatelessWidget {
  const _Locked(this.insights);

  final Insights insights;

  @override
  Widget build(BuildContext context) {
    return _Content(
      title: InsightCopy.teaserTitle(insights.progress),
      line: InsightCopy.lockedLine(
        insights.progress,
        loggedToday: insights.loggedToday,
      ),
      locked: true,
      below: [
        AppConstants.gap12,
        CountdownBoxes(
          ticked: insights.progress.activeDays,
          todayIndex: countdownTodayIndex(
            insights.progress,
            loggedToday: insights.loggedToday,
          ),
          boxSize: AppConstants.countdownBoxSizeCompact,
        ),
      ],
    );
  }
}

/// The first 7 days: the Buddy's line, the dots, the counters.
class _Journey extends StatelessWidget {
  const _Journey(this.insights);

  final Insights insights;

  static const _counterStyle = TextStyle(
    fontSize: AppTheme.fontSizeCaptionLG,
    height: AppTheme.lineHeightSnug,
    color: AppTheme.mutedForeground,
  );

  Widget _counter(List<CopySpan> spans) => Text.rich(
    TextSpan(
      style: _counterStyle,
      children: [
        for (final (text, strong) in spans)
          TextSpan(
            text: text,
            style: strong ? const TextStyle(fontWeight: FontWeight.w600) : null,
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final progress = insights.progress;
    return _Content(
      title: InsightCopy.teaserTitle(progress),
      line: InsightCopy.journeyLine(
        progress,
        loggedToday: insights.loggedToday,
      ),
      locked: true,
      below: [
        AppConstants.gap12,
        JourneyDots(days: insights.journey),
        AppConstants.gap8,
        Wrap(
          spacing: AppConstants.spacingMd,
          runSpacing: AppConstants.spacingXs,
          children: [
            _counter(InsightCopy.journeyDaysSpans(progress)),
            _counter(InsightCopy.journeyGutFeelingsSpans(progress)),
          ],
        ),
      ],
    );
  }
}

/// The Home [pick], its counts and „kein Befund".
class _Unlocked extends StatelessWidget {
  const _Unlocked(this.pick);

  final InsightPick pick;

  static const _metaStyle = TextStyle(
    fontSize: AppTheme.fontSizeCaptionLG,
    height: AppTheme.lineHeightSnug,
    color: AppTheme.mutedForeground,
  );

  @override
  Widget build(BuildContext context) {
    final (title, line, counts) = switch (pick) {
      NoticedPick(:final noticed) => (
        InsightCopy.noticedTitle,
        InsightCopy.noticedHeadline(noticed),
        InsightCopy.noticedGood(noticed),
      ),
      GoodDaysPick(:final goodDays) => (
        InsightCopy.goodDaysTitle,
        InsightCopy.goodDaysLine(goodDays),
        InsightCopy.goodDaysSub(goodDays),
      ),
      NothingYetPick() => (
        InsightCopy.learningTitle,
        InsightCopy.nothingYet,
        null,
      ),
    };
    return _Content(
      title: title,
      line: line,
      below: [
        AppConstants.gap8,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (counts == null)
              const Spacer()
            else
              Expanded(child: Text(counts, style: _metaStyle)),
            const SizedBox(width: AppConstants.spacing10),
            Text(
              InsightCopy.noFinding,
              style: _metaStyle.copyWith(
                fontWeight: FontWeight.w600,
                color: AppTheme.foreground,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
