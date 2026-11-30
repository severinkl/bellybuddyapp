import 'package:material_ui/material_ui.dart';

/// The one way the app opens a modal bottom sheet: [showModalBottomSheet]
/// kept clear of the system bars, the bottom bar and the keyboard.
///
/// - The app draws edge to edge: on Android the navigation bar (on iOS the
///   home indicator) lies over the bottom of the screen. The sheet stays
///   below the status bar (`useSafeArea`), and its content sits in a bottom
///   [SafeArea]: the background reaches the screen edge, what it holds ends
///   above the bar. Sheets need no SafeArea of their own.
/// - It opens on the root navigator: over the tabs' bottom bar and its
///   plus, not under them (the tab pages run on under the bar), and a tab
///   switch can't leave it open.
/// - It is lifted above the keyboard: padding outside the content shrinks
///   the sheet (a [DraggableScrollableSheet] too) instead of overflowing.
///   While the keyboard is up the bar's padding is 0, so the two never add
///   up. Sheets need no keyboard padding of their own.
Future<T?> showBbModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool isDismissible = true,
  bool? showDragHandle,
  Color? backgroundColor,
  ShapeBorder? shape,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    useRootNavigator: true,
    useSafeArea: true,
    showDragHandle: showDragHandle,
    backgroundColor: backgroundColor,
    shape: shape,
    builder: (sheetContext) => _AboveKeyboard(
      child: SafeArea(top: false, child: builder(sheetContext)),
    ),
  );
}

/// A sheet that the user can drag between 30 % and 90 % of the screen,
/// starting at 60 %: [builder] gets the controller its scroll view must use.
Future<T?> showBbBottomSheet<T>({
  required BuildContext context,
  required Widget Function(BuildContext, ScrollController) builder,
  bool isDismissible = true,
}) {
  return showBbModalSheet<T>(
    context: context,
    isDismissible: isDismissible,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: builder,
    ),
  );
}

/// [child] above the keyboard. Its own widget: only it rebuilds while the
/// keyboard moves, not the sheet's content.
class _AboveKeyboard extends StatelessWidget {
  const _AboveKeyboard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: child,
  );
}
