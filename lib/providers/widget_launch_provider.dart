import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where a tap on the home-screen widget leads.
enum WidgetLaunch {
  /// Anywhere but the „+": Home.
  home,

  /// The „+": Home with the „Eintragen" sheet open.
  log,
}

/// The [WidgetLaunch] of [uri], one of the widget's links
/// (`bellybuddy://widget/home`, `bellybuddy://widget/log`); null for
/// anything else.
WidgetLaunch? widgetLaunchOf(Uri? uri) {
  if (uri == null || uri.scheme != 'bellybuddy' || uri.host != 'widget') {
    return null;
  }
  return switch (uri.path) {
    '/home' => WidgetLaunch.home,
    '/log' => WidgetLaunch.log,
    _ => null,
  };
}

/// A request to open the „Eintragen" sheet (the widget's „+"), held until
/// the tab shell is up to open it ([BbBottomNav]).
class PendingLogSheetNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void request() => state = true;

  /// Whether a request was pending; clears it.
  bool consume() {
    final pending = state;
    state = false;
    return pending;
  }
}

final pendingLogSheetProvider = NotifierProvider<PendingLogSheetNotifier, bool>(
  PendingLogSheetNotifier.new,
);
