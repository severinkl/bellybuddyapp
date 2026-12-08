import 'dart:async';

import 'package:belly_buddy/services/dictation_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// A [SpeechEngine] whose locale lookup and `listen` can be held open.
class _HeldEngine implements SpeechEngine {
  Completer<String?>? localeGate;
  Completer<void>? listenGate;
  void Function(String)? onStatus;
  void Function(String)? onTranscript;
  int listens = 0;
  int stops = 0;
  String? localeUsed;

  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String code) onError,
  }) async {
    this.onStatus = onStatus;
    return true;
  }

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<String?> germanLocale() => localeGate?.future ?? Future.value(null);

  @override
  Future<void> listen({
    required void Function(String transcript) onTranscript,
    required String localeId,
  }) async {
    listens++;
    localeUsed = localeId;
    this.onTranscript = onTranscript;
    await listenGate?.future;
  }

  @override
  Future<void> stop() async => stops++;
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _HeldEngine engine;
  late SpeechDictationService service;

  setUp(() async {
    engine = _HeldEngine();
    service = SpeechDictationService(engine);
    await service.available();
  });

  test('without a German locale it listens in de_DE', () async {
    service.listen().listen((_) {});
    await settle();
    expect(engine.localeUsed, 'de_DE');
  });

  test(
    'a stop while the locale is looked up: the recogniser never starts',
    () async {
      engine.localeGate = Completer();
      final stream = service.listen();
      var done = false;
      stream.listen((_) {}, onDone: () => done = true);
      await settle();

      await service.stop();
      engine.localeGate!.complete('de_AT');
      await settle();

      expect(engine.listens, 0);
      expect(engine.stops, 0);
      expect(done, isTrue);
    },
  );

  test('a stop while listen starts: stopped once it has started', () async {
    engine.listenGate = Completer();
    final heard = <String>[];
    var done = false;
    service.listen().listen(heard.add, onDone: () => done = true);
    await settle();
    expect(engine.listens, 1);

    await service.stop();
    expect(engine.stops, 1);
    expect(done, isFalse, reason: 'the final result may still come');

    engine.listenGate!.complete();
    await settle();
    expect(engine.stops, 2);

    engine.onTranscript!('ein Apfel');
    engine.onStatus!('listening');
    engine.onStatus!('done');
    await settle();
    expect(heard, ['ein Apfel']);
    expect(done, isTrue);
  });

  test(
    'a stop of a running session leaves the stream for its final result',
    () async {
      final heard = <String>[];
      var done = false;
      service.listen().listen(heard.add, onDone: () => done = true);
      await settle();
      engine.onStatus!('listening');

      await service.stop();
      expect(engine.stops, 1);
      engine.onTranscript!('fertig');
      await settle();
      expect(heard, ['fertig']);
      expect(done, isFalse);
    },
  );

  test('a late done of the earlier session does not end the new one', () async {
    service.listen().listen((_) {});
    await settle();
    engine.onStatus!('listening');
    await service.stop();

    var done = false;
    service.listen().listen((_) {}, onDone: () => done = true);
    await settle();
    engine.onStatus!('done'); // the first session's
    await settle();
    expect(done, isFalse);

    engine.onStatus!('listening');
    engine.onStatus!('done');
    await settle();
    expect(done, isTrue);
  });

  test(
    'tap-tap-tap: the stop of the old session does not stop the new one',
    () async {
      engine.listenGate = Completer();
      service.listen().listen((_) {});
      await settle();
      await service.stop();
      expect(engine.stops, 1);

      // Started again before the old listen has finished starting.
      service.listen().listen((_) {});
      await settle();
      engine.listenGate!.complete();
      await settle();

      expect(engine.stops, 1);
    },
  );

  test('a session nobody listens to any more ends with its done, even '
      'without listening', () async {
    final heard = service.listen().listen((_) {});
    await settle();
    await heard.cancel();
    expect(service.hasSession, isTrue);

    engine.onStatus!('done');
    await settle();
    expect(service.hasSession, isFalse);
  });

  test('a session still listened to waits for its own listening', () async {
    service.listen().listen((_) {});
    await settle();
    engine.onStatus!('done');
    await settle();
    expect(service.hasSession, isTrue);
  });
}
