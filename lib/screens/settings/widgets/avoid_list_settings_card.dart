import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/constants.dart';
import '../../../providers/avoided_foods_provider.dart';
import '../../../services/insights/test_copy.dart';
import '../../../widgets/common/settings_section_card.dart';
import '../../patterns/widgets/avoid_list_section.dart';

/// Profil's „Meide ich gerade" card, below „Unverträglichkeiten" (a list of
/// its own: never written into the intolerances). Nothing while the avoid
/// list is not open ([avoidListAvailableProvider]).
class AvoidListSettingsCard extends ConsumerWidget {
  const AvoidListSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(avoidListAvailableProvider)) return const SizedBox.shrink();
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppConstants.gap16,
        SettingsSectionCard(
          icon: Icons.do_not_disturb_on_outlined,
          title: TestCopy.avoidListTitle,
          child: AvoidListSection(inCard: true),
        ),
      ],
    );
  }
}
