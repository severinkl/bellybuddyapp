// ignore_for_file: invalid_use_of_internal_member
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:belly_buddy/models/ranked_replacement.dart';
import 'package:belly_buddy/models/alternative_choice.dart';
import 'package:belly_buddy/models/ingredient_suggestion_group.dart';
import 'package:belly_buddy/models/replacement_ingredient.dart';
import 'package:belly_buddy/services/alternative_choice_service.dart';
import 'package:belly_buddy/services/daily_review/daily_review_copy.dart';
import 'package:belly_buddy/utils/gut_feeling_rating.dart';
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/buddy_state.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/screens/dashboard/dashboard_screen.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/screens/dashboard/widgets/test_day_card.dart';
import 'package:belly_buddy/providers/test_day_provider.dart';
import 'package:belly_buddy/services/insights/test_day.dart';
import 'package:belly_buddy/screens/dashboard/widgets/buddy_hero.dart';
import 'package:belly_buddy/screens/dashboard/widgets/care_ring.dart';
import 'package:belly_buddy/screens/dashboard/widgets/daily_review_card.dart';
import 'package:belly_buddy/screens/dashboard/widgets/insight_card.dart';
import 'package:belly_buddy/screens/dashboard/widgets/notification_opt_in_sheet.dart';
import 'package:belly_buddy/screens/dashboard/widgets/journey_dots.dart';
import 'package:belly_buddy/screens/dashboard/widgets/journey_reward_line.dart';
import 'package:belly_buddy/screens/dashboard/widgets/journey_day_sheet.dart';
import 'package:belly_buddy/screens/dashboard/widgets/journey_reward_list_sheet.dart';
import 'package:belly_buddy/screens/dashboard/widgets/tutorial/dashboard_tutorial_overlay.dart';
import 'package:belly_buddy/screens/dashboard/widgets/tutorial/dashboard_tutorial_steps.dart';
import 'package:belly_buddy/screens/dashboard/widgets/tutorial/spotlight_painter.dart';
import 'package:belly_buddy/screens/dashboard/widgets/tutorial/tutorial_keys.dart';
import 'package:belly_buddy/screens/dashboard/widgets/tutorial/tutorial_step.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/screens/dashboard/widgets/buddy_talk_pill.dart';
import 'package:belly_buddy/providers/buddy_events_provider.dart';
import 'package:belly_buddy/providers/buddy_offers_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/buddy_welcome_provider.dart';
import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/providers/alternative_choices_provider.dart';
import 'package:belly_buddy/providers/daily_review_provider.dart';
import 'package:belly_buddy/providers/ingredient_suggestion_provider.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/repositories/recommendation_repository.dart';
import 'package:belly_buddy/screens/dashboard/widgets/tips_row.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/journey_provider.dart';
import 'package:belly_buddy/providers/journey_rewards_provider.dart';
import 'package:belly_buddy/providers/tutorial_provider.dart';
import 'package:belly_buddy/providers/tried_follow_up_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/profile_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/screens/recommendations/recommendations_screen.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/services/journey/journey_copy.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/services/buddy/buddy_copy.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/services/buddy/daily_care.dart';
import 'package:belly_buddy/services/daily_review/daily_review_rules.dart';
import 'package:belly_buddy/widgets/buddy/buddy.dart';
import 'package:belly_buddy/widgets/buddy/need_meter.dart';
import 'package:belly_buddy/widgets/buddy/streak_badge.dart';
import 'package:belly_buddy/widgets/buddy/streak_week_row.dart';

import 'package:belly_buddy/screens/patterns/widgets/finding_next_steps.dart';

import '../../helpers/app_lifecycle.dart';
import '../../helpers/app_host.dart';
import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/logs.dart';
import '../../helpers/purchases_fakes.dart';
import '../../helpers/riverpod_helpers.dart';
import '../../helpers/widget_tester_helpers.dart';

/// The app's clock in the insight-card tests, pinned: their entries
/// ([insightSourceFor]) lie before it, in the insights' window on any date.
final _insightsNow = DateTime(2026, 11, 23, 14);

/// The signed-in user's id, switchable (sign-in as another user).
final _user = SwitchableUserId();

List<Override> _overrides({
  FakeBuddyRepository? buddyRepo,
  FakeEntryRepository? entryRepo,
  FakeProfileRepository? profileRepo,
  FakeRecommendationRepository? recommendationRepo,
  FakeIngredientRepository? ingredientRepo,
  UserProfile? profile,
  bool switchableUser = false,
}) => [
  recommendationRepositoryProvider.overrideWithValue(
    recommendationRepo ?? FakeRecommendationRepository(),
  ),
  profileRepositoryProvider.overrideWithValue(
    profileRepo ??
        (profile == null
            ? FakeProfileRepository()
            : (FakeProfileRepository()..seedProfile(profile))),
  ),
  entryRepositoryProvider.overrideWithValue(entryRepo ?? FakeEntryRepository()),
  ingredientRepositoryProvider.overrideWithValue(
    ingredientRepo ?? FakeIngredientRepository(),
  ),
  buddyRepositoryProvider.overrideWithValue(buddyRepo ?? FakeBuddyRepository()),
  if (switchableUser)
    _user.override
  else
    currentUserIdProvider.overrideWithValue(testUserId),
  isAuthenticatedProvider.overrideWithValue(true),
];

/// A Buddy (onboarded) serving [status]; records what the hero marks shown.
/// A refresh keeps the status.
class _RecordingBuddy extends FakeBuddyNotifier {
  _RecordingBuddy(BuddyStatus status) : super(() => status);

  /// Every announcement the hero marked shown, in order.
  final List<BuddyAnnouncement> shown = [];

  @override
  Future<void> refresh() async {}

  @override
  Future<void> markAnnouncementsShown(
    List<BuddyAnnouncement> announcements, {
    Map<BuddyAnnouncement, String> keys = const {},
  }) {
    shown.addAll(announcements);
    return super.markAnnouncementsShown(announcements, keys: keys);
  }
}

/// An onboarded Buddy's status.
BuddyStatus _onboardedStatus({
  int streak = 4,
  int? goal,
  bool todayCounted = false,
  List<BuddyAnnouncement> announcements = const [],
}) => buddyStatus(
  streak: streak,
  goal: goal,
  todayCounted: todayCounted,
  announcements: announcements,
  onboardingCompletedAt: DateTime(2026, 11, 1),
);

/// A Buddy whose onboarding is done, so the onboarding gate stays off.
FakeBuddyRepository _onboardedBuddy() => FakeBuddyRepository()
  ..store[testUserId] = BuddyState(
    userId: testUserId,
    onboardingCompletedAt: DateTime(2026, 11, 1),
  );

/// Lets the dashboard load and run its first-run prompts.
Future<void> _settleFirstRun(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Home and a stand-in Ich as tabs of an indexed-stack shell, as in the
/// app: a tab is built on its first visit and kept from then on.
Future<(ProviderContainer, GoRouter)> _pumpTabs(
  WidgetTester tester, {
  required FakeProfileRepository profileRepo,
  required String initialLocation,
  FakeEntryRepository? entryRepo,
  List<Override> extra = const [],
}) async {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => shell,
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.dashboard,
                builder: (_, _) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.me,
                builder: (_, _) => const Scaffold(body: Text('Ich')),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer.test(
    overrides: [
      ..._overrides(
        profileRepo: profileRepo,
        buddyRepo: _onboardedBuddy(),
        entryRepo: entryRepo,
      ),
      ...extra,
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  return (container, router);
}

Future<void> _go(WidgetTester tester, GoRouter router, String path) async {
  router.go(path);
  await tester.pumpAndSettle();
}

/// Essen's level at [now] after a meal at [meal] (its math is
/// care_meters_test's).
double _foodAfter(DateTime meal, DateTime now) =>
    CareMeters.at(CareLog(lastMealAt: meal), now).food;

/// A step's copy with its bold parts in `**`.
String _markedCopy(TutorialStep step) => step.richText.map((span) {
  final text = span.toPlainText();
  final bold = (span as TextSpan).style?.fontWeight == FontWeight.w700;
  return bold ? '**$text**' : text;
}).join();

const _tourSkip = 'Überspringen';
const _welcomeModalTitle = 'Willkommen bei Belly Buddy!';
const _optInTitle = NotificationOptInSheet.title;

/// Home in the app: the real router and shell under [AppTestHost], whose
/// root keeps the tips loaded (its sign-in load brings [tips]'s sets).
/// [profiles] holds the user's profile (default: [testUserProfile]).
Future<ProviderContainer> _pumpHome(
  WidgetTester tester, {
  FakeRecommendationRepository? tips,
  FakeProfileRepository? profiles,
  List<Override> extra = const [],
}) async {
  final container = ProviderContainer.test(
    overrides: [
      ...baseOverrides(tips: tips, profiles: profiles),
      ...extra,
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const AppTestHost()),
  );
  await _settleFirstRun(tester);
  return container;
}

/// Lets the Buddy's first cue play: he waves, then his opt-in sheet opens.
Future<void> _untilOptIn(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The rect the tour's spotlight cuts out.
Rect _spotlight(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<SpotlightPainter>()
    .single
    .targetRect;

/// A tip set that nobody opened yet.
FakeRecommendationRepository _unseenTips() => FakeRecommendationRepository(
  sets: [testRecommendation(createdAt: DateTime(2026, 11, 16))],
);

void main() {
  // No opt-in dialog over Home and no Buddy announcement flags set; a test
  // that needs other prefs sets its own.
  setUp(
    () => SharedPreferences.setMockInitialValues({
      AppConstants.keyNotificationModalShown: true,
    }),
  );

  group('variant B (Review Focus 4)', () {
    final three = unlockedInsights(
      noticed: [
        noticedItem('Zwiebel'),
        noticedItem('Knoblauch'),
        noticedItem('Lauch'),
      ],
    );
    const more = '+ 2 weitere mit Belly Buddy Plus ›';

    testWidgets('Muster locked: exactly the first item with its next steps '
        'and „+ 2 weitere mit Belly Buddy Plus"', (tester) async {
      await _pumpHome(
        tester,
        extra: [insightsProviderSeededWith(three), ...patternsLockedOverrides],
      );
      final card = find.byKey(InsightCard.cardKey, skipOffstage: false);
      Finder inCard(Finder f) =>
          find.descendant(of: card, matching: f, skipOffstage: false);
      expect(
        inCard(find.text('Zwiebel war an 4 von 5 schweren Tagen dabei.')),
        findsOneWidget,
      );
      expect(inCard(find.textContaining('Knoblauch')), findsNothing);
      expect(inCard(find.textContaining('Lauch')), findsNothing);
      expect(
        inCard(find.byKey(FindingNextSteps.alternativesKey('Zwiebel'))),
        findsOneWidget,
      );
      expect(inCard(find.text(more)), findsOneWidget);
    });

    for (final (name, plus) in [
      ('paywall off', plusSwitchOffOverrides),
      ('with Plus', plusOpenOverrides),
      ('Plus locked before journey day 14', plusLockedAtDay(13)),
    ]) {
      testWidgets('$name: no Plus line', (tester) async {
        await _pumpHome(
          tester,
          extra: [insightsProviderSeededWith(three), ...plus],
        );
        expect(find.text(more, skipOffstage: false), findsNothing);
        expect(
          find.text(
            'Zwiebel war an 4 von 5 schweren Tagen dabei.',
            skipOffstage: false,
          ),
          findsOneWidget,
        );
      });
    }
  });

  group('DashboardScreen Neue Tipps row', () {
    testWidgets('an unseen tip set shows the row under the insight card', (
      tester,
    ) async {
      await _pumpHome(tester, tips: _unseenTips());

      expect(find.byKey(TipsRow.rowKey), findsOneWidget);
      expect(find.text('✨ Neue Tipps · Woche 47 · 1 Tipp'), findsOneWidget);
      expect(
        tester.getRect(find.byKey(TipsRow.rowKey)).top,
        greaterThanOrEqualTo(
          tester.getRect(find.byKey(InsightCard.cardKey)).bottom,
        ),
      );
    });

    testWidgets('tapping it opens the Tipps', (tester) async {
      // Tall and wide: the row clear of the bar, the Tipps laid out for the
      // width of a real font.
      tester.view
        ..physicalSize = const Size(800, 1200)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = await _pumpHome(tester, tips: _unseenTips());

      await tester.tap(find.byKey(TipsRow.rowKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        container
            .read(routerProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        RoutePaths.recommendations,
      );
      expect(find.byType(RecommendationsScreen), findsOneWidget);
    });

    testWidgets('no row when every set is seen', (tester) async {
      await _pumpHome(tester);

      expect(find.byKey(TipsRow.rowKey, skipOffstage: false), findsNothing);
    });

    testWidgets('pull-to-refresh brings tips that came since', (tester) async {
      final repo = FakeRecommendationRepository();
      await _pumpHome(tester, tips: repo);
      expect(find.byKey(TipsRow.rowKey, skipOffstage: false), findsNothing);

      repo.sets = [testRecommendation(createdAt: DateTime(2026, 11, 16))];
      await tester.fling(
        find.byType(RefreshIndicator),
        const Offset(0, 400),
        1000,
      );
      await _settleFirstRun(tester);

      expect(find.byKey(TipsRow.rowKey), findsOneWidget);
    });

    testWidgets('fits 375×667 at text scale 1.3 with the row', (tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpHome(tester, tips: _unseenTips());

      expect(find.byKey(TipsRow.rowKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Buddy talk pill', () {
    testWidgets('sits under the Buddy above the next action; 375×667 at 1.3', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpHome(
        tester,
        extra: [buddyChatEnabledProvider.overrideWithValue(true)],
      );

      final buddy = tester.getRect(find.byType(AnimatedBuddy));
      final pill = tester.getRect(find.byKey(BuddyTalkPill.pillKey));
      final action = tester.getRect(find.byKey(BuddyHero.actionKey));
      expect(pill.top, greaterThanOrEqualTo(buddy.bottom));
      expect(pill.bottom, lessThanOrEqualTo(action.top));
      expect(tester.takeException(), isNull);
    });

    testWidgets('is not on Home while the chat switch is off', (tester) async {
      await _pumpHome(tester);
      expect(find.byKey(BuddyTalkPill.pillKey), findsNothing);
    });
  });

  group('DashboardScreen', () {
    testWidgets('Home names its route „Home" and has a heading', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final home = find.semantics.byLabel('Home');
      expect(home, findsOne);
      expect(
        home.evaluate().single.getSemanticsData(),
        isSemantics(label: 'Home', isHeader: true, namesRoute: true),
      );
      handle.dispose();
    });

    testWidgets('the opt-in sheet\'s ✕ is „Schließen", 48 × 48', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(
          profile: testUserProfile(),
          buddyRepo: _onboardedBuddy(),
        ),
      );
      await _settleFirstRun(tester);
      await _untilOptIn(tester);
      expect(find.text(_optInTitle), findsOneWidget);

      // The ✕, not the sheet's barrier (which dismisses).
      final node = find.semantics
          .byLabel('Schließen')
          .evaluate()
          .where(
            (n) => !n.getSemanticsData().hasAction(SemanticsAction.dismiss),
          )
          .single;
      expect(
        node.getSemanticsData(),
        isSemantics(isButton: true, hasTapAction: true),
      );
      expect(node.rect.size, const Size(48, 48));
      handle.dispose();
    });

    testWidgets('renders the care ring with all four needs', (tester) async {
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CareRing), findsOneWidget);
      for (final label in ['Essen', 'Trinken', 'Bauchgefühl', 'Klo']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
    });

    testWidgets('Home shows chip, ring, one button and the insight card, '
        'nothing else', (tester) async {
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Für dich erstellt', skipOffstage: false), findsNothing);
      expect(find.text('Heute', skipOffstage: false), findsNothing);
      expect(find.byIcon(Icons.settings, skipOffstage: false), findsNothing);
      expect(
        find.byIcon(Icons.feedback_outlined, skipOffstage: false),
        findsNothing,
      );
      expect(find.byType(StreakWeekRow, skipOffstage: false), findsNothing);

      expect(find.byType(BuddyHero), findsOneWidget);
      expect(find.byType(AnimatedBuddy), findsOneWidget);
      expect(find.byKey(BuddyHero.actionKey), findsOneWidget);
      expect(
        find.byKey(InsightCard.cardKey, skipOffstage: false),
        findsOneWidget,
      );
      // New user without a buddy_state row: the badge still shows the
      // streak, in the ring.
      expect(
        find.descendant(
          of: find.byType(CareRing),
          matching: find.byType(StreakBadge),
        ),
        findsOneWidget,
      );

      // Top to bottom: the hero (band, ring, button), then the card.
      final hero = tester.getRect(find.byType(BuddyHero));
      expect(
        tester.getRect(find.byType(CareRing)).top - hero.top,
        AppConstants.homeHeadroom,
      );
      expect(
        tester.getRect(find.byKey(BuddyHero.actionKey)).top,
        greaterThan(tester.getRect(find.byType(CareRing)).bottom),
      );
      expect(
        tester.getRect(find.byKey(InsightCard.cardKey)).top,
        greaterThan(hero.bottom),
      );
    });

    testWidgets('Home: the card sits between the Buddy and the insight '
        'card', (tester) async {
      final review = DailyReview(
        day: ReviewDay(DateTime(2026, 11, 27), yesterday: false),
        meals: 2,
        lastGut: null,
        alternative: null,
        alternativeLocked: false,
        extras: const [],
      );
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(),
          dailyReviewProvider.overrideWithValue(review),
          dailyReviewUpsellRouteProvider.overrideWithValue(null),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));

      final card = tester.getRect(find.byKey(DailyReviewCard.cardKey));
      expect(
        card.top,
        greaterThan(tester.getRect(find.byType(BuddyHero)).bottom),
      );
      expect(
        tester.getRect(find.byKey(InsightCard.cardKey)).top,
        card.bottom + AppConstants.spacingMd,
      );
    });

    testWidgets('a running test: its card under the Buddy, above the '
        'review', (tester) async {
      final review = DailyReview(
        day: ReviewDay(DateTime(2026, 11, 27), yesterday: false),
        meals: 2,
        lastGut: null,
        alternative: null,
        alternativeLocked: false,
        extras: const [],
      );
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(),
          dailyReviewProvider.overrideWithValue(review),
          dailyReviewUpsellRouteProvider.overrideWithValue(null),
          testDayProvider.overrideWith(
            (_) => TestDay(
              subject: const TestSubject('ingredient', 'zwiebel', 'Zwiebel'),
              startsOn: DateTime(2026, 11, 25),
              dayIndex: 3,
              totalDays: 8,
              leaveOutDays: 5,
              phase: TestPhase.leaveOut,
              avoidChips: const ['Zwiebel'],
              eveningNudge: false,
            ),
          ),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));

      final testCard = tester.getRect(find.byType(TestDayCard));
      expect(
        testCard.top,
        greaterThan(tester.getRect(find.byType(BuddyHero)).bottom),
      );
      expect(
        tester.getRect(find.byKey(DailyReviewCard.cardKey)).top,
        testCard.bottom,
      );
    });

    for (final c in [
      (
        name: 'meals, a gut feeling and no suggestion: no card',
        gut: GutFeelingRatingLevel.gut as GutFeelingRatingLevel?,
        locked: false,
        yesterday: false,
        shown: false,
      ),
      (
        name: 'meals and no gut feeling: the gut ask',
        gut: null,
        locked: false,
        yesterday: false,
        shown: true,
      ),
      (
        name: 'locked alternative: the hint',
        gut: GutFeelingRatingLevel.gut,
        locked: true,
        yesterday: false,
        shown: true,
      ),
      (
        name:
            'yesterday, no gut feeling and no suggestion: no card (no ask '
            'for yesterday)',
        gut: null,
        locked: false,
        yesterday: true,
        shown: false,
      ),
      (
        name: 'yesterday, no gut feeling, locked alternative: the hint',
        gut: null,
        locked: true,
        yesterday: true,
        shown: true,
      ),
    ]) {
      testWidgets('review with nothing to do: ${c.name}', (tester) async {
        final review = DailyReview(
          day: ReviewDay(DateTime(2026, 11, 27), yesterday: c.yesterday),
          meals: 2,
          lastGut: c.gut,
          alternative: null,
          alternativeLocked: c.locked,
          extras: const [],
        );
        await tester.pumpWithProviders(
          const DashboardScreen(),
          overrides: [
            ..._overrides(),
            dailyReviewProvider.overrideWithValue(review),
            dailyReviewUpsellRouteProvider.overrideWithValue(null),
          ],
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(DailyReviewCard.cardKey, skipOffstage: false),
          c.shown ? findsOneWidget : findsNothing,
        );
      });
    }

    for (final c in [
      (
        name: 'a gut feeling logged: no card, nothing to flash',
        gut: GutFeelingRatingLevel.gut as GutFeelingRatingLevel?,
        locked: false,
        shown: false,
      ),
      (
        name: 'locked, a gut feeling logged: no card',
        gut: GutFeelingRatingLevel.gut,
        locked: true,
        shown: false,
      ),
      (
        name: 'no gut feeling yet: the card with the gut ask',
        gut: null,
        locked: false,
        shown: true,
      ),
    ]) {
      testWidgets('a pending alternative, ${c.name}', (tester) async {
        final review = DailyReview(
          day: ReviewDay(DateTime(2026, 11, 27), yesterday: false),
          meals: 2,
          lastGut: c.gut,
          alternative: null,
          alternativeLocked: c.locked,
          alternativePending: true,
          extras: const [],
        );
        await tester.pumpWithProviders(
          const DashboardScreen(),
          overrides: [
            ..._overrides(),
            dailyReviewProvider.overrideWithValue(review),
            dailyReviewUpsellRouteProvider.overrideWithValue(null),
          ],
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(DailyReviewCard.cardKey, skipOffstage: false),
          c.shown ? findsOneWidget : findsNothing,
        );
      });
    }

    testWidgets('the review hidden: each Home visit still refreshes the '
        'suggestions and retries the choices', (tester) async {
      final suggestions = _CountingSuggestions();
      final choices = _CountingChoices();
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      final review = DailyReview(
        day: ReviewDay(DateTime(2026, 11, 27), yesterday: false),
        meals: 2,
        lastGut: GutFeelingRatingLevel.gut,
        alternative: null,
        alternativeLocked: false,
        extras: const [],
      );
      await tester.pumpWithProviders(
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (_, on, child) => TickerMode(enabled: on, child: child!),
          child: const DashboardScreen(),
        ),
        overrides: [
          ..._overrides(),
          dailyReviewProvider.overrideWithValue(review),
          dailyReviewUpsellRouteProvider.overrideWithValue(null),
          ingredientSuggestionProvider.overrideWith(() => suggestions),
          alternativeChoicesProvider.overrideWith(() => choices),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(DailyReviewCard.cardKey, skipOffstage: false),
        findsNothing,
      );
      final fetches = suggestions.fetches;
      final retries = choices.retries;

      // Another tab, then Home again.
      visible.value = false;
      await tester.pump();
      visible.value = true;
      await tester.pump();
      await tester.pump();

      expect(suggestions.fetches, fetches + 1);
      expect(choices.retries, retries + 1);
      expect(
        find.byKey(DailyReviewCard.cardKey, skipOffstage: false),
        findsNothing,
      );
    });

    // The review as the real provider builds it: one pair, gone from it
    // (nothing left to do) as soon as a choice for it is in the list.
    DailyReview lastPairReview(Ref ref) {
      final day = ReviewDay(DateTime(2026, 11, 27), yesterday: false);
      final chosen = ref.watch(alternativeChoicesProvider).value ?? const [];
      return DailyReview(
        day: day,
        meals: 2,
        lastGut: GutFeelingRatingLevel.gut,
        alternative: chosen.isNotEmpty
            ? null
            : const AlternativePick(
                group: IngredientSuggestionGroup(
                  ingredientId: 'i-zwiebel',
                  ingredientName: 'Zwiebel',
                  mealCount: 1,
                  isNew: false,
                  suggestionIds: ['s1'],
                  meals: [],
                  replacements: [],
                ),
                replacement: ReplacementIngredient(
                  id: 'r-lauch',
                  name: 'Lauchgrün',
                ),
                recentMeals: 1,
              ),
        alternativeLocked: false,
        extras: const [],
      );
    }

    testWidgets('„Probiere ich" on the last pair: the card stays while it '
        'saves and then shows the saved state', (tester) async {
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(),
          dailyReviewProvider.overrideWith(lastPairReview),
          dailyReviewUpsellRouteProvider.overrideWithValue(null),
          // Not under test (it would look for meals since the try).
          triedFollowUpDueProvider.overrideWith((ref) async => null),
          alternativeChoicesProvider.overrideWith(_SavingChoices.new),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));

      await tester.ensureVisible(find.byKey(DailyReviewCard.tryKey));
      await tester.tap(find.byKey(DailyReviewCard.tryKey));
      await tester.pump();
      // Optimistically in the list: the review has nothing left to do, but
      // the write is still running.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DashboardScreen)),
      );
      expect(container.read(dailyReviewProvider)!.actionable, isFalse);
      expect(find.byKey(DailyReviewCard.cardKey), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(DailyReviewCard.cardKey), findsOneWidget);
      expect(find.byKey(DailyReviewCard.savedOpenKey), findsOneWidget);
    });

    testWidgets('„Passt nicht für mich" on the last pair: the card stays and '
        'the undo SnackBar shows', (tester) async {
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(),
          dailyReviewProvider.overrideWith(lastPairReview),
          dailyReviewUpsellRouteProvider.overrideWithValue(null),
          // Not under test (it would look for meals since the try).
          triedFollowUpDueProvider.overrideWith((ref) async => null),
          alternativeChoicesProvider.overrideWith(_SavingChoices.new),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));

      await tester.ensureVisible(find.byKey(DailyReviewCard.skipKey));
      await tester.tap(find.byKey(DailyReviewCard.skipKey));
      await tester.pump();
      expect(find.byKey(DailyReviewCard.cardKey), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(DailyReviewCard.cardKey), findsOneWidget);
      expect(
        find.text(DailyReviewCopy.skipped('Lauchgrün', 'Zwiebel')),
        findsOneWidget,
      );
      expect(find.text(DailyReviewCopy.undo), findsOneWidget);
    });

    testWidgets('a failed write on the last pair: the error shows and the '
        'slot decides again', (tester) async {
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(),
          dailyReviewProvider.overrideWith(lastPairReview),
          dailyReviewUpsellRouteProvider.overrideWithValue(null),
          // Not under test (it would look for meals since the try).
          triedFollowUpDueProvider.overrideWith((ref) async => null),
          alternativeChoicesProvider.overrideWith(
            () => _SavingChoices(fail: true),
          ),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));

      await tester.ensureVisible(find.byKey(DailyReviewCard.tryKey));
      await tester.tap(find.byKey(DailyReviewCard.tryKey));
      await tester.pump();
      expect(find.byKey(DailyReviewCard.cardKey), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(DailyReviewCopy.failed), findsOneWidget);
      // Rolled back: the pair is open again, so the card shows it.
      expect(find.byKey(DailyReviewCard.tryKey), findsOneWidget);
      expect(find.byKey(DailyReviewCard.savedOpenKey), findsNothing);
    });

    testWidgets('no review: no card, the insight card right under the Buddy', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(),
          dailyReviewProvider.overrideWithValue(null),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.byKey(DailyReviewCard.cardKey, skipOffstage: false),
        findsNothing,
      );
      expect(
        tester.getRect(find.byKey(InsightCard.cardKey)).top,
        tester.getRect(find.byType(BuddyHero)).bottom + AppConstants.spacingMd,
      );
    });

    testWidgets('the insight card shows the progress toward the first '
        'patterns', (tester) async {
      final entryRepo = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 2,
          gutFeelings: 1,
          now: _insightsNow,
        );
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(entryRepo: entryRepo),
          buddyClockProvider.overrideWithValue(() => _insightsNow),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('2 von 7 Tagen', skipOffstage: false), findsOneWidget);
      // Loaded once on mount: the dashboard's load joins the card's.
      expect(entryRepo.insightSourceCalls, 1);
    });

    testWidgets("a journey user's card shows the line", (tester) async {
      final entries = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 1,
          gutFeelings: 0,
          now: _insightsNow,
        );
      final container = ProviderContainer.test(
        overrides: [
          ...baseOverrides(entries: entries),
          buddyClockProvider.overrideWithValue(() => _insightsNow),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AppTestHost(),
        ),
      );
      await _settleFirstRun(tester);

      expect(container.read(journeyProvider), isTrue);
      // Day 1 earned yesterday, nothing today yet: day 2 waits.
      final line = find.descendant(
        of: find.byKey(InsightCard.cardKey),
        matching: find.byKey(JourneyRewardLineView.lineKey),
      );
      expect(line, findsOneWidget);
      expect(
        find.descendant(
          of: line,
          matching: find.text('Heute wartet: Ein Wissen-Häppchen'),
        ),
        findsOneWidget,
      );
      expect(
        tester.getRect(line).top,
        greaterThanOrEqualTo(tester.getRect(find.byType(JourneyDots)).bottom),
      );

      // Its tap target reaches the card's bottom edge, and opens the list,
      // not Muster.
      await tester.ensureVisible(find.byKey(InsightCard.cardKey));
      await tester.pump();
      final card = tester.getRect(find.byKey(InsightCard.cardKey));
      expect(tester.getRect(line).bottom, card.bottom);
      await tester.tapAt(Offset(card.center.dx, card.bottom - 4));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(JourneyRewardListSheet), findsOneWidget);
      expect(
        container.read(routerProvider).state.matchedLocation,
        RoutePaths.dashboard,
      );
    });

    testWidgets("a journey user's card without a line (the rewards not read "
        'yet): no slot for it', (tester) async {
      final entries = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 1,
          gutFeelings: 0,
          now: _insightsNow,
        );
      final container = ProviderContainer.test(
        overrides: [
          ...baseOverrides(entries: entries),
          buddyClockProvider.overrideWithValue(() => _insightsNow),
          journeyRewardsSeededWith(null),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AppTestHost(),
        ),
      );
      await _settleFirstRun(tester);

      expect(container.read(journeyProvider), isTrue);
      expect(find.byType(JourneyDots), findsOneWidget);
      expect(container.read(journeyRewardLineProvider), isNull);
      expect(
        tester.widget<InsightCard>(find.byType(InsightCard)).journeyReward,
        isNull,
      );
    });

    testWidgets("a user past day 7 sees Stage 2's card", (tester) async {
      SharedPreferences.setMockInitialValues({
        AppConstants.keyNotificationModalShown: true,
        '${AppConstants.keyInsightJourneyPrefix}$testUserId': false,
      });
      final entryRepo = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 2,
          gutFeelings: 1,
          now: _insightsNow,
        );
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(entryRepo: entryRepo),
          buddyClockProvider.overrideWithValue(() => _insightsNow),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('MUSTER IN 5 TAGEN', skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byType(JourneyDots, skipOffstage: false), findsNothing);
    });

    testWidgets('pull-to-refresh fetches the insights again', (tester) async {
      final entryRepo = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 2,
          gutFeelings: 1,
          now: _insightsNow,
        );
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(entryRepo: entryRepo),
          buddyClockProvider.overrideWithValue(() => _insightsNow),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));
      entryRepo.insightSource = insightSourceFor(
        activeDays: 3,
        gutFeelings: 1,
        now: _insightsNow,
      );

      await tester.fling(
        find.byType(RefreshIndicator),
        const Offset(0, 400),
        1000,
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(entryRepo.insightSourceCalls, 2);
      expect(find.text('3 von 7 Tagen', skipOffstage: false), findsOneWidget);
    });

    testWidgets('deleting the 3rd gut-feeling entry locks the card again, '
        'without pull-to-refresh', (tester) async {
      // Past day 7 at the first load would decide against the journey: this
      // user has it from before.
      SharedPreferences.setMockInitialValues({
        AppConstants.keyNotificationModalShown: true,
        '${AppConstants.keyInsightJourneyPrefix}$testUserId': true,
      });
      final entryRepo = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 7,
          gutFeelings: 3,
          now: _insightsNow,
        );
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(entryRepo: entryRepo),
          buddyClockProvider.overrideWithValue(() => _insightsNow),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));
      // Unlocked, no meals: nothing stands out yet.
      expect(
        find.text(
          'Noch fällt mir nichts Eindeutiges auf – trag weiter ein, dann '
          'sehe ich mehr.',
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DashboardScreen)),
      );

      entryRepo.insightSource = insightSourceFor(
        activeDays: 7,
        gutFeelings: 2,
        now: _insightsNow,
      );
      await container
          .read(entriesProvider.notifier)
          .deleteByType('gutFeeling', 'gut-1');
      await tester.pump(const Duration(milliseconds: 100));

      expect(entryRepo.insightSourceCalls, 2);
      expect(
        find.text('Bauchgefühl 2 von 3', skipOffstage: false),
        findsOneWidget,
      );
    });

    testWidgets('back in the foreground on a new day, the insights are '
        'computed again', (tester) async {
      var now = DateTime(2026, 11, 23, 23, 50);
      final entryRepo = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 2,
          gutFeelings: 1,
          now: now,
        );
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(entryRepo: entryRepo),
          buddyClockProvider.overrideWithValue(() => now),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(entryRepo.insightSourceCalls, 1);

      // The same day: nothing.
      returnFromBackground();
      await tester.pump();
      expect(entryRepo.insightSourceCalls, 1);

      // The device slept past midnight; its timer stood still.
      now = DateTime(2026, 11, 24, 7);
      returnFromBackground();
      await tester.pump();
      expect(entryRepo.insightSourceCalls, 2);
      expect(entryRepo.insightSourceRequests.last.now, now);
    });

    testWidgets('after a user change the card never shows the previous '
        "user's numbers", (tester) async {
      final entryRepo = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 2,
          gutFeelings: 1,
          now: _insightsNow,
        );
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(entryRepo: entryRepo, switchableUser: true),
          buddyClockProvider.overrideWithValue(() => _insightsNow),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('2 von 7 Tagen', skipOffstage: false), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DashboardScreen)),
      );
      final card = find.byKey(InsightCard.cardKey, skipOffstage: false);

      // The next user's insights load: no card meanwhile.
      entryRepo.holdInsightSource = true;
      _user.set(container, 'u2');
      await tester.pump();
      expect(entryRepo.insightSourceRequests.last.userId, 'u2');
      expect(card, findsNothing);

      // Their first load fails: still none of the previous user's numbers.
      entryRepo.heldInsightSources.single.completeError(Exception('offline'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(card, findsNothing);

      // Loaded later: their own numbers.
      entryRepo
        ..holdInsightSource = false
        ..insightSource = insightSourceFor(
          activeDays: 1,
          gutFeelings: 0,
          now: _insightsNow,
        );
      await container.read(insightsProvider.notifier).refresh();
      await tester.pump();
      expect(find.text('1 von 7 Tagen', skipOffstage: false), findsOneWidget);
    });

    testWidgets('390×844 phone: a big Buddy, the ring and its button above '
        'the nav', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        tester.getSize(find.byType(AnimatedBuddy)).height,
        greaterThanOrEqualTo(180),
      );
      // The bottom nav (64 + the 34 home-indicator inset) covers the rest.
      const navTop = 844.0 - 64 - 34;
      expect(
        tester
            .getRect(find.byKey(CareRing.needKey(CareNeed.gutFeeling)))
            .bottom,
        lessThanOrEqualTo(navTop),
      );
      expect(
        tester.getRect(find.byKey(CareRing.needKey(CareNeed.toilet))).bottom,
        lessThanOrEqualTo(navTop),
      );
      expect(
        tester.getRect(find.byKey(BuddyHero.actionKey)).bottom,
        lessThanOrEqualTo(navTop),
      );
    });

    testWidgets('mounts the tour targets on Home: Buddy, next action, insight '
        'card', (tester) async {
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.widget(find.byKey(TutorialKeys.buddy)), isA<BuddyHero>());
      expect(
        find.descendant(
          of: find.byKey(TutorialKeys.nextAction),
          matching: find.byKey(BuddyHero.actionKey),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget(find.byKey(TutorialKeys.insight, skipOffstage: false)),
        isA<InsightCard>(),
      );
    });

    test('tour has 7 steps over the new keys', () {
      expect(dashboardTutorialSteps.map((s) => s.targetKey), [
        TutorialKeys.buddy,
        TutorialKeys.nextAction,
        TutorialKeys.plus,
        TutorialKeys.insight,
        TutorialKeys.tagebuch,
        TutorialKeys.entdecken,
        TutorialKeys.ich,
      ]);
      expect(dashboardTutorialSteps.map(_markedCopy), [
        'Das ist dein **Buddy**! Jeder Eintrag hält euren 🔥 **Streak** am '
            'Leben. Seine **Blasen** füllen sich, wenn du einträgst, und '
            'leeren sich langsam – tipp auf eine, um einzutragen.',
        'Dieser Knopf schlägt dir den **nächsten Eintrag** vor – passend zur '
            'Tageszeit.',
        'Hier trägst du **alles** ein: Essen, Trinken, Bauchgefühl und Klo.',
        'Sobald genug Einträge da sind, zeig ich dir hier, **was mir an '
            'deinem Bauch auffällt**.',
        'Im **Tagebuch** siehst du alle deine Einträge, Tag für Tag.',
        'Unter **Entdecken** findest du Alternativen, deine Rezepte und '
            'Wissen rund um die Verdauung.',
        'Unter **Ich** kannst du mich umbenennen, dein Streak-Ziel ändern und '
            'alles einstellen.',
      ]);
      // The old tour's false or outdated claims are gone; Entdecken shows
      // a new user no Tipps.
      for (final step in dashboardTutorialSteps) {
        final text = step.richText.map((s) => s.toPlainText()).join();
        for (final banned in [
          'Serie',
          'Speisen',
          'tracken',
          '1 x pro Tag',
          'Tipps',
        ]) {
          expect(text, isNot(contains(banned)), reason: text);
        }
      }
    });

    testWidgets('a failing Buddy never fails loading or pull-to-refresh', (
      tester,
    ) async {
      final buddyRepo = FakeBuddyRepository()..throwOnFetch = true;
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(buddyRepo: buddyRepo),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.byType(AnimatedBuddy), findsOneWidget);
      expect(find.byType(StreakBadge), findsNothing);
      final fetchesAfterLoad = buddyRepo.fetchCount;

      await tester.fling(
        find.byType(RefreshIndicator),
        const Offset(0, 400),
        1000,
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(tester.takeException(), isNull);
      expect(buddyRepo.fetchCount, greaterThan(fetchesAfterLoad));
      expect(find.byType(AnimatedBuddy), findsOneWidget);
    });

    testWidgets('loads the Buddy once on mount (no double fetch)', (
      tester,
    ) async {
      final buddyRepo = FakeBuddyRepository();
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(buddyRepo: buddyRepo),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(buddyRepo.fetchCount, 1);
    });
  });

  group('DashboardScreen taps on a phone', () {
    const trackers = {
      CareNeed.food: RoutePaths.mealTracker,
      CareNeed.drink: RoutePaths.drinkTracker,
      CareNeed.gutFeeling: RoutePaths.gutFeelingTracker,
      CareNeed.toilet: RoutePaths.toiletTracker,
    };

    /// Home at 14:00 (nothing logged: lunch is next) on a [size] phone
    /// with [padding], under a router with the Tagebuch and the trackers.
    Future<GoRouter> pumpPhone(
      WidgetTester tester,
      Size size,
      FakeViewPadding padding,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = padding;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: RoutePaths.dashboard,
        routes: [
          GoRoute(
            path: RoutePaths.dashboard,
            builder: (_, _) => const DashboardScreen(),
          ),
          ...stubRoutes([RoutePaths.diary, ...trackers.values]),
        ],
      );
      addTearDown(router.dispose);
      final container = ProviderContainer.test(
        overrides: [
          ..._overrides(
            profile: testUserProfile(),
            buddyRepo: _onboardedBuddy(),
          ),
          buddyClockProvider.overrideWithValue(
            () => DateTime(2026, 11, 23, 14),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: germanRouterApp(router),
        ),
      );
      await _settleFirstRun(tester);
      return router;
    }

    String location(GoRouter router) =>
        router.routerDelegate.currentConfiguration.last.matchedLocation;

    /// Taps at [at], expects [path] on top, then goes back Home.
    Future<void> tapOpens(
      WidgetTester tester,
      GoRouter router,
      Offset at,
      String path, {
      required String reason,
    }) async {
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(location(router), path, reason: reason);
      router.go(RoutePaths.dashboard);
      await tester.pumpAndSettle();
    }

    /// The circle of [need]'s meter.
    Rect meterCircle(WidgetTester tester, CareNeed need) => tester.getRect(
      find.descendant(
        of: find.byKey(CareRing.needKey(need)),
        matching: find.byType(NeedMeter),
      ),
    );

    for (final (name, size, padding) in [
      (
        '393×852',
        const Size(393, 852),
        const FakeViewPadding(top: 59, bottom: 34),
      ),
      ('375×667', const Size(375, 667), const FakeViewPadding(top: 20)),
    ]) {
      testWidgets('$name: a bubble opens its own tracker, on its meter and '
          'on its lower edge; the button opens the suggested one', (
        tester,
      ) async {
        final router = await pumpPhone(tester, size, padding);
        expect(find.text('Mittagessen eintragen'), findsOneWidget);

        for (final MapEntry(key: need, value: path) in trackers.entries) {
          await tapOpens(
            tester,
            router,
            meterCircle(tester, need).center,
            path,
            reason: '$need meter',
          );
          // Just above the bubble's bottom, under its last line.
          final bubble = tester.getRect(find.byKey(CareRing.needKey(need)));
          await tapOpens(
            tester,
            router,
            Offset(bubble.center.dx, bubble.bottom - 1),
            path,
            reason: '$need lower edge',
          );
        }

        await tapOpens(
          tester,
          router,
          tester.getCenter(find.byKey(BuddyHero.actionKey)),
          RoutePaths.mealTracker,
          reason: 'next-action button',
        );
      });
    }
  });

  group('Home with the real daily review chain', () {
    testWidgets('the minute ticks 19:29 → 19:30 with a meal today: the card '
        'appears and the Buddy says the line once', (tester) async {
      var now = DateTime(2026, 11, 23, 19, 29);
      final meal = testMealEntry(
        id: 'm1',
        trackedAt: wallClockFromWire('2026-11-23T12:00:00+00:00'),
      );
      final entryRepo = FakeEntryRepository()
        ..seedResult(
          testEntryQueryResult(
            meals: [meal],
            toiletEntries: const [],
            gutFeelings: const [],
            drinks: const [],
          ),
        );
      final groups = [
        IngredientSuggestionGroup(
          ingredientId: 'onion',
          ingredientName: 'Zwiebel',
          mealCount: 1,
          isNew: false,
          suggestionIds: const ['s1'],
          meals: [
            MealDetail(id: 'm1', title: 'Mittag', trackedAt: meal.trackedAt),
          ],
          replacements: RankedReplacement.inOrder(const [
            ReplacementIngredient(id: 'chive', name: 'Schnittlauch'),
          ]),
        ),
      ];
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(
            profile: testUserProfile(),
            buddyRepo: _onboardedBuddy(),
            entryRepo: entryRepo,
            ingredientRepo: FakeIngredientRepository(groups: groups),
          ),
          alternativeChoiceServiceProvider.overrideWithValue(_NoChoices()),
          buddyClockProvider.overrideWithValue(() => now),
        ],
      );
      final lines = <String>[];
      Future<void> watch(Duration d) async {
        const step = Duration(milliseconds: 100);
        for (var t = Duration.zero; t < d; t += step) {
          await tester.pump(step);
          final buddy = find.byType(AnimatedBuddy);
          if (buddy.evaluate().isEmpty) continue;
          final line = tester.widget<AnimatedBuddy>(buddy).controller.bubble;
          if (line != null && (lines.isEmpty || lines.last != line)) {
            lines.add(line);
          }
        }
      }

      await watch(const Duration(seconds: 2));
      expect(find.byKey(DailyReviewCard.cardKey), findsNothing);
      expect(lines, isNot(contains(DailyReviewCopy.cueLine)));

      now = DateTime(2026, 11, 23, 19, 30);
      await watch(const Duration(seconds: 60));

      expect(find.byKey(DailyReviewCard.cardKey), findsOneWidget);
      expect(
        find.text('Statt Zwiebel könntest du morgen Schnittlauch probieren.'),
        findsOneWidget,
      );
      expect(lines.where((l) => l == DailyReviewCopy.cueLine), hasLength(1));

      // Later minutes: not said again.
      now = DateTime(2026, 11, 23, 19, 31);
      await watch(const Duration(seconds: 60));
      expect(lines.where((l) => l == DailyReviewCopy.cueLine), hasLength(1));
    });
  });

  group('DashboardScreen shows the signed-in user\'s day', () {
    final now = DateTime(2026, 11, 23, 14);
    final lunchAt = DateTime(2026, 11, 23, 12);
    EntryQueryResult lunchToday() => testEntryQueryResult(
      meals: [testMealEntry(trackedAt: lunchAt)],
      toiletEntries: const [],
      gutFeelings: const [],
      drinks: const [],
    );

    /// A few frames, well under the hero's one-minute tick.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('after sign-up / onboarding: the ring shows the day as soon '
        'as it loads', (tester) async {
      final entryRepo = FakeEntryRepository()..seedResult(lunchToday());
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(
            profile: testUserProfile(),
            buddyRepo: _onboardedBuddy(),
            entryRepo: entryRepo,
          ),
          buddyClockProvider.overrideWithValue(() => now),
        ],
      );
      await settle(tester);

      // Lunch at 12:00, 2 h ago.
      expect(needMeterLevel(tester, CareNeed.food), _foodAfter(lunchAt, now));
    });

    testWidgets('after signing out and in again: Home shows the new day '
        'without a tab switch', (tester) async {
      final entryRepo = FakeEntryRepository()
        ..seedResult(
          testEntryQueryResult(
            meals: const [],
            toiletEntries: const [],
            gutFeelings: const [],
            drinks: const [],
          ),
        );
      final router = GoRouter(
        initialLocation: RoutePaths.dashboard,
        routes: [
          GoRoute(
            path: RoutePaths.dashboard,
            builder: (_, _) => const DashboardScreen(),
          ),
          ...stubRoutes([RoutePaths.welcome]),
        ],
      );
      addTearDown(router.dispose);
      final container = ProviderContainer.test(
        overrides: [
          ..._overrides(
            profile: testUserProfile(),
            buddyRepo: _onboardedBuddy(),
            entryRepo: entryRepo,
          ),
          buddyClockProvider.overrideWithValue(() => now),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: germanRouterApp(router),
        ),
      );
      await settle(tester);
      expect(
        needMeterLevel(tester, CareNeed.food),
        AppConstants.careMeterFloor,
      );

      // Twice: each round leaves the providers in another order.
      for (final meal in [
        DateTime(2026, 11, 23, 12),
        DateTime(2026, 11, 23, 13),
      ]) {
        // Sign-out: Home goes, the app drops the user's entries.
        router.go(RoutePaths.welcome);
        await settle(tester);
        container.invalidate(entriesProvider);
        // Sign-in: the account has a [meal] today; Home is built again.
        entryRepo.seedResult(
          testEntryQueryResult(
            meals: [testMealEntry(trackedAt: meal)],
            toiletEntries: const [],
            gutFeelings: const [],
            drinks: const [],
          ),
        );
        router.go(RoutePaths.dashboard);
        await settle(tester);

        expect(
          needMeterLevel(tester, CareNeed.food),
          _foodAfter(meal, now),
          reason: '$meal',
        );
      }
    });
  });

  group('DashboardScreen first run', () {
    testWidgets('a new user gets the spotlight tour directly, without a '
        'welcome modal', (tester) async {
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(
          profile: testUserProfile(alreadySeenTutorial: false),
          buddyRepo: _onboardedBuddy(),
        ),
      );
      await _settleFirstRun(tester);

      expect(find.text(_tourSkip), findsOneWidget);
      expect(find.text(_welcomeModalTitle), findsNothing);
    });

    testWidgets('right after the Buddy onboarding he welcomes the user '
        'first; the tour follows once he has said it', (tester) async {
      final container = ProviderContainer.test(
        overrides: _overrides(
          profile: testUserProfile(alreadySeenTutorial: false),
          buddyRepo: _onboardedBuddy(),
        ),
      );
      // As the onboarding's last step does before it opens Home.
      container
          .read(buddyWelcomeProvider.notifier)
          .set(BuddyWelcomeNotifier.line);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.theme,
            home: const DashboardScreen(),
          ),
        ),
      );
      await _settleFirstRun(tester);

      BuddyController buddy() =>
          tester.widget<AnimatedBuddy>(find.byType(AnimatedBuddy)).controller;
      expect(buddy().bubble, BuddyWelcomeNotifier.line);
      expect(find.text(_tourSkip), findsNothing);

      // His line has had its time: now the tour.
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(_tourSkip), findsOneWidget);
    });

    testWidgets('the Buddy offers the opt-in (his cue) while push is off', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(
          profile: testUserProfile(),
          buddyRepo: _onboardedBuddy(),
        ),
      );
      await _settleFirstRun(tester);
      await _untilOptIn(tester);

      expect(find.text(_optInTitle), findsOneWidget);
    });

    testWidgets('push on but the opt-in never offered on this device '
        '(reinstall, never answered): the opt-in still comes', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(
          profile: testUserProfile(pushEnabled: true),
          buddyRepo: _onboardedBuddy(),
        ),
      );
      await _settleFirstRun(tester);
      await _untilOptIn(tester);

      expect(find.text(_optInTitle), findsOneWidget);
    });

    testWidgets('no tour and no opt-in while the Buddy onboarding '
        'gate is about to take over', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: _overrides(
          profile: testUserProfile(alreadySeenTutorial: false),
        ),
      );
      await _settleFirstRun(tester);

      expect(find.text(_tourSkip), findsNothing);
      expect(find.text(_welcomeModalTitle), findsNothing);
      expect(find.text(_optInTitle), findsNothing);
    });
  });

  group('DashboardScreen tour spotlight', () {
    // A cold start opens Home from /loading: its page still slides in while
    // the tour starts. Each hole frames its target where it ends up.
    final phones = [
      (
        name: 'iPhone 17 Pro, 402×874',
        size: const Size(402, 874),
        dpr: 3.0,
        top: 62.0,
        bottom: 34.0,
        textScale: 1.0,
      ),
      (
        name: '375×667 at text scale 1.3',
        size: const Size(375, 667),
        dpr: 2.0,
        top: 20.0,
        bottom: 0.0,
        textScale: 1.3,
      ),
    ];
    for (final phone in phones) {
      testWidgets(
        '${phone.name}: the first hole frames the Buddy in his ring, '
        'centred, and each later one its target',
        variant: const TargetPlatformVariant({
          TargetPlatform.iOS,
          TargetPlatform.android,
        }),
        (tester) async {
          tester.view
            ..physicalSize = phone.size * phone.dpr
            ..devicePixelRatio = phone.dpr
            ..padding = FakeViewPadding(
              top: phone.top * phone.dpr,
              bottom: phone.bottom * phone.dpr,
            );
          addTearDown(tester.view.reset);
          tester.platformDispatcher.textScaleFactorTestValue = phone.textScale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await _pumpHome(
            tester,
            profiles: FakeProfileRepository()
              ..seedProfile(testUserProfile(alreadySeenTutorial: false)),
          );
          await tester.pumpAndSettle();
          expect(find.text(_tourSkip), findsOneWidget);

          final hero = tester.getRect(find.byKey(TutorialKeys.buddy));
          final ring = tester.getRect(find.byType(CareRing));
          final hole = _spotlight(tester);
          expect(hole, hero.inflate(AppConstants.spacingXs));
          expect(hole.intersect(ring), ring, reason: 'the ring is in the hole');
          // So is the room his bubble may take above the ring.
          final room = tester
              .widget<CareRing>(find.byType(CareRing))
              .overBuddyRoom;
          expect(
            room,
            allOf(
              greaterThan(0),
              lessThanOrEqualTo(ring.top - hole.top - AppConstants.spacingXs),
            ),
          );
          expect(hole.center.dx, closeTo(phone.size.width / 2, 0.01));

          for (final step in dashboardTutorialSteps.skip(1)) {
            await tester.tap(find.byKey(DashboardTutorialOverlay.advanceKey));
            await tester.pumpAndSettle();
            expect(
              _spotlight(tester),
              tester
                  .getRect(find.byKey(step.targetKey))
                  .inflate(AppConstants.spacingXs),
              reason: '${step.targetKey}',
            );
          }
        },
      );

      testWidgets('${phone.name}: his bubble hides while the tour is up, so '
          '„Überspringen" covers nothing he says; after it, it is back', (
        tester,
      ) async {
        tester.view
          ..physicalSize = phone.size * phone.dpr
          ..devicePixelRatio = phone.dpr
          ..padding = FakeViewPadding(
            top: phone.top * phone.dpr,
            bottom: phone.bottom * phone.dpr,
          );
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = phone.textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _pumpHome(
          tester,
          profiles: FakeProfileRepository()
            ..seedProfile(testUserProfile(alreadySeenTutorial: false)),
        );
        await tester.pumpAndSettle();

        // The pill sits in the room his bubble rises into, above the ring.
        final skip = tester.getRect(
          find.byKey(DashboardTutorialOverlay.skipKey),
        );
        final ring = tester.getRect(find.byType(CareRing));
        final room = Rect.fromLTRB(
          ring.left,
          ring.top - AppConstants.homeHeadroom,
          ring.right,
          ring.top,
        );
        expect(skip.overlaps(room), isTrue);
        expect(find.byType(BuddySpeechBubble), findsNothing);
        expect(
          tester.widget<BuddyHero>(find.byType(BuddyHero)).showsBubble,
          isFalse,
        );

        await tester.tap(find.text(_tourSkip));
        await tester.pumpAndSettle();
        expect(find.text(_tourSkip), findsNothing);
        expect(find.byType(BuddySpeechBubble), findsOneWidget);
      });
    }
  });

  group('DashboardScreen tour replay', () {
    testWidgets('replay from Ich starts the tour on Home once', (tester) async {
      final profileRepo = FakeProfileRepository()
        ..seedProfile(testUserProfile());
      final (container, router) = await _pumpTabs(
        tester,
        profileRepo: profileRepo,
        initialLocation: RoutePaths.me,
      );
      expect(find.byType(DashboardScreen, skipOffstage: false), findsNothing);

      // „Tutorial wiederholen": Home is built for the first time after it.
      container.read(tutorialProvider.notifier).requestReplay();
      await _go(tester, router, RoutePaths.dashboard);

      expect(find.text(_tourSkip), findsOneWidget);
      expect(container.read(tutorialProvider), isFalse);

      await tester.tap(find.text(_tourSkip));
      await tester.pumpAndSettle();
      expect(find.text(_tourSkip), findsNothing);
      expect(profileRepo.tutorialUpdateCalled, isTrue);

      // Back on Home later: the request was taken, no second tour.
      await _go(tester, router, RoutePaths.me);
      await _go(tester, router, RoutePaths.dashboard);
      expect(find.text(_tourSkip), findsNothing);
    });

    testWidgets('replay while Home is already built', (tester) async {
      final profileRepo = FakeProfileRepository()
        ..seedProfile(testUserProfile());
      final (container, router) = await _pumpTabs(
        tester,
        profileRepo: profileRepo,
        initialLocation: RoutePaths.dashboard,
      );
      // Seen before: Home opens without the tour.
      expect(find.text(_tourSkip), findsNothing);
      await _go(tester, router, RoutePaths.me);

      // As „Tutorial wiederholen" does: request, then go Home.
      container.read(tutorialProvider.notifier).requestReplay();
      await _go(tester, router, RoutePaths.dashboard);

      expect(find.text(_tourSkip), findsOneWidget);
      expect(container.read(tutorialProvider), isFalse);

      await tester.tap(find.text(_tourSkip));
      await tester.pumpAndSettle();
      expect(profileRepo.tutorialUpdateCalled, isTrue);

      await _go(tester, router, RoutePaths.me);
      await _go(tester, router, RoutePaths.dashboard);
      expect(find.text(_tourSkip), findsNothing);
    });

    testWidgets('replay works after Home\'s first load failed', (tester) async {
      final profileRepo = FakeProfileRepository()
        ..seedProfile(testUserProfile());
      // Offline: today's entries fail to load.
      final entryRepo = FakeEntryRepository()
        ..fetchForDateError = Exception('offline');
      final (container, router) = await _pumpTabs(
        tester,
        profileRepo: profileRepo,
        entryRepo: entryRepo,
        initialLocation: RoutePaths.dashboard,
      );
      await _go(tester, router, RoutePaths.me);

      container.read(tutorialProvider.notifier).requestReplay();
      await _go(tester, router, RoutePaths.dashboard);

      expect(find.text(_tourSkip), findsOneWidget);
      expect(container.read(tutorialProvider), isFalse);
    });
  });

  group('DashboardScreen tour covers Home', () {
    final now = DateTime(2026, 11, 23, 14);
    const thanks = 'Danke! 🔥 1 Tag';
    const goalTitle = "Wir haben's geschafft! Neues Ziel?";

    BuddyController buddyOf(WidgetTester tester) =>
        tester.widget<AnimatedBuddy>(find.byType(AnimatedBuddy)).controller;

    /// Home for a new user (the tour not seen) whose Buddy is [buddy],
    /// at [now]; [welcome] as the Buddy onboarding leaves it, and a log's
    /// event pending if [logged].
    Future<ProviderContainer> pumpNewUser(
      WidgetTester tester,
      _RecordingBuddy buddy, {
      bool welcome = false,
      bool logged = false,
    }) async {
      final container = ProviderContainer.test(
        overrides: [
          ..._overrides(profile: testUserProfile(alreadySeenTutorial: false)),
          buddyProvider.overrideWith(() => buddy),
          buddyClockProvider.overrideWithValue(() => now),
        ],
      );
      if (welcome) {
        container
            .read(buddyWelcomeProvider.notifier)
            .set(BuddyWelcomeNotifier.line);
      }
      if (logged) {
        container
            .read(buddyEventsProvider.notifier)
            .emit(
              BuddyLogEvent(
                EntryKind.meal,
                LogSentiment.good,
                at: now,
                trackedAt: now,
              ),
            );
      }
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.theme,
            home: const DashboardScreen(),
          ),
        ),
      );
      await _settleFirstRun(tester);
      return container;
    }

    /// Pumps [d] in 100 ms steps, checking [during] after each.
    Future<void> pumpChecking(
      WidgetTester tester,
      Duration d,
      void Function() during,
    ) async {
      for (
        var t = Duration.zero;
        t < d;
        t += const Duration(milliseconds: 100)
      ) {
        await tester.pump(const Duration(milliseconds: 100));
        during();
      }
    }

    /// Skips the tour and lets Home take over again.
    Future<void> skipTour(WidgetTester tester) async {
      await tester.tap(find.text(_tourSkip));
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(_tourSkip), findsNothing);
    }

    testWidgets("a new user: his welcome, then the tour; the first log's "
        'thanks waits for the tour and comes once it is done', (tester) async {
      final buddy = _RecordingBuddy(
        _onboardedStatus(streak: 1, todayCounted: true),
      );
      await pumpNewUser(tester, buddy, welcome: true, logged: true);
      expect(buddyOf(tester).bubble, BuddyWelcomeNotifier.line);
      expect(find.text(_tourSkip), findsNothing);

      // His welcome has had its time: the tour. However long it is up, he
      // thanks nobody behind it.
      await pumpChecking(tester, const Duration(seconds: 4), () {});
      expect(find.text(_tourSkip), findsOneWidget);
      await pumpChecking(
        tester,
        const Duration(seconds: 8),
        () => expect(buddyOf(tester).bubble, isNot(thanks)),
      );

      await skipTour(tester);
      expect(buddyOf(tester).bubble, thanks);
    });

    testWidgets('his welcome, then the tour: an announcement waits for the '
        'tour and counts as shown only once he said it', (tester) async {
      final buddy = _RecordingBuddy(
        _onboardedStatus(announcements: const [BuddyAnnouncement.saverEarned]),
      );
      await pumpNewUser(tester, buddy, welcome: true);
      expect(buddyOf(tester).bubble, BuddyWelcomeNotifier.line);

      await pumpChecking(tester, const Duration(seconds: 4), () {});
      expect(find.text(_tourSkip), findsOneWidget);
      await pumpChecking(tester, const Duration(seconds: 8), () {
        expect(buddyOf(tester).bubble, isNot(BuddyCopy.saverEarned));
        expect(buddy.shown, isEmpty);
      });

      await skipTour(tester);
      expect(buddyOf(tester).bubble, BuddyCopy.saverEarned);
      expect(buddy.shown, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      expect(buddy.shown, [BuddyAnnouncement.saverEarned]);
    });

    testWidgets("a cue's sheet never opens over the tour: the new goal waits "
        'until it is done', (tester) async {
      final buddy = _RecordingBuddy(
        _onboardedStatus(
          streak: 7,
          goal: 7,
          announcements: const [BuddyAnnouncement.goalReached],
        ),
      );
      await pumpNewUser(tester, buddy);
      expect(find.text(_tourSkip), findsOneWidget);

      await pumpChecking(
        tester,
        buddyActionDuration(BuddyAction.celebrate) + const Duration(seconds: 2),
        () => expect(find.text(goalTitle), findsNothing),
      );
      expect(find.text(_tourSkip), findsOneWidget);
      expect(buddy.shown, isEmpty);

      await skipTour(tester);
      await tester.pump(buddyActionDuration(BuddyAction.celebrate));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(goalTitle), findsOneWidget);
    });

    testWidgets('replay from Ich with an announcement pending: it waits for '
        'the tour and counts as shown only once he said it', (tester) async {
      final buddy = _RecordingBuddy(_onboardedStatus());
      final (container, router) = await _pumpTabs(
        tester,
        profileRepo: FakeProfileRepository()..seedProfile(testUserProfile()),
        initialLocation: RoutePaths.dashboard,
        extra: [buddyProvider.overrideWith(() => buddy)],
      );
      await _go(tester, router, RoutePaths.me);
      buddy.push(
        _onboardedStatus(announcements: const [BuddyAnnouncement.saverEarned]),
      );

      // As „Tutorial wiederholen" does: request, then go Home.
      container.read(tutorialProvider.notifier).requestReplay();
      await _go(tester, router, RoutePaths.dashboard);
      expect(find.text(_tourSkip), findsOneWidget);
      await pumpChecking(tester, const Duration(seconds: 8), () {
        expect(buddyOf(tester).bubble, isNot(BuddyCopy.saverEarned));
        expect(buddy.shown, isEmpty);
      });

      await skipTour(tester);
      expect(buddyOf(tester).bubble, BuddyCopy.saverEarned);
      await tester.pump(const Duration(seconds: 5));
      expect(buddy.shown, [BuddyAnnouncement.saverEarned]);
    });
  });

  group('DashboardScreen Buddy offers', () {
    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(DashboardScreen)));

    testWidgets('an unseen tip set is offered to the Buddy', (tester) async {
      final container = await _pumpHome(tester, tips: _unseenTips());

      final status = container.read(buddyProvider).value!;
      expect(status.announcements, [BuddyAnnouncement.tipsArrived]);
      expect(
        status.announcementKeys[BuddyAnnouncement.tipsArrived],
        endsWith('_rec-1'),
      );
    });

    testWidgets('an offer made while the Buddy failed to load comes once he '
        'loads', (tester) async {
      final buddies = onboardedBuddyRepository()..throwOnFetch = true;
      final container = ProviderContainer.test(
        overrides: baseOverrides(tips: _unseenTips(), buddies: buddies),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AppTestHost(),
        ),
      );
      await _settleFirstRun(tester);
      expect(container.read(buddyOffersProvider), isNotEmpty);
      expect(container.read(buddyProvider).hasValue, isFalse);

      buddies.throwOnFetch = false;
      await container.read(buddyProvider.notifier).reload();
      await _settleFirstRun(tester);

      expect(container.read(buddyProvider).value!.announcements, [
        BuddyAnnouncement.tipsArrived,
      ]);
    });

    testWidgets('a journey user on day 1 hears the reward', (tester) async {
      final entries = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 1,
          gutFeelings: 0,
          now: _insightsNow,
        );
      final container = ProviderContainer.test(
        overrides: [
          ...baseOverrides(entries: entries),
          buddyClockProvider.overrideWithValue(() => _insightsNow),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AppTestHost(),
        ),
      );
      await _settleFirstRun(tester);

      expect(container.read(journeyProvider), isTrue);
      final status = container.read(buddyProvider).value!;
      expect(status.announcements, [BuddyAnnouncement.journeyReward]);
      expect(
        status.announcementKeys[BuddyAnnouncement.journeyReward],
        endsWith('_journeyReward_day1'),
      );

      // He celebrates, then gives day 1's recipe.
      await tester.pump(buddyActionDuration(BuddyAction.celebrate));
      await tester.pump();
      expect(find.byType(JourneyDaySheet), findsOneWidget);
      expect(find.text(JourneyCopy.day1Line), findsOneWidget);
    });

    testWidgets('repeated offers queue it once', (tester) async {
      final entryRepo = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 7,
          gutFeelings: 3,
          now: _insightsNow,
        );
      // patterns_unlocked_at can't be written (offline), so the patterns
      // lock again under the rule.
      final logs = captureLogs();
      final profileRepo = FakeProfileRepository()
        ..seedProfile(testUserProfile())
        ..patternsUnlockedError = Exception('offline');
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(entryRepo: entryRepo, profileRepo: profileRepo),
          buddyClockProvider.overrideWithValue(() => _insightsNow),
        ],
      );
      await _settleFirstRun(tester);
      final container = containerOf(tester);
      expect(container.read(buddyProvider).value!.announcements, [
        BuddyAnnouncement.weeklyTipsOffer,
      ]);

      // The insights recompute after each write: unlocked, locked again,
      // unlocked again, so the offer comes once more.
      for (final gutFeelings in [3, 2, 3]) {
        entryRepo.insightSource = insightSourceFor(
          activeDays: 7,
          gutFeelings: gutFeelings,
          now: _insightsNow,
        );
        await container
            .read(entriesProvider.notifier)
            .deleteByType('gutFeeling', 'gut-1');
        await tester.pump(const Duration(milliseconds: 100));
        // Locked again (2 gut-feeling entries), the offer is withdrawn.
        expect(
          container.read(buddyOffersProvider),
          gutFeelings == 3
              ? {BuddyAnnouncement.weeklyTipsOffer: onceSuffix}
              : isEmpty,
          reason: '$gutFeelings gut-feeling entries',
        );
      }

      expect(entryRepo.insightSourceCalls, 4);
      expect(container.read(buddyProvider).value!.announcements, [
        BuddyAnnouncement.weeklyTipsOffer,
      ]);
      expect(
        logs,
        contains('Insights [ERROR]: Recording the unlocked patterns failed'),
      );
    });

    testWidgets('once patterns_unlocked_at is written, the offer stays '
        'under the rule', (tester) async {
      final entryRepo = FakeEntryRepository()
        ..insightSource = insightSourceFor(
          activeDays: 7,
          gutFeelings: 3,
          now: _insightsNow,
        );
      final profileRepo = FakeProfileRepository()
        ..seedProfile(testUserProfile());
      await tester.pumpWithProviders(
        const DashboardScreen(),
        overrides: [
          ..._overrides(entryRepo: entryRepo, profileRepo: profileRepo),
          buddyClockProvider.overrideWithValue(() => _insightsNow),
        ],
      );
      await _settleFirstRun(tester);
      final container = containerOf(tester);
      expect(profileRepo.patternsUnlockedWrites, 1);

      entryRepo.insightSource = insightSourceFor(
        activeDays: 7,
        gutFeelings: 2,
        now: _insightsNow,
      );
      await container
          .read(entriesProvider.notifier)
          .deleteByType('gutFeeling', 'gut-1');
      await tester.pump(const Duration(milliseconds: 100));

      expect(container.read(insightsProvider).value!.thin, isTrue);
      expect(container.read(buddyOffersProvider), {
        BuddyAnnouncement.weeklyTipsOffer: onceSuffix,
      });
      expect(profileRepo.patternsUnlockedWrites, 1);
    });
  });
}

/// No stored alternative choices.
class _NoChoices implements AlternativeChoiceService {
  @override
  Future<List<Map<String, dynamic>>> fetch(String userId) async => const [];

  @override
  Future<Map<String, dynamic>> upsert({
    required String userId,
    required String ingredientId,
    required String replacementId,
    required AlternativeChoiceKind kind,
  }) => throw UnimplementedError();

  @override
  Future<void> delete(String id) => throw UnimplementedError();
}

/// Counts [fetchSuggestions]; holds no groups.
class _CountingSuggestions extends IngredientSuggestionNotifier {
  int fetches = 0;

  @override
  AsyncValue<List<IngredientSuggestionGroup>> build() =>
      const AsyncValue.data([]);

  @override
  Future<void> fetchSuggestions() async => fetches++;
}

/// Counts [retryIfFailed]; no choices.
class _CountingChoices extends AlternativeChoicesNotifier {
  int retries = 0;

  @override
  Future<List<AlternativeChoice>> build() async => const [];

  @override
  void retryIfFailed() => retries++;
}

/// Choices that put every verdict in the list at once, like the real
/// notifier, and store it 50 ms later ([fail]: the write fails and the list
/// is as before).
class _SavingChoices extends AlternativeChoicesNotifier {
  _SavingChoices({this.fail = false});

  final bool fail;

  @override
  Future<List<AlternativeChoice>> build() async => const [];

  @override
  Future<bool> choose({
    required String ingredientId,
    required String ingredientName,
    required ReplacementIngredient replacement,
    required AlternativeChoiceKind kind,
  }) async {
    final before = state.value ?? const <AlternativeChoice>[];
    final now = DateTime.utc(2026, 11, 27, 12);
    state = AsyncData([
      AlternativeChoice(
        id: 'c-${replacement.id}',
        ingredientId: ingredientId,
        ingredientName: ingredientName,
        replacementId: replacement.id,
        replacementName: replacement.name,
        kind: kind,
        createdAt: now,
        chosenAt: now,
      ),
      ...before,
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (fail) {
      state = AsyncData(before);
      return false;
    }
    return true;
  }
}
