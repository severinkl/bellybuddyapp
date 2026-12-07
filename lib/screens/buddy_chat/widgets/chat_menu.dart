import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../buddy_memory_screen.dart';
import '../chat_reminders_screen.dart';

/// What the header menu can do.
enum ChatMenuAction { memory, reminders, deleteConversation }

/// The words of the chat menu's confirmations.
abstract final class ChatMenuCopy {
  static const deleteConversationBody =
      'Das ganze Gespräch löschen? Was der Buddy sich gemerkt hat, bleibt.';
}

/// The chat's menu in the header: „Was Buddy über mich weiß“,
/// „Erinnerungen“ and, unless a reply runs ([canDeleteConversation]: the
/// backend would answer `busy`), „Gespräch löschen“.
class ChatMenu extends StatelessWidget {
  const ChatMenu({
    super.key,
    required this.onSelected,
    required this.canDeleteConversation,
  });

  static const menuKey = Key('chat_menu');
  static const tooltip = 'Menü';
  static const memory = BuddyMemoryScreen.title;
  static const reminders = ChatRemindersScreen.title;
  static const deleteConversation = 'Gespräch löschen';

  final ValueChanged<ChatMenuAction> onSelected;
  final bool canDeleteConversation;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ChatMenuAction>(
      key: menuKey,
      tooltip: tooltip,
      icon: const Icon(Icons.more_vert, color: AppTheme.foreground),
      onSelected: onSelected,
      itemBuilder: (_) => [
        const PopupMenuItem(value: ChatMenuAction.memory, child: Text(memory)),
        const PopupMenuItem(
          value: ChatMenuAction.reminders,
          child: Text(reminders),
        ),
        if (canDeleteConversation)
          const PopupMenuItem(
            value: ChatMenuAction.deleteConversation,
            child: Text(deleteConversation),
          ),
      ],
    );
  }
}
