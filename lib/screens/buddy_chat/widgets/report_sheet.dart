import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../providers/buddy_chat_provider.dart';
import '../../../services/buddy_chat_service.dart';
import '../../../utils/error_copy.dart';
import '../../../utils/logger.dart';
import '../../../widgets/common/bb_bottom_sheet.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_labeled_field.dart';

/// „Antwort melden“: reports the Buddy message [messageId] with an
/// optional comment. True when it was sent (the sheet closed itself), null
/// when the user left it. A reply can be reported more than once.
Future<bool?> showReportSheet(BuildContext context, String messageId) {
  return showBbModalSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppTheme.card,
    builder: (_) => ReportSheet(messageId: messageId),
  );
}

class ReportSheet extends ConsumerStatefulWidget {
  const ReportSheet({super.key, required this.messageId});

  final String messageId;

  static const title = 'Antwort melden';
  static const intro =
      'Was war falsch oder unpassend? Dein Hinweis hilft uns, den Belly '
      'Buddy besser zu machen. Ein Hinweis ist freiwillig.';
  static const fieldLabel = 'Dein Hinweis (optional)';
  static const send = 'Senden';
  static const thanks = 'Danke, das schauen wir uns an.';
  static final failed = ErrorCopy.actionFailed('Das Melden');
  static const commentKey = Key('report_comment');
  static const sendKey = Key('report_send');

  @override
  ConsumerState<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<ReportSheet> {
  static const _log = AppLogger('ReportSheet');

  /// The counter's limit is characters a person sees; the server counts
  /// code points: a text with more of those is cut at the limit too.
  static final _codePointCap = TextInputFormatter.withFunction((
    oldValue,
    newValue,
  ) {
    final runes = newValue.text.runes;
    if (runes.length <= AppConstants.chatReportCommentMaxLength) {
      return newValue;
    }
    final cut = String.fromCharCodes(
      runes.take(AppConstants.chatReportCommentMaxLength),
    );
    return TextEditingValue(
      text: cut,
      selection: TextSelection.collapsed(offset: cut.length),
    );
  });

  final _comment = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    final text = _comment.text.trim();
    final service = ref.read(buddyChatServiceProvider);
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await service.reportMessage(
        widget.messageId,
        comment: text.isEmpty ? null : text,
      );
    } catch (e) {
      // Only the outcome: the error could echo what was sent.
      _log.warn('not sent (${e.runtimeType})');
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e is ChatException && e.code == ChatException.network
            ? BuddyChatCopy.offline
            : ReportSheet.failed;
      });
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return PopScope(
      canPop: !_sending,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppConstants.spacingMd,
          0,
          AppConstants.spacingMd,
          AppConstants.spacingMd,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: const Text(
                  ReportSheet.title,
                  style: TextStyle(
                    fontSize: AppTheme.fontSizeSubtitle,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.foreground,
                  ),
                ),
              ),
              AppConstants.gap8,
              const Text(
                ReportSheet.intro,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeBody,
                  height: AppTheme.lineHeightBody,
                  color: AppTheme.mutedForeground,
                ),
              ),
              AppConstants.gap12,
              // The field's name for screen readers; the intro above says it
              // is optional.
              BbLabeledField(
                label: ReportSheet.fieldLabel,
                child: TextField(
                  key: ReportSheet.commentKey,
                  controller: _comment,
                  enabled: !_sending,
                  minLines: 3,
                  maxLines: 6,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  maxLength: AppConstants.chatReportCommentMaxLength,
                  inputFormatters: [_codePointCap],
                  buildCounter:
                      (
                        context, {
                        required currentLength,
                        required isFocused,
                        required maxLength,
                      }) => Text(
                        '$currentLength / $maxLength',
                        style: const TextStyle(
                          fontSize: AppTheme.fontSizeCaption,
                          color: AppTheme.mutedForeground,
                        ),
                      ),
                ),
              ),
              if (error != null) ...[
                AppConstants.gap8,
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeBody,
                      color: AppTheme.destructive,
                      height: AppTheme.lineHeightBody,
                    ),
                  ),
                ),
              ],
              AppConstants.gap16,
              BbButton(
                tapKey: ReportSheet.sendKey,
                label: ReportSheet.send,
                isLoading: _sending,
                onPressed: () => unawaited(_send()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
