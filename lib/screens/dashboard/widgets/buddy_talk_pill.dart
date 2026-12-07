import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../providers/buddy_chat_enabled_provider.dart';
import '../../../router/route_names.dart';
import '../../../widgets/common/circle_icon_button.dart';

/// The way into the chat on Home, directly under the Buddy: a pill that
/// looks like a text field with a microphone, but is a button (it never
/// opens a keyboard here). A tap on the pill opens the chat; a tap on the
/// microphone opens it with dictation started (the chat handles a device
/// without speech recognition and a denied permission itself).
///
/// Nothing, and no space, while the chat switch is off or still loading.
class BuddyTalkPill extends ConsumerWidget {
  const BuddyTalkPill({super.key});

  static const pillKey = ValueKey('buddy_talk_pill');
  static const micKey = ValueKey('buddy_talk_pill_mic');
  static const hint = 'Erzähl mir was …';
  static const pillLabel = 'Mit dem Belly Buddy schreiben';
  static const micLabel = 'Dem Belly Buddy diktieren';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(buddyChatEnabledProvider)) return const SizedBox.shrink();
    final radius = BorderRadius.circular(AppConstants.radiusFull);
    void open() => context.push(RoutePaths.buddyChatWith());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AppConstants.gap12,
        Material(
          color: AppTheme.card,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: const BorderSide(
              color: AppTheme.border,
              width: AppConstants.borderWidthMd,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: pillLabel,
                  excludeSemantics: true,
                  onTap: open,
                  child: InkWell(
                    key: pillKey,
                    borderRadius: radius,
                    onTap: open,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: AppConstants.minTapTarget,
                      ),
                      child: const Padding(
                        padding: EdgeInsets.only(
                          left: AppConstants.spacingMd,
                          right: AppConstants.spacingSm,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            hint,
                            style: TextStyle(
                              fontSize: AppTheme.fontSizeBody,
                              color: AppTheme.mutedForeground,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppConstants.spacingXs),
                child: CircleIconButton(
                  tapKey: micKey,
                  icon: Icons.mic_none_outlined,
                  semanticLabel: micLabel,
                  backgroundColor: AppTheme.foreground,
                  iconColor: AppTheme.background,
                  onPressed: () => context.push(
                    RoutePaths.buddyChat,
                    extra: const BuddyChatDictation(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
