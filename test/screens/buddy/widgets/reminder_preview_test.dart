import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/screens/buddy/widgets/reminder_preview.dart';
import 'package:belly_buddy/services/reminder_copy.dart';

import '../../../helpers/riverpod_helpers.dart';

void main() {
  Future<List<NotificationPreview>> pumpPreview(
    WidgetTester tester,
    UserProfile profile,
  ) async {
    await tester.pumpWithProviders(
      Scaffold(
        body: SingleChildScrollView(
          child: ReminderPreview(buddyName: 'Kiwi', profile: profile),
        ),
      ),
    );
    return tester
        .widgetList<NotificationPreview>(find.byType(NotificationPreview))
        .toList();
  }

  testWidgets('the earliest meal reminder, then the evening at the review '
      'time with the evening Bauchgefühl text', (tester) async {
    final previews = await pumpPreview(
      tester,
      const UserProfile(
        mealReminderTimes: ['18:00', '11:55'],
        dailyReviewTime: '20:30',
      ),
    );

    expect([for (final p in previews) p.time], ['11:55', '20:30']);
    expect(previews.last.body, ReminderCopy.eveningGutFeeling);
    expect(
      tester.getTopLeft(find.text('11:55')).dy,
      lessThan(tester.getTopLeft(find.text('20:30')).dy),
    );
  });

  testWidgets('the evening off: no evening preview', (tester) async {
    final previews = await pumpPreview(
      tester,
      const UserProfile(
        mealReminderTimes: ['12:30'],
        dailySummaryEnabled: false,
      ),
    );
    expect([for (final p in previews) p.time], ['12:30']);
  });
}
