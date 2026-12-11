import 'package:belly_buddy/screens/welcome/welcome_screen.dart';
import 'package:flutter_test/flutter_test.dart';

// The welcome screen's animated Buddy ticks every frame, so `pumpAndSettle`
// never settles while it is on screen: these helpers pump in steps instead.
// Once the app has navigated away from it, `pumpAndSettle` works again.

/// Pumps in [step]s until [finder] matches; fails after [timeout].
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
  Duration step = const Duration(milliseconds: 100),
}) async {
  final steps = timeout.inMicroseconds ~/ step.inMicroseconds;
  for (var i = 0; i < steps && finder.evaluate().isEmpty; i++) {
    await tester.pump(step);
  }
  expect(finder, findsWidgets, reason: 'not shown within $timeout');
}

/// Waits until the welcome screen with its sleeping Buddy can be tapped (the
/// app's splash overlay is gone). Use it instead of `pumpAndSettle` after
/// `pumpWidget` when the app starts signed out.
Future<void> pumpUntilWelcome(WidgetTester tester) async {
  await pumpUntilFound(tester, find.byKey(WelcomeScreen.hintKey));
  await pumpUntilFound(
    tester,
    find.byKey(WelcomeScreen.signInButtonKey).hitTestable(),
  );
}

/// Checks that „Los geht's" ([WelcomeScreen.registrationButtonKey]) can be
/// tapped; it is there from the first frame, so there is nothing to wait for.
Future<void> finishWelcomeStory(WidgetTester tester) async {
  final button = find.byKey(WelcomeScreen.registrationButtonKey);
  if (button.hitTestable().evaluate().isNotEmpty) return;
  fail('„Los geht\'s" is not tappable on the welcome screen');
}
