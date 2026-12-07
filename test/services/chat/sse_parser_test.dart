import 'dart:convert';
import 'dart:io';

import 'package:belly_buddy/services/chat/sse_parser.dart';
import 'package:flutter_test/flutter_test.dart';

Future<List<({String event, String data})>> parse(List<List<int>> chunks) =>
    parseSse(Stream.fromIterable(chunks)).toList();

Future<List<({String event, String data})>> parseText(String text) =>
    parse([utf8.encode(text)]);

void main() {
  final sample = File('test/fixtures/chat/stream.txt').readAsBytesSync();

  test('reads the sample stream: five events, the comment skipped', () async {
    final events = await parse([sample]);

    expect(events.map((e) => e.event), [
      'start',
      'delta',
      'mood',
      'delta',
      'done',
    ]);
    expect(jsonDecode(events[1].data), {'text': 'Müsli klingt gut. '});
  });

  test('gives the same events with the stream split at every byte', () async {
    final whole = await parse([sample]);
    for (var i = 1; i < sample.length; i++) {
      final split = await parse([sample.sublist(0, i), sample.sublist(i)]);
      expect(split, whole, reason: 'split at byte $i');
    }
  });

  test('gives the same events with every byte its own chunk', () async {
    final whole = await parse([sample]);

    expect(
      await parse([
        for (final b in sample) [b],
      ]),
      whole,
    );
  });

  test('an umlaut split between its two bytes stays whole', () async {
    final bytes = utf8.encode(
      'event: delta\ndata: {"text": "Bauchgefühl"}\n\n',
    );
    final ue = bytes.indexOf(0xC3); // first byte of „ü"
    expect(bytes[ue + 1], 0xBC);

    final events = await parse([
      bytes.sublist(0, ue + 1),
      bytes.sublist(ue + 1),
    ]);

    expect(events.single.data, '{"text": "Bauchgefühl"}');
  });

  test(r'reads \r\n line ends, also split between \r and \n', () async {
    final bytes = utf8.encode('event: delta\r\ndata: {"a":1}\r\n\r\n');
    final cr = bytes.indexOf(13);

    final events = await parse([
      bytes.sublist(0, cr + 1),
      bytes.sublist(cr + 1),
    ]);

    expect(events, [(event: 'delta', data: '{"a":1}')]);
  });

  test(r'reads bare \r line ends', () async {
    expect(await parseText('event: x\rdata: 1\r\r'), [(event: 'x', data: '1')]);
  });

  test('skips comment lines, id and retry', () async {
    final events = await parseText(
      ': ping\n\nid: 7\nretry: 100\nevent: delta\n: inside\ndata: d\n\n',
    );

    expect(events, [(event: 'delta', data: 'd')]);
  });

  test('joins several data lines with a newline', () async {
    expect(await parseText('event: e\ndata: a\ndata: b\n\n'), [
      (event: 'e', data: 'a\nb'),
    ]);
  });

  test('an event without a name is a message; without data none', () async {
    expect(await parseText('data: x\n\nevent: empty\n\n'), [
      (event: 'message', data: 'x'),
    ]);
  });

  test('keeps the value as is after one optional space', () async {
    expect(await parseText('event:e\ndata:  two\n\n'), [
      (event: 'e', data: ' two'),
    ]);
  });

  test('drops an unfinished last event', () async {
    expect(await parseText('event: a\ndata: 1\n\nevent: b\ndata: 2\n'), [
      (event: 'a', data: '1'),
    ]);
  });

  test('passes on an error of the byte stream', () async {
    final stream = Stream<List<int>>.multi((c) {
      c.add(utf8.encode('event: a\ndata: 1\n\n'));
      c.addError(const SocketException('reset'));
      c.close();
    });

    final events = <({String event, String data})>[];
    await expectLater(
      parseSse(stream).forEach(events.add),
      throwsA(isA<SocketException>()),
    );
    expect(events, [(event: 'a', data: '1')]);
  });
}
