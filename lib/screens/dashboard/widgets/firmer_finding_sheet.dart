import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/constants.dart';
import '../../../providers/tolerance_test_provider.dart';
import '../../../services/insights/firmer_finding.dart';
import '../../../widgets/buddy/buddy_ask_sheet.dart';
import '../../../widgets/common/bb_button.dart';
import '../../patterns/widgets/finding_next_steps.dart';

/// What the user picked in [FirmerFindingSheet].
enum FirmerFindingChoice { open, test }

/// The Buddy's calm note that [finding] firmed up ([FirmerFindingSheet],
/// spec §9). „Ansehen" pops [FirmerFindingChoice.open], „Testen"
/// [FirmerFindingChoice.test]; dismissed: null.
Future<FirmerFindingChoice?> showFirmerFindingSheet(
  BuildContext context, {
  required FirmerFinding finding,
}) => showBuddySheet<FirmerFindingChoice>(
  context,
  builder: (_) => FirmerFindingSheet(finding: finding),
);

/// „Bei Zwiebel bin ich mir jetzt sicherer: Es war an 3 von 5 schweren
/// Tagen dabei." with „Ansehen" and, while a test may be offered
/// ([canOfferTestProvider]: the Muster open, no test running, not
/// restrictive; as the findings' next steps), „Testen". No celebration:
/// it's an observation, not a win.
class FirmerFindingSheet extends ConsumerWidget {
  const FirmerFindingSheet({super.key, required this.finding});

  final FirmerFinding finding;

  static const openKey = Key('firmer_finding_open');
  static const testKey = Key('firmer_finding_test');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canTest = ref.watch(canOfferTestProvider);
    return BuddyAskSheet(
      line: FirmerFindingCopy.line(finding),
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BbButton(
            tapKey: openKey,
            label: FirmerFindingCopy.open,
            onPressed: () => Navigator.pop(context, FirmerFindingChoice.open),
          ),
          if (canTest) ...[
            AppConstants.gap8,
            BbButton(
              tapKey: testKey,
              label: FirmerFindingCopy.test,
              semanticLabel: NextStepCopy.testLabel(finding.subject.name),
              isOutlined: true,
              onPressed: () => Navigator.pop(context, FirmerFindingChoice.test),
            ),
          ],
        ],
      ),
    );
  }
}
