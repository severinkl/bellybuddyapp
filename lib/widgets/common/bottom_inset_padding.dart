import 'package:material_ui/material_ui.dart';

/// For a scroll view that runs on to the bottom edge of the screen: under
/// the tabs' bottom bar (the tab pages run on under it) or under the system
/// navigation bar of the edge-to-edge app. [builder] gets [padding] with the
/// MediaQuery bottom padding added, so the last item scrolls fully clear of
/// the bar (and the plus) while the content still shows behind it.
///
/// The MediaQuery lookup is here, not in the page's build: only the scroll
/// view rebuilds when that padding changes, not the whole page (or every
/// tab of the shell).
class BottomInsetPadding extends StatelessWidget {
  const BottomInsetPadding({
    super.key,
    required this.padding,
    required this.builder,
  });

  final EdgeInsets padding;
  final Widget Function(BuildContext context, EdgeInsets padding) builder;

  @override
  Widget build(BuildContext context) => builder(
    context,
    padding.copyWith(
      bottom: padding.bottom + MediaQuery.paddingOf(context).bottom,
    ),
  );
}
