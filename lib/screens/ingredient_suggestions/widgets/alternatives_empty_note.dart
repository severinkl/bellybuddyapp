import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../providers/ingredient_suggestion_provider.dart';
import '../../../utils/error_copy.dart';

/// What an empty Alternativen list says (W7), by where the server's work
/// stands ([AlternativesGeneration]); with „Probiere ich" rows above it
/// ([more]) it speaks of further ones, never of none.
abstract final class AlternativesEmptyCopy {
  /// A look at the meals is under way (or about to start).
  static const preparing =
      'Ich schnüffle gerade durch deine Mahlzeiten – Alternativen kommen '
      'gleich hierher.';
  static const preparingMore =
      'Ich schnüffle gerade durch deine Mahlzeiten – weitere Alternativen '
      'kommen gleich hierher.';

  /// The look finished, nothing came: true after 0 meals and after 90.
  static const none =
      'Noch keine Alternativen. Ich steck meine Nase weiter in deine '
      'Mahlzeiten – sobald ich etwas finde, wofür es eine gibt, findest du '
      'sie hier.';
  static const noneMore =
      'Keine weiteren Alternativen. Ich schnüffle weiter – sobald etwas Neues '
      'dabei ist, findest du sie hier.';

  /// The look failed.
  static final failed = ErrorCopy.createFailed(
    'Neue Alternativen',
    plural: true,
  );

  /// A search that matches none of the listed ones.
  static String noMatch(String query) =>
      'Zu „${query.trim()}" hab ich keine Alternativen.';

  static String of(AlternativesGeneration state, {required bool more}) =>
      switch (state) {
        AlternativesGeneration.unknown ||
        AlternativesGeneration.running => more ? preparingMore : preparing,
        AlternativesGeneration.done => more ? noneMore : none,
        AlternativesGeneration.failed => failed,
      };
}

/// The line of an empty Alternativen list ([AlternativesEmptyCopy.of]);
/// shown, it has the server look at the meals once this session
/// ([AlternativesGenerationNotifier.ensureChecked]), so „being prepared"
/// always ends in „none" or the error. The error has „Nochmal versuchen".
class AlternativesEmptyNote extends ConsumerStatefulWidget {
  const AlternativesEmptyNote({
    super.key,
    this.more = false,
    this.textAlign = TextAlign.start,
  });

  /// „Probiere ich" rows are shown above it.
  final bool more;

  final TextAlign textAlign;

  static const retryKey = Key('alternatives_empty_retry');

  @override
  ConsumerState<AlternativesEmptyNote> createState() =>
      _AlternativesEmptyNoteState();
}

class _AlternativesEmptyNoteState extends ConsumerState<AlternativesEmptyNote> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref.read(alternativesGenerationProvider.notifier).ensureChecked();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(alternativesGenerationProvider);
    final failed = state == AlternativesGeneration.failed;
    final align = widget.textAlign == TextAlign.center
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: align,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            AlternativesEmptyCopy.of(state, more: widget.more),
            textAlign: widget.textAlign,
            style: const TextStyle(
              fontSize: AppTheme.fontSizeBody,
              color: AppTheme.mutedForeground,
              height: AppTheme.lineHeightBody,
            ),
          ),
        ),
        if (failed) ...[
          AppConstants.gap8,
          TextButton(
            key: AlternativesEmptyNote.retryKey,
            style: TextButton.styleFrom(minimumSize: AppConstants.minTapSize),
            onPressed: () => unawaited(
              ref.read(alternativesGenerationProvider.notifier).run(),
            ),
            child: const Text(ErrorCopy.retry),
          ),
        ],
      ],
    );
  }
}
