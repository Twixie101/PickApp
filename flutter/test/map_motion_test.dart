import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:pickapp/core/theme/map_styles.dart';
import 'package:pickapp/shared/widgets/map_markers/map_motion.dart';

void main() {
  test('interpolates rider coordinates continuously between updates', () {
    const start = LatLng(-15.4, 28.2);
    const end = LatLng(-15.2, 28.6);

    final atStart = interpolateLatLng(start, end, 0);
    final atEnd = interpolateLatLng(start, end, 1);
    final midpoint = interpolateLatLng(start, end, 0.5);
    final clampedEnd = interpolateLatLng(start, end, 2);

    expect(atStart.latitude, start.latitude);
    expect(atStart.longitude, start.longitude);
    expect(atEnd.latitude, end.latitude);
    expect(atEnd.longitude, end.longitude);
    expect(midpoint.latitude, closeTo(-15.3, 1e-8));
    expect(midpoint.longitude, closeTo(28.4, 1e-8));
    expect(clampedEnd.latitude, end.latitude);
    expect(clampedEnd.longitude, end.longitude);
  });

  test('calculates north and east rider headings', () {
    expect(bearingRadiansBetween(const LatLng(0, 0), const LatLng(1, 0)), 0);
    expect(
      bearingRadiansBetween(const LatLng(0, 0), const LatLng(0, 1)),
      closeTo(math.pi / 2, 1e-8),
    );
  });

  test('interpolates across the shortest antimeridian path', () {
    final midpoint = interpolateLatLng(
      const LatLng(0, 179),
      const LatLng(0, -179),
      0.5,
    );

    expect(midpoint.latitude, 0);
    expect(midpoint.longitude.abs(), closeTo(180, 1e-8));
  });

  test(
    'map styles apply themed raster tiles without changing their source',
    () {
      final light = MapStyles.lightMode();
      final dark = MapStyles.darkMode();

      expect(light.urlTemplate, MapStyles.standardTileUrl);
      expect(dark.urlTemplate, MapStyles.standardTileUrl);
      expect(MapStyles.userAgent, 'com.tktech.pickapp');
      expect(light.tileBuilder, isNotNull);
      expect(dark.tileBuilder, isNotNull);
    },
  );
}
