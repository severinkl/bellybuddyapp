import 'package:flutter/rendering.dart' show BoxHitTestResult, RenderProxyBox;
import 'package:material_ui/material_ui.dart';

/// A bottom sheet's own messenger, so its SnackBars (a failed save, a link
/// that did not open) show in the sheet: the page's messenger paints on a
/// Scaffold under the sheet and its scrim.
class BbSheetMessenger extends StatelessWidget {
  const BbSheetMessenger({super.key, required this.child})
    : _fitContent = false;

  /// For a sheet as tall as its content (not one that fills the height it
  /// gets, like a [DraggableScrollableSheet]): [child] sizes the sheet, and
  /// the SnackBars show over it on a layer of its size that only takes the
  /// taps that land on a SnackBar.
  const BbSheetMessenger.fitContent({super.key, required this.child})
    : _fitContent = true;

  final Widget child;
  final bool _fitContent;

  /// The messenger of the page under the sheet that holds [context], for a
  /// SnackBar that outlasts the sheet: the messenger above the nearest one.
  /// With only one messenger above [context] (no sheet), that one.
  static ScaffoldMessengerState pageOf(BuildContext context) {
    final nearest = ScaffoldMessenger.of(context);
    return nearest.context.findAncestorStateOfType<ScaffoldMessengerState>() ??
        nearest;
  }

  @override
  Widget build(BuildContext context) {
    if (_fitContent) {
      return ScaffoldMessenger(
        child: Stack(
          children: [
            child,
            const Positioned.fill(
              child: _SnackBarsOnlyHits(
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  resizeToAvoidBottomInset: false,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // The sheet keeps its height with the keyboard up.
        resizeToAvoidBottomInset: false,
        body: child,
      ),
    );
  }
}

/// Lets a tap through to what lies below unless it lands on something
/// inside the Scaffold (a SnackBar), not on the Scaffold's own empty
/// background.
class _SnackBarsOnlyHits extends SingleChildRenderObjectWidget {
  const _SnackBarsOnlyHits({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSnackBarsOnlyHits();
}

class _RenderSnackBarsOnlyHits extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final probe = BoxHitTestResult();
    if (!super.hitTest(probe, position: position)) return false;
    // The deepest hit first; the Scaffold's background is the outermost
    // Material. Hit only that: nothing of the Scaffold's was tapped.
    final targets = [for (final entry in probe.path) entry.target];
    final background = targets.lastWhere(
      (t) => t is MaterialInkController,
      orElse: () => this,
    );
    if (identical(targets.first, background)) return false;
    return super.hitTest(result, position: position);
  }
}
