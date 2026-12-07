import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/note_entry.dart';

void main() {
  group('NoteEntry', () {
    test('reads a row as PostgREST sends it', () {
      final note = NoteEntry.fromJson({
        'id': 'n1',
        'user_id': 'u1',
        'text': 'Heute viel Stress im Büro',
        'tracked_at': '2026-11-24T23:30:00+00:00',
        'created_at': '2026-11-24T22:30:05.120+00:00',
      });

      expect(note.id, 'n1');
      expect(note.userId, 'u1');
      expect(note.text, 'Heute viel Stress im Büro');
      // The wall clock as entered, not shifted to the device's zone.
      expect(note.trackedAt, DateTime(2026, 11, 24, 23, 30));
      expect(note.trackedAt.isUtc, isFalse);
      // created_at is a real instant.
      expect(note.createdAt, DateTime.utc(2026, 11, 24, 22, 30, 5, 120));
    });

    test('round trip keeps the wall-clock tracked_at', () {
      final note = NoteEntry(
        id: 'n1',
        userId: 'u1',
        text: 'Spaziergang nach dem Essen',
        trackedAt: DateTime(2026, 3, 25, 23, 30),
      );

      final json = note.toJson();
      expect(json['id'], 'n1');
      expect(json['user_id'], 'u1');
      expect(json['text'], 'Spaziergang nach dem Essen');
      expect(json['tracked_at'], '2026-03-25T23:30:00.000Z');

      expect(NoteEntry.fromJson(json), note);
    });

    test('created_at is optional', () {
      final note = NoteEntry.fromJson({
        'id': 'n1',
        'text': 'x',
        'tracked_at': '2026-03-25T08:00:00.000',
      });
      expect(note.createdAt, isNull);
      expect(note.userId, isNull);
    });
  });
}
