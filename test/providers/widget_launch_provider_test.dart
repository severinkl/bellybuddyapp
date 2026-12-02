import 'package:belly_buddy/providers/widget_launch_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('widgetLaunchOf', () {
    test('the widget\'s two links', () {
      expect(
        widgetLaunchOf(Uri.parse('bellybuddy://widget/log?homeWidget')),
        WidgetLaunch.log,
      );
      expect(
        widgetLaunchOf(Uri.parse('bellybuddy://widget/home?homeWidget')),
        WidgetLaunch.home,
      );
      expect(
        widgetLaunchOf(Uri.parse('bellybuddy://widget/log')),
        WidgetLaunch.log,
      );
    });

    test('anything else is not a widget launch', () {
      expect(widgetLaunchOf(null), isNull);
      expect(widgetLaunchOf(Uri.parse('bellybuddy://widget/other')), isNull);
      expect(widgetLaunchOf(Uri.parse('bellybuddy://else/log')), isNull);
      expect(widgetLaunchOf(Uri.parse('https://widget/log')), isNull);
    });
  });

  test('a log-sheet request is consumed once', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final pending = c.read(pendingLogSheetProvider.notifier);

    expect(pending.consume(), isFalse);
    pending.request();
    expect(c.read(pendingLogSheetProvider), isTrue);
    expect(pending.consume(), isTrue);
    expect(pending.consume(), isFalse);
    expect(c.read(pendingLogSheetProvider), isFalse);
  });
}
