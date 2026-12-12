import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/avoided_food.dart';
import 'package:belly_buddy/models/ingredient_search_result.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/avoided_foods_provider.dart';
import 'package:belly_buddy/providers/ingredient_autocomplete_provider.dart';
import 'package:belly_buddy/screens/patterns/widgets/avoid_list_section.dart';
import 'package:belly_buddy/screens/patterns/widgets/avoid_picker_sheet.dart';
import 'package:belly_buddy/screens/settings/widgets/avoid_list_settings_card.dart';
import 'package:belly_buddy/services/insights/test_copy.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/widgets/common/fodmap_info_sheet.dart';

import '../../../helpers/app_host.dart';

const _zwiebel = TestSubject('ingredient', 'zwiebel', 'Zwiebel');
const _lactose = TestSubject('group', 'lactose', 'Laktose');

class _FakeAvoided extends AvoidedFoodsNotifier {
  _FakeAvoided(this.initial);

  final List<AvoidedFood> initial;

  /// The next loads fail (each counted in [loads]).
  bool failLoad = false;
  int loads = 0;
  final added = <({TestSubject s, AvoidSource source})>[];
  final removed = <String>[];
  bool ok = true;

  @override
  Future<List<AvoidedFood>> build() async {
    loads++;
    if (failLoad) throw Exception('offline');
    return initial;
  }

  @override
  Future<bool> avoid(
    TestSubject s, {
    AvoidSource source = AvoidSource.manual,
    String? testId,
  }) async {
    added.add((s: s, source: source));
    if (!ok) return false;
    state = AsyncData([
      AvoidedFood(
        id: 'new${added.length}',
        subject: s,
        source: source,
        createdAt: DateTime(2026, 11, 29, 12),
      ),
      ...?state.value,
    ]);
    return true;
  }

  @override
  Future<bool> stopAvoiding(String id) async {
    removed.add(id);
    if (!ok) return false;
    state = AsyncData([
      for (final f in state.value ?? const <AvoidedFood>[])
        if (f.id != id) f,
    ]);
    return true;
  }
}

class _FakeSearch extends IngredientAutocompleteNotifier {
  final queries = <String>[];

  @override
  Future<void> searchIngredients(String query) async {
    queries.add(query);
    state = IngredientAutocompleteState(
      suggestions: query.trim().length < 2
          ? const []
          : const [
              IngredientSearchResult(
                id: 'i1',
                name: 'Zwiebel',
                matchedName: 'Zwiebel',
                isOwn: false,
              ),
              IngredientSearchResult(
                id: 'i2',
                name: 'Frühlingszwiebel',
                matchedName: 'Frühlingszwiebel',
                isOwn: false,
              ),
            ],
    );
  }
}

AvoidedFood _food(
  String id,
  TestSubject s, {
  AvoidSource source = AvoidSource.manual,
  DateTime? at,
}) => AvoidedFood(
  id: id,
  subject: s,
  source: source,
  testId: source == AvoidSource.test ? 't1' : null,
  // Noon local: the same day in any zone the test runs in.
  createdAt: at ?? DateTime(2026, 11, 28, 12),
);

Future<(_FakeAvoided, _FakeSearch)> _pump(
  WidgetTester tester, {
  bool available = true,
  List<AvoidedFood> list = const [],
  Widget section = const AvoidListSection(),
  bool failLoad = false,
}) async {
  final avoided = _FakeAvoided(list)..failLoad = failLoad;
  final search = _FakeSearch();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(body: ListView(children: [section])),
      ),
      GoRoute(
        path: '/other',
        builder: (_, _) => const Scaffold(body: Text('page:other')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        avoidListAvailableProvider.overrideWithValue(available),
        avoidedFoodsProvider.overrideWith(() => avoided),
        ingredientAutocompleteProvider.overrideWith(() => search),
      ],
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  return (avoided, search);
}

void main() {
  testWidgets('a row being stored has no × (no id to remove by yet)', (
    tester,
  ) async {
    await _pump(tester, list: [_food('local-0', _zwiebel)]);
    expect(find.textContaining('Zwiebel · seit'), findsOneWidget);
    expect(find.byKey(AvoidListSection.removeKey('local-0')), findsNothing);
  });

  testWidgets('a failed load: the error line and a retry that loads again', (
    tester,
  ) async {
    final (avoided, _) = await _pump(
      tester,
      list: [_food('a', _zwiebel)],
      failLoad: true,
    );
    expect(find.text(ErrorCopy.loadFailed('Deine Liste')), findsOneWidget);
    avoided.failLoad = false;
    await tester.tap(find.byKey(AvoidListSection.retryKey));
    await tester.pumpAndSettle();
    expect(find.text(ErrorCopy.loadFailed('Deine Liste')), findsNothing);
    expect(find.text('Zwiebel · seit 28. Nov'), findsOneWidget);
    expect(avoided.loads, 2);
  });

  testWidgets('list not open (policy): nothing at all', (tester) async {
    await _pump(tester, available: false, list: [_food('a', _zwiebel)]);
    expect(find.text('MEIDE ICH GERADE'), findsNothing);
    expect(find.byKey(AvoidListSection.addKey), findsNothing);
    expect(find.textContaining('Zwiebel'), findsNothing);
  });

  testWidgets('rows „Name · seit d. MMM" (+ „nach deinem Test"), newest '
      'first, with „Etwas hinzufügen"', (tester) async {
    await _pump(
      tester,
      list: [
        _food('b', _lactose, source: AvoidSource.test),
        _food('a', _zwiebel, at: DateTime(2026, 11, 3, 12)),
      ],
    );
    expect(find.text('MEIDE ICH GERADE'), findsOneWidget);
    final lactose = find.text('Laktose · seit 28. Nov · nach deinem Test');
    final onion = find.text('Zwiebel · seit 3. Nov');
    expect(lactose, findsOneWidget);
    expect(onion, findsOneWidget);
    expect(
      tester.getTopLeft(lactose).dy,
      lessThan(tester.getTopLeft(onion).dy),
    );
    expect(find.text(TestCopy.avoidAdd), findsOneWidget);
  });

  testWidgets('× reads „… nicht mehr meiden", is 48 square and removes '
      'the row', (tester) async {
    final handle = tester.ensureSemantics();
    final (avoided, _) = await _pump(tester, list: [_food('a', _zwiebel)]);
    expect(find.bySemanticsLabel('Zwiebel nicht mehr meiden'), findsOneWidget);
    final x = find.byKey(AvoidListSection.removeKey('a'));
    expect(tester.getSize(x).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(x).height, greaterThanOrEqualTo(48));
    await tester.tap(x);
    await tester.pumpAndSettle();
    expect(avoided.removed, ['a']);
    expect(find.text('Zwiebel · seit 28. Nov'), findsNothing);
    handle.dispose();
  });

  testWidgets('a failed removal says so', (tester) async {
    final (avoided, _) = await _pump(tester, list: [_food('a', _zwiebel)]);
    avoided.ok = false;
    await tester.tap(find.byKey(AvoidListSection.removeKey('a')));
    await tester.pumpAndSettle();
    expect(find.text(ErrorCopy.generic), findsOneWidget);
  });

  testWidgets('„Nochmal" after the section left: nothing happens, no error', (
    tester,
  ) async {
    final (avoided, _) = await _pump(tester, list: [_food('a', _zwiebel)]);
    avoided.ok = false;
    await tester.tap(find.byKey(AvoidListSection.removeKey('a')));
    await tester.pump();
    GoRouter.of(tester.element(find.byType(AvoidListSection))).go('/other');
    await tester.pumpAndSettle();
    final retry = find.text(ErrorCopy.retryShort);
    expect(find.byType(AvoidListSection), findsNothing);
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(avoided.removed, ['a']);
  });

  testWidgets('closing the picker without a pick empties the shared search', (
    tester,
  ) async {
    final (avoided, search) = await _pump(tester);
    await tester.tap(find.byKey(AvoidListSection.addKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(AvoidPickerSheet.searchKey), 'zwieb');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byKey(AvoidPickerSheet.resultKey('i1')), findsOneWidget);
    // Back closes the sheet.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(TestCopy.avoidPickerTitle), findsNothing);
    expect(search.queries.last, '');
    expect(avoided.added, isEmpty);
  });

  testWidgets('„Etwas hinzufügen": a FODMAP group is added by hand; listed '
      'ones are not offered', (tester) async {
    final (avoided, _) = await _pump(
      tester,
      list: [_food('a', TestCopy.groups.first)],
    );
    await tester.tap(find.byKey(AvoidListSection.addKey));
    await tester.pumpAndSettle();
    expect(find.text(TestCopy.avoidPickerTitle), findsOneWidget);
    // Fruktane is on the list already.
    expect(find.byKey(AvoidPickerSheet.groupKey('fructans')), findsNothing);
    await tester.tap(find.byKey(AvoidPickerSheet.groupKey('lactose')));
    await tester.pumpAndSettle();
    expect(avoided.added.single.s, _lactose);
    expect(avoided.added.single.source, AvoidSource.manual);
    expect(find.text('Laktose · seit 29. Nov'), findsOneWidget);
  });

  testWidgets('„Was heißt das?" under the groups opens the FODMAP info', (
    tester,
  ) async {
    final (avoided, _) = await _pump(tester);
    await tester.tap(find.byKey(AvoidListSection.addKey));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(FodmapInfoLink.linkKey));
    await tester.tap(find.byKey(FodmapInfoLink.linkKey));
    await tester.pumpAndSettle();
    expect(find.byType(FodmapInfoSheet), findsOneWidget);
    expect(avoided.added, isEmpty);
    // Back closes the info, then the picker (it empties the search).
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(TestCopy.avoidPickerTitle), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets('„Etwas hinzufügen": an ingredient from the search', (
    tester,
  ) async {
    final (avoided, search) = await _pump(tester);
    await tester.tap(find.byKey(AvoidListSection.addKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(AvoidPickerSheet.searchKey), 'zwieb');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(search.queries, contains('zwieb'));
    await tester.tap(find.byKey(AvoidPickerSheet.resultKey('i1')));
    await tester.pumpAndSettle();
    expect(avoided.added.single.s, _zwiebel);
    expect(find.text('Zwiebel · seit 29. Nov'), findsOneWidget);
  });

  testWidgets('a failed add says so', (tester) async {
    final (avoided, _) = await _pump(tester);
    avoided.ok = false;
    await tester.tap(find.byKey(AvoidListSection.addKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(AvoidPickerSheet.groupKey('lactose')));
    await tester.pumpAndSettle();
    expect(find.text(ErrorCopy.generic), findsOneWidget);
  });

  group('Profil card', () {
    testWidgets('open: „Meide ich gerade" with the rows', (tester) async {
      await _pump(
        tester,
        list: [_food('a', _zwiebel)],
        section: const AvoidListSettingsCard(),
      );
      expect(find.text(TestCopy.avoidListTitle), findsOneWidget);
      expect(find.text('Zwiebel · seit 28. Nov'), findsOneWidget);
    });

    testWidgets('not open: nothing', (tester) async {
      await _pump(
        tester,
        available: false,
        list: [_food('a', _zwiebel)],
        section: const AvoidListSettingsCard(),
      );
      expect(find.text(TestCopy.avoidListTitle), findsNothing);
      expect(find.byKey(AvoidListSection.addKey), findsNothing);
    });
  });
}
