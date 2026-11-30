import 'dart:async';

import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/recipes/collection_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/app_host.dart';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  testWidgets('„Rezepte ohne" pushed from a root-level page (the test '
      'result): the collection opens, back returns to the page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer.test(overrides: baseOverrides());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AppTestHost(),
      ),
    );
    await tester.pumpAndSettle();
    final router = container.read(routerProvider)..go(RoutePaths.dashboard);
    await tester.pumpAndSettle();
    unawaited(router.push(RoutePaths.progress));
    await tester.pumpAndSettle();

    unawaited(
      router.push(
        RoutePaths.collectionWithout(
          kind: 'ingredient',
          key: 'zwiebel',
          name: 'Zwiebel',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(CollectionScreen), findsOneWidget);
    expect(find.byKey(CollectionScreen.withoutChipKey), findsOneWidget);
    expect(find.text('ohne Zwiebel'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(router.state.uri.path, RoutePaths.progress);
  });
}
