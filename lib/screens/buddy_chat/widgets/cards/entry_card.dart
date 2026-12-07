import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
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
import '../../../../widgets/common/bb_tap_area.dart';
import '../chat_photo_picking.dart';
import 'card_frame.dart';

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

  /// „Mahlzeit", „Getränk", „Klo", „Bauchgefühl", „Notiz".
  static String kind(ChatCardKind kind) => switch (kind) {
    ChatCardKind.meal => 'Mahlzeit',
    ChatCardKind.drink => 'Getränk',
    ChatCardKind.toilet => 'Klo',
    ChatCardKind.gutFeeling => 'Bauchgefühl',
    ChatCardKind.note => 'Notiz',
    _ => '',
  };

  /// [at] (wall clock) as „heute 12:30", „gestern 19:00", else
  /// „4. Dez. 19:00", by calendar days back from [now].
  static String time(DateTime at, DateTime now) {
    final clock = formatTime(at);
    if (isSameDay(at, now)) return 'heute $clock';
    if (isSameDay(at, addDays(now, -1))) return 'gestern $clock';
    return '${DateFormat('d. MMM', 'de_DE').format(at)} $clock';
  }

  /// „Mahlzeit · heute 12:30".
  static String heading(ChatCardKind kind, EntryProposal p, DateTime now) =>
      '${EntryCardCopy.kind(kind)} · ${time(p.trackedAt, now)}';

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

  /// „250 ml Tee".
  static String drink(DrinkProposal p) =>
      '${DrinkHelpers.formatAmount(p.amountMl)} ${p.drinkName}';

  /// One line about the proposal, for a group's list („Porridge,
  /// Banane").
  static String summary(EntryProposal p) => switch (p) {
    MealProposal() =>
      p.ingredients.isEmpty
          ? p.title
          : '${p.title}: ${p.ingredients.map((i) => i.name).join(', ')}',
    DrinkProposal() => drink(p),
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
    final actions = _actions;
    final card = _card;
    final wasSaved = actions.isSavedHere(card);
    final refusal = await actions.save(card);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _refusal = refusal;
    });
    // Only a tap that saved: not one that found nothing to do.
    if (refusal != null || wasSaved || !actions.isSavedHere(card)) return;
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
    final proposal = ChatProposal.tryParse(_card.kind, _card.payload);
    if (proposal is! EntryProposal) return const SizedBox.shrink();
    final kind = EntryCardCopy.kind(_card.kind);
    if (_card.state == ChatCardState.dismissed) {
      return ChatCardFrame(
        child: Text(
          '$kind · ${EntryCardCopy.dismissed}',
          style: const TextStyle(
            fontSize: AppTheme.fontSizeCaption,
            color: AppTheme.mutedForeground,
          ),
        ),
      );
    }
    final proposed = _card.state == ChatCardState.proposed;
    final actionable = widget.actionable;
    return ChatCardFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: ChatCardHeading(
                  EntryCardCopy.heading(_card.kind, proposal, DateTime.now()),
                ),
              ),
              if (proposed && actionable)
                IconButton(
                  onPressed: _busy ? null : _dismiss,
                  tooltip: EntryCardCopy.dismiss,
                  icon: const Icon(
                    Icons.close,
                    size: AppConstants.iconSizeSm,
                    color: AppTheme.mutedForeground,
                  ),
                ),
            ],
          ),
          EntryCardContent(proposal: proposal),
          if (proposed && actionable && lacksChatPhoto(ref, _card, proposal))
            const Padding(
              padding: EdgeInsets.only(top: AppConstants.spacingXs),
              child: Text(
                ChatPhotoCopy.withoutPhoto,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeCaption,
                  color: AppTheme.mutedForeground,
                ),
              ),
            ),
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
    return Padding(
      padding: const EdgeInsets.only(top: AppConstants.spacingSm),
      child: Row(
        children: [
          Icon(
            waits ? Icons.cloud_upload_outlined : Icons.check_circle,
            size: AppConstants.iconSizeXs,
            color: waits ? AppTheme.mutedForeground : AppTheme.primaryText,
          ),
          const SizedBox(width: AppConstants.spacing6),
          Expanded(
            child: Text(
              waits ? EntryCardCopy.queued : EntryCardCopy.saved,
              style: const TextStyle(
                fontSize: AppTheme.fontSizeCaptionLG,
                fontWeight: FontWeight.w600,
                color: AppTheme.foreground,
              ),
            ),
          ),
          if (canUndo)
            BbTapArea(
              label: '${EntryCardCopy.undo}: $kind',
              excludeChild: true,
              onTap: busy ? null : onUndo,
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

/// What an entry card proposes: a meal's title and ingredients (the
/// flagged ones in the app's FODMAP style), a drink's amount and name, the
/// stool type's name, the gut feeling's values above 1, a note's text.
class EntryCardContent extends StatelessWidget {
  const EntryCardContent({super.key, required this.proposal});

  final EntryProposal proposal;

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
        DrinkProposal() => [ChatCardTitle(EntryCardCopy.drink(p))],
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
/// colour with its warning mark, its groups said to assistive tech.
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
      if (i.fodmaps.isEmpty)
        TextSpan(text: i.name)
      else ...[
        const WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(
            Icons.warning_amber_rounded,
            size: AppConstants.iconSizeXs,
            color: AppTheme.gutFeelingNeutralIcon,
          ),
        ),
        TextSpan(
          text: i.name,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppTheme.gutFeelingNeutralIcon,
          ),
        ),
      ],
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
