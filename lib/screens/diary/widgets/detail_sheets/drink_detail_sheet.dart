import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../widgets/common/bb_sheet_messenger.dart';
import '../../../../providers/diary_provider.dart';
import '../../../../models/drink.dart';
import '../../../../providers/drink_tracker_provider.dart';
import '../../../../providers/entries_provider.dart';
import '../../../../services/outbox/entry_writer.dart' show WriteResult;
import '../../../../utils/drink_helpers.dart';
import '../../../../utils/save_helper.dart';
import 'detail_sheet_scaffold.dart';
import 'drink_detail.dart';

class DrinkDetailSheet extends StatefulWidget {
  final DiaryEntry entry;
  final DrinkDiaryData data;
  final WidgetRef parentRef;
  final ScrollController scrollController;

  const DrinkDetailSheet({
    super.key,
    required this.entry,
    required this.data,
    required this.parentRef,
    required this.scrollController,
  });

  @override
  State<DrinkDetailSheet> createState() => _DrinkDetailSheetState();
}

class _DrinkDetailSheetState extends State<DrinkDetailSheet> {
  bool _isEditing = false;
  bool _saving = false;
  late final TextEditingController _amountController;
  late DateTime _trackedAt;
  String? _notes;

  /// The drink picked while editing; null: the entry's own.
  Drink? _pickedDrink;
  bool _pickingDrink = false;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController()
      // Speichern follows whether the typed amount is valid.
      ..addListener(() => setState(() {}));
    _resetEditState();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  void _resetEditState() {
    _amountController.text = widget.data.drink.amountMl.toString();
    _trackedAt = widget.data.drink.trackedAt;
    _notes = widget.data.drink.notes;
    _pickedDrink = null;
    _pickingDrink = false;
  }

  /// The typed amount, or null when it isn't 1 to 3000 ml.
  int? get _amountMl => DrinkHelpers.parseAmount(_amountController.text);

  Future<void> _save() async {
    final drink = widget.data.drink;
    setState(() => _saving = true);
    final movedTo = _trackedAt == drink.trackedAt ? null : _trackedAt;
    final messenger = BbSheetMessenger.pageOf(context);
    WriteResult? result;
    final ok = await saveWithFeedback(context, () async {
      result = await widget.parentRef
          .read(entriesProvider.notifier)
          .updateDrinkById(
            widget.entry.id,
            amountMl: _amountMl!,
            drinkId: _pickedDrink?.id,
            drinkName: _pickedDrink?.name,
            notes: _notes,
            trackedAt: movedTo,
            current: drink,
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

  void _startEditing() {
    setState(() => _isEditing = true);
    // The search needs the drinks (usually loaded already).
    final tracker = widget.parentRef.read(drinkTrackerProvider);
    if (tracker.allDrinks.isEmpty) {
      unawaited(
        widget.parentRef.read(drinkTrackerProvider.notifier).loadDrinks(),
      );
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
      onEditPressed: _startEditing,
      onCancelPressed: () => setState(() {
        _resetEditState();
        _isEditing = false;
      }),
      onSavePressed: _amountMl == null ? null : _save,
      onTrackedAtChanged: (dt) => setState(() => _trackedAt = dt),
      onDelete: () async {
        final result = await widget.parentRef
            .read(entriesProvider.notifier)
            .deleteByType(widget.entry.type.name, widget.entry.id);
        refreshDiaryDays(widget.parentRef);
        return result;
      },
      content: DrinkDetail(
        drink: widget.data.drink,
        isEditing: _isEditing,
        amountController: _amountController,
        editNotes: _notes,
        onNotesChanged: (v) => setState(() => _notes = v),
        editDrinkName: _pickedDrink?.name,
        pickingDrink: _pickingDrink,
        onToggleDrinkPick: () => setState(() => _pickingDrink = !_pickingDrink),
        onDrinkPicked: (d) => setState(() {
          _pickedDrink = d;
          _pickingDrink = false;
        }),
      ),
    );
  }
}
