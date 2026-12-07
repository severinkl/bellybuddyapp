import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/buddy/animated_buddy.dart';
import '../../../widgets/buddy/buddy_controller.dart';

/// The chat's app bar: back, the small animated Belly Buddy driven by
/// [controller] (null: none, e.g. while the chat loads) and his name, and
/// [actions] on the right (the chat menu).
class ChatHeader extends StatelessWidget implements PreferredSizeWidget {
  const ChatHeader({
    super.key,
    required this.onBack,
    this.controller,
    this.actions,
  });

  static const name = 'Belly Buddy';

  final VoidCallback onBack;
  final BuddyController? controller;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    return AppBar(
      backgroundColor: AppTheme.screenBackground,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: onBack,
      ),
      titleSpacing: 0,
      title: Row(
        children: [
          if (controller != null) ...[
            SizedBox.square(
              dimension: AppConstants.chatHeaderBuddySize,
              // Too small to poke (a tap target of its own).
              child: AnimatedBuddy(
                controller: controller,
                name: name,
                interactive: false,
              ),
            ),
            const SizedBox(width: AppConstants.spacingSm),
          ],
          const Flexible(
            child: Text(name, overflow: TextOverflow.ellipsis, maxLines: 1),
          ),
        ],
      ),
      actions: actions,
    );
  }
}
