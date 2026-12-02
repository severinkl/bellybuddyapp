import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/data_share.dart';
import '../../../services/share_secrets_store.dart';
import '../../../utils/logger.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/bb_chip_selector.dart';
import '../../../widgets/common/bb_labeled_field.dart';
import '../share_terms_copy.dart';
import 'share_explainers.dart';
import 'share_terms.dart';

export 'share_terms.dart';

/// „Dein Name in der Ansicht", „Zeitraum" with its timeline
/// ([SharePeriodTimeline], marking [endsAt]) and the switches under
/// [switchesHeading], each with what it shares. With [prefillLastName] an
/// empty name takes the one used for the last share.
class ShareTermsForm extends ConsumerStatefulWidget {
  const ShareTermsForm({
    super.key,
    required this.controller,
    required this.switchesHeading,
    this.prefillLastName = false,
    this.endsAt,
    this.link = false,
  });

  final ShareTermsController controller;
  final String switchesHeading;
  final bool prefillLastName;

  /// When the share ends; null when it runs until the user ends it.
  final DateTime? endsAt;

  /// A link (its end is „Link endet am …"), not a connection.
  final bool link;

  @override
  ConsumerState<ShareTermsForm> createState() => _ShareTermsFormState();
}

class _ShareTermsFormState extends ConsumerState<ShareTermsForm> {
  static const _log = AppLogger('ShareTermsForm');
  static const _maxNameLength = 40;

  @override
  void initState() {
    super.initState();
    if (widget.prefillLastName) unawaited(_prefillName());
  }

  Future<void> _prefillName() async {
    try {
      final saved = await ref.read(shareSecretsStoreProvider).lastDisplayName();
      final name = widget.controller.name;
      if (!mounted || saved == null || name.text.isNotEmpty) return;
      name.text = saved;
    } catch (e, st) {
      _log.error('reading the last name failed', e, st);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c.termsChanged,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ShareFormHeading('Dein Name in der Ansicht'),
          BbLabeledField(
            label: 'Dein Name in der Ansicht',
            child: TextField(
              controller: c.name,
              inputFormatters: const [_CodePointLimit(_maxNameLength)],
              textCapitalization: TextCapitalization.words,
            ),
          ),
          AppConstants.gap16,
          const ShareFormHeading('Zeitraum'),
          Wrap(
            spacing: AppConstants.spacingSm,
            children: [
              for (final (period, label) in [
                (SharePeriod.days14, '14 Tage'),
                (SharePeriod.days30, '30 Tage'),
                (SharePeriod.all, 'Alles'),
              ])
                BbFilterChip(
                  label: label,
                  selected: c.period == period,
                  onSelected: (_) => c.period = period,
                ),
            ],
          ),
          SharePeriodTimeline(
            period: c.period,
            endLine: shareEndLine(widget.endsAt, link: widget.link),
          ),
          AppConstants.gap24,
          ShareFormHeading(widget.switchesHeading),
          _switches(c),
        ],
      ),
    );
  }

  /// One switch per [ShareCategory], each with what it shares (or needs):
  /// photos need meals, patterns need gut.
  Widget _switches(ShareTermsController c) {
    final categories = c.categories;
    Widget tile(
      ShareCategory category,
      bool value,
      ValueChanged<bool>? onChanged,
    ) => SwitchListTile(
      title: Text(category.label),
      subtitle: Text(shareSwitchSubtitle(category, categories)),
      value: value,
      onChanged: onChanged,
    );
    return BbCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          tile(ShareCategory.meals, c.meals, (v) => c.meals = v),
          tile(ShareCategory.drinks, c.drinks, (v) => c.drinks = v),
          tile(ShareCategory.gut, c.gut, (v) => c.gut = v),
          tile(ShareCategory.toilet, c.toilet, (v) => c.toilet = v),
          tile(
            ShareCategory.patterns,
            c.patterns,
            c.gut ? (v) => c.patterns = v : null,
          ),
          tile(
            ShareCategory.photos,
            c.photos,
            c.meals ? (v) => c.photos = v : null,
          ),
        ],
      ),
    );
  }
}

/// A section heading of the share screens.
class ShareFormHeading extends StatelessWidget {
  const ShareFormHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.spacingSm),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: AppTheme.fontSizeBodyLG,
          fontWeight: FontWeight.w600,
          color: AppTheme.foreground,
        ),
      ),
    );
  }
}

/// Keeps a text at [max] code points, as core counts its `char_length`
/// (Flutter's maxLength counts graphemes: one emoji can be several code
/// points). Cuts whole graphemes only.
class _CodePointLimit extends TextInputFormatter {
  const _CodePointLimit(this.max);

  final int max;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.runes.length <= max) return newValue;
    final kept = StringBuffer();
    var count = 0;
    for (final grapheme in newValue.text.characters) {
      count += grapheme.runes.length;
      if (count > max) break;
      kept.write(grapheme);
    }
    final text = kept.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
