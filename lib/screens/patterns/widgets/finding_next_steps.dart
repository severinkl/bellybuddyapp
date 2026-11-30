import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../models/tolerance_test.dart';
import '../../../providers/tolerance_test_provider.dart';
import '../../../router/route_names.dart';
import '../../../utils/ingredient_key.dart';
import '../../../widgets/common/bb_button.dart';

/// The words of a finding's next steps (spec §9).
abstract final class NextStepCopy {
  static const test = 'Testen';
  static const alternatives = 'Alternativen';

  /// Read by a screen reader: „Zwiebel testen".
  static String testLabel(String name) => '$name testen';

  /// Read by a screen reader: „Alternativen zu Zwiebel".
  static String alternativesLabel(String name) => 'Alternativen zu $name';
}

/// Where a „Fällt mir auf" finding leads (spec §9): [Testen] opens the
/// Verträglichkeits-Test's intro for [name] while a test may be offered
/// ([canOfferTestProvider]: Plus open, no test running, not restrictive);
/// [Alternativen] opens the Alternativen searched for [name].
class FindingNextSteps extends ConsumerWidget {
  const FindingNextSteps({super.key, required this.name});

  /// The finding's food, as the insights spell it.
  final String name;

  static Key testKey(String name) => Key('finding_test_$name');
  static Key alternativesKey(String name) => Key('finding_alternatives_$name');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canTest = ref.watch(canOfferTestProvider);
    return Wrap(
      spacing: AppConstants.spacingSm,
      runSpacing: AppConstants.spacingXs,
      children: [
        if (canTest)
          BbButton(
            tapKey: testKey(name),
            label: NextStepCopy.test,
            semanticLabel: NextStepCopy.testLabel(name),
            isOutlined: true,
            compact: true,
            onPressed: () => context.push(
              RoutePaths.toleranceTest,
              extra: TestSubject('ingredient', ingredientKey(name), name),
            ),
          ),
        BbButton(
          tapKey: alternativesKey(name),
          label: NextStepCopy.alternatives,
          semanticLabel: NextStepCopy.alternativesLabel(name),
          isOutlined: true,
          compact: true,
          onPressed: () =>
              context.push(RoutePaths.ingredientSuggestionsFor(name)),
        ),
      ],
    );
  }
}

/// Home's card's next steps: for a „Fällt mir auf" pick its
/// [FindingNextSteps]; none for any other pick or none.
Widget? homeNextSteps(InsightPick? pick) => switch (pick) {
  NoticedPick(:final noticed) => FindingNextSteps(name: noticed.name),
  _ => null,
};
