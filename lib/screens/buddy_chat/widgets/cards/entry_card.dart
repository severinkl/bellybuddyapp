import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../models/chat/chat_card.dart';
import '../../../../models/chat/chat_photo.dart';
import '../../../../providers/buddy_chat_provider.dart';
import '../../../../providers/chat_card_actions.dart';
import '../../../../providers/outbox_provider.dart' show pendingOutboxProvider;
import '../../../../router/tracker_routes.dart';
import '../../../../utils/date_format_utils.dart';
import '../../../../utils/drink_helpers.dart';
import '../../../../utils/error_copy.dart';
import '../../../../widgets/buddy/buddy_actions.dart';
import '../chat_link.dart';
import '../chat_photo_picking.dart';
import 'card_frame.dart';
import 'card_lines.dart';

/// The German texts of the entry cards.
abstract final class EntryCardCopy {
  static const change = 'Ändern';
  static const save = 'Eintragen';
  static const saved = 'Eingetragen';
  static const undo = 'Rückgängig';
  static const queued = 'Gespeichert, wird übertragen';
  static const dismiss = 'Nicht eintragen';
  static const dismissed = 'nicht eingetragen';
  static const allGood = 'Alles gut';

  /// „Mahlzeit", „Getränk", „Klo", „Bauchgefühl", „Notiz"; empty for no
  /// entry kind.
  static String kind(ChatEntryKind? kind) => switch (kind) {
    ChatEntryKind.meal => 'Mahlzeit',
    ChatEntryKind.drink => 'Getränk',
    ChatEntryKind.toilet => 'Klo',
    ChatEntryKind.gutFeeling => 'Bauchgefühl',
    ChatEntryKind.note => 'Notiz',
    null => '',
  };

  /// [at] (wall clock) as „heute 12:30", „gestern 19:00", else
  /// „4. Dez. 19:00", by calendar days back from [now].
  static String time(DateTime at, DateTime now) {
    final clock = formatTime(at);
    if (isSameDay(at, now)) return 'heute $clock';
    if (isSameDay(at, addDays(now, -1))) return 'gestern $clock';
    return '${formatDayMonthShort(at)} $clock';
  }

  /// „Mahlzeit · heute 12:30".
  static String heading(ChatCardKind kind, EntryProposal p, DateTime now) =>
      '${EntryCardCopy.kind(kind.entryKind)} · ${time(p.trackedAt, now)}';

  /// A gut symptom's value in words (2 to 5; 1 is none).
  static String level(int value) => switch (value) {
    <= 2 => 'leicht',
    3 => 'mittel',
    4 => 'stark',
    _ => 'sehr stark',
  };

  /// The gut feeling's values above 1 in words („Blähungen: stark", a mood
  /// by its name); „Alles gut" without any.
  static List<String> gutFeelingLines(GutFeelingProposal p) {
    final symptoms = [p.bloating, p.gas, p.cramps, p.fullness];
    final moods = [p.stress, p.happiness, p.energy, p.focus, p.bodyFeel];
    final lines = [
      for (final (i, v) in symptoms.indexed)
        if (v > 1) '${AppConstants.gutFeelingSymptoms[i]}: ${level(v)}',
      for (final (i, v) in moods.indexed)
        if (v != null && v > 1) AppConstants.stimmungLabels[i],
    ];
    return lines.isEmpty ? const [allGood] : lines;
  }

  /// The stool type's name (1 to 5); an older entry's step outside them
  /// (a change card's `before`) as „Stufe 7".
  static String stoolType(int type) =>
      AppConstants.stoolTypeDescriptions[type] ?? 'Stufe $type';

  /// Under a drink the app does not have yet, while the card is
  /// [ChatCardState.proposed].
  static const newDrink = 'Neues Getränk, kommt in deine Liste';

  /// „250 ml Tee".
  static String drink(DrinkProposal p) =>
      '${DrinkHelpers.formatAmount(p.amountMl)} ${p.drinkName}';

  /// One line about the proposal, for a group's list („Porridge,
  /// Banane"); a new drink marked „(neu)" only while [proposed].
  static String summary(EntryProposal p, {required bool proposed}) =>
      switch (p) {
        MealProposal() =>
          p.ingredients.isEmpty
              ? p.title
              : '${p.title}: ${p.ingredients.map((i) => i.name).join(', ')}',
        DrinkProposal() => p.isNew && proposed ? '${drink(p)} (neu)' : drink(p),
        ToiletProposal() => stoolType(p.stoolType),
        GutFeelingProposal() => gutFeelingLines(p).join(', '),
        NoteProposal() => p.text,
      };
}

/// Whether [card] is a proposed meal that comes from the photo of its turn
/// ([MealProposal.hasPhoto]) whose bytes are no longer in memory: it saves
/// without a photo.
bool lacksChatPhoto(WidgetRef ref, ChatCard card, EntryProposal proposal) =>
    card.state == ChatCardState.proposed &&
    proposal is MealProposal &&
    proposal.hasPhoto &&
    !ref.watch(
      buddyChatProvider.select(
        (chat) => chat.value?.photoTurns.photoOfCard(card.id) != null,
      ),
    );

/// A proposed diary entry under the Belly Buddy's reply: what it is and
/// when, its content, „Ändern" (the kind's tracker, filled with it) and
/// „Eintragen" (saved like a tracker saves, [ChatCardActions.save]). Saved,
/// it says so („Rückgängig" in the session it was saved in), or that it
/// waits on the phone; dismissed, it is one muted line. [onBuddy] plays
/// the header Buddy (eating for a meal, drinking for a drink). Not
/// [actionable] (a card of the reply still running, not stored yet), it
/// shows its content only.
class EntryCard extends ConsumerStatefulWidget {
  const EntryCard({
    super.key,
    required this.card,
    required this.onBuddy,
    this.actionable = true,
  });

  final ChatCard card;
  final ValueChanged<BuddyAction> onBuddy;
  final bool actionable;

  @override
  ConsumerState<EntryCard> createState() => _EntryCardState();
}

class _EntryCardState extends ConsumerState<EntryCard> {
  /// „Eintragen" or „Rückgängig" runs.
  bool _busy = false;

  /// Why the last „Eintragen" was refused.
  String? _refusal;

  /// „Ändern"'s tracker is open: a second tap is ignored.
  bool _changing = false;

  ChatCard get _card => widget.card;
  ChatCardActions get _actions => ref.read(chatCardActionsProvider);

  @override
  void initState() {
    super.initState();
    // Saved through „Ändern" with nobody hearing it, or on another device.
    if (widget.actionable && _card.state == ChatCardState.proposed) {
      unawaited(_actions.settleIfSaved(_card));
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _refusal = null;
    });
    final card = _card;
    final result = await _actions.save(card);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _refusal = switch (result) {
        EntryRefused(:final text) => text,
        _ => null,
      };
    });
    // Only a tap that saved: not one that found nothing to do.
    if (result is! EntrySaved) return;
    switch (card.kind) {
      case ChatCardKind.meal:
        widget.onBuddy(BuddyAction.eat);
      case ChatCardKind.drink:
        widget.onBuddy(BuddyAction.drink);
      default:
        break;
    }
  }

  Future<void> _change(EntryProposal proposal) async {
    if (_busy || _changing) return;
    final actions = _actions;
    final card = _card;
    setState(() {
      _refusal = null;
      _changing = true;
    });
    // A meal from the photo of its turn takes the photo along while the
    // chat holds it.
    final photo = proposal is MealProposal && proposal.hasPhoto
        ? ref.read(buddyChatProvider).value?.photoTurns.photoOfCard(card.id)
        : null;
    try {
      await openTrackerWithProposal(
        context,
        proposal,
        entryId: ChatCardActions.entryIdFor(card.id),
        photo: photo,
        onSaved: (id) => actions.markChanged(card, id),
        onUndone: () => actions.markUndone(card),
      );
    } finally {
      if (mounted) setState(() => _changing = false);
    }
    // The tracker closed: its save may have gone through unheard.
    unawaited(actions.settleIfSaved(card, again: true));
  }

  Future<void> _dismiss() async {
    if (_busy) return;
    await _actions.dismiss(_card);
  }

  Future<void> _undo() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _actions.undo(_card);
    } catch (_) {
      showErrorSnackOn(messenger, ChatCardCopy.undoFailed);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final proposal = _card.proposal;
    if (proposal is! EntryProposal) return const SizedBox.shrink();
    final kind = EntryCardCopy.kind(_card.kind.entryKind);
    if (_card.state == ChatCardState.dismissed) {
      return ChatCardFrame(
        child: ChatCardDetail('$kind · ${EntryCardCopy.dismissed}'),
      );
    }
    final proposed = _card.state == ChatCardState.proposed;
    final actionable = widget.actionable;
    return ChatCardFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChatCardHeader(
            EntryCardCopy.heading(_card.kind, proposal, DateTime.now()),
            dismissTooltip: proposed && actionable
                ? EntryCardCopy.dismiss
                : null,
            onDismiss: _busy ? null : _dismiss,
          ),
          EntryCardContent(proposal: proposal, proposed: proposed),
          if (proposed && actionable && lacksChatPhoto(ref, _card, proposal))
            const Padding(
              padding: EdgeInsets.only(top: AppConstants.spacingXs),
              child: ChatCardDetail(ChatPhotoCopy.withoutPhoto),
            ),
          if (proposed && actionable) ...[
            if (_refusal case final refusal?) ChatCardNotice(refusal),
            ChatCardButtons(
              children: [
                ChatCardButton(
                  label: EntryCardCopy.change,
                  semanticLabel: '${EntryCardCopy.change}: $kind',
                  onTap: _busy || _changing ? null : () => _change(proposal),
                ),
                ChatCardButton(
                  label: EntryCardCopy.save,
                  semanticLabel: '${EntryCardCopy.save}: $kind',
                  primary: true,
                  busy: _busy,
                  onTap: _save,
                ),
              ],
            ),
          ] else if (!proposed)
            _SavedLine(card: _card, kind: kind, busy: _busy, onUndo: _undo),
        ],
      ),
    );
  }
}

/// „Eingetragen" (or that it waits on the phone) and, for a card saved here
/// in this session, „Rückgängig".
class _SavedLine extends ConsumerWidget {
  const _SavedLine({
    required this.card,
    required this.kind,
    required this.busy,
    required this.onUndo,
  });

  final ChatCard card;
  final String kind;
  final bool busy;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entryId = card.entryId;
    final waits =
        entryId != null &&
        ref.watch(
          pendingOutboxProvider.select(
            (items) => items.any((i) => i.id == entryId),
          ),
        );
    final canUndo = ref.watch(chatCardActionsProvider).canUndo(card);
    return ChatCardDoneLine(
      waits ? EntryCardCopy.queued : EntryCardCopy.saved,
      icon: waits ? Icons.cloud_upload_outlined : Icons.check_circle,
      iconColor: waits ? AppTheme.mutedForeground : AppTheme.primaryText,
      trailing: canUndo
          ? ChatLink(
              EntryCardCopy.undo,
              semanticLabel: '${EntryCardCopy.undo}: $kind',
              onTap: busy ? null : onUndo,
            )
          : null,
    );
  }
}

/// What an entry card proposes: a meal's title and ingredients (the
/// flagged ones in the app's FODMAP style), a drink's amount and name, the
/// stool type's name, the gut feeling's values above 1, a note's text.
/// A new drink says so only while [proposed]: saved, it is in the list.
class EntryCardContent extends StatelessWidget {
  const EntryCardContent({
    super.key,
    required this.proposal,
    required this.proposed,
  });

  final EntryProposal proposal;
  final bool proposed;

  @override
  Widget build(BuildContext context) {
    final p = proposal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: switch (p) {
        MealProposal() => [
          ChatCardTitle(p.title),
          if (p.ingredients.isNotEmpty) ChatCardIngredients(p.ingredients),
        ],
        DrinkProposal() => [
          ChatCardTitle(EntryCardCopy.drink(p)),
          if (p.isNew && proposed) const ChatCardDetail(EntryCardCopy.newDrink),
        ],
        ToiletProposal() => [
          ChatCardTitle(EntryCardCopy.stoolType(p.stoolType)),
          if (p.notes case final notes?) ChatCardDetail(notes),
        ],
        GutFeelingProposal() => [
          for (final line in EntryCardCopy.gutFeelingLines(p))
            ChatCardTitle(line),
          if (p.notes case final notes?) ChatCardDetail(notes),
        ],
        NoteProposal() => [ChatCardTitle(p.text)],
      },
    );
  }
}

/// A meal's ingredients in one line; a flagged one bold in the FODMAP
/// colour (no warning mark: a flag is no alarm), its groups said to
/// assistive tech.
class ChatCardIngredients extends StatelessWidget {
  const ChatCardIngredients(this.ingredients, {super.key});

  final List<MealProposalIngredient> ingredients;

  /// [ingredients] as assistive tech says them: each with its groups.
  static String spoken(List<MealProposalIngredient> ingredients) => [
    for (final i in ingredients)
      i.fodmaps.isEmpty ? i.name : '${i.name}, ${i.fodmaps.join(', ')}',
  ].join('; ');

  /// [ingredients] as text spans, the flagged ones marked.
  static List<InlineSpan> spans(List<MealProposalIngredient> ingredients) => [
    for (final (n, i) in ingredients.indexed) ...[
      if (n > 0) const TextSpan(text: ', '),
      TextSpan(
        text: i.name,
        style: i.fodmaps.isEmpty
            ? null
            : const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppTheme.gutFeelingNeutralIcon,
              ),
      ),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    const base = TextStyle(
      fontSize: AppTheme.fontSizeCaption,
      color: AppTheme.mutedForeground,
    );
    return Semantics(
      container: true,
      label: 'Zutaten: ${spoken(ingredients)}',
      child: ExcludeSemantics(
        child: Text.rich(TextSpan(style: base, children: spans(ingredients))),
      ),
    );
  }
}
