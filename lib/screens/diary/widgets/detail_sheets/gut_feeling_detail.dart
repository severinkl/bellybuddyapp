import 'package:material_ui/material_ui.dart';
import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../models/gut_feeling_entry.dart';
import '../../../../utils/gut_feeling_rating.dart';
import '../../../../widgets/common/note_field.dart';
import '../../../../widgets/common/optional_row.dart';
import 'gut_feeling_edit_state.dart';

class GutFeelingDetail extends StatefulWidget {
  final GutFeelingEntry gut;
  final bool isEditing;
  final GutFeelingEditState? editState;

  const GutFeelingDetail({
    super.key,
    required this.gut,
    required this.isEditing,
    this.editState,
  });

  @override
  State<GutFeelingDetail> createState() => _GutFeelingDetailState();
}

class _GutFeelingDetailState extends State<GutFeelingDetail> {
  /// The entry as shown: with the edited values while editing.
  GutFeelingEntry get _shown {
    final es = widget.editState;
    if (!widget.isEditing || es == null) return widget.gut;
    return widget.gut.copyWith(
      bloating: es.bloating,
      gas: es.gas,
      cramps: es.cramps,
      fullness: es.fullness,
      stress: es.stress,
      happiness: es.happiness,
      energy: es.energy,
      focus: es.focus,
      bodyFeel: es.bodyFeel,
      notes: es.notes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rating = calculateGutFeelingRating(_shown);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Rating pill + the strongest symptom it comes from
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppConstants.spacing12,
                vertical: AppConstants.spacing6,
              ),
              decoration: BoxDecoration(
                color: rating.color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(AppConstants.radiusRound),
              ),
              child: Text(
                rating.level.label,
                style: TextStyle(
                  color: rating.color,
                  fontWeight: FontWeight.w600,
                  fontSize: AppTheme.fontSizeBody,
                ),
              ),
            ),
            const SizedBox(width: AppConstants.spacing12),
            Expanded(
              child: Text(
                gutFeelingScoreLabel(rating.score),
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeBody,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.mutedForeground,
                ),
              ),
            ),
          ],
        ),
        AppConstants.gap16,
        // One screen as in the tracker: the symptoms, then the mood in an
        // optional row that starts open when the entry has a mood value.
        _buildBauchgefuehlTab(),
        OptionalRow(
          label: 'Stimmung (optional)',
          initiallyOpen: _hasMood,
          child: Padding(
            padding: const EdgeInsets.only(top: AppConstants.spacingSm),
            child: _buildStimmungTab(),
          ),
        ),
        if (widget.isEditing)
          NoteRow(
            initial: widget.editState!.notes,
            onChanged: widget.editState!.onNotesChanged,
          )
        else
          NoteText(widget.gut.notes),
      ],
    );
  }

  bool get _hasMood =>
      widget.gut.stress != null ||
      widget.gut.happiness != null ||
      widget.gut.energy != null ||
      widget.gut.focus != null ||
      widget.gut.bodyFeel != null;

  Widget _buildBauchgefuehlTab() {
    if (widget.isEditing) {
      final es = widget.editState!;
      return Column(
        children: [
          _editSlider(
            AppConstants.gutFeelingSymptoms[0],
            es.bloating,
            es.onBloatingChanged,
          ),
          _editSlider(
            AppConstants.gutFeelingSymptoms[1],
            es.gas,
            es.onGasChanged,
          ),
          _editSlider(
            AppConstants.gutFeelingSymptoms[2],
            es.cramps,
            es.onCrampsChanged,
          ),
          _editSlider(
            AppConstants.gutFeelingSymptoms[3],
            es.fullness,
            es.onFullnessChanged,
          ),
        ],
      );
    }
    return Column(
      children: [
        _detailRow(AppConstants.gutFeelingSymptoms[0], widget.gut.bloating),
        _detailRow(AppConstants.gutFeelingSymptoms[1], widget.gut.gas),
        _detailRow(AppConstants.gutFeelingSymptoms[2], widget.gut.cramps),
        _detailRow(AppConstants.gutFeelingSymptoms[3], widget.gut.fullness),
      ],
    );
  }

  Widget _buildStimmungTab() {
    if (widget.isEditing) {
      final es = widget.editState!;
      return Column(
        children: [
          _editSlider(
            AppConstants.stimmungLabels[0],
            es.stress,
            es.onStressChanged,
          ),
          _editSlider(
            AppConstants.stimmungLabels[1],
            es.happiness,
            es.onHappinessChanged,
          ),
          _editSlider(
            AppConstants.stimmungLabels[2],
            es.energy,
            es.onEnergyChanged,
          ),
          _editSlider(
            AppConstants.stimmungLabels[3],
            es.focus,
            es.onFocusChanged,
          ),
          _editSlider(
            AppConstants.stimmungLabels[4],
            es.bodyFeel,
            es.onBodyFeelChanged,
          ),
        ],
      );
    }
    final hasAny =
        widget.gut.stress != null ||
        widget.gut.happiness != null ||
        widget.gut.energy != null ||
        widget.gut.focus != null ||
        widget.gut.bodyFeel != null;
    if (!hasAny) {
      return const Text(
        'Keine Stimmungsdaten eingetragen',
        style: TextStyle(color: AppTheme.mutedForeground),
      );
    }
    return Column(
      children: [
        if (widget.gut.stress != null)
          _detailRow(AppConstants.stimmungLabels[0], widget.gut.stress!),
        if (widget.gut.happiness != null)
          _detailRow(AppConstants.stimmungLabels[1], widget.gut.happiness!),
        if (widget.gut.energy != null)
          _detailRow(AppConstants.stimmungLabels[2], widget.gut.energy!),
        if (widget.gut.focus != null)
          _detailRow(AppConstants.stimmungLabels[3], widget.gut.focus!),
        if (widget.gut.bodyFeel != null)
          _detailRow(AppConstants.stimmungLabels[4], widget.gut.bodyFeel!),
      ],
    );
  }

  /// A 1-5 slider for [label]. A null [value] (a mood value never set)
  /// shows as „nicht angegeben" until the slider is moved.
  Widget _editSlider(String label, int? value, ValueChanged<int> onChanged) {
    final color = value == null
        ? AppTheme.mutedForeground
        : getValueColor(value);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.spacing12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // The label wraps, so a long one or „nicht angegeben" fits a
              // narrow sheet and larger text.
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: AppTheme.fontSizeBodyLG),
                ),
              ),
              const SizedBox(width: AppConstants.spacingSm),
              Text(
                value == null ? 'nicht angegeben' : '$value / 5',
                style: TextStyle(
                  fontSize: AppTheme.fontSizeBodyLG,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
          // A local overlay for the Slider's value-indicator portal, as in
          // BbSlider: in the app's overlay its semantics node outlives the
          // slider's own when the sheet shrinks or scrolls the slider out
          // of view, and iOS then empties the whole accessibility tree.
          Overlay.wrap(
            clipBehavior: Clip.none,
            child: SliderTheme(
              data: SliderThemeData(
                activeTrackColor: color,
                thumbColor: color,
                inactiveTrackColor: color.withValues(alpha: 0.2),
              ),
              child: Slider(
                value: (value ?? 1).toDouble(),
                min: 1,
                max: 5,
                divisions: 4,
                // Read by its name and as „N von 5", not in percent.
                label: label,
                showValueIndicator: ShowValueIndicator.never,
                semanticFormatterCallback: (v) =>
                    value == null && v.round() == 1
                    ? 'nicht angegeben'
                    : '${v.round()} von 5',
                onChanged: (v) => onChanged(v.round()),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, int value) {
    final color = getValueColor(value);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: AppTheme.fontSizeBodyLG),
            ),
          ),
          const SizedBox(width: AppConstants.spacingSm),
          Text(
            '$value / 5',
            style: TextStyle(
              fontSize: AppTheme.fontSizeBodyLG,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
