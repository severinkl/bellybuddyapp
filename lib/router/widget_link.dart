import 'route_names.dart';

/// The query parameter that asks the tab shell to open the „Eintragen"
/// sheet once ([BbTabScaffold] consumes it and drops it from the location).
const openLogSheetParam = 'log';

/// Where a home-screen widget link leads: `bellybuddy://widget/home` to
/// Home, `bellybuddy://widget/log` (the „+") to Home with the sheet; null
/// for any other location.
String? widgetLinkRedirect(Uri uri) {
  if (uri.scheme != 'bellybuddy' || uri.host != 'widget') return null;
  return switch (uri.path) {
    '/home' => RoutePaths.dashboard,
    '/log' => '${RoutePaths.dashboard}?$openLogSheetParam=1',
    _ => null,
  };
}
