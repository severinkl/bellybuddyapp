import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_event.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_photo.dart';
import 'package:belly_buddy/models/chat/chat_quota.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_chat_screen.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_bubble.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_input_bar.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_link.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_photo_picking.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/services/photo_picker.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/widgets/common/circle_icon_button.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app_host.dart';
import '../../helpers/buddy_chat_fakes.dart';
import '../../helpers/fake_photo_picker.dart';
import '../../helpers/logs.dart';
import '../../helpers/riverpod_helpers.dart';

/// A 1x1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// The most bytes of a JPEG whose data URL (`data:image/jpeg;base64,` and
/// four characters per three bytes) stays within 5 * 1024 * 1024 characters:
/// 23 + 4 * ceil(n / 3) <= 5242880.
const _maxJpegBytes = 3932142;

const _quota = ChatQuota(plus: false, dayLeft: 10);

ChatCard _mealCard(String id, {required bool hasPhoto}) =>
    testChatCard(id, ChatCardKind.meal, {
      'title': 'Porridge',
      'ingredients': [
        {'name': 'Hafer', 'fodmaps': <String>[]},
      ],
      'tracked_at': '2026-12-06T07:30:00+00:00',
      'has_photo': hasPhoto,
    }, groupId: id);

ChatMessage _user(String id, {String text = 'Mein Teller', bool had = true}) =>
    testChatMessage(
      id,
      role: ChatRole.user,
      text: text,
    ).copyWith(hadImage: had);

/// A service whose `send` answers with what the test queues in [turns]
/// (a list of events per turn, or an exception thrown by the stream).
class _PhotoService extends Fake implements BuddyChatService {
  final turns = <List<Object>>[];

  /// While set, `send` streams these events (a turn that keeps running).
  Stream<ChatEvent>? hold;

  /// What `state` answers.
  var stateMessages = <ChatMessage>[];
  final sent = <({String text, Uint8List? image, String? mime})>[];

  @override
  Future<ChatStateDto> state({
    String? before,
    int limit = 50,
    String? reminderId,
  }) async => ChatStateDto(
    enabled: true,
    messages: stateMessages,
    hasMore: false,
    chips: const [],
    quota: _quota,
    busy: false,
  );

  @override
  Future<void> deleteMessage(String id) async {}

  @override
  Future<void> deleteConversation() async {}

  @override
  Stream<ChatEvent> send({
    required String text,
    Uint8List? image,
    String? imageMime,
  }) async* {
    sent.add((text: text, image: image, mime: imageMime));
    if (hold case final hold?) yield* hold;
    for (final e in turns.removeAt(0)) {
      if (e is ChatEvent) yield e;
      if (e is Exception) throw e;
    }
  }
}

/// A picked file whose bytes cannot be read (gone meanwhile).
class _UnreadableXFile extends MemoryXFile {
  _UnreadableXFile() : super(Uint8List(0), 'teller.jpg');

  @override
  Future<Uint8List> readAsBytes() =>
      Future.error(const FileSystemException('gone'));
}

/// [child] in the app's German theme and localizations.
Widget germanApp(Widget child) => MaterialApp(
  locale: germanLocale,
  localizationsDelegates: germanLocalizations,
  supportedLocales: const [germanLocale],
  home: child,
);

void main() {
  group('the chat provider keeps the photo in memory', () {
    late _PhotoService service;
    late ProviderContainer container;
    late SwitchableUserId user;

    setUp(() {
      captureLogs();
      SharedPreferences.setMockInitialValues({});
      service = _PhotoService();
      user = SwitchableUserId();
      container = createContainer(
        overrides: [
          buddyChatServiceProvider.overrideWithValue(service),
          user.override,
        ],
      );
      container.listen(buddyChatProvider, (_, _) {});
    });

    BuddyChatNotifier notifier() => container.read(buddyChatProvider.notifier);
    BuddyChatState current() => container.read(buddyChatProvider).requireValue;

    Future<void> sendTurn(
      String n, {
      bool hasPhotoCard = false,
      Uint8List? image,
    }) async {
      service.turns.add([
        ChatStarted(_user('u$n')),
        ChatDone(
          testChatMessage(
            'b$n',
            cards: [if (hasPhotoCard) _mealCard('c$n', hasPhoto: true)],
          ),
          _quota,
        ),
      ]);
      await notifier().send(
        'Teller $n',
        photo: ChatPhoto(
          bytes: image ?? Uint8List.fromList([int.parse(n)]),
          mime: 'image/png',
        ),
      );
    }

    test('send hands bytes and mime to the service', () async {
      await container.read(buddyChatProvider.future);
      await sendTurn('1');

      expect(service.sent.single.image, [1]);
      expect(service.sent.single.mime, 'image/png');
      expect(current().photoTurns.photoOfMessage('u1')!.bytes, [1]);
    });

    test('a meal card with has_photo gets the bytes of its turn', () async {
      await container.read(buddyChatProvider.future);
      await sendTurn('1', hasPhotoCard: true);
      await sendTurn('2');

      expect(current().photoTurns.photoOfCard('c1')!.bytes, [1]);
      expect(current().photoTurns.photoOfCard('c1')!.ext, 'png');
      expect(current().photoTurns.photoOfCard('other'), isNull);
    });

    test('only the last three photo turns stay', () async {
      await container.read(buddyChatProvider.future);
      for (final n in ['1', '2', '3', '4']) {
        await sendTurn(n, hasPhotoCard: true);
      }

      expect(current().photoTurns.photoOfMessage('u1'), isNull);
      expect(current().photoTurns.photoOfCard('c1'), isNull);
      expect(current().photoTurns.photoOfCard('c4'), isNotNull);
      expect(current().photoTurns, hasLength(3));
    });

    test('a photo with no text is sent', () async {
      await container.read(buddyChatProvider.future);
      service.turns.add([
        ChatStarted(_user('u1', text: '')),
        ChatDone(testChatMessage('b1'), _quota),
      ]);
      await notifier().send(
        '',
        photo: ChatPhoto(bytes: _png, mime: 'image/png'),
      );

      expect(service.sent.single.text, '');
      expect(current().messages.first.id, 'u1');
    });

    test('a failed turn hands the photo back with the text', () async {
      await container.read(buddyChatProvider.future);
      service.turns.add([
        ChatStarted(_user('u1')),
        const ChatFailed('ai_unavailable', 'Gerade nicht erreichbar.'),
      ]);
      await notifier().send(
        'Teller',
        photo: ChatPhoto(bytes: _png, mime: 'image/png'),
      );

      expect(current().unsentText, 'Teller');
      expect(current().unsentPhoto!.bytes, _png);
      expect(current().photoTurns, isEmpty);
      expect(current().messages, isEmpty);
    });

    test('two photo turns each keep their own photo', () async {
      await container.read(buddyChatProvider.future);
      await sendTurn('1', hasPhotoCard: true);
      await sendTurn('2', hasPhotoCard: true);

      expect(current().photoTurns.photoOfCard('c1')!.bytes, [1]);
      expect(current().photoTurns.photoOfCard('c2')!.bytes, [2]);
    });

    test('a user change lets go of every photo', () async {
      await container.read(buddyChatProvider.future);
      await sendTurn('1', hasPhotoCard: true);

      user.set(container, 'someone-else');
      await container.read(buddyChatProvider.future);

      expect(current().photoTurns, isEmpty);
      expect(current().photoTurns.photoOfCard('c1'), isNull);
    });

    test('deleting the conversation lets go of every photo', () async {
      await container.read(buddyChatProvider.future);
      await sendTurn('1', hasPhotoCard: true);
      await sendTurn('2', hasPhotoCard: true);

      await notifier().deleteConversation();

      expect(current().photoTurns, isEmpty);
      expect(current().photoTurns.photoOfCard('c2'), isNull);
    });

    test('deleting the conversation drops the restored photo too', () async {
      await container.read(buddyChatProvider.future);
      service.turns.add([
        ChatStarted(_user('u1')),
        const ChatFailed('ai_unavailable', 'Gerade nicht erreichbar.'),
      ]);
      await notifier().send(
        'Teller',
        photo: ChatPhoto(bytes: _png, mime: 'image/png'),
      );

      await notifier().deleteConversation();

      expect(current().unsentPhoto, isNull);
    });

    test(
      'deleting the user message drops its photo, the others stay',
      () async {
        await container.read(buddyChatProvider.future);
        await sendTurn('1', hasPhotoCard: true);
        await sendTurn('2', hasPhotoCard: true);

        await notifier().deleteMessage('u1');

        expect(current().photoTurns.photoOfMessage('u1'), isNull);
        expect(current().photoTurns.photoOfCard('c1'), isNull);
        expect(current().photoTurns.photoOfCard('c2')!.bytes, [2]);
      },
    );

    test('deleting the reply drops the photo its cards would save', () async {
      await container.read(buddyChatProvider.future);
      await sendTurn('1', hasPhotoCard: true);
      await sendTurn('2', hasPhotoCard: true);

      await notifier().deleteMessage('b2');

      expect(current().photoTurns.photoOfCard('c2'), isNull);
      expect(current().photoTurns.photoOfCard('c1')!.bytes, [1]);
    });

    test('a turn recovered through a reload: its reply\'s meal card saves '
        'with the kept photo', () async {
      await container.read(buddyChatProvider.future);
      // The stream breaks after `start`; the server did store the turn.
      service.stateMessages = [
        _user('u1'),
        testChatMessage('b1', cards: [_mealCard('c1', hasPhoto: true)]),
      ];
      service.turns.add([
        ChatStarted(_user('u1')),
        const ChatException(
          status: 0,
          code: ChatException.connectionLost,
          message: 'lost',
        ),
      ]);
      await notifier().send(
        'Teller',
        photo: ChatPhoto(bytes: _png, mime: 'image/png'),
      );

      expect(current().messages.map((m) => m.id), ['u1', 'b1']);
      expect(current().photoTurns.photoOfCard('c1')!.bytes, _png);
      expect(current().photoTurns.photoOfMessage('u1')!.bytes, _png);

      // A refresh changes nothing about that.
      await notifier().refresh();
      expect(current().photoTurns.photoOfCard('c1')!.bytes, _png);
    });

    test('lost before it started, recovered through a reload: the photo '
        'comes along all the same', () async {
      await container.read(buddyChatProvider.future);
      service.stateMessages = [
        _user('u1', text: 'Teller'),
        testChatMessage('b1', cards: [_mealCard('c1', hasPhoto: true)]),
      ];
      service.turns.add([
        const ChatException(
          status: 0,
          code: ChatException.connectionLost,
          message: 'lost',
        ),
      ]);
      await notifier().send(
        'Teller',
        photo: ChatPhoto(bytes: _png, mime: 'image/png'),
      );

      expect(current().messages.map((m) => m.id), ['u1', 'b1']);
      expect(current().photoTurns.photoOfCard('c1')!.bytes, _png);
    });

    test('a user change drops the running turn\'s photo', () async {
      await container.read(buddyChatProvider.future);
      final hold = StreamController<ChatEvent>();
      service.hold = hold.stream;
      final running = notifier().send(
        'Teller',
        photo: ChatPhoto(bytes: _png, mime: 'image/jpeg'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(notifier().holdsTurnPhoto, isTrue);

      user.set(container, 'other-user');
      await container.read(buddyChatProvider.future);

      expect(notifier().holdsTurnPhoto, isFalse);
      await hold.close();
      await running;
    });

    test('a message without a photo leaves no unsent photo', () async {
      await container.read(buddyChatProvider.future);
      service.turns.add([
        const ChatFailed('ai_unavailable', 'Gerade nicht erreichbar.'),
      ]);
      await notifier().send('Nur Text');

      expect(current().unsentText, 'Nur Text');
      expect(current().unsentPhoto, isNull);
    });
  });

  group('the size limit is the data URL\'s', () {
    test('the boundary of a JPEG', () {
      expect(ChatPhoto.fits(_maxJpegBytes, 'image/jpeg'), isTrue);
      expect(ChatPhoto.fits(_maxJpegBytes + 1, 'image/jpeg'), isFalse);
      expect(
        ChatPhoto.dataUrlLength(_maxJpegBytes, 'image/jpeg'),
        lessThanOrEqualTo(5 * 1024 * 1024),
      );
      expect(
        ChatPhoto.dataUrlLength(_maxJpegBytes + 1, 'image/jpeg'),
        greaterThan(5 * 1024 * 1024),
      );
    });

    test('the length is the encoded one', () {
      for (final n in [0, 1, 2, 3, 4, 100]) {
        expect(
          ChatPhoto.dataUrlLength(n, 'image/png'),
          'data:image/png;base64,${base64Encode(Uint8List(n))}'.length,
        );
      }
    });

    test('PNG has a shorter prefix, other types never fit', () {
      expect(ChatPhoto.fits(_maxJpegBytes + 1, 'image/png'), isFalse);
      expect(ChatPhoto.fits(10, 'image/gif'), isFalse);
    });
  });

  group('ChatInputBar photo', () {
    Future<void> pump(
      WidgetTester tester, {
      Uint8List? photo,
      bool enabled = true,
      bool canSend = true,
      VoidCallback? onPhoto,
      VoidCallback? onRemove,
      bool Function(String text)? onSend,
    }) => tester.pumpWidget(
      germanApp(
        Scaffold(
          body: ChatInputBar(
            onSend: onSend ?? (_) => true,
            onPhoto: onPhoto ?? () {},
            photo: photo,
            onRemovePhoto: onRemove,
            enabled: enabled,
            canSend: canSend,
          ),
        ),
      ),
    );

    CircleIconButton button(WidgetTester tester, Key key) =>
        tester.widget<CircleIconButton>(
          find.byWidgetPredicate(
            (w) => w is CircleIconButton && w.tapKey == key,
          ),
        );

    testWidgets('the thumbnail shows with a remove control', (tester) async {
      var removed = 0;
      await pump(tester, photo: _png, onRemove: () => removed++);

      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
      expect(find.bySemanticsLabel('Dein Foto'), findsOneWidget);
      expect(find.bySemanticsLabel('Foto entfernen'), findsOneWidget);
      await tester.tap(find.byKey(ChatInputBar.removePhotoKey));
      expect(removed, 1);
    });

    testWidgets('a photo alone can be sent', (tester) async {
      final sent = <String>[];
      await pump(
        tester,
        photo: _png,
        onSend: (text) {
          sent.add(text);
          return true;
        },
      );

      expect(button(tester, ChatInputBar.sendKey).onPressed, isNotNull);
      await tester.tap(find.byKey(ChatInputBar.sendKey));
      expect(sent, ['']);
    });

    testWidgets('no text and no photo: not sendable', (tester) async {
      await pump(tester);

      expect(button(tester, ChatInputBar.sendKey).onPressed, isNull);
    });

    testWidgets('the photo button is named and disabled like sending', (
      tester,
    ) async {
      await pump(tester);
      expect(find.bySemanticsLabel('Foto hinzufügen'), findsOneWidget);
      expect(button(tester, ChatInputBar.photoKey).onPressed, isNotNull);

      await pump(tester, canSend: false);
      expect(button(tester, ChatInputBar.photoKey).onPressed, isNull);

      await pump(tester, enabled: false);
      expect(button(tester, ChatInputBar.photoKey).onPressed, isNull);
    });
  });

  group('ChatBubble photo', () {
    testWidgets('shows the photo from memory', (tester) async {
      await tester.pumpWidget(
        germanApp(
          Scaffold(
            body: ChatBubble(
              text: 'Mein Teller',
              fromUser: true,
              photo: _png,
              hadPhoto: true,
            ),
          ),
        ),
      );

      expect(find.byKey(ChatBubble.photoKey), findsOneWidget);
      expect(find.byKey(ChatBubble.photoTagKey), findsNothing);
      expect(find.text('Mein Teller'), findsOneWidget);
    });

    testWidgets('shows the Foto tag without the bytes', (tester) async {
      await tester.pumpWidget(
        germanApp(
          const Scaffold(
            body: ChatBubble(
              text: 'Mein Teller',
              fromUser: true,
              hadPhoto: true,
            ),
          ),
        ),
      );

      expect(find.byKey(ChatBubble.photoKey), findsNothing);
      expect(find.text('Foto'), findsOneWidget);
    });
  });

  group('the chat screen', () {
    Future<FakeBuddyChatNotifier> pump(
      WidgetTester tester, {
      FakePhotoPicker? picker,
      BuddyChatState? state,
    }) async {
      final fake = FakeBuddyChatNotifier(state ?? const BuddyChatState());
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const BuddyChatScreen()),
        ],
      );
      addTearDown(router.dispose);
      final container = ProviderContainer.test(
        overrides: [
          buddyChatProvider.overrideWith(() => fake),
          currentUserIdProvider.overrideWithValue(null),
          photoPickerProvider.overrideWithValue(picker ?? FakePhotoPicker()),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: germanRouterApp(router),
        ),
      );
      await tester.pumpAndSettle();
      return fake;
    }

    Future<void> choose(WidgetTester tester, String option) async {
      await tester.tap(find.byKey(ChatInputBar.photoKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option));
      await tester.pumpAndSettle();
    }

    testWidgets('picking shows the thumbnail, remove clears it', (
      tester,
    ) async {
      final picker = FakePhotoPicker(result: MemoryXFile(_png, 'teller.png'));
      await pump(tester, picker: picker);

      await choose(tester, 'Aus Galerie wählen');

      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
      expect(picker.picks.single.source, ImageSource.gallery);
      expect(picker.picks.single.maxWidth, PhotoPicker.mealMaxWidth);

      await tester.tap(find.byKey(ChatInputBar.removePhotoKey));
      await tester.pump();
      expect(find.byKey(ChatInputBar.photoPreviewKey), findsNothing);
    });

    testWidgets('the camera option picks from the camera', (tester) async {
      final picker = FakePhotoPicker(result: MemoryXFile(_png, 'a.jpg'));
      await pump(tester, picker: picker);

      await choose(tester, 'Foto aufnehmen');

      expect(picker.picks.single.source, ImageSource.camera);
    });

    testWidgets('send passes bytes and mime, then the thumbnail is gone', (
      tester,
    ) async {
      final picker = FakePhotoPicker(result: MemoryXFile(_png, 'teller.png'));
      final fake = await pump(tester, picker: picker);
      await choose(tester, 'Aus Galerie wählen');

      await tester.tap(find.byKey(ChatInputBar.sendKey));
      await tester.pumpAndSettle();

      expect(fake.sent, ['']);
      expect(fake.sentPhotos.single!.bytes, _png);
      expect(fake.sentPhotos.single!.mime, 'image/png');
      expect(find.byKey(ChatInputBar.photoPreviewKey), findsNothing);
    });

    testWidgets('a cancelled pick changes nothing and says nothing', (
      tester,
    ) async {
      await pump(tester, picker: FakePhotoPicker());

      await choose(tester, 'Aus Galerie wählen');

      expect(find.byKey(ChatInputBar.photoPreviewKey), findsNothing);
      expect(find.textContaining('Foto konnte'), findsNothing);
    });

    testWidgets('a picked file that cannot be read says so', (tester) async {
      captureLogs();
      await pump(tester, picker: FakePhotoPicker(result: _UnreadableXFile()));

      await choose(tester, 'Aus Galerie wählen');

      expect(tester.takeException(), isNull);
      expect(find.byKey(ChatInputBar.photoPreviewKey), findsNothing);
      expect(find.text(ErrorCopy.loadFailed('Das Bild')), findsOneWidget);
    });

    testWidgets('a denied camera says so and the chat still sends text', (
      tester,
    ) async {
      final picker = FakePhotoPicker(
        error: PlatformException(code: 'camera_access_denied'),
      );
      final fake = await pump(tester, picker: picker);

      await choose(tester, 'Foto aufnehmen');

      expect(
        find.text(
          'Ich darf gerade nicht auf deine Kamera zugreifen. '
          'Du kannst das in den Einstellungen ändern.',
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Hallo');
      await tester.pump();
      await tester.tap(find.byKey(ChatInputBar.sendKey));
      await tester.pumpAndSettle();
      expect(fake.sent, ['Hallo']);
      expect(fake.sentPhotos.single, isNull);
    });

    testWidgets('a photo too large is not attached', (tester) async {
      final picker = FakePhotoPicker(
        result: MemoryXFile(Uint8List(_maxJpegBytes + 1), 'gross.jpg'),
      );
      await pump(tester, picker: picker);

      await choose(tester, 'Aus Galerie wählen');

      expect(find.byKey(ChatInputBar.photoPreviewKey), findsNothing);
      expect(find.text(ChatPhotoCopy.unusable), findsOneWidget);
    });

    testWidgets('a photo of another type is not attached', (tester) async {
      final picker = FakePhotoPicker(result: MemoryXFile(_png, 'bild.gif'));
      await pump(tester, picker: picker);

      await choose(tester, 'Aus Galerie wählen');

      expect(find.byKey(ChatInputBar.photoPreviewKey), findsNothing);
      expect(find.text(ChatPhotoCopy.unusable), findsOneWidget);
    });

    testWidgets('a failed turn brings the photo back above the input', (
      tester,
    ) async {
      final fake = await pump(tester);

      fake.emit(
        fake.current.copyWith(
          failure: BuddyChatCopy.connectionLost,
          unsentText: 'Teller',
          unsentPhoto: ChatPhoto(bytes: _png, mime: 'image/png'),
        ),
      );
      await tester.pump();

      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(ChatInputBar.fieldKey))
            .controller!
            .text,
        'Teller',
      );
    });

    testWidgets('„Nochmal“ while a reply is waited for keeps text and photo', (
      tester,
    ) async {
      final fake = await pump(tester);
      fake.emit(
        fake.current.copyWith(
          failure: BuddyChatCopy.connectionLost,
          unsentText: 'Teller',
          unsentPhoto: ChatPhoto(bytes: _png, mime: 'image/png'),
        ),
      );
      await tester.pump();
      // Back after a while: the reload finds the server busy, the failure
      // line stays with the waiting state.
      fake.emit(fake.current.copyWith(sending: true));
      await tester.pump();
      expect(
        tester.widget<ChatLink>(find.byType(ChatLink)).onTap,
        isNull,
        reason: '„Nochmal“ is disabled like the send button',
      );

      await tester.tap(find.text(ErrorCopy.retryShort), warnIfMissed: false);
      await tester.pump();

      expect(fake.sent, isEmpty);
      expect(
        tester
            .widget<TextField>(find.byKey(ChatInputBar.fieldKey))
            .controller!
            .text,
        'Teller',
      );
      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
    });

    testWidgets('a send the chat refuses keeps the text and photo', (
      tester,
    ) async {
      final picker = FakePhotoPicker(result: MemoryXFile(_png, 'teller.png'));
      final fake = await pump(tester, picker: picker);
      await choose(tester, 'Aus Galerie wählen');
      await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Teller');
      fake.refuseSends = true;

      await tester.tap(find.byKey(ChatInputBar.sendKey));
      await tester.pumpAndSettle();

      expect(fake.sent, isEmpty);
      expect(
        tester
            .widget<TextField>(find.byKey(ChatInputBar.fieldKey))
            .controller!
            .text,
        'Teller',
      );
      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
    });

    testWidgets('a photo-only failure leaves a focused field\'s selection', (
      tester,
    ) async {
      final fake = await pump(tester);
      await tester.tap(find.byKey(ChatInputBar.fieldKey));
      await tester.pump();
      final field = tester.widget<TextField>(find.byKey(ChatInputBar.fieldKey));
      expect(field.controller!.selection.baseOffset, isNonNegative);

      final writes = <TextEditingValue>[];
      field.controller!.addListener(() => writes.add(field.controller!.value));
      fake.emit(
        fake.current.copyWith(
          failure: BuddyChatCopy.connectionLost,
          unsentText: '',
          unsentPhoto: ChatPhoto(bytes: _png, mime: 'image/png'),
        ),
      );
      await tester.pump();

      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
      expect(field.controller!.text, '');
      expect(writes, isEmpty, reason: 'the input is not written to');
      expect(field.controller!.selection.baseOffset, isNonNegative);
    });

    testWidgets('no photo button action while a reply runs', (tester) async {
      await pump(tester, state: const BuddyChatState(sending: true));

      final button = tester.widget<CircleIconButton>(
        find.byWidgetPredicate(
          (w) => w is CircleIconButton && w.tapKey == ChatInputBar.photoKey,
        ),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('the user message shows the photo from memory, else the tag', (
      tester,
    ) async {
      final fake = await pump(
        tester,
        state: BuddyChatState(
          messages: [
            _user('u1'),
            _user('u2', text: 'Älter'),
          ],
          photoTurns: [
            ChatPhotoTurn(
              userMessageId: 'u2',
              photo: ChatPhoto(bytes: _png, mime: 'image/png'),
            ),
          ],
        ),
      );

      expect(find.byKey(ChatBubble.photoKey), findsOneWidget);
      expect(find.byKey(ChatBubble.photoTagKey), findsOneWidget);

      // After a refresh the memory is gone: tags only.
      fake.emit(fake.current.copyWith(photoTurns: const []));
      await tester.pump();
      expect(find.byKey(ChatBubble.photoKey), findsNothing);
      expect(find.byKey(ChatBubble.photoTagKey), findsNWidgets(2));
    });

    testWidgets('a has_photo meal card without bytes says Ohne Foto', (
      tester,
    ) async {
      await pump(
        tester,
        state: BuddyChatState(
          messages: [
            testChatMessage('b1', cards: [_mealCard('c1', hasPhoto: true)]),
          ],
        ),
      );

      expect(find.text('Ohne Foto'), findsOneWidget);
    });

    testWidgets('a has_photo meal in a group says Ohne Foto on its row', (
      tester,
    ) async {
      await pump(
        tester,
        state: BuddyChatState(
          messages: [
            testChatMessage(
              'b1',
              cards: [
                testChatCard('n1', ChatCardKind.note, {
                  'text': 'Notiz',
                  'tracked_at': '2026-12-06T09:00:00+00:00',
                }, groupId: 'g'),
                _mealCard('c1', hasPhoto: true).copyWith(groupId: 'g'),
              ],
            ),
          ],
        ),
      );

      expect(find.text('Alle 2 eintragen'), findsOneWidget);
      expect(find.text('Ohne Foto'), findsOneWidget);
    });

    testWidgets('a reply still running never says Ohne Foto', (tester) async {
      await pump(
        tester,
        state: BuddyChatState(
          sending: true,
          streamingText: 'Ich schaue',
          streamingCards: [_mealCard('c1', hasPhoto: true)],
        ),
      );

      expect(find.text('Porridge'), findsOneWidget);
      expect(find.text('Ohne Foto'), findsNothing);
    });

    testWidgets('a newer photo is kept when the failed turn\'s comes back', (
      tester,
    ) async {
      final newer = Uint8List.fromList([..._png, 0]);
      final picker = FakePhotoPicker(result: MemoryXFile(newer, 'neu.png'));
      final fake = await pump(tester, picker: picker);
      await choose(tester, 'Aus Galerie wählen');

      fake.emit(
        fake.current.copyWith(
          failure: BuddyChatCopy.connectionLost,
          unsentText: 'Teller',
          unsentPhoto: ChatPhoto(bytes: _png, mime: 'image/png'),
        ),
      );
      await tester.pump();

      final shown = tester.widget<Image>(
        find.descendant(
          of: find.byKey(ChatInputBar.photoPreviewKey),
          matching: find.byType(Image),
        ),
      );
      final image = (shown.image as ResizeImage).imageProvider;
      expect((image as MemoryImage).bytes, newer);
      expect(
        tester
            .widget<TextField>(find.byKey(ChatInputBar.fieldKey))
            .controller!
            .text,
        'Teller',
      );
    });

    testWidgets('the remove control has the minimum touch size', (
      tester,
    ) async {
      await pump(
        tester,
        picker: FakePhotoPicker(result: MemoryXFile(_png, 'a.png')),
      );
      await choose(tester, 'Aus Galerie wählen');

      final size = tester.getSize(find.byKey(ChatInputBar.removePhotoKey));
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    });

    testWidgets('a has_photo meal card with its bytes does not', (
      tester,
    ) async {
      await pump(
        tester,
        state: BuddyChatState(
          messages: [
            testChatMessage('b1', cards: [_mealCard('c1', hasPhoto: true)]),
          ],
          photoTurns: [
            ChatPhotoTurn(
              userMessageId: 'u1',
              photo: ChatPhoto(bytes: _png, mime: 'image/png'),
              cardIds: const {'c1'},
            ),
          ],
        ),
      );

      expect(find.text('Ohne Foto'), findsNothing);
    });
  });
}
