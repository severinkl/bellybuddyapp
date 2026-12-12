import 'package:material_ui/material_ui.dart';
import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../models/toilet_entry.dart';
import '../../../../widgets/common/consistency_scale.dart';
import '../../../../widgets/common/note_field.dart';

class ToiletDetail extends StatelessWidget {
  final ToiletEntry toilet;
  final bool isEditing;
  final int editStoolType;
  final ValueChanged<int> onStoolTypeChanged;
  final String? editNotes;
  final ValueChanged<String?> onNotesChanged;

  const ToiletDetail({
    super.key,
    required this.toilet,
    required this.isEditing,
    required this.editStoolType,
    required this.onStoolTypeChanged,
    this.editNotes,
    required this.onNotesChanged,
  });

  @override
  Widget build(BuildContext context) {
    final currentType = isEditing ? editStoolType : toilet.stoolType;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConsistencyScale(
          value: currentType,
          onChanged: isEditing ? onStoolTypeChanged : null,
        ),
        if (!isEditing) ...[
          AppConstants.gap16,
          Text(
            'Konsistenz: ${AppConstants.stoolTypeDescriptions[toilet.stoolType] ?? 'Normal'}',
            style: const TextStyle(fontSize: AppTheme.fontSizeSubtitle),
          ),
          Text(
            'Stufe ${toilet.stoolType} von 5',
            style: const TextStyle(color: AppTheme.mutedForeground),
          ),
        ],
        if (isEditing) ...[
          AppConstants.gap8,
          NoteRow(initial: editNotes, onChanged: onNotesChanged),
        ] else
          NoteText(toilet.notes),
      ],
    );
  }
}
