import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

LatLng interpolateLatLng(LatLng from, LatLng to, double progress) {
  final t = progress.clamp(0.0, 1.0);
  if (t == 0) return from;
  if (t == 1) return to;
  final longitudeDelta = ((to.longitude - from.longitude + 540) % 360) - 180;
  final longitude = from.longitude + longitudeDelta * t;
  final normalizedLongitude = ((longitude + 540) % 360) - 180;
  return LatLng(
    from.latitude + (to.latitude - from.latitude) * t,
    normalizedLongitude,
  );
}

double bearingRadiansBetween(LatLng from, LatLng to) {
  final latitude1 = from.latitude * math.pi / 180;
  final latitude2 = to.latitude * math.pi / 180;
  final longitudeDelta = (to.longitude - from.longitude) * math.pi / 180;
  final y = math.sin(longitudeDelta) * math.cos(latitude2);
  final x =
      math.cos(latitude1) * math.sin(latitude2) -
      math.sin(latitude1) * math.cos(latitude2) * math.cos(longitudeDelta);
  final bearing = math.atan2(y, x);
  return (bearing + math.pi * 2) % (math.pi * 2);
}
