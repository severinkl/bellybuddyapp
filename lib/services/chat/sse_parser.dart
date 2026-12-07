import 'dart:convert';

/// The events of a server-sent event stream: [bytes] as they arrive, cut
/// anywhere (a multi-byte character split across chunks included). Lines
/// end in `\n`, `\r\n` or `\r`; a blank line ends an event. Comment lines
/// (`:`), `id` and `retry` are ignored; several `data` lines join with
/// `\n`; an event without `event` is a `message`, one without `data` is
/// dropped, as is an unfinished last event.
Stream<({String event, String data})> parseSse(Stream<List<int>> bytes) async* {
  String? event;
  final data = <String>[];
  await for (final line
      in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.isEmpty) {
      if (data.isNotEmpty) {
        yield (event: event ?? 'message', data: data.join('\n'));
      }
      event = null;
      data.clear();
      continue;
    }
    if (line.startsWith(':')) continue;
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    switch (field) {
      case 'event':
        event = value;
      case 'data':
        data.add(value);
    }
  }
}
