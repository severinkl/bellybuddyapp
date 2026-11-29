import 'package:material_ui/material_ui.dart';
import '../../config/app_theme.dart';
import '../../router/navigation_extensions.dart';
import 'bb_success_overlay.dart';

class TrackerScreenScaffold extends StatelessWidget {
  final Key? trackerKey;
  final String title;
  final Widget? titleWidget;
  final bool showSuccess;
  final String successMessage;
  final String? successSubMessage;
  final String? successMascotAsset;

  /// Replaces the success mascot (see [BbSuccessOverlay.illustration]).
  final Widget? successIllustration;

  /// The calm success screen (see [BbSuccessOverlay.calm]).
  final bool successCalm;

  /// See [BbSuccessOverlay.autoClose].
  final bool successAutoClose;
  final Widget body;
  final List<Widget>? appBarActions;
  final List<Widget>? successActions;
  final Widget? successBottomCallout;
  final VoidCallback? onSuccessDismissed;

  const TrackerScreenScaffold({
    super.key,
    this.trackerKey,
    this.title = '',
    this.titleWidget,
    required this.showSuccess,
    required this.successMessage,
    required this.body,
    this.successSubMessage,
    this.successMascotAsset,
    this.successIllustration,
    this.successCalm = false,
    this.successAutoClose = true,
    this.appBarActions,
    this.successActions,
    this.successBottomCallout,
    this.onSuccessDismissed,
  });

  @override
  Widget build(BuildContext context) {
    if (showSuccess) {
      return BbSuccessOverlay(
        message: successMessage,
        subMessage:
            successSubMessage ?? 'Ist jetzt in deinem Tagebuch eingetragen.',
        mascotAsset: successMascotAsset,
        illustration: successIllustration,
        calm: successCalm,
        autoClose: successAutoClose,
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
        actions: appBarActions,
      ),
      body: SafeArea(top: false, child: body),
    );
  }
}
