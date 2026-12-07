import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../models/chat/chat_card.dart';
import '../../../../providers/relief_provider.dart';
import '../../../../router/route_names.dart';
import '../../../../services/relief/relief_content.dart';
import 'card_frame.dart';

/// The German texts of the relief card.
abstract final class ReliefCardCopy {
  static const heading = 'Akuthilfe';

  /// „Bauchatmung · 4 Min.".
  static String title(ReliefExercise exercise) =>
      '${exercise.title} · ${ReliefCopy.minutesLabel(exercise.minutes)}';
}

/// The exercise a relief link [card] opens: null when it is no relief link,
/// relief is off, or the id is not among the app's exercises.
ReliefExercise? linkedExercise(WidgetRef ref, ChatCard card) {
  final link = ChatProposal.tryParse(card.kind, card.payload);
  if (link is! ReliefLink || !ref.watch(reliefEnabledProvider)) return null;
  return exerciseIn(ref.watch(reliefContentProvider), link.exerciseId);
}

/// A link to one of the app's relief exercises under the Belly Buddy's
/// reply: its title and duration, „Starten" opens it. A link, not a
/// proposal: never reported, never dismissed. Hidden when relief is off or
/// the exercise is unknown; not [actionable] (the reply still running), it
/// shows without its button.
class ReliefCard extends ConsumerWidget {
  const ReliefCard({super.key, required this.card, this.actionable = true});

  final ChatCard card;
  final bool actionable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exercise = linkedExercise(ref, card);
    if (exercise == null) return const SizedBox.shrink();
    final title = ReliefCardCopy.title(exercise);
    return ChatCardFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ChatCardHeading(ReliefCardCopy.heading),
          ChatCardTitle(title),
          if (actionable)
            ChatCardButtons(
              children: [
                ChatCardButton(
                  label: ReliefCopy.start,
                  semanticLabel: '${ReliefCopy.start}: ${exercise.title}',
                  onTap: () =>
                      context.push(RoutePaths.reliefExerciseFor(exercise.id)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
