import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/services/buddy/log_moment.dart';
import 'package:belly_buddy/widgets/buddy/log_success.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool autoCloses(LogMoment moment) => LogSuccess(
    kind: moment.kind,
    moment: moment,
  ).overlay(onDismissed: () {}).autoClose;

  test("today's first entry closes itself: its celebration follows", () {
    expect(
      autoCloses(const LogMoment(kind: EntryKind.meal, ignitesDay: 3)),
      isTrue,
    );
  });

  test('a calm page (a hard first entry) closes itself', () {
    expect(
      autoCloses(
        const LogMoment(
          kind: EntryKind.toilet,
          sentiment: LogSentiment.bad,
          ignitesDay: 3,
        ),
      ),
      isTrue,
    );
  });

  test('a later entry of the day closes itself', () {
    expect(autoCloses(const LogMoment(kind: EntryKind.meal)), isTrue);
  });
}
