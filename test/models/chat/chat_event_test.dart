import 'package:belly_buddy/models/chat/chat_event.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChatEvent.decode', () {
    test('an error without text or code gets the fallback', () {
      final event = ChatEvent.decode('error', '{}');

      expect(
        event,
        isA<ChatFailed>()
            .having((e) => e.code, 'code', 'unknown')
            .having((e) => e.message, 'message', chatFailedFallbackText),
      );
    });

    test('data that is not JSON or not an object gives null', () {
      expect(ChatEvent.decode('delta', 'Hallo'), isNull);
      expect(ChatEvent.decode('delta', '["Hallo"]'), isNull);
    });

    test('an unknown event name gives null', () {
      expect(ChatEvent.decode('ping', '{}'), isNull);
    });

    test('memory_removed reads the id', () {
      expect(
        ChatEvent.decode('memory_removed', '{"id": "f1"}'),
        isA<ChatMemoryRemoved>().having((e) => e.id, 'id', 'f1'),
      );
    });
  });
}
