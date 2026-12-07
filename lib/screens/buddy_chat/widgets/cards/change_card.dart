import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../models/chat/chat_card.dart';
import '../../../../providers/chat_card_actions.dart';
import '../../../../providers/entries_provider.dart';
import '../../../../utils/drink_helpers.dart';
import '../../../../utils/error_copy.dart';
import '../../../../widgets/common/bb_tap_area.dart';
import '../../../diary/widgets/detail_sheets/detail_sheet_scaffold.dart'
    show deleteTooLateToUndo, offerDeleteUndo;
import 'card_frame.dart';
import 'entry_card.dart';

/// The German texts of the change and delete cards.
abstract final class ChangeCardCopy {
  static const apply = 'Übernehmen';
  static const delete = 'Löschen';
  static const changed = 'Geändert';
  static const deleted = 'Gelöscht';
  static const gone = 'Diesen Eintrag gibt es nicht mehr.';
  static const notApplied = 'nicht übernommen';
  static const notDeleted = 'nicht gelöscht';

  /// The close control of a change and of a delete card.
  static const dismissChange = 'Nicht übernehmen';
  static const dismissDelete = 'Nicht löschen';

  /// A value that is not set (no notes, a mood never set).
  static const none = '–';

  /// „Mahlzeit", „Getränk", … for the entry kind.
  static String kind(ChatEntryKind kind) =>
      EntryCardCopy.kind(ChatCardKind.values.byName(kind.name));

  /// „Klo ändern" / „Klo löschen".
  static String title(ChatEntryKind kind, {required bool delete}) =>
      '${ChangeCardCopy.kind(kind)} ${delete ? 'löschen' : 'ändern'}';

  /// „Klo ändern · heute 08:00": the entry's time as it was proposed.
  static String heading(
    ChatEntryKind kind,
    EntryProposal before,
    DateTime now, {
    required bool delete,
  }) =>
      '${title(kind, delete: delete)} · '
      '${EntryCardCopy.time(before.trackedAt, now)}';

  /// The name of [field] on a card's row.
  static String label(EntryField field) => switch (field) {
    EntryField.title => 'Titel',
    EntryField.ingredients => 'Zutaten',
    EntryField.drink => 'Getränk',
    EntryField.amount => 'Menge',
    EntryField.stoolType => 'Konsistenz',
    EntryField.bloating => AppConstants.gutFeelingSymptoms[0],
    EntryField.gas => AppConstants.gutFeelingSymptoms[1],
    EntryField.cramps => AppConstants.gutFeelingSymptoms[2],
    EntryField.fullness => AppConstants.gutFeelingSymptoms[3],
    EntryField.stress => AppConstants.stimmungLabels[0],
    EntryField.happiness => AppConstants.stimmungLabels[1],
    EntryField.energy => AppConstants.stimmungLabels[2],
    EntryField.focus => AppConstants.stimmungLabels[3],
    EntryField.bodyFeel => AppConstants.stimmungLabels[4],
    EntryField.notes || EntryField.text => 'Notiz',
    EntryField.trackedAt => 'Zeit',
  };

  /// [field] of [p] in words, as the Verlauf shows it („3 / 5", „250 ml").
  static String value(EntryField field, EntryProposal p, DateTime now) {
    String scale(int? v) => v == null ? none : '$v / 5';
    String text(String? t) => t == null || t.trim().isEmpty ? none : t;
    return switch ((field, p)) {
      (EntryField.trackedAt, _) => EntryCardCopy.time(p.trackedAt, now),
      (EntryField.title, final MealProposal p) => p.title,
      (EntryField.ingredients, final MealProposal p) =>
        p.ingredients.isEmpty
            ? none
            : p.ingredients.map((i) => i.name).join(', '),
      (EntryField.drink, final DrinkProposal p) => p.drinkName,
      (EntryField.amount, final DrinkProposal p) => DrinkHelpers.formatAmount(
        p.amountMl,
      ),
      (EntryField.stoolType, final ToiletProposal p) => EntryCardCopy.stoolType(
        p.stoolType,
      ),
      (EntryField.notes, final ToiletProposal p) => text(p.notes),
      (EntryField.bloating, final GutFeelingProposal p) => scale(p.bloating),
      (EntryField.gas, final GutFeelingProposal p) => scale(p.gas),
      (EntryField.cramps, final GutFeelingProposal p) => scale(p.cramps),
      (EntryField.fullness, final GutFeelingProposal p) => scale(p.fullness),
      (EntryField.stress, final GutFeelingProposal p) => scale(p.stress),
      (EntryField.happiness, final GutFeelingProposal p) => scale(p.happiness),
      (EntryField.energy, final GutFeelingProposal p) => scale(p.energy),
      (EntryField.focus, final GutFeelingProposal p) => scale(p.focus),
      (EntryField.bodyFeel, final GutFeelingProposal p) => scale(p.bodyFeel),
      (EntryField.notes, final GutFeelingProposal p) => text(p.notes),
      (EntryField.text, final NoteProposal p) => p.text,
      _ => none,
    };
  }
}

/// A proposed change or delete of an existing diary entry under the Belly
/// Buddy's reply. A change shows only the fields that differ as „vorher →
/// nachher" rows and „Übernehmen" ([ChatCardActions.applyChange]); a delete
/// shows the entry and „Löschen" ([ChatCardActions.applyDelete]). Both can
/// be dismissed. As it shows, the entry is looked up
/// ([ChatCardActions.checkEntry]): gone, the card says so. Resolved, it
/// says „Geändert" / „Gelöscht". A delete goes the Verlauf's way: the
/// entry is hidden, „Eintrag gelöscht." offers „Rückgängig" and so does the
/// card while it shows; only then is it deleted. A change has no undo. Not
/// [actionable] (a card of the reply still running), it shows its content
/// only.
class ChangeCard extends ConsumerStatefulWidget {
  const ChangeCard({super.key, required this.card, this.actionable = true});

  final ChatCard card;
  final bool actionable;

  @override
  ConsumerState<ChangeCard> createState() => _ChangeCardState();
}

class _ChangeCardState extends ConsumerState<ChangeCard> {
  /// „Übernehmen" or „Löschen" runs.
  bool _busy = false;

  /// Why the last tap was refused.
  String? _refusal;

  ChatCard get _card => widget.card;
  ChatCardActions get _actions => ref.read(chatCardActionsProvider);

  @override
  void initState() {
    super.initState();
    if (widget.actionable && _card.state == ChatCardState.proposed) {
      unawaited(_actions.checkEntry(_card));
    }
  }

  Future<void> _apply({required bool delete}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _refusal = null;
    });
    final actions = _actions;
    final card = _card;
    final String? refusal;
    if (delete) {
      // Taken now: the card may be gone once the entry is looked up.
      final messenger = ScaffoldMessenger.of(context);
      final accessibleNavigation = MediaQuery.accessibleNavigationOf(context);
      final entries = ref.read(entriesProvider.notifier);
      refusal = await actions.applyDelete(card);
      if (refusal == null && actions.isDeletePending(card)) {
        final hide = offerDeleteUndo(
          messenger,
          accessibleNavigation: accessibleNavigation,
          entries: entries,
          restore: () => actions.undoDelete(card, fromSnack: true),
          commit: () => actions.finishDelete(card),
        );
        actions.showsDeleteUndo(card, hide);
      }
    } else {
      refusal = await actions.applyChange(card);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _refusal = refusal;
    });
  }

  Future<void> _dismiss() async {
    if (_busy) return;
    await _actions.dismiss(_card);
  }

  /// The card's „Rückgängig" of its pending delete.
  void _undoDelete() {
    if (!_actions.undoDelete(_card)) {
      showErrorSnackOn(ScaffoldMessenger.of(context), deleteTooLateToUndo);
    }
  }

  @override
  Widget build(BuildContext context) {
    final proposal = ChatProposal.tryParse(_card.kind, _card.payload);
    final (kind, before, after) = switch (proposal) {
      ChangeProposal(:final entryKind, :final before, :final after) => (
        entryKind,
        before,
        after,
      ),
      DeleteProposal(:final entryKind, :final before) => (
        entryKind,
        before,
        null,
      ),
      _ => (null, null, null),
    };
    if (kind == null || before == null) return const SizedBox.shrink();
    final delete = after == null;
    final title = ChangeCardCopy.title(kind, delete: delete);
    if (_card.state == ChatCardState.dismissed) {
      final gone = ref.watch(chatCardActionsProvider).isGone(_card);
      return ChatCardFrame(
        child: Semantics(
          liveRegion: gone,
          child: Text(
            gone
                ? '$title · ${ChangeCardCopy.gone}'
                : '$title · ${delete ? ChangeCardCopy.notDeleted : ChangeCardCopy.notApplied}',
            style: const TextStyle(
              fontSize: AppTheme.fontSizeCaption,
              color: AppTheme.mutedForeground,
            ),
          ),
        ),
      );
    }
    final now = DateTime.now();
    final actions = ref.watch(chatCardActionsProvider);
    // Hidden for its delete, „Rückgängig" open (also over a reload that
    // shows it proposed again).
    final deletePending = delete && actions.isDeletePending(_card);
    final proposed = _card.state == ChatCardState.proposed && !deletePending;
    final actionable = widget.actionable;
    return ChatCardFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: ChatCardHeading(
                  ChangeCardCopy.heading(kind, before, now, delete: delete),
                ),
              ),
              if (proposed && actionable)
                IconButton(
                  onPressed: _busy ? null : _dismiss,
                  tooltip: delete
                      ? ChangeCardCopy.dismissDelete
                      : ChangeCardCopy.dismissChange,
                  icon: const Icon(
                    Icons.close,
                    size: AppConstants.iconSizeSm,
                    color: AppTheme.mutedForeground,
                  ),
                ),
            ],
          ),
          if (after == null)
            EntryCardContent(proposal: before)
          else
            for (final field in (proposal as ChangeProposal).changed)
              _ChangeRow(field: field, before: before, after: after, now: now),
          if (proposed && actionable) ...[
            if (_refusal case final refusal?)
              Padding(
                padding: const EdgeInsets.only(top: AppConstants.spacingSm),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    refusal,
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeCaption,
                      color: AppTheme.destructive,
                    ),
                  ),
                ),
              ),
            ChatCardButtons(
              children: [
                if (delete)
                  ChatCardButton(
                    label: ChangeCardCopy.delete,
                    semanticLabel:
                        '${ChangeCardCopy.delete}: ${ChangeCardCopy.kind(kind)}',
                    destructive: true,
                    busy: _busy,
                    onTap: () => _apply(delete: true),
                  )
                else
                  ChatCardButton(
                    label: ChangeCardCopy.apply,
                    semanticLabel: '${ChangeCardCopy.apply}: $title',
                    primary: true,
                    busy: _busy,
                    onTap: () => _apply(delete: false),
                  ),
              ],
            ),
          ] else if (!proposed)
            _ResolvedLine(
              delete ? ChangeCardCopy.deleted : ChangeCardCopy.changed,
              undoLabel: deletePending ? '${EntryCardCopy.undo}: $title' : null,
              onUndo: _undoDelete,
            ),
        ],
      ),
    );
  }
}

/// One changed field: its name, then „vorher → nachher" (new ingredients
/// in the FODMAP style of the entry cards).
class _ChangeRow extends StatelessWidget {
  const _ChangeRow({
    required this.field,
    required this.before,
    required this.after,
    required this.now,
  });

  final EntryField field;
  final EntryProposal before;
  final EntryProposal after;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final label = ChangeCardCopy.label(field);
    final was = ChangeCardCopy.value(field, before, now);
    final will = ChangeCardCopy.value(field, after, now);
    final a = after;
    final newIngredients =
        field == EntryField.ingredients &&
        a is MealProposal &&
        a.ingredients.isNotEmpty;
    final spokenWill = newIngredients
        ? ChatCardIngredients.spoken(a.ingredients)
        : will;
    return Padding(
      padding: const EdgeInsets.only(top: AppConstants.spacing6),
      child: Semantics(
        container: true,
        label: '$label: vorher $was, nachher $spokenWill',
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ChatCardDetail(label),
              Text.rich(
                TextSpan(
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeBody,
                    color: AppTheme.foreground,
                  ),
                  children: [
                    TextSpan(
                      text: was,
                      style: const TextStyle(color: AppTheme.mutedForeground),
                    ),
                    const TextSpan(text: ' → '),
                    TextSpan(
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      children: newIngredients
                          ? ChatCardIngredients.spans(a.ingredients)
                          : [TextSpan(text: will)],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// „Geändert" / „Gelöscht" with a check; with [undoLabel] (what assistive
/// tech reads) „Rückgängig" ([onUndo]).
class _ResolvedLine extends StatelessWidget {
  const _ResolvedLine(this.text, {this.undoLabel, required this.onUndo});

  final String text;
  final String? undoLabel;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppConstants.spacingSm),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle,
            size: AppConstants.iconSizeXs,
            color: AppTheme.primaryText,
          ),
          const SizedBox(width: AppConstants.spacing6),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: AppTheme.fontSizeCaptionLG,
                fontWeight: FontWeight.w600,
                color: AppTheme.foreground,
              ),
            ),
          ),
          if (undoLabel case final label?)
            BbTapArea(
              label: label,
              excludeChild: true,
              onTap: onUndo,
              child: const Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppConstants.spacingSm,
                ),
                child: Text(
                  EntryCardCopy.undo,
                  style: TextStyle(
                    fontSize: AppTheme.fontSizeCaptionLG,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
