import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:pickapp/shared/errors/app_failure.dart';

final roadRoutingClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final roadRoutingServiceProvider = Provider<RoadRoutingService>(
  (ref) => RoadRoutingService(ref.watch(roadRoutingClientProvider)),
);

class RoadRoute {
  const RoadRoute({
    required this.points,
    this.distanceMeters,
    this.durationSeconds,
    this.isFallback = false,
    this.errorMessage,
  });

  final List<LatLng> points;
  final double? distanceMeters;
  final double? durationSeconds;
  final bool isFallback;
  final String? errorMessage;

  bool get hasUsableMetrics =>
      (distanceMeters != null &&
          distanceMeters!.isFinite &&
          distanceMeters! > 0) ||
      (durationSeconds != null &&
          durationSeconds!.isFinite &&
          durationSeconds! > 0);
}

bool hasUsableRouteCoordinates(LatLng? origin, LatLng? destination) {
  if (origin == null || destination == null) return false;
  return const Distance().as(LengthUnit.Meter, origin, destination) > 1;
}

class RoadRoutingService {
  RoadRoutingService(
    this._client, {
    Duration timeout = const Duration(seconds: 8),
  }) : _timeout = timeout;

  static const _baseUrl = String.fromEnvironment(
    'PICKAPP_ROUTING_BASE_URL',
    defaultValue: 'https://router.project-osrm.org',
  );
  static const _userAgent = 'PickApp/1.0 (Lusaka delivery routing)';

  final http.Client _client;
  final Duration _timeout;

  Future<RoadRoute> route({
    required String orderId,
    required LatLng origin,
    required LatLng destination,
  }) async {
    if (!hasUsableRouteCoordinates(origin, destination)) {
      return RoadRoute(
        points: List.unmodifiable([origin, destination]),
        distanceMeters: 0,
        durationSeconds: 0,
      );
    }

    try {
      final response = await _client
          .get(
            _routeUri(origin, destination),
            headers: const {'User-Agent': _userAgent},
          )
          .timeout(_timeout);
      if (response.statusCode != 200) {
        throw StateError('Routing service returned ${response.statusCode}');
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Routing response must be an object');
      }
      final routes = decoded['routes'];
      if (routes is! List || routes.isEmpty || routes.first is! Map) {
        throw const FormatException('Routing response contains no route');
      }
      final route = Map<String, dynamic>.from(routes.first as Map);
      final geometry = route['geometry'];
      if (geometry is! Map || geometry['coordinates'] is! List) {
        throw const FormatException('Routing response has no route geometry');
      }

      final points = (geometry['coordinates'] as List)
          .map(_pointFromGeoJson)
          .toList(growable: false);
      if (points.length < 2) {
        throw const FormatException('Routing response has too few points');
      }

      return RoadRoute(
        points: List.unmodifiable(points),
        distanceMeters: _finiteNumber(route['distance']),
        durationSeconds: _finiteNumber(route['duration']),
      );
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'delivery.route',
        context: {'orderId': orderId},
      );
      return RoadRoute(
        points: List.unmodifiable([origin, destination]),
        isFallback: true,
        errorMessage: AppFailure.from(error).message,
      );
    }
  }

  Uri _routeUri(LatLng origin, LatLng destination) {
    final baseUri = Uri.parse(_baseUrl);
    final coordinates =
        '${origin.longitude},${origin.latitude};'
        '${destination.longitude},${destination.latitude}';
    return baseUri.replace(
      path: '/route/v1/driving/$coordinates',
      queryParameters: const {
        'overview': 'full',
        'geometries': 'geojson',
        'steps': 'false',
      },
    );
  }

  LatLng _pointFromGeoJson(dynamic value) {
    if (value is! List || value.length < 2) {
      throw const FormatException('Route coordinate is invalid');
    }
    final longitude = _finiteNumber(value[0]);
    final latitude = _finiteNumber(value[1]);
    if (longitude == null ||
        latitude == null ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw const FormatException('Route coordinate is out of range');
    }
    return LatLng(latitude, longitude);
  }

  double? _finiteNumber(dynamic value) {
    final number = value is num ? value.toDouble() : double.tryParse('$value');
    return number != null && number.isFinite ? number : null;
  }
}
