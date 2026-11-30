import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/current_test_provider.dart';

ToleranceTestView _row(
  String id, {
  String status = 'active',
  String startsOn = '2026-11-25',
  required DateTime today,
}) => toleranceTestFromRow({
  'id': id,
  'subject_kind': 'ingredient',
  'subject_key': 'zwiebel',
  'subject_name': 'Zwiebel',
  'origin': 'picked',
  'status': status,
  'starts_on': startsOn,
  'leave_out_days': 5,
  'reintro_days': 3,
}, today: today);

void main() {
  final today = DateTime(2026, 11, 30);

  test('a row read on the first reintroduction day is on day 6, '
      'reintroduction; a finished one is done', () {
    final active = _row('a', today: today);
    expect(active.dayIndex, 6);
    expect(active.phase, TestPhase.reintro);
    expect(active.result, isNull);
    final done = _row('d', status: 'completed', today: today);
    expect(done.phase, TestPhase.done);
    expect(done.dayIndex, 8);
  });

  test('ownCurrentTest: the active row first, else a completed one within '
      '14 days of its result day, never a stopped one', () {
    final active = _row('a', today: today);
    final completed = _row(
      'c',
      status: 'completed',
      startsOn: '2026-11-10',
      today: today,
    );
    final old = _row(
      'o',
      status: 'completed',
      startsOn: '2026-11-01',
      today: today,
    );
    final stopped = _row('s', status: 'stopped', today: today);
    expect(ownCurrentTest([completed, active], today)?.id, 'a');
    expect(ownCurrentTest([stopped, completed], today)?.id, 'c');
    // Result day 9 Nov: 21 days ago.
    expect(ownCurrentTest([old], today), isNull);
    expect(ownCurrentTest(null, today), isNull);
  });
}
