import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../providers/learned_record_provider.dart';
import '../../../providers/patterns_access_provider.dart';
import '../../../providers/profile_provider.dart';
import '../../../providers/today_provider.dart';
import '../../../services/insights/insight_copy.dart';
import '../../../services/plus/plus_copy.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/plus_locked_card.dart';
import '../../registration/widgets/step_field_label.dart';
import 'avoid_list_section.dart';
import 'first_overview_card.dart';
import 'noticed_list.dart';
import 'your_tests_section.dart';

/// The Muster page while the Muster are locked ([patternsLockedProvider],
/// from journey day 14 without Belly Buddy Plus; variant B): Home's taste
/// ([learnedInsightPickProvider]) in full with its next steps, the other
/// „Fällt mir auf" items as blurred rows without their names, the calm Plus
/// card (in the lock's first week honest that everything was free until
/// now), then „Deine Tests" and „Meide ich gerade", which stay reachable.
class PatternsTaste extends ConsumerWidget {
  const PatternsTaste({super.key, required this.insights});

  final Insights insights;

  static const hiddenKey = Key('patterns_taste_hidden');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final taste = ref.watch(learnedInsightPickProvider) ?? insights.pick;
    final more = moreFindings(insights, taste);
    final since = ref.watch(patternsLockedSinceProvider).value;
    final today = ref.watch(todayProvider);
    final unlockedAt = ref.watch(
      profileProvider.select((p) => p.value?.patternsUnlockedAt),
    );
    // „Bis hier waren alle Muster frei" only for who had them free.
    final isNew =
        lockIsNew(since, today) && hadFreeMuster(unlockedAt, since ?? today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...switch (taste) {
          NoticedPick(:final noticed) => [
            const StepFieldLabel(InsightCopy.noticedTitle),
            AppConstants.gap8,
            NoticedList(noticed: [noticed]),
          ],
          GoodDaysPick(:final goodDays) => [
            const StepFieldLabel(InsightCopy.goodDaysTitle),
            AppConstants.gap8,
            BbCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    InsightCopy.goodDaysLine(goodDays),
                    style: AppTheme.bodyStyle,
                  ),
                  AppConstants.gap4,
                  Text(
                    InsightCopy.goodDaysSub(goodDays),
                    style: AppTheme.bodyMutedStyle,
                  ),
                ],
              ),
            ),
          ],
          // No calendar on this page.
          NothingYetPick() => [
            FirstOverviewCard(insights: insights, withDays: false),
          ],
        },
        if (more > 0) ...[
          AppConstants.gap16,
          StepFieldLabel(PlusCopy.hiddenFindings(more)),
          AppConstants.gap8,
          _HiddenRows(key: hiddenKey, count: more),
        ],
        AppConstants.gap24,
        PlusLockedCard(
          title: PlusCopy.tasteTitle,
          line: isNew ? PlusCopy.tasteNewLine : PlusCopy.tasteLine,
        ),
        const YourTestsSection(),
        const AvoidListSection(),
      ],
    );
  }
}

/// [count] blurred sample rows: what Plus holds, never the user's names.
class _HiddenRows extends StatelessWidget {
  const _HiddenRows({super.key, required this.count});

  final int count;

  /// Clearly fictional: a placeholder, not the user's data.
  static const _sample = Noticed(
    name: 'Beispiel-Zutat',
    hard: 3,
    hardDays: 4,
    good: 1,
    goodDays: 5,
  );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: PlusCopy.hiddenFindingsSemantics(count),
      child: ExcludeSemantics(
        child: BbCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppConstants.spacing12,
            children: [
              for (var i = 0; i < count; i++)
                Row(
                  children: [
                    const Icon(
                      Icons.lock_outline,
                      size: AppConstants.iconSizeXs,
                      color: AppTheme.mutedForeground,
                    ),
                    const SizedBox(width: AppConstants.spacingSm),
                    Expanded(
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: AppConstants.patternsPreviewBlur,
                          sigmaY: AppConstants.patternsPreviewBlur,
                        ),
                        child: Text(
                          InsightCopy.noticedRow(_sample),
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: AppTheme.bodyStyle,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
