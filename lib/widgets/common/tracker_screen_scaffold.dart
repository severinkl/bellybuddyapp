import 'package:material_ui/material_ui.dart';
import '../../config/app_theme.dart';
import '../../router/navigation_extensions.dart';
import '../buddy/log_success.dart';
import 'pinned_save_bar.dart' show PinnedSaveBar;
import '../../config/constants.dart';

/// A tracker's page: its app bar (back through [Navigator.maybePop], so a
/// discard guard can intercept) over [body], or the success page of the
/// new entry ([logSuccess]) once [showSuccess].
///
/// A form passes its fields as [content] instead of [body]: they scroll
/// (with [contentPadding], inside [contentTransition] when given) above
/// [saveBar], pinned below them, so nothing sits under it at rest.
class TrackerScreenScaffold extends StatelessWidget {
  final Key? trackerKey;
  final String title;
  final Widget? titleWidget;

  /// The app bar's height; null: the default toolbar height.
  final double? toolbarHeight;
  final bool showSuccess;

  /// A new entry's success page ([LogSuccess]: headline, sub-line,
  /// illustration and auto-close from what it did); null for a tracker
  /// that shows none (the note's), which never sets [showSuccess].
  final LogSuccess? logSuccess;

  /// The page below the app bar, as is; null with [content].
  final Widget? body;

  /// The form's fields, scrolling above [saveBar]; null with [body].
  final Widget? content;

  /// The scrolling [content]'s padding.
  final EdgeInsetsGeometry contentPadding;

  /// Wraps the scrolling [content] (an entry animation).
  final Widget Function(Widget scrolling)? contentTransition;

  /// Pinned below [content] (a [PinnedSaveBar]); none while null.
  final Widget? saveBar;
  final List<Widget>? successActions;
  final Widget? successBottomCallout;
  final VoidCallback? onSuccessDismissed;

  const TrackerScreenScaffold({
    super.key,
    this.trackerKey,
    this.title = '',
    this.titleWidget,
    this.toolbarHeight,
    this.showSuccess = false,
    this.logSuccess,
    this.body,
    this.content,
    this.contentPadding = AppConstants.paddingLg,
    this.contentTransition,
    this.saveBar,
    this.successActions,
    this.successBottomCallout,
    this.onSuccessDismissed,
  }) : assert(
         (body == null) != (content == null),
         'Pass either body or content.',
       ),
       assert(
         !showSuccess || logSuccess != null,
         'showSuccess needs a logSuccess.',
       );

  @override
  Widget build(BuildContext context) {
    final logSuccess = this.logSuccess;
    if (showSuccess && logSuccess != null) {
      return logSuccess.overlay(
        onDismissed: onSuccessDismissed ?? context.popOrGoDashboard,
        actions: successActions,
        bottomCallout: successBottomCallout,
      );
    }

    return Scaffold(
      key: trackerKey,
      backgroundColor: AppTheme.screenBackground,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        toolbarHeight: toolbarHeight,
        backgroundColor: AppTheme.screenBackground,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          // Route through Navigator.maybePop so enclosing PopScope widgets
          // (e.g. the meal tracker's discard-changes guard) can intercept the
          // pop. Falls back to go_router's context.pop when no PopScope blocks.
          onPressed: () async {
            final didPop = await Navigator.maybePop(context);
            if (!didPop && context.mounted) context.popOrGoDashboard();
          },
        ),
        title: titleWidget ?? Text(title),
      ),
      body: SafeArea(top: false, child: body ?? _form()),
    );
  }

  Widget _form() {
    final scrolling = SingleChildScrollView(
      padding: contentPadding,
      child: content,
    );
    return Column(
      children: [
        Expanded(child: contentTransition?.call(scrolling) ?? scrolling),
        ?saveBar,
      ],
    );
  }
}
