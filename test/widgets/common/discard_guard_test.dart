import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:belly_buddy/widgets/common/discard_guard.dart';

import '../../helpers/app_host.dart' show germanRouterApp;

Future<void> _pump(
  WidgetTester tester, {
  required bool dirty,
  Future<bool> Function()? onKeepDraft,
  Future<void> Function()? onDiscard,
}) async {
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
          onKeepDraft: onKeepDraft,
          onDiscard: onDiscard,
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

  group('with a draft to keep', () {
    testWidgets('„Entwurf behalten" between the two; it keeps and leaves', (
      tester,
    ) async {
      var kept = 0;
      await _pump(
        tester,
        dirty: true,
        onKeepDraft: () async {
          kept++;
          return true;
        },
      );
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      final labels = [
        for (final b in tester.widgetList<TextButton>(find.byType(TextButton)))
          (b.child! as Text).data,
      ];
      expect(labels, ['Weiter bearbeiten', 'Entwurf behalten', 'Verwerfen']);

      await tester.tap(find.text(keepDraftLabel));
      await tester.pumpAndSettle();
      expect(kept, 1);
      expect(find.text('home-sentinel'), findsOneWidget);
    });

    testWidgets('a draft that could not be kept stays', (tester) async {
      await _pump(tester, dirty: true, onKeepDraft: () async => false);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.tap(find.text(keepDraftLabel));
      await tester.pumpAndSettle();
      expect(find.text('form'), findsOneWidget);
    });

    testWidgets('„Verwerfen" runs onDiscard and leaves', (tester) async {
      var discarded = 0;
      await _pump(
        tester,
        dirty: true,
        onKeepDraft: () async => true,
        onDiscard: () async => discarded++,
      );
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verwerfen'));
      await tester.pumpAndSettle();
      expect(discarded, 1);
      expect(find.text('home-sentinel'), findsOneWidget);
    });
  });
}
