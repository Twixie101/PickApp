import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/widgets/geo_tagged_camera_widget.dart';
import 'package:pickapp/shared/models/order_model.dart';

void main() {
  testWidgets('desktop verification opens without initializing camera plugin', (
    tester,
  ) async {
    final isDesktop =
        !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);
    if (!isDesktop) return;

    await tester.pumpWidget(
      MaterialApp(
        home: GeoTaggedCameraWidget(
          orderId: 'order-1',
          verificationType: VerificationType.pickup,
          onVerificationComplete: (_, _, _, _) async {},
        ),
      ),
    );

    expect(find.textContaining('Desktop test mode'), findsOneWidget);
    expect(find.text('Starting camera'), findsNothing);
  });
}
