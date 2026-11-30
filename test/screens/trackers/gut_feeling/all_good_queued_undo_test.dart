// ignore_for_file: invalid_use_of_internal_member
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/gut_feeling_entry.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/services/outbox/entry_writer.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/services/outbox/outbox_runner.dart';

import '../../../helpers/outbox_fakes.dart';

/// „Rückgängig" on a queued „Alles gut" goes through the same
/// [EntriesNotifier] as the insert, over a real outbox: the entry that never
/// left the phone is cancelled and never reaches the server.
void main() {
  late Directory root;
  late Outbox outbox;
  late FakeEntryServer server;
  late ProviderContainer container;

  setUp(() {
    root = Directory.systemTemp.createTempSync('all_good_undo_test');
    outbox = Outbox(root, 'u1');
    server = FakeEntryServer()..offline = true;
    final writer = EntryWriter(
      repo: server,
      upload: FakePhotoUploads().call,
      userId: 'u1',
      outbox: () async => outbox,
      isQueued: (id) async => (await outbox.items()).any((i) => i.id == id),
      onQueued: () async {},
      requestFlush: () {},
    );
    container = ProviderContainer(
      overrides: [
        entryWriterProvider.overrideWithValue(writer),
        currentUserIdProvider.overrideWithValue('u1'),
      ],
    );
  });
  tearDown(() {
    container.dispose();
    root.deleteSync(recursive: true);
  });

  test('undo of an offline one-tap insert removes it: no ghost after the '
      'flush', () async {
    final notifier = container.read(entriesProvider.notifier);
    final entry = GutFeelingEntry(
      id: 'g1',
      trackedAt: DateTime(2026, 11, 29, 12),
      bloating: 1,
      gas: 1,
      cramps: 1,
      fullness: 1,
    );

    expect(await notifier.addGutFeeling(entry), WriteResult.queued);
    expect((await outbox.items()).single.id, 'g1');

    await notifier.deleteGutFeeling('g1');

    // Back online: the flush sends what is left and the server ends with no
    // entry.
    server.offline = false;
    final runner = OutboxRunner(
      repo: server,
      upload: FakePhotoUploads().call,
      outbox: () async => outbox,
      currentUserId: () => 'u1',
      onChanged: () async {},
      onSent: (_) {},
    );
    await runner.flush();
    expect(server.rowCount('gut_feeling_entries'), 0);
    expect(await outbox.items(), isEmpty);
  });
}
