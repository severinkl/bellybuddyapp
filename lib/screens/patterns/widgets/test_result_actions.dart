import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/avoided_food.dart';
import '../../../models/tolerance_test.dart';
import '../../../providers/avoided_foods_provider.dart';
import '../../../router/route_names.dart';
import '../../../services/insights/test_copy.dart';
import '../../../utils/error_copy.dart';
import '../../../widgets/common/bb_button.dart';

/// What a finished test's result offers (spec §9), under its text:
/// - `worse` / `slightlyWorse`: „Erstmal meiden" / „Nicht meiden" (only
///   while the avoid list is open, [avoidListAvailableProvider], and the
///   subject is not on it yet), then the links „Alternativen zu …" and
///   „Rezepte ohne …";
/// - `unclear`: „Nochmal testen" only (once completed and [canOffer]);
/// - `better` / `noDifference`: nothing.
///
/// „Erstmal meiden" is the user's choice: it adds the subject with
/// `source: test` and the test's id, then says what follows. „Nicht
/// meiden" only hides the buttons on this visit (nothing is stored).
class TestResultActions extends ConsumerStatefulWidget {
  const TestResultActions({
    super.key,
    required this.test,
    required this.result,
    required this.canOffer,
  });

  final ToleranceTestView test;
  final TestResult result;
  final bool canOffer;

  static const retestKey = Key('tolerance_test_retest');
  static const avoidKey = Key('tolerance_test_avoid');
  static const dontAvoidKey = Key('tolerance_test_dont_avoid');
  static const alternativesKey = Key('tolerance_test_alternatives');
  static const recipesKey = Key('tolerance_test_recipes');

  @override
  ConsumerState<TestResultActions> createState() => _TestResultActionsState();
}

class _TestResultActionsState extends ConsumerState<TestResultActions> {
  /// „Nicht meiden" tapped on this visit.
  bool _declined = false;

  /// „Erstmal meiden" stored on this visit.
  bool _avoided = false;

  /// „Erstmal meiden" is being stored: the button shows it is busy (the
  /// list already holds the subject optimistically).
  bool _busy = false;

  TestSubject get _subject => widget.test.subject;

  Future<void> _avoid() async {
    // Also the snack's retry, which may come after leaving the page.
    if (!mounted || _busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final ok = await ref
        .read(avoidedFoodsProvider.notifier)
        .avoid(_subject, source: AvoidSource.test, testId: widget.test.id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _avoided = ok;
    });
    // Shown only while the list is open: the buttons are gated on it.
    if (!ok && ref.read(avoidListAvailableProvider)) {
      showErrorSnackOn(messenger, ErrorCopy.generic, onRetry: _avoid);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _subject;
    final outcome = widget.result.outcome;
    if (outcome == TestOutcome.unclear) {
      // Only once completed: an active test past its end blocks a start.
      if (widget.test.status != 'completed' || !widget.canOffer) {
        return const SizedBox.shrink();
      }
      return BbButton(
        tapKey: TestResultActions.retestKey,
        label: TestCopy.retest,
        isOutlined: true,
        onPressed: () =>
            context.pushReplacement(RoutePaths.toleranceTest, extra: s),
      );
    }
    if (outcome != TestOutcome.worse && outcome != TestOutcome.slightlyWorse) {
      return const SizedBox.shrink();
    }
    final available = ref.watch(avoidListAvailableProvider);
    final list = ref.watch(avoidedFoodsProvider);
    final loaded = avoidListLoaded(list);
    final listed =
        loaded && (list.value?.any((f) => f.subject.sameAs(s)) ?? false);
    // „Okay, ich markiere …" only while it is still on the list (removed
    // meanwhile, e.g. in Profil: the buttons come back).
    final avoided = _avoided && listed;
    // Until the list has loaded the buttons wait (no offer for a subject
    // avoided already); a failed load offers them (avoid loads it again,
    // and the server ignores a duplicate).
    final offer =
        available &&
        (loaded || (list.hasError && !list.isLoading)) &&
        (!listed || _busy) &&
        !_declined &&
        !avoided;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppConstants.spacing12,
      children: [
        if (offer)
          Row(
            spacing: AppConstants.spacingSm,
            children: [
              Expanded(
                child: BbButton(
                  tapKey: TestResultActions.avoidKey,
                  label: TestCopy.avoidAction,
                  isLoading: _busy,
                  onPressed: _avoid,
                ),
              ),
              Expanded(
                child: BbButton(
                  tapKey: TestResultActions.dontAvoidKey,
                  label: TestCopy.dontAvoidAction,
                  isOutlined: true,
                  onPressed: _busy
                      ? null
                      : () => setState(() => _declined = true),
                ),
              ),
            ],
          ),
        if (available && avoided)
          Semantics(
            liveRegion: true,
            child: Text(TestCopy.avoided(s), style: AppTheme.bodyStyle),
          ),
        Wrap(
          spacing: AppConstants.spacingSm,
          children: [
            _Link(
              tapKey: TestResultActions.alternativesKey,
              label: TestCopy.alternativesLink(s),
              // A group's name matches no ingredient: the whole list.
              onTap: () => context.push(
                s.kind == 'ingredient'
                    ? RoutePaths.ingredientSuggestionsFor(s.name)
                    : RoutePaths.ingredientSuggestions,
              ),
            ),
            _Link(
              tapKey: TestResultActions.recipesKey,
              label: TestCopy.recipesLink(s),
              // Over the shell; back returns to the result.
              onTap: () => context.push(
                RoutePaths.collectionWithout(
                  kind: s.kind,
                  key: s.key,
                  name: s.name,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Link extends StatelessWidget {
  const _Link({required this.tapKey, required this.label, required this.onTap});

  final Key tapKey;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    key: tapKey,
    onPressed: onTap,
    style: TextButton.styleFrom(
      minimumSize: AppConstants.minTapSize,
      padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingSm),
    ),
    child: Text(label),
  );
}
