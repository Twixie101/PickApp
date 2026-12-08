import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/rider/services/location_source.dart';
import 'package:pickapp/shared/models/order_model.dart';

void main() {
  test(
    'desktop location helpers do not invoke mobile geolocation plugins',
    () async {
      final isDesktop =
          !kIsWeb &&
          (Platform.isLinux || Platform.isWindows || Platform.isMacOS);
      if (!isDesktop) return;

      const expected = LocationPoint(latitude: -15.3875, longitude: 28.3228);
      const source = GeolocatorLocationSource();

      expect(await source.lastKnownPosition(), expected);
      expect(await source.currentPosition(), expected);
      expect(await source.openAppSettings(), isFalse);
      expect(await source.openLocationSettings(), isFalse);
      expect(await source.watchPositions().first, expected);
    },
  );
}
