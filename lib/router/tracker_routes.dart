import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../models/chat/chat_card.dart';
import '../models/chat/chat_photo.dart';
import '../screens/trackers/tracker_proposal.dart';
import '../services/buddy/daily_care.dart';
import 'route_names.dart';

/// The tracker screen's path for logging [need].
String trackerPathFor(CareNeed need) => switch (need) {
  CareNeed.food => RoutePaths.mealTracker,
  CareNeed.drink => RoutePaths.drinkTracker,
  CareNeed.gutFeeling => RoutePaths.gutFeelingTracker,
  CareNeed.toilet => RoutePaths.toiletTracker,
};

/// Opens [need]'s tracker; [at] is the moment to log it at (null: now).
void openTracker(BuildContext context, CareNeed need, {DateTime? at}) {
  context.push(trackerPathFor(need), extra: at);
}

/// Opens the note tracker; [at] is the moment to write the note at (null:
/// now).
void openNoteTracker(BuildContext context, {DateTime? at}) {
  context.push(RoutePaths.noteTracker, extra: at);
}

/// Opens the tracker of [proposal]'s kind, filled with it (a Belly Buddy
/// chat card's „Ändern"), the entry to be saved under [entryId]; a meal
/// starts with [photo]. [onSaved] gets the id of the entry the tracker
/// saves, [onUndone] hears when the tracker's own „Rückgängig" took it
/// back. Completes when the tracker closes.
Future<void> openTrackerWithProposal(
  BuildContext context,
  EntryProposal proposal, {
  required String entryId,
  ChatPhoto? photo,
  required void Function(String entryId) onSaved,
  void Function()? onUndone,
}) async {
  final (String path, Object extra) = switch (proposal) {
    MealProposal() => (
      RoutePaths.mealTracker,
      TrackerProposal<MealProposal>(
        proposal,
        entryId: entryId,
        photo: photo,
        onSaved: onSaved,
        onUndone: onUndone,
      ),
    ),
    DrinkProposal() => (
      RoutePaths.drinkTracker,
      TrackerProposal<DrinkProposal>(
        proposal,
        entryId: entryId,
        onSaved: onSaved,
        onUndone: onUndone,
      ),
    ),
    ToiletProposal() => (
      RoutePaths.toiletTracker,
      TrackerProposal<ToiletProposal>(
        proposal,
        entryId: entryId,
        onSaved: onSaved,
        onUndone: onUndone,
      ),
    ),
    GutFeelingProposal() => (
      RoutePaths.gutFeelingTracker,
      TrackerProposal<GutFeelingProposal>(
        proposal,
        entryId: entryId,
        onSaved: onSaved,
        onUndone: onUndone,
      ),
    ),
    NoteProposal() => (
      RoutePaths.noteTracker,
      TrackerProposal<NoteProposal>(
        proposal,
        entryId: entryId,
        onSaved: onSaved,
        onUndone: onUndone,
      ),
    ),
  };
  await context.push<Object?>(path, extra: extra);
}
