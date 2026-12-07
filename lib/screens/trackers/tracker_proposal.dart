import '../../models/chat/chat_card.dart';

/// A Belly Buddy chat proposal a tracker opens with (the route's `extra`,
/// „Ändern" on an entry card): [proposal] fills the form; once the tracker
/// has saved the entry through its own path, [onSaved] gets the new
/// entry's id (the card then counts as changed). When the tracker's own
/// „Rückgängig" takes that entry back, [onUndone] is called (the card
/// then counts as dismissed).
class TrackerProposal<P extends EntryProposal> {
  const TrackerProposal(this.proposal, {required this.onSaved, this.onUndone});

  final P proposal;
  final void Function(String entryId) onSaved;
  final void Function()? onUndone;
}
