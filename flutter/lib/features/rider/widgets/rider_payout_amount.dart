import 'package:material_ui/material_ui.dart';

class RiderPayoutAmount extends StatelessWidget {
  const RiderPayoutAmount({
    required this.grossAmountZmw,
    required this.platformCutZmw,
    required this.netAmountZmw,
    super.key,
  });

  final double grossAmountZmw;
  final double platformCutZmw;
  final double netAmountZmw;

  @override
  Widget build(BuildContext context) => Text(
    'Estimated split: K ${grossAmountZmw.toStringAsFixed(2)} gross − '
    'K ${platformCutZmw.toStringAsFixed(2)} PickApp cut = '
    'K ${netAmountZmw.toStringAsFixed(2)} net',
    style: Theme.of(context).textTheme.titleSmall?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}
