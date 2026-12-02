import 'dart:async';

import 'package:belly_buddy/services/home_widget/home_widget_data.dart';
import 'package:belly_buddy/services/home_widget/home_widget_sync.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The `home_widget` channel over an in-memory store.
class _FakePlugin {
  final store = <String, Object?>{};
  final saved = <String>[];
  var updates = 0;

  /// While set, reads wait for it (a slow store), [blockedReads] at most.
  Completer<void>? readGate;
  var blockedReads = 0;

  Future<Object?> handle(MethodCall call) async {
    final args = (call.arguments as Map?)?.cast<String, Object?>();
    switch (call.method) {
      case 'setAppGroupId':
        return true;
      case 'getWidgetData':
        final id = args!['id'];
        if (readGate != null && blockedReads > 0) {
          blockedReads--;
          await readGate!.future;
        }
        return store[id];
      case 'saveWidgetData':
        store[args!['id']! as String] = args['data'];
        saved.add(args['id']! as String);
        return true;
      case 'updateWidget':
        updates++;
        return true;
    }
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('home_widget');
  late _FakePlugin plugin;

  setUp(() {
    plugin = _FakePlugin();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, plugin.handle);
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  final data = HomeWidgetData(streak: 4, countedDay: DateTime(2026, 12, 2));

  test('new data is stored and the widget redrawn', () async {
    await HomeWidgetPluginSync().push(data);

    expect(plugin.store, data.toStore());
    expect(plugin.updates, 1);
  });

  test('data already stored (an earlier launch): nothing written', () async {
    plugin.store.addAll(data.toStore());

    await HomeWidgetPluginSync().push(data);

    expect(plugin.saved, isEmpty);
    expect(plugin.updates, 0);
  });

  test('signed out with nothing stored: nothing written', () async {
    await HomeWidgetPluginSync().push(
      const HomeWidgetData(streak: 0, countedDay: null),
    );

    expect(plugin.saved, isEmpty);
    expect(plugin.updates, 0);
  });

  test('signed out after a streak: the widget is cleared', () async {
    plugin.store.addAll(data.toStore());
    const empty = HomeWidgetData(streak: 0, countedDay: null);

    await HomeWidgetPluginSync().push(empty);

    expect(plugin.store, empty.toStore());
    expect(plugin.updates, 1);
  });

  test('pushes run one after another: the later data wins', () async {
    final later = HomeWidgetData(streak: 5, countedDay: DateTime(2026, 12, 2));
    // The first push's store reads hang until both pushes started.
    plugin
      ..readGate = Completer<void>()
      ..blockedReads = 4;
    final sync = HomeWidgetPluginSync();

    final first = sync.push(data);
    final second = sync.push(later);
    await Future<void>.delayed(Duration.zero);
    plugin.readGate!.complete();
    await Future.wait([first, second]);

    expect(plugin.store, later.toStore());
    expect(plugin.updates, 2);
  });

  test('the same data twice in a session is written once', () async {
    final sync = HomeWidgetPluginSync();
    await sync.push(data);
    await sync.push(data);

    expect(plugin.updates, 1);
  });

  test('a failing plugin is swallowed', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (_) async => throw PlatformException(code: 'x'),
        );
    await expectLater(HomeWidgetPluginSync().push(data), completes);
  });
}
