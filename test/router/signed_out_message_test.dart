// ignore_for_file: invalid_use_of_internal_member
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/auth/auth_screen.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/app_host.dart';
import '../helpers/fakes.dart';
import '../helpers/reduce_motion.dart';

String _path(ProviderContainer c) =>
    c.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

/// Review Focus 5: the session expired while the app was in the
/// background. The sign-in screen shows „Du wurdest abgemeldet. Melde dich
/// wieder an – deine Einträge sind sicher."; a deliberate „Abmelden" shows
/// nothing.
void main() {
  late FakeAuthRepository auth;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      AppConstants.keyNotificationModalShown: true,
    });
    auth = FakeAuthRepository();
  });

  Future<ProviderContainer> pumpSignedIn(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    reduceMotion(tester);
    final container = ProviderContainer.test(
      overrides: baseOverrides(auth: auth),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AppTestHost(followAuth: true),
      ),
    );
    await tester.pumpAndSettle();
    container.read(routerProvider).go(RoutePaths.dashboard);
    await tester.pumpAndSettle();
    expect(_path(container), RoutePaths.dashboard);
    return container;
  }

  testWidgets('the server ends the session: the sign-in screen says so', (
    tester,
  ) async {
    final c = await pumpSignedIn(tester);

    auth.simulateServerSignOut();
    await tester.pumpAndSettle();

    expect(_path(c), RoutePaths.auth);
    expect(find.text(ErrorCopy.signedOut), findsOneWidget);
    expect(
      find.text(
        'Du wurdest abgemeldet. Melde dich wieder an – deine Einträge sind '
        'sicher.',
      ),
      findsOneWidget,
    );

    // Back to the welcome screen: the message is dismissed, no loop.
    await tester.tap(find.byKey(AuthScreen.backButtonKey));
    await tester.pumpAndSettle();
    expect(_path(c), RoutePaths.welcome);
    expect(c.read(signedOutByServerProvider), isFalse);
  });

  testWidgets('a deliberate „Abmelden" shows nothing', (tester) async {
    final c = await pumpSignedIn(tester);

    await c.read(authNotifierProvider.notifier).signOut();
    await tester.pumpAndSettle();

    expect(_path(c), RoutePaths.welcome);
    c.read(routerProvider).go(RoutePaths.auth);
    await tester.pumpAndSettle();
    expect(find.byType(AuthScreen), findsOneWidget);
    expect(find.text(ErrorCopy.signedOut), findsNothing);
  });
}
