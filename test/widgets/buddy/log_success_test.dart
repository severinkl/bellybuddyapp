import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/services/buddy/log_moment.dart';
import 'package:belly_buddy/widgets/buddy/log_success.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool autoCloses(LogMoment moment) => LogSuccess(
    kind: moment.kind,
    moment: moment,
  ).overlay(onDismissed: () {}).autoClose;

  test('the day\'s first flame has more to show: no auto-close', () {
    expect(
      autoCloses(const LogMoment(kind: EntryKind.meal, ignitesDay: 3)),
      isFalse,
    );
  });

  test('a calm page (a hard first entry) shows no flame: it closes itself', () {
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
