// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/screens/settings/settings_screen.dart';
import 'package:belly_buddy/screens/settings/widgets/rename_buddy_item.dart';
import 'package:belly_buddy/utils/buddy_name.dart';

import '../../helpers/fakes.dart';
import '../../helpers/riverpod_helpers.dart';

const _renameError = 'Bitte gib einen Namen mit 1 bis 20 Zeichen ein.';

void main() {
  Future<FakeBuddyNotifier> pump(
    WidgetTester tester, {
    FutureOr<BuddyStatus?> Function()? status,
    bool failRename = false,
  }) async {
    final buddy = FakeBuddyNotifier(
      status ?? () => buddyStatus(name: 'Bruno', streak: 3),
    )..failRename = failRename;
    await tester.pumpWithProviders(
      const SettingsScreen(),
      overrides: [buddyProvider.overrideWith(() => buddy)],
    );
    await tester.pumpAndSettle();
    return buddy;
  }

  Future<void> openRename(WidgetTester tester) async {
    await tester.tap(find.byKey(RenameBuddyItem.renameKey));
    await tester.pumpAndSettle();
    expect(find.text('Buddy umbenennen'), findsOneWidget);
  }

  TextButton saveButton(WidgetTester tester) =>
      tester.widget<TextButton>(find.widgetWithText(TextButton, 'Speichern'));

  testWidgets('Einstellungen has „Belly Buddy umbenennen" with the current '
      'name, below Mein Profil', (tester) async {
    await pump(tester);

    expect(find.text('Belly Buddy umbenennen'), findsOneWidget);
    expect(find.text('Aktuell: Bruno'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(RenameBuddyItem.renameKey)).dy,
      greaterThan(tester.getTopLeft(find.text('Mein Profil')).dy),
    );
  });

  testWidgets('while the Buddy loads: no rename row', (tester) async {
    await pump(tester, status: () => Completer<BuddyStatus?>().future);

    expect(find.byKey(RenameBuddyItem.renameKey), findsNothing);
    expect(find.text('Mein Profil'), findsOneWidget);
  });

  testWidgets('rename saves a valid name', (tester) async {
    final buddy = await pump(tester);

    await openRename(tester);
    await tester.enterText(find.byType(TextField), '  Pepe ');
    await tester.pump();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(buddy.names, ['Pepe']);
    expect(find.text('Buddy umbenennen'), findsNothing);
    expect(find.text('Aktuell: Pepe'), findsOneWidget);
    expect(find.text('Aktuell: Bruno'), findsNothing);
  });

  testWidgets('rename rejects empty and caps the length', (tester) async {
    final buddy = await pump(tester);

    await openRename(tester);
    expect(find.text(_renameError), findsNothing);
    expect(saveButton(tester).onPressed, isNotNull);

    // Empty is rejected with the error.
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(find.text(_renameError), findsOneWidget);
    expect(saveButton(tester).onPressed, isNull);

    // Neither the button nor the keyboard's done saves it.
    await tester.tap(find.text('Speichern'));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Buddy umbenennen'), findsOneWidget);

    // Like in the registration, a 21st character is not taken at all.
    await tester.enterText(find.byType(TextField), 'a' * 21);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'a' * 20,
    );
    expect(find.text('20/20'), findsOneWidget);
    expect(find.text(_renameError), findsNothing);

    // 20 characters are fine again.
    await tester.enterText(find.byType(TextField), 'a' * 20);
    await tester.pump();
    expect(find.text(_renameError), findsNothing);
    expect(saveButton(tester).onPressed, isNotNull);

    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(find.text('Buddy umbenennen'), findsNothing);
    expect(buddy.names, isEmpty);
    expect(find.text('Aktuell: Bruno'), findsOneWidget);
  });

  testWidgets('rename counts the characters a person sees', (tester) async {
    await pump(tester);

    await openRename(tester);
    const heart = '\u2764\uFE0F';
    await tester.enterText(find.byType(TextField), 'Kiwi ${heart * 7}');
    await tester.pump();

    expect(find.text('12/20'), findsOneWidget);
    expect(find.text(_renameError), findsNothing);
    expect(saveButton(tester).onPressed, isNotNull);
  });

  testWidgets('rename saves 20 hearts', (tester) async {
    final buddy = await pump(tester);

    await openRename(tester);
    final hearts = '\u2764\uFE0F' * 20;
    await tester.enterText(find.byType(TextField), hearts);
    await tester.pump();
    expect(find.text(_renameError), findsNothing);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(buddy.names, [hearts]);
  });

  testWidgets('rename to the same name saves nothing', (tester) async {
    final buddy = await pump(tester);

    await openRename(tester);
    await tester.enterText(find.byType(TextField), ' Bruno ');
    await tester.pump();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Buddy umbenennen'), findsNothing);
    expect(buddy.names, isEmpty);
  });

  testWidgets('rename failure', (tester) async {
    final buddy = await pump(tester, failRename: true);

    await openRename(tester);
    await tester.enterText(find.byType(TextField), 'Pepe');
    await tester.pump();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(buddy.names, ['Pepe']);
    expect(
      find.text('Umbenennen hat nicht geklappt. Versuch es bitte nochmal.'),
      findsOneWidget,
    );
    expect(find.text('Aktuell: Bruno'), findsOneWidget);
    expect(find.text('Aktuell: Pepe'), findsNothing);
  });

  testWidgets('rename refused by a database counting fewer symbols says '
      'so', (tester) async {
    // Refused as a check counting fewer code points than the app would.
    final hearts = '\u2764\uFE0F' * 10;
    final buddy = await pump(tester);
    buddy.renameError = const PostgrestException(
      message:
          'new row for relation "buddy_state" violates check constraint '
          '"buddy_state_name_check"',
      code: '23514',
    );

    await openRename(tester);
    await tester.enterText(find.byType(TextField), hearts);
    await tester.pump();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(buddy.names, [hearts]);
    expect(find.text(BuddyNameRules.tooManySymbols), findsOneWidget);
    expect(
      find.text('Umbenennen hat nicht geklappt. Versuch es bitte nochmal.'),
      findsNothing,
    );
    expect(find.text('Aktuell: Bruno'), findsOneWidget);
  });

  testWidgets('rename refused by another check keeps the general message', (
    tester,
  ) async {
    final buddy = await pump(tester);
    buddy.renameError = const PostgrestException(
      message:
          'new row for relation "buddy_state" violates check constraint '
          '"buddy_state_savers_check"',
      code: '23514',
    );

    await openRename(tester);
    await tester.enterText(find.byType(TextField), 'Pepe');
    await tester.pump();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text(BuddyNameRules.tooManySymbols), findsNothing);
    expect(
      find.text('Umbenennen hat nicht geklappt. Versuch es bitte nochmal.'),
      findsOneWidget,
    );
  });

  testWidgets('while a new name saves, Umbenennen does not open again', (
    tester,
  ) async {
    final buddy = await pump(tester);
    final save = Completer<void>();
    buddy.nameSave = save.future;

    await openRename(tester);
    await tester.enterText(find.byType(TextField), 'Pepe');
    await tester.pump();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Buddy umbenennen'), findsNothing);

    await tester.tap(find.byKey(RenameBuddyItem.renameKey));
    await tester.pumpAndSettle();
    expect(find.text('Buddy umbenennen'), findsNothing);

    save.complete();
    await tester.pumpAndSettle();
    await openRename(tester);
    expect(buddy.names, ['Pepe']);
  });
}
