import 'dart:async';

import 'package:belly_buddy/models/chat/chat_quota.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/chat_reminders_provider.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/buddy_chat_fakes.dart';
import '../helpers/fakes.dart';
import '../helpers/logs.dart';

final _r1 = testReminder('r1', 'Wasser trinken', DateTime.utc(2099, 3, 6, 7));
final _r2 = testReminder('r2', 'Bauchgefühl', DateTime.utc(2099, 3, 6, 19));

/// Who is signed in, settable.
class _User extends Notifier<String?> {
  _User(this.initial);

  final String? initial;

  @override
  String? build() => initial;

  void set(String? id) => state = id;
}

final _userProvider = NotifierProvider<_User, String?>(() => _User('u1'));

class _Harness {
  _Harness(this.container, this.service, this.notifications);

  final ProviderContainer container;
  final FakeBuddyChatService service;
  final FakeNotificationRepository notifications;

  ChatRemindersNotifier get notifier =>
      container.read(chatRemindersProvider.notifier);
  List<String>? get shown =>
      container.read(chatRemindersProvider).value?.map((r) => r.id).toList();
  List<List<String>> get syncs => [
    for (final s in notifications.chatReminderSyncs) [for (final r in s) r.id],
  ];
}

_Harness _harness({
  List<String> reminderIds = const [],
  bool enabled = true,
  String? user = 'u1',
}) {
  captureLogs();
  final service = FakeBuddyChatService()
    ..reminderList.addAll([
      for (final r in [_r1, _r2])
        if (reminderIds.contains(r.id)) r,
    ]);
  final notifications = FakeNotificationRepository();
  final container = ProviderContainer.test(
    overrides: [
      _userProvider.overrideWith(() => _User(user)),
      currentUserIdProvider.overrideWith((ref) => ref.watch(_userProvider)),
      buddyChatEnabledProvider.overrideWithValue(enabled),
      buddyChatServiceProvider.overrideWithValue(service),
      notificationRepositoryProvider.overrideWithValue(notifications),
    ],
  );
  return _Harness(container, service, notifications);
}

/// `GET /state` answering an empty chat, on or off.
class _StateService extends FakeBuddyChatService {
  _StateService(this.enabled);

  final bool enabled;

  @override
  Future<ChatStateDto> state({
    String? before,
    int limit = 50,
    String? reminderId,
  }) async => ChatStateDto(
    enabled: enabled,
    messages: const [],
    hasMore: false,
    chips: const [],
    quota: enabled
        ? const ChatQuota(plus: false, tasterLeft: 3, dayLeft: 20)
        : null,
  );
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('chatRemindersProvider', () {
    test('loads the open reminders and schedules them', () async {
      final h = _harness(reminderIds: ['r1', 'r2']);

      await h.container.read(chatRemindersProvider.future);
      await _settle();

      expect(h.shown, ['r1', 'r2']);
      expect(h.syncs, [
        ['r1', 'r2'],
      ]);
    });

    test('a failed load leaves the scheduled ones alone', () async {
      final h = _harness(reminderIds: ['r1']);
      h.service.reminderError = chatOffline;

      await expectLater(
        h.container.read(chatRemindersProvider.future),
        throwsA(isA<ChatException>()),
      );
      expect(h.notifications.chatReminderSyncs, isEmpty);

      // „Nochmal“ loads and schedules.
      await h.notifier.load();
      expect(h.shown, ['r1']);
      expect(h.syncs, [
        ['r1'],
      ]);
    });

    test('loads made while one runs share it', () async {
      final h = _harness(reminderIds: ['r1']);
      final gate = h.service.reminderGate = Completer<void>();
      h.container.read(chatRemindersProvider);
      final a = h.notifier.load();
      final b = h.notifier.load();
      gate.complete();
      await Future.wait([a, b]);

      expect(h.service.reminderLoads, 1);
    });

    test('cancel: off the list at once, the notification goes once the '
        'server took it', () async {
      final h = _harness(reminderIds: ['r1', 'r2']);
      await h.container.read(chatRemindersProvider.future);
      await _settle();

      final cancel = h.notifier.cancel('r1');
      expect(h.shown, ['r2']);
      await cancel;

      expect(h.service.cancelledReminders, ['r1']);
      expect(h.syncs.last, ['r2']);
    });

    test(
      'a failed cancel puts it back, throws and schedules nothing',
      () async {
        final h = _harness(reminderIds: ['r1', 'r2']);
        await h.container.read(chatRemindersProvider.future);
        await _settle();
        final syncs = h.syncs.length;
        h.service.reminderError = chatOffline;

        await expectLater(
          h.notifier.cancel('r1'),
          throwsA(isA<ChatException>()),
        );

        expect(h.shown, ['r1', 'r2']);
        expect(h.syncs.length, syncs);
      },
    );

    test(
      'a load that started before a cancel does not bring it back',
      () async {
        final h = _harness(reminderIds: ['r1', 'r2']);
        await h.container.read(chatRemindersProvider.future);
        final gate = h.service.reminderGate = Completer<void>();
        // The server still lists r1 when this load is answered.
        final staleList = [_r1, _r2];
        final load = h.notifier.load();
        h.service.reminderGate = null;
        await h.notifier.cancel('r1');
        h.service.reminderList
          ..clear()
          ..addAll(staleList);
        gate.complete();
        await load;
        await _settle();

        expect(h.shown, ['r2']);
        expect(h.syncs.last, ['r2']);
      },
    );

    test('add: on the list in time order and scheduled; a load that started '
        'before keeps it', () async {
      final h = _harness(reminderIds: ['r2']);
      await h.container.read(chatRemindersProvider.future);
      final gate = h.service.reminderGate = Completer<void>();
      final load = h.notifier.load();

      await h.notifier.add(_r1);
      expect(h.shown, ['r1', 'r2']);
      gate.complete();
      await load;
      await _settle();

      expect(h.shown, ['r1', 'r2']);
      expect(h.syncs.last, ['r1', 'r2']);
    });

    test('a new user starts empty and loads their own', () async {
      final h = _harness(reminderIds: ['r1']);
      await h.container.read(chatRemindersProvider.future);
      h.service.reminderList.clear();

      h.container.read(_userProvider.notifier).set('u2');
      await h.container.read(chatRemindersProvider.future);
      await _settle();

      expect(h.shown, isEmpty);
      expect(h.syncs.last, isEmpty);
    });

    test('while the chat is off nothing is asked', () async {
      final h = _harness(reminderIds: ['r1'], enabled: false);

      expect(await h.container.read(chatRemindersProvider.future), isEmpty);
      expect(h.service.reminderLoads, 0);
      expect(h.notifications.chatReminderSyncs, isEmpty);
    });
  });

  group('chatReminderSyncProvider', () {
    test('on start with a signed-in user and the chat on: loads and '
        'schedules once', () async {
      final h = _harness(reminderIds: ['r1']);

      h.container.listen(chatReminderSyncProvider, (_, _) {});
      await _settle();

      expect(h.service.reminderLoads, 1);
      expect(h.syncs, [
        ['r1'],
      ]);
    });

    test('signed out or the chat off: nothing', () async {
      final out = _harness(reminderIds: ['r1'], user: null);
      out.container.listen(chatReminderSyncProvider, (_, _) {});
      await _settle();
      expect(out.service.reminderLoads, 0);

      final off = _harness(reminderIds: ['r1'], enabled: false);
      off.container.listen(chatReminderSyncProvider, (_, _) {});
      await _settle();
      expect(off.service.reminderLoads, 0);
    });

    test('after a sign-in: loads for the new user', () async {
      final h = _harness(reminderIds: ['r1'], user: null);
      h.container.listen(chatReminderSyncProvider, (_, _) {});
      await _settle();

      h.container.read(_userProvider.notifier).set('u1');
      await _settle();
      await _settle();

      expect(h.service.reminderLoads, 1);
      expect(h.syncs.last, ['r1']);
    });

    test('each time the chat loads: again', () async {
      final h = _harness(reminderIds: ['r1']);
      h.container.listen(chatReminderSyncProvider, (_, _) {});
      await _settle();

      h.container.read(chatOpensProvider.notifier).opened();
      await _settle();

      expect(h.service.reminderLoads, 2);
    });

    test('the chat loading counts as an open (not when it is off)', () async {
      SharedPreferences.setMockInitialValues({});
      for (final (enabled, opens) in [(true, 1), (false, 0)]) {
        captureLogs();
        final container = ProviderContainer.test(
          overrides: [
            currentUserIdProvider.overrideWithValue('u1'),
            buddyChatServiceProvider.overrideWithValue(_StateService(enabled)),
          ],
        );
        await container.read(buddyChatProvider.future);

        await container.read(buddyChatProvider.notifier).open(reminderId: 'r1');

        expect(container.read(chatOpensProvider), opens);
      }
    });
  });
}
