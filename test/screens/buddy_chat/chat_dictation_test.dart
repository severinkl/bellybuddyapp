import 'dart:async';

import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/dictation_provider.dart';
import 'package:belly_buddy/providers/outbox_triggers_provider.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_notice.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_chat_screen.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_input_bar.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_mic_button.dart';
import 'package:belly_buddy/utils/url_utils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_host.dart';
import '../../helpers/buddy_chat_fakes.dart';
import '../../helpers/dictation_fakes.dart';

void main() {
  late FakeDictationService service;
  late FakeBuddyChatNotifier chat;

  Future<void> pump(
    WidgetTester tester, {
    bool startDictation = false,
    BuddyChatState state = const BuddyChatState(),
    List<Override> overrides = const [],
  }) async {
    chat = FakeBuddyChatNotifier(state);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => BuddyChatScreen(startDictation: startDictation),
        ),
      ],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer.test(
      overrides: [
        buddyChatProvider.overrideWith(() => chat),
        dictationServiceProvider.overrideWithValue(service),
        ...overrides,
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: germanRouterApp(router),
      ),
    );
    await tester.pumpAndSettle();
  }

  String field(WidgetTester tester) => tester
      .widget<TextField>(find.byKey(ChatInputBar.fieldKey))
      .controller!
      .text;

  Future<void> tapMic(WidgetTester tester) async {
    await tester.tap(find.byKey(ChatMicButtonKeys.button));
    await tester.pumpAndSettle();
  }

  Future<void> say(WidgetTester tester, String text) async {
    service.say(text);
    await tester.pump();
    await tester.pump();
  }

  setUp(() => service = FakeDictationService());

  testWidgets('no permission is asked before the first tap', (tester) async {
    await pump(tester);
    expect(service.availableCalls, 0);
    expect(find.byKey(ChatMicButtonKeys.button), findsOneWidget);
    expect(find.bySemanticsLabel('Diktat starten'), findsOneWidget);
  });

  testWidgets('tap starts; partials follow the existing text; tap stops', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Heute');
    await tapMic(tester);
    expect(service.listening, isTrue);
    expect(find.bySemanticsLabel('Diktat beenden'), findsOneWidget);

    await say(tester, 'ich');
    expect(field(tester), 'Heute ich');
    await say(tester, 'ich habe Reis gegessen');
    expect(field(tester), 'Heute ich habe Reis gegessen');

    await tapMic(tester);
    expect(service.stops, 1);
    await say(tester, 'ich habe Reis gegessen.');
    await service.finish();
    await tester.pump();
    expect(field(tester), 'Heute ich habe Reis gegessen.');
    expect(chat.sent, isEmpty);
    expect(find.bySemanticsLabel('Diktat starten'), findsOneWidget);
  });

  testWidgets('dictation stops filling at 4000 characters and stops', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'a' * 3990);
    await tester.pump();
    await tapMic(tester);
    await say(tester, 'Heute gab es Reis mit Gemüse');

    expect(field(tester).runes.length, 4000);
    expect(field(tester), endsWith(' Heute gab'));
    expect(service.stops, 1);
  });

  testWidgets('editing by hand stops listening and keeps the field', (
    tester,
  ) async {
    await pump(tester);
    await tapMic(tester);
    await say(tester, 'Reis');
    await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Reis und Fisch');
    await tester.pump();
    expect(service.listening, isFalse);
    await say(tester, 'Reis mehr');
    expect(field(tester), 'Reis und Fisch');
    expect(find.bySemanticsLabel('Diktat starten'), findsOneWidget);
  });

  testWidgets('sending stops listening and sends what the field shows', (
    tester,
  ) async {
    await pump(tester);
    await tapMic(tester);
    await say(tester, 'Mir geht es gut');
    await tester.tap(find.byKey(ChatInputBar.sendKey));
    await tester.pump();
    expect(chat.sent, ['Mir geht es gut']);
    expect(service.listening, isFalse);
    await say(tester, 'noch mehr');
    expect(field(tester), '');
  });

  testWidgets('dictation works while a reply runs', (tester) async {
    await pump(tester, state: const BuddyChatState(sending: true));
    await tapMic(tester);
    expect(service.listening, isTrue);
  });

  testWidgets('denied: the line with a button to the settings', (tester) async {
    service
      ..isAvailable = false
      ..isPermitted = false;
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      appSettingsChannel,
      (call) async {
        calls.add(call.method);
        return true;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        appSettingsChannel,
        null,
      ),
    );
    await pump(tester);
    await tapMic(tester);

    expect(
      find.text(
        'Ich darf dein Mikrofon gerade nicht benutzen. '
        'Du kannst das in den Einstellungen ändern.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(ChatMicButtonKeys.button), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Einstellungen'));
    await tester.pumpAndSettle();
    expect(calls, ['openAppSettings']);

    // Tapped again: told again.
    await tapMic(tester);
    expect(service.availableCalls, 2);
    expect(find.textContaining('Mikrofon'), findsOneWidget);
  });

  testWidgets('unavailable: the mic button goes, one quiet line says why', (
    tester,
  ) async {
    service
      ..isAvailable = false
      ..isPermitted = true;
    await pump(tester);
    await tapMic(tester);

    expect(find.byKey(ChatMicButtonKeys.button), findsNothing);
    expect(
      find.text(
        'Diktieren geht auf diesem Gerät leider nicht. Du kannst tippen.',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Einstellungen'), findsNothing);
  });

  testWidgets('leaving the screen stops listening', (tester) async {
    await pump(tester);
    await tapMic(tester);
    expect(service.listening, isTrue);
    final stops = service.stops;

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(service.stops, greaterThan(stops));
    expect(service.listening, isFalse);
  });

  testWidgets('a hand edit while the final result is awaited drops it', (
    tester,
  ) async {
    await pump(tester);
    await tapMic(tester);
    await say(tester, 'Reis');
    await tapMic(tester); // graceful stop: the final result is awaited
    await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Reis und Fisch');
    await tester.pump();
    await say(tester, 'Reis.');
    expect(field(tester), 'Reis und Fisch');
  });

  testWidgets('going offline while listening stops it; the mic stays tappable', (
    tester,
  ) async {
    final changes = StreamController<List<ConnectivityResult>>.broadcast();
    addTearDown(changes.close);
    await pump(
      tester,
      overrides: [
        connectivityChangesProvider.overrideWithValue(changes.stream),
      ],
    );
    await tapMic(tester);
    await say(tester, 'Reis');

    changes.add([ConnectivityResult.none]);
    await tester.pumpAndSettle();

    expect(find.text(ChatNotice.offline), findsOneWidget);
    expect(find.bySemanticsLabel('Diktat starten'), findsOneWidget);
    expect(service.stops, 1);
    await say(tester, 'Reis jetzt');
    expect(field(tester), 'Reis jetzt', reason: 'the final result lands');

    // Listening while offline began (started from the pill): the button still stops.
    await tester.pumpWidget(
      germanApp(
        Scaffold(
          body: ChatInputBar(
            onSend: (_) => true,
            onMic: () {},
            enabled: false,
            dictating: true,
          ),
        ),
      ),
    );
    expect(
      tester
          .widget<GestureDetector>(find.byKey(ChatMicButtonKeys.button))
          .onTap,
      isNotNull,
    );
  });

  testWidgets('the recogniser timing out ends listening, text stays', (
    tester,
  ) async {
    await pump(tester);
    await tapMic(tester);
    await say(tester, 'Hallo');
    await service.finish();
    await tester.pump();
    expect(field(tester), 'Hallo');
    expect(find.bySemanticsLabel('Diktat starten'), findsOneWidget);
  });

  testWidgets('a recogniser error keeps the text quietly', (tester) async {
    await pump(tester);
    await tapMic(tester);
    await say(tester, 'Hallo');
    service.fail();
    await tester.pump();
    expect(field(tester), 'Hallo');
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets(
    'dictation from the pill starts listening once the chat is loaded',
    (tester) async {
      await pump(tester, startDictation: true);
      expect(service.listens, 1);
      expect(service.listening, isTrue);
    },
  );

  testWidgets('dictation from the pill, unavailable: only hides the button', (
    tester,
  ) async {
    service.isAvailable = false;
    await pump(tester, startDictation: true);
    expect(service.listens, 0);
    expect(find.byKey(ChatMicButtonKeys.button), findsNothing);
  });

  group('the button', () {
    testWidgets('pulses while listening, still with reduced motion', (
      tester,
    ) async {
      ChatMicButton.pulseEnabled = true;
      addTearDown(() => ChatMicButton.pulseEnabled = false);
      await tester.pumpWidget(
        germanApp(
          Scaffold(body: ChatMicButton(listening: true, onPressed: () {})),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(ChatMicButtonKeys.pulse), findsOneWidget);

      await tester.pumpWidget(
        germanApp(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: ChatMicButton(listening: true, onPressed: () {}),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(ChatMicButtonKeys.pulse), findsNothing);
      expect(find.byIcon(Icons.mic), findsOneWidget);
    });

    testWidgets('is disabled offline', (tester) async {
      await tester.pumpWidget(
        germanApp(
          Scaffold(
            body: ChatInputBar(
              onSend: (_) => true,
              onMic: () {},
              enabled: false,
            ),
          ),
        ),
      );
      final b = tester.widget<GestureDetector>(
        find.byKey(ChatMicButtonKeys.button),
      );
      expect(b.onTap, isNull);
    });
  });
}

/// [child] in the app's German theme and localizations.
Widget germanApp(Widget child) => MaterialApp(
  locale: germanLocale,
  localizationsDelegates: germanLocalizations,
  supportedLocales: const [germanLocale],
  home: child,
);
