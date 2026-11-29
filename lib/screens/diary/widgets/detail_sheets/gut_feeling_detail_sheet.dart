import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../widgets/common/bb_sheet_messenger.dart';
import '../../../../providers/diary_provider.dart';
import '../../../../providers/entries_provider.dart';
import '../../../../services/outbox/entry_writer.dart' show WriteResult;
import '../../../../utils/save_helper.dart';
import 'detail_sheet_scaffold.dart';
import 'gut_feeling_detail.dart';
import 'gut_feeling_edit_state.dart';

class GutFeelingDetailSheet extends StatefulWidget {
  final DiaryEntry entry;
  final GutFeelingDiaryData data;
  final WidgetRef parentRef;
  final ScrollController scrollController;

  const GutFeelingDetailSheet({
    super.key,
    required this.entry,
    required this.data,
    required this.parentRef,
    required this.scrollController,
  });

  @override
  State<GutFeelingDetailSheet> createState() => _GutFeelingDetailSheetState();
}

class _GutFeelingDetailSheetState extends State<GutFeelingDetailSheet> {
  bool _isEditing = false;
  bool _saving = false;

  late int _bloating;
  late int _gas;
  late int _cramps;
  late int _fullness;
  int? _stress;
  int? _happiness;
  int? _energy;
  int? _focus;
  int? _bodyFeel;
  String? _notes;
  late DateTime _trackedAt;

  @override
  void initState() {
    super.initState();
    _resetEditState();
  }

  void _resetEditState() {
    final gut = widget.data.gutFeeling;
    _bloating = gut.bloating;
    _gas = gut.gas;
    _cramps = gut.cramps;
    _fullness = gut.fullness;
    _stress = gut.stress;
    _happiness = gut.happiness;
    _energy = gut.energy;
    _focus = gut.focus;
    _bodyFeel = gut.bodyFeel;
    _notes = gut.notes;
    _trackedAt = gut.trackedAt;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final movedTo = _trackedAt == widget.data.gutFeeling.trackedAt
        ? null
        : _trackedAt;
    final messenger = BbSheetMessenger.pageOf(context);
    WriteResult? result;
    final ok = await saveWithFeedback(context, () async {
      result = await widget.parentRef
          .read(entriesProvider.notifier)
          .updateGutFeelingById(
            widget.entry.id,
            bloating: _bloating,
            gas: _gas,
            cramps: _cramps,
            fullness: _fullness,
            stress: _stress,
            happiness: _happiness,
            energy: _energy,
            focus: _focus,
            bodyFeel: _bodyFeel,
            notes: _notes,
            trackedAt: movedTo,
            current: widget.data.gutFeeling,
          );
      refreshDiaryDays(widget.parentRef, movedTo: movedTo);
    });
    if (ok) showIfQueued(messenger, result!);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DetailSheetScaffold(
      title: widget.entry.title,
      trackedAt: _trackedAt,
      scrollController: widget.scrollController,
      canEdit: true,
      isEditing: _isEditing,
      saving: _saving,
      onEditPressed: () => setState(() => _isEditing = true),
      onCancelPressed: () => setState(() {
        _resetEditState();
        _isEditing = false;
      }),
      onSavePressed: _save,
      onTrackedAtChanged: (dt) => setState(() => _trackedAt = dt),
      onDelete: () async {
        final result = await widget.parentRef
            .read(entriesProvider.notifier)
            .deleteByType(widget.entry.type.name, widget.entry.id);
        refreshDiaryDays(widget.parentRef);
        return result;
      },
      content: GutFeelingDetail(
        gut: widget.data.gutFeeling,
        isEditing: _isEditing,
        editState: _isEditing
            ? GutFeelingEditState(
                bloating: _bloating,
                gas: _gas,
                cramps: _cramps,
                fullness: _fullness,
                stress: _stress,
                happiness: _happiness,
                energy: _energy,
                focus: _focus,
                bodyFeel: _bodyFeel,
                notes: _notes,
                onNotesChanged: (v) => setState(() => _notes = v),
                onBloatingChanged: (v) => setState(() => _bloating = v),
                onGasChanged: (v) => setState(() => _gas = v),
                onCrampsChanged: (v) => setState(() => _cramps = v),
                onFullnessChanged: (v) => setState(() => _fullness = v),
                onStressChanged: (v) => setState(() => _stress = v),
                onHappinessChanged: (v) => setState(() => _happiness = v),
                onEnergyChanged: (v) => setState(() => _energy = v),
                onFocusChanged: (v) => setState(() => _focus = v),
                onBodyFeelChanged: (v) => setState(() => _bodyFeel = v),
              )
            : null,
      ),
    );
  }
}
