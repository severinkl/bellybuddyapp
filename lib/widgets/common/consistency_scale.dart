import 'package:material_ui/material_ui.dart';
import '../../config/app_theme.dart';
import '../../config/constants.dart';

/// The five-step stool consistency scale (1 „Sehr hart" … 5 „Flüssig", in
/// the Bristol colours). With [onChanged] the steps are tappable; without,
/// the scale is read-only.
class ConsistencyScale extends StatelessWidget {
  final int value;
  final ValueChanged<int>? onChanged;

  const ConsistencyScale({super.key, required this.value, this.onChanged});

  static const steps = 5;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return Row(
      children: List.generate(steps, (i) {
        final type = i + 1;
        final isSelected = type == value;
        final color = AppTheme.stoolColor(type);
        return Expanded(
          child: Semantics(
            button: onChanged != null,
            selected: isSelected,
            label:
                '${AppConstants.stoolTypeDescriptions[type]}, $type von $steps',
            excludeSemantics: true,
            onTap: onChanged == null ? null : () => onChanged(type),
            child: GestureDetector(
              onTap: onChanged == null ? null : () => onChanged(type),
              child: Container(
                margin: EdgeInsets.only(
                  right: i < steps - 1 ? AppConstants.spacing6 : 0,
                ),
                padding: const EdgeInsets.symmetric(
                  vertical: AppConstants.spacing10,
                ),
                decoration: BoxDecoration(
                  color: isSelected ? color : color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppConstants.radiusSm),
                  border: isSelected
                      ? Border.all(color: color, width: 2)
                      : null,
                ),
                child: Column(
                  children: [
                    Text(
                      '$type',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: AppTheme.fontSizeSubtitle,
                        color: isSelected ? Colors.white : color,
                      ),
                    ),
                    const SizedBox(height: AppConstants.spacing2),
                    Text(
                      AppConstants.stoolTypeDescriptions[type]!,
                      style: TextStyle(
                        fontSize: AppTheme.fontSizeXS,
                        color: isSelected
                            ? Colors.white
                            : AppTheme.mutedForeground,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
