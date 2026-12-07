import 'package:belly_buddy/screens/buddy_chat/widgets/cards/card_lines.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget child) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));

void main() {
  group('ChatLink', () {
    testWidgets('is one button named by its semantic label', (tester) async {
      var taps = 0;
      await _pump(
        tester,
        ChatLink(
          'Rückgängig',
          semanticLabel: 'Rückgängig: Tee',
          onTap: () {
            taps++;
          },
        ),
      );
      expect(find.bySemanticsLabel('Rückgängig: Tee'), findsOneWidget);
      await tester.tap(find.text('Rückgängig'));
      expect(taps, 1);
    });

    testWidgets('is disabled without onTap', (tester) async {
      await _pump(tester, const ChatLink('Nochmal'));
      expect(
        tester.getSemantics(find.bySemanticsLabel('Nochmal')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
    });
  });

  group('ChatCardHeader', () {
    testWidgets('shows the close button only with a tooltip', (tester) async {
      var dismissed = 0;
      await _pump(
        tester,
        ChatCardHeader(
          'Mahlzeit',
          dismissTooltip: 'Nicht eintragen',
          onDismiss: () => dismissed++,
        ),
      );
      await tester.tap(find.byTooltip('Nicht eintragen'));
      expect(dismissed, 1);

      await _pump(tester, const ChatCardHeader('Mahlzeit'));
      expect(find.byType(IconButton), findsNothing);
      expect(find.text('Mahlzeit'), findsOneWidget);
    });
  });

  group('ChatCardDoneLine', () {
    testWidgets('shows its text, a check and the trailing widget', (
      tester,
    ) async {
      await _pump(
        tester,
        const ChatCardDoneLine('Eingetragen', trailing: ChatLink('Rückgängig')),
      );
      expect(find.text('Eingetragen'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('Rückgängig'), findsOneWidget);
    });
  });

  group('ChatCardNotice', () {
    testWidgets('is a live region', (tester) async {
      await _pump(tester, const ChatCardNotice('Hat nicht geklappt.'));
      expect(
        tester.getSemantics(find.text('Hat nicht geklappt.')),
        isSemantics(label: 'Hat nicht geklappt.', isLiveRegion: true),
      );
    });
  });
}
