import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:belly_buddy/widgets/common/discard_guard.dart';

import '../../helpers/app_host.dart' show germanRouterApp;

Future<void> _pump(WidgetTester tester, {required bool dirty}) async {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home-sentinel')),
      ),
      GoRoute(
        path: '/form',
        builder: (_, _) => DiscardGuard(
          dirty: dirty,
          child: Scaffold(
            appBar: AppBar(
              leading: Builder(
                builder: (context) => IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
            ),
            body: const Text('form'),
          ),
        ),
      ),
    ],
  );
  await tester.pumpWidget(germanRouterApp(router));
  await tester.pumpAndSettle();
  router.push('/form');
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('clean: back pops without asking', (tester) async {
    await _pump(tester, dirty: false);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsNothing);
    expect(find.text('home-sentinel'), findsOneWidget);
  });

  testWidgets('dirty: back asks; „Weiter bearbeiten" stays', (tester) async {
    await _pump(tester, dirty: true);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    expect(find.text('Deine Änderungen gehen verloren.'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsNothing);
    expect(find.text('form'), findsOneWidget);
  });

  testWidgets('dirty: „Verwerfen" leaves', (tester) async {
    await _pump(tester, dirty: true);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verwerfen'));
    await tester.pumpAndSettle();
    expect(find.text('form'), findsNothing);
    expect(find.text('home-sentinel'), findsOneWidget);
  });
}
