import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pickapp/features/customer/widgets/checkout_progress.dart';

void main() {
  testWidgets('checkout progress names each stage and advances forward', (
    tester,
  ) async {
    const steps = ['Cart', 'Delivery', 'Rider'];

    for (var index = 0; index < steps.length; index++) {
      final currentStep = index + 1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CheckoutProgress(currentStep: currentStep)),
        ),
      );

      expect(
        find.text('Step $currentStep of 3 · ${steps[index]}'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        (currentStep - 0.5) / 3,
      );
    }
  });
}
