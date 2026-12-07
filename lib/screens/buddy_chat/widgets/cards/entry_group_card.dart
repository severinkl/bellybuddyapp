import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../models/chat/chat_card.dart';
import '../../../../providers/chat_card_actions.dart';
import '../../../../utils/error_copy.dart';
import '../../../../widgets/buddy/buddy_actions.dart';
import '../chat_photo_picking.dart';
import 'card_frame.dart';
import 'change_card.dart';
import 'entry_card.dart';
import 'relief_card.dart';
import 'reminder_card.dart';

/// The entry kinds a card can propose.
const _entryKinds = {
  ChatCardKind.meal,
  ChatCardKind.drink,
  ChatCardKind.toilet,
  ChatCardKind.gutFeeling,
  ChatCardKind.note,
};

/// The entry cards of [cards] that can be shown: of an entry kind, their
/// payload readable.
List<ChatCard> shownEntryCards(List<ChatCard> cards) => [
  for (final card in cards)
    if (_entryKinds.contains(card.kind) &&
        ChatProposal.tryParse(card.kind, card.payload) is EntryProposal)
      card,
];

/// The cards of [cards] that show under a reply: readable entry, change,
/// delete and reminder cards, and relief links to an exercise the app shows
/// ([linkedExercise]).
List<ChatCard> shownCards(WidgetRef ref, List<ChatCard> cards) => [
  for (final card in cards)
    if (switch (card.kind) {
      ChatCardKind.change || ChatCardKind.delete || ChatCardKind.reminder =>
        ChatProposal.tryParse(card.kind, card.payload) != null,
      ChatCardKind.relief => linkedExercise(ref, card) != null,
      _ => shownEntryCards([card]).isNotEmpty,
    })
      card,
];

/// The cards under one reply of the Belly Buddy ([shownCards] of [cards]),
/// in their order. Entry cards: a group of two or more (one `group_id`),
/// all still proposed, as one [EntryGroupCard] where its first card is;
/// the others, and a group the user chose to check one by one, as
/// [EntryCard]s. A change or delete card is a [ChangeCard], never part of
/// a group; a reminder a [ReminderCard]; a relief link a [ReliefCard].
/// [onBuddy] plays the header Buddy (celebrating when a group is saved).
/// Not [actionable] (the cards of the reply still running: core stores
/// them when it ends), they show their content only: no buttons, no ticks.
class ChatReplyCards extends ConsumerStatefulWidget {
  const ChatReplyCards({
    super.key,
    required this.cards,
    required this.onBuddy,
    this.actionable = true,
  });

  final List<ChatCard> cards;
  final ValueChanged<BuddyAction> onBuddy;
  final bool actionable;

  @override
  ConsumerState<ChatReplyCards> createState() => _ChatReplyCardsState();
}

class _ChatReplyCardsState extends ConsumerState<ChatReplyCards> {
  /// Groups shown as single cards („Einzeln prüfen", or after saving).
  final _expanded = <String>{};

  /// Groups whose „Alle N eintragen" runs: shown as a group meanwhile.
  final _saving = <String>{};

  Future<void> _saveAll(String groupId, List<ChatCard> ticked) async {
    if (_saving.contains(groupId)) return;
    setState(() => _saving.add(groupId));
    final messenger = ScaffoldMessenger.of(context);
    final actions = ref.read(chatCardActionsProvider);
    final before = {
      for (final c in ticked)
        if (!actions.isSavedHere(c)) c.id,
    };
    final refusals = await actions.saveAll(ticked);
    if (!mounted) return;
    setState(() {
      _saving.remove(groupId);
      _expanded.add(groupId);
    });
    final refusal = refusals.nonNulls.firstOrNull;
    // Only when this tap saved something.
    final savedNow = ticked.any(
      (c) => before.contains(c.id) && actions.isSavedHere(c),
    );
    if (savedNow) widget.onBuddy(BuddyAction.celebrate);
    if (refusal != null) showErrorSnackOn(messenger, refusal);
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<ChatCard>>{};
    for (final card in shownEntryCards(widget.cards)) {
      (groups[card.groupId] ??= []).add(card);
    }
    final children = <Widget>[];
    for (final card in shownCards(ref, widget.cards)) {
      switch (card.kind) {
        case ChatCardKind.change || ChatCardKind.delete:
          children.add(
            ChangeCard(
              key: ValueKey('card-${card.id}'),
              card: card,
              actionable: widget.actionable,
            ),
          );
        case ChatCardKind.reminder:
          children.add(
            ReminderCard(
              key: ValueKey('card-${card.id}'),
              card: card,
              actionable: widget.actionable,
            ),
          );
        case ChatCardKind.relief:
          children.add(
            ReliefCard(
              key: ValueKey('card-${card.id}'),
              card: card,
              actionable: widget.actionable,
            ),
          );
        default:
          // An entry card: its group, where the group's first card is.
          final cards = groups.remove(card.groupId);
          if (cards != null) children.addAll(_entryCards(card.groupId, cards));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) AppConstants.gap8,
          child,
        ],
      ],
    );
  }

  /// The entry [cards] of group [groupId]: one [EntryGroupCard], or one
  /// [EntryCard] each.
  List<Widget> _entryCards(String groupId, List<ChatCard> cards) {
    final asGroup =
        cards.length > 1 &&
        (_saving.contains(groupId) ||
            (!_expanded.contains(groupId) &&
                cards.every((c) => c.state == ChatCardState.proposed)));
    if (!asGroup) {
      return [
        for (final card in cards)
          EntryCard(
            key: ValueKey('card-${card.id}'),
            card: card,
            onBuddy: widget.onBuddy,
            actionable: widget.actionable,
          ),
      ];
    }
    return [
      EntryGroupCard(
        key: ValueKey('group-$groupId'),
        cards: cards,
        saving: _saving.contains(groupId),
        actionable: widget.actionable,
        onSaveAll: (ticked) => _saveAll(groupId, ticked),
        onExpand: () => setState(() => _expanded.add(groupId)),
      ),
    ];
  }
}

/// Several proposed entries of one reply as one card: a ticked list (each
/// line can be unticked), „Alle N eintragen" (the ticked ones, in time
/// order: [onSaveAll]) and „Einzeln prüfen" (as single cards:
/// [onExpand]). Not [actionable]: the list only.
class EntryGroupCard extends StatefulWidget {
  const EntryGroupCard({
    super.key,
    required this.cards,
    required this.saving,
    required this.onSaveAll,
    required this.onExpand,
    this.actionable = true,
  });

  final List<ChatCard> cards;
  final bool saving;
  final bool actionable;
  final ValueChanged<List<ChatCard>> onSaveAll;
  final VoidCallback onExpand;

  static const checkOneByOne = 'Einzeln prüfen';

  /// „Alle 5 eintragen"; „3 eintragen" when some are unticked.
  static String saveAllLabel(int ticked, int all) =>
      ticked == all ? 'Alle $ticked eintragen' : '$ticked eintragen';

  @override
  State<EntryGroupCard> createState() => _EntryGroupCardState();
}

class _EntryGroupCardState extends State<EntryGroupCard> {
  /// The cards the user unticked, by id.
  final _unticked = <String>{};

  List<ChatCard> get _proposed => [
    for (final c in widget.cards)
      if (c.state == ChatCardState.proposed) c,
  ];

  @override
  Widget build(BuildContext context) {
    final proposed = _proposed;
    final ticked = [
      for (final c in proposed)
        if (!_unticked.contains(c.id)) c,
    ];
    final now = DateTime.now();
    return ChatCardFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, card) in widget.cards.indexed) ...[
            if (i > 0)
              const Divider(
                height: AppConstants.spacing2,
                color: AppTheme.secondary,
              ),
            _GroupLine(
              card: card,
              now: now,
              showsTick: widget.actionable,
              ticked: !_unticked.contains(card.id),
              onToggle: widget.saving || card.state != ChatCardState.proposed
                  ? null
                  : () => setState(() {
                      if (!_unticked.remove(card.id)) _unticked.add(card.id);
                    }),
            ),
          ],
          if (widget.actionable)
            ChatCardButtons(
              children: [
                ChatCardButton(
                  label: EntryGroupCard.checkOneByOne,
                  onTap: widget.saving ? null : widget.onExpand,
                ),
                ChatCardButton(
                  label: EntryGroupCard.saveAllLabel(
                    ticked.length,
                    proposed.length,
                  ),
                  primary: true,
                  busy: widget.saving,
                  onTap: ticked.isEmpty ? null : () => widget.onSaveAll(ticked),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// One entry of a group: its tick, what and when, and its content in one
/// line. A line already saved shows a check without a tick to change.
class _GroupLine extends ConsumerWidget {
  const _GroupLine({
    required this.card,
    required this.now,
    required this.showsTick,
    required this.ticked,
    required this.onToggle,
  });

  final ChatCard card;
  final DateTime now;

  /// False: the line without a tick box, nothing to tap.
  final bool showsTick;
  final bool ticked;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final proposal = card.proposal as EntryProposal;
    // Not for a reply still running: its cards are not linked to a photo yet.
    final withoutPhoto = showsTick && lacksChatPhoto(ref, card, proposal);
    final heading = EntryCardCopy.heading(card.kind, proposal, now);
    final summary = EntryCardCopy.summary(proposal);
    final saved =
        card.state == ChatCardState.saved ||
        card.state == ChatCardState.changed;
    final on = saved || (card.state == ChatCardState.proposed && ticked);
    final box = Container(
      width: AppConstants.iconSizeMd,
      height: AppConstants.iconSizeMd,
      decoration: BoxDecoration(
        color: on ? AppTheme.primary : AppTheme.background,
        borderRadius: BorderRadius.circular(AppConstants.radiusSm),
        border: on
            ? null
            : Border.all(
                color: AppTheme.mutedForeground,
                width: AppConstants.borderWidthMd,
              ),
      ),
      child: on
          ? const Icon(
              Icons.check,
              size: AppConstants.iconSizeXs,
              color: AppTheme.foreground,
            )
          : null,
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChatCardHeading(heading),
        Text(
          summary,
          style: const TextStyle(
            fontSize: AppTheme.fontSizeBody,
            fontWeight: FontWeight.w600,
            color: AppTheme.foreground,
          ),
        ),
        if (saved) const ChatCardDetail(EntryCardCopy.saved),
        if (withoutPhoto) const ChatCardDetail(ChatPhotoCopy.withoutPhoto),
      ],
    );
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppConstants.spacing6),
      child: Row(
        children: [
          if (showsTick) ...[
            box,
            const SizedBox(width: AppConstants.spacing10),
          ],
          Expanded(child: text),
        ],
      ),
    );
    if (!showsTick) return row;
    return Semantics(
      container: true,
      checked: on,
      enabled: onToggle != null,
      label: saved
          ? '$heading: $summary, ${EntryCardCopy.saved}'
          : withoutPhoto
          ? '$heading: $summary, ${ChatPhotoCopy.withoutPhoto}'
          : '$heading: $summary',
      onTap: onToggle,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onToggle,
          child: row,
        ),
      ),
    );
  }
}
