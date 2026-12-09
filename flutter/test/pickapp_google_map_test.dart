import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as google_maps;
import 'package:latlong2/latlong.dart' as latlong;
import 'package:pickapp/shared/widgets/pickapp_google_map.dart';

void main() {
  test('uses the Lusaka fallback and converts map coordinates both ways', () {
    expect(lusakaMapCenter.latitude, -15.4167);
    expect(lusakaMapCenter.longitude, 28.2833);

    const point = latlong.LatLng(-15.42, 28.29);
    final googlePoint = toGoogleMapsPoint(point);
    final appPoint = fromGoogleMapsPoint(googlePoint);

    expect(googlePoint, const google_maps.LatLng(-15.42, 28.29));
    expect(appPoint, point);
  });

  test(
    'provides valid forest palette styles for both map brightness modes',
    () {
      final lightStyle = pickAppGoogleMapStyle(Brightness.light);
      final darkStyle = pickAppGoogleMapStyle(Brightness.dark);

      expect(jsonDecode(lightStyle), isA<List<dynamic>>());
      expect(jsonDecode(darkStyle), isA<List<dynamic>>());
      expect(lightStyle, contains('#DAF1DE'));
      expect(lightStyle, contains('#235347'));
      expect(darkStyle, contains('#051F20'));
      expect(darkStyle, contains('#8EB69B'));
    },
  );
}
