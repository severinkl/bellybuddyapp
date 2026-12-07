import 'package:belly_buddy/providers/dictation_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/dictation_fakes.dart';

void main() {
  late FakeDictationService service;
  late ProviderContainer container;
  late List<String> heard;

  DictationNotifier notifier() => container.read(dictationProvider.notifier);
  DictationState state() => container.read(dictationProvider);

  setUp(() {
    service = FakeDictationService();
    container = ProviderContainer.test(
      overrides: [dictationServiceProvider.overrideWithValue(service)],
    );
    container.listen(dictationProvider, (_, _) {});
    heard = [];
  });

  group('dictationText', () {
    test('keeps the text in front with one space', () {
      expect(dictationText('Heute', 'ging es'), 'Heute ging es');
      expect(dictationText('Heute ', 'ging es'), 'Heute ging es');
      expect(dictationText('Heute\n', 'ging es'), 'Heute\nging es');
      expect(dictationText('', 'ging es'), 'ging es');
      expect(dictationText('Heute', ''), 'Heute');
    });
  });

  test('nothing asks for permission before the first start', () {
    notifier();
    expect(service.availableCalls, 0);
    expect(state(), DictationState.idle);
  });

  test('start listens, hands on transcripts, the recogniser ends it', () async {
    await notifier().start(heard.add);
    expect(state(), DictationState.listening);
    expect(service.availableCalls, 1);

    service.say('ein');
    service.say('ein Apfel');
    await Future<void>.delayed(Duration.zero);
    expect(heard, ['ein', 'ein Apfel']);

    await service.finish();
    await Future<void>.delayed(Duration.zero);
    expect(state(), DictationState.idle);
  });

  test('a recogniser error ends listening quietly', () async {
    await notifier().start(heard.add);
    service.say('ein');
    service.fail();
    await Future<void>.delayed(Duration.zero);
    expect(state(), DictationState.idle);
    expect(heard, ['ein']);
  });

  test('a graceful stop still delivers the final result', () async {
    await notifier().start(heard.add);
    notifier().stop(finalResult: true);
    expect(state(), DictationState.idle);
    expect(service.stops, 1);

    service.say('ein Apfel');
    await service.finish();
    await Future<void>.delayed(Duration.zero);
    expect(heard, ['ein Apfel']);
  });

  test('a plain stop drops what comes after', () async {
    await notifier().start(heard.add);
    notifier().stop();
    service.say('zu spät');
    await Future<void>.delayed(Duration.zero);
    expect(heard, isEmpty);
    expect(service.stops, 1);
  });

  test('denied: permission missing', () async {
    service
      ..isAvailable = false
      ..isPermitted = false;
    await notifier().start(heard.add);
    expect(state(), DictationState.denied);
    expect(service.listens, 0);
  });

  test('unavailable is sticky, denied can be tried again', () async {
    service
      ..isAvailable = false
      ..isPermitted = true;
    await notifier().start(heard.add);
    expect(state(), DictationState.unavailable);
    await notifier().start(heard.add);
    expect(service.availableCalls, 1);

    final other = FakeDictationService(isAvailable: false, isPermitted: false);
    container = ProviderContainer.test(
      overrides: [dictationServiceProvider.overrideWithValue(other)],
    );
    container.listen(dictationProvider, (_, _) {});
    await notifier().start(heard.add);
    other
      ..isAvailable = true
      ..isPermitted = true;
    await notifier().start(heard.add);
    expect(state(), DictationState.listening);
  });

  test('start, final, start again, partial: nothing is duplicated', () async {
    final first = <String>[];
    final second = <String>[];
    await notifier().start(first.add);
    service.say('ein Apfel');
    await Future<void>.delayed(Duration.zero);
    await service.finish();
    await Future<void>.delayed(Duration.zero);
    expect(state(), DictationState.idle);

    await notifier().start(second.add);
    service.say('und Reis');
    await Future<void>.delayed(Duration.zero);
    expect(first, ['ein Apfel']);
    expect(second, ['und Reis']);
    // What the screen shows: the first transcript stays, the second follows.
    expect(
      dictationText(dictationText('', first.last), second.last),
      'ein Apfel und Reis',
    );
  });

  test('active while listening and while a final result is awaited', () async {
    expect(notifier().active, isFalse);
    await notifier().start(heard.add);
    expect(notifier().active, isTrue);
    notifier().stop(finalResult: true);
    expect(notifier().active, isTrue);
    notifier().stop();
    expect(notifier().active, isFalse);
  });

  test('disposing stops the recogniser', () async {
    await notifier().start(heard.add);
    container.dispose();
    expect(service.stops, 1);
  });
}
