import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/router/widget_link.dart';
import 'package:belly_buddy/widgets/log_sheet/log_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/app_host.dart';
import '../helpers/fakes.dart';

/// The platform opening [location] (a deep link while the app runs).
/// [settle] false: the welcome screen's Buddy never settles; pump a while.
Future<void> _pushRoute(
  WidgetTester tester,
  String location, {
  bool settle = true,
}) async {
  const codec = JSONMethodCodec();
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/navigation',
    codec.encodeMethodCall(
      MethodCall('pushRouteInformation', {'location': location, 'state': null}),
    ),
    (_) {},
  );
  settle
      ? await tester.pumpAndSettle()
      : await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  group('widgetLinkRedirect', () {
    test('the widget\'s links lead to Home, the „+" with the sheet', () {
      expect(
        widgetLinkRedirect(Uri.parse('bellybuddy://widget/home')),
        RoutePaths.dashboard,
      );
      expect(
        widgetLinkRedirect(Uri.parse('bellybuddy://widget/log')),
        '${RoutePaths.dashboard}?$openLogSheetParam=1',
      );
    });

    test('anything else is left alone', () {
      expect(widgetLinkRedirect(Uri.parse('/dashboard')), isNull);
      expect(widgetLinkRedirect(Uri.parse('/log')), isNull);
      expect(widgetLinkRedirect(Uri.parse('bellybuddy://widget/x')), isNull);
      expect(widgetLinkRedirect(Uri.parse('bellybuddy://other/log')), isNull);
      expect(widgetLinkRedirect(Uri.parse('https://widget/log')), isNull);
    });
  });

  group('the real router', () {
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      bool signedIn = true,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer.test(
        overrides: baseOverrides(auth: FakeAuthRepository(signedIn: signedIn)),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AppTestHost(),
        ),
      );
      signedIn
          ? await tester.pumpAndSettle()
          : await tester.pump(const Duration(seconds: 1));
      return container;
    }

    String path(ProviderContainer c) => c
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .toString();

    testWidgets('warm start: „+" opens Home with the sheet, once', (
      tester,
    ) async {
      final c = await pump(tester);
      expect(c.read(isAuthenticatedProvider), isTrue);

      await _pushRoute(tester, 'bellybuddy://widget/log');

      expect(find.byType(LogSheet), findsOneWidget);
      expect(path(c), RoutePaths.dashboard, reason: 'the request is consumed');
    });

    testWidgets('warm start: the rest opens Home without the sheet', (
      tester,
    ) async {
      final c = await pump(tester);
      await _pushRoute(tester, 'bellybuddy://widget/home');

      expect(find.byType(LogSheet), findsNothing);
      expect(path(c), RoutePaths.dashboard);
    });

    testWidgets('cold start with the „+" link opens the sheet', (tester) async {
      tester.platformDispatcher.defaultRouteNameTestValue =
          'bellybuddy://widget/log';
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      final c = await pump(tester);

      expect(find.byType(LogSheet), findsOneWidget);
      expect(path(c), RoutePaths.dashboard);
    });

    testWidgets('signed out: the normal start, no sheet', (tester) async {
      final c = await pump(tester, signedIn: false);
      await _pushRoute(tester, 'bellybuddy://widget/log', settle: false);

      expect(find.byType(LogSheet), findsNothing);
      expect(path(c), RoutePaths.welcome);
    });
  });
}
