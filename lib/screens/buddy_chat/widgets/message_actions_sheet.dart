import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/common/bb_bottom_sheet.dart';
import '../../../widgets/common/bb_sheet_row.dart';

/// What the actions sheet of a message can do.
enum MessageAction { copy, delete, report }

/// The long press on a stored message: a small sheet with the actions that
/// apply ([canCopy]: the message has text; [canDelete]: no reply runs;
/// [canReport]: a Buddy or opener message). Returns the picked action, null when dismissed.
Future<MessageAction?> showMessageActionsSheet(
  BuildContext context, {
  required bool canDelete,
  required bool canReport,
  required bool canCopy,
}) {
  // Nothing to offer: no sheet.
  if (!canCopy && !canReport && !canDelete) return Future.value();
  return showBbModalSheet<MessageAction>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppTheme.card,
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(
        AppConstants.spacingMd,
        0,
        AppConstants.spacingMd,
        AppConstants.spacingMd,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canCopy)
            _Row(
              key: MessageActionsCopy.copyKey,
              icon: Icons.copy_outlined,
              label: MessageActionsCopy.copy,
              onTap: () => Navigator.of(sheetContext).pop(MessageAction.copy),
            ),
          if (canReport) ...[
            if (canCopy) AppConstants.gap8,
            _Row(
              key: MessageActionsCopy.reportKey,
              icon: Icons.flag_outlined,
              label: MessageActionsCopy.report,
              onTap: () => Navigator.of(sheetContext).pop(MessageAction.report),
            ),
          ],
          if (canDelete) ...[
            if (canCopy || canReport) AppConstants.gap8,
            _Row(
              key: MessageActionsCopy.deleteKey,
              icon: Icons.delete_outline,
              label: MessageActionsCopy.delete,
              destructive: true,
              onTap: () => Navigator.of(sheetContext).pop(MessageAction.delete),
            ),
          ],
        ],
      ),
    ),
  );
}

/// The words and keys of the message actions sheet.
abstract final class MessageActionsCopy {
  static const copy = 'Kopieren';
  static const report = 'Antwort melden';
  static const delete = 'Löschen';
  static const copied = 'Kopiert.';
  static const copyKey = Key('message_action_copy');
  static const reportKey = Key('message_action_report');
  static const deleteKey = Key('message_action_delete');
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive ? AppTheme.destructive : AppTheme.foreground;
    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true,
      label: label,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppConstants.minTapTarget),
        child: BbSheetRow(
          onTap: onTap,
          leading: Icon(icon, color: color, size: AppConstants.iconSizeMd),
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppTheme.fontSizeBodyLG,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}
