import 'package:material_ui/material_ui.dart';

class CheckoutProgress extends StatelessWidget {
  const CheckoutProgress({super.key, required this.currentStep});

  final int currentStep;

  static const _steps = ['Cart', 'Delivery', 'Rider'];

  @override
  Widget build(BuildContext context) {
    assert(currentStep >= 1 && currentStep <= _steps.length);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Step $currentStep of ${_steps.length} · ${_steps[currentStep - 1]}',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Semantics(
            label: 'Checkout progress',
            value: 'Step $currentStep of ${_steps.length}',
            child: LinearProgressIndicator(
              value: (currentStep - 0.5) / _steps.length,
              minHeight: 6,
            ),
          ),
        ),
      ],
    );
  }
}
