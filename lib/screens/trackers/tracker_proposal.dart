import '../../models/chat/chat_card.dart';
import '../../models/chat/chat_photo.dart';

/// A Belly Buddy chat proposal a tracker opens with (the route's `extra`,
/// „Ändern" on an entry card): [proposal] fills the form; the new entry is
/// saved under [entryId] when given (the card's own entry id, so a later
/// „Eintragen" of the same card writes nothing twice); once the tracker
/// has saved it through its own path, [onSaved] gets the entry's id (the
/// card then counts as changed). When the tracker's own „Rückgängig" takes
/// that entry back, [onUndone] is called (the card then counts as
/// dismissed). [photo]: the photo a meal card came from, still in memory;
/// the meal tracker starts with it.
class TrackerProposal<P extends EntryProposal> {
  const TrackerProposal(
    this.proposal, {
    required this.onSaved,
    this.onUndone,
    this.entryId,
    this.photo,
  });

  final P proposal;
  final void Function(String entryId) onSaved;
  final void Function()? onUndone;
  final String? entryId;
  final ChatPhoto? photo;
}
