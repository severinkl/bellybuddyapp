import 'package:material_ui/material_ui.dart';

/// The one way the app opens a modal bottom sheet: [showModalBottomSheet]
/// kept clear of the system bars. The app draws edge to edge, so on Android
/// the navigation bar (and on iOS the home indicator) lies over the bottom
/// of the screen; a sheet's last button must not sit under it.
///
/// [useSafeArea] keeps the sheet below the status bar; the sheet's content
/// is wrapped in a bottom [SafeArea], so its background still reaches the
/// screen edge while what it holds ends above the bar. A sheet with a text
/// field still lifts itself above the keyboard (`MediaQuery.viewInsetsOf`):
/// while the keyboard is up the bar's padding is 0, so the two never add up.
Future<T?> showBbModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool isDismissible = true,
  bool useRootNavigator = false,
  bool useSafeArea = true,
  bool? showDragHandle,
  Color? backgroundColor,
  ShapeBorder? shape,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    useRootNavigator: useRootNavigator,
    useSafeArea: useSafeArea,
    showDragHandle: showDragHandle,
    backgroundColor: backgroundColor,
    shape: shape,
    builder: (sheetContext) =>
        SafeArea(top: false, child: builder(sheetContext)),
  );
}

Future<T?> showBbBottomSheet<T>({
  required BuildContext context,
  required Widget Function(BuildContext) builder,
  bool isDismissible = true,
  bool isScrollControlled = true,
}) {
  return showBbModalSheet<T>(
    context: context,
    isDismissible: isDismissible,
    isScrollControlled: isScrollControlled,
    builder: (context) {
      return DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) {
          return SingleChildScrollView(
            controller: scrollController,
            child: builder(context),
          );
        },
      );
    },
  );
}
