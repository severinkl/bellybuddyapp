import 'package:material_ui/material_ui.dart';
import '../../../../config/constants.dart';
import '../../../../widgets/common/mood_slider_row.dart';

class BauchgefuehlTab extends StatelessWidget {
  final int bloating, gas, cramps, fullness;
  final ValueChanged<int> onBloatingChanged,
      onGasChanged,
      onCrampsChanged,
      onFullnessChanged;

  const BauchgefuehlTab({
    super.key,
    required this.bloating,
    required this.gas,
    required this.cramps,
    required this.fullness,
    required this.onBloatingChanged,
    required this.onGasChanged,
    required this.onCrampsChanged,
    required this.onFullnessChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MoodSliderRow(
          value: bloating,
          onChanged: onBloatingChanged,
          leftLabel: 'gar nicht',
          title: AppConstants.gutFeelingSymptoms[0],
          rightLabel: 'stark',
          semanticLabel: AppConstants.gutFeelingSymptoms[0],
          leftMascot: AppConstants.mascotHappyStomach,
          rightMascot: AppConstants.mascotBloatingStomach,
          mascotFit: BoxFit.cover,
        ),
        MoodSliderRow(
          value: gas,
          onChanged: onGasChanged,
          leftLabel: 'gar nicht',
          title: AppConstants.gutFeelingSymptoms[1],
          rightLabel: 'stark',
          semanticLabel: AppConstants.gutFeelingSymptoms[1],
          leftMascot: AppConstants.mascotZen,
          rightMascot: AppConstants.mascotFlatulance,
          mascotFit: BoxFit.cover,
        ),
        MoodSliderRow(
          value: cramps,
          onChanged: onCrampsChanged,
          leftLabel: 'gar nicht',
          title: AppConstants.gutFeelingSymptoms[2],
          rightLabel: 'stark',
          semanticLabel: AppConstants.gutFeelingSymptoms[2],
          leftMascot: AppConstants.mascotNoCramp,
          rightMascot: AppConstants.mascotCramp,
          mascotFit: BoxFit.cover,
        ),
        MoodSliderRow(
          value: fullness,
          onChanged: onFullnessChanged,
          leftLabel: 'gar nicht',
          title: AppConstants.gutFeelingSymptoms[3],
          rightLabel: 'stark',
          semanticLabel: AppConstants.gutFeelingSymptoms[3],
          leftMascot: AppConstants.mascotInLove,
          rightMascot: AppConstants.mascotFullness,
          mascotFit: BoxFit.cover,
        ),
      ],
    );
  }
}
