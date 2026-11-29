import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/providers/notification_provider.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/screens/dashboard/widgets/notification_opt_in_sheet.dart';
import 'package:belly_buddy/screens/dashboard/widgets/reminders_ask_sheet.dart';

import '../../../helpers/fakes.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('no ask known (none due, or not loaded): no sheet, not on', (
    tester,
  ) async {
    final os = FakeNotificationRepository()
      ..permission = NotificationPermission.notDetermined;
    late WidgetRef widgetRef;
    late BuildContext widgetContext;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reminderAskProvider.overrideWith((ref) async => null),
          notificationRepositoryProvider.overrideWithValue(os),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                widgetRef = ref;
                widgetContext = context;
                ref.watch(reminderAskProvider);
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final result = askForNotifications(widgetContext, widgetRef);
    await tester.pumpAndSettle();

    expect(find.byType(DeviceOptInSheet), findsNothing);
    expect(find.byType(NotificationOptInSheet), findsNothing);
    expect(await result, isFalse);
    expect(os.requests, 0);
  });
}
