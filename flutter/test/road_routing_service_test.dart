import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:pickapp/features/rider/services/road_routing_service.dart';

void main() {
  const origin = LatLng(-15.4, 28.3);
  const destination = LatLng(-15.42, 28.32);

  test('decodes an OSRM driving route and route metrics', () async {
    final client = MockClient((request) async {
      expect(request.url.path, contains('/route/v1/driving/'));
      expect(request.url.queryParameters['geometries'], 'geojson');
      return http.Response(
        jsonEncode({
          'code': 'Ok',
          'routes': [
            {
              'distance': 2200.5,
              'duration': 600,
              'geometry': {
                'type': 'LineString',
                'coordinates': [
                  [28.3, -15.4],
                  [28.31, -15.41],
                  [28.32, -15.42],
                ],
              },
            },
          ],
        }),
        200,
      );
    });
    addTearDown(client.close);

    final route = await RoadRoutingService(
      client,
    ).route(orderId: 'order-1', origin: origin, destination: destination);

    expect(route.isFallback, isFalse);
    expect(route.points, [origin, const LatLng(-15.41, 28.31), destination]);
    expect(route.distanceMeters, 2200.5);
    expect(route.durationSeconds, 600);
  });

  test('treats missing or identical route coordinates as unavailable', () {
    expect(hasUsableRouteCoordinates(null, destination), isFalse);
    expect(hasUsableRouteCoordinates(origin, null), isFalse);
    expect(hasUsableRouteCoordinates(origin, origin), isFalse);
    expect(hasUsableRouteCoordinates(origin, destination), isTrue);
    expect(
      const RoadRoute(
        points: [],
        distanceMeters: 0,
        durationSeconds: 0,
      ).hasUsableMetrics,
      isFalse,
    );
  });

  test('does not request a route for identical coordinates', () async {
    final client = MockClient((_) async {
      fail('Routing must not be requested for identical coordinates');
    });
    addTearDown(client.close);

    final route = await RoadRoutingService(
      client,
    ).route(orderId: 'order-1', origin: origin, destination: origin);

    expect(route.isFallback, isFalse);
    expect(route.distanceMeters, 0);
    expect(route.durationSeconds, 0);
  });

  test('returns a direct fallback when routing fails', () async {
    final client = MockClient((_) async => http.Response('{}', 503));
    addTearDown(client.close);

    final route = await RoadRoutingService(
      client,
    ).route(orderId: 'order-1', origin: origin, destination: destination);

    expect(route.isFallback, isTrue);
    expect(route.points, [origin, destination]);
    expect(route.errorMessage, isNotEmpty);
  });

  test('returns a direct fallback when routing times out', () async {
    final client = MockClient((_) => Completer<http.Response>().future);
    addTearDown(client.close);

    final route = await RoadRoutingService(
      client,
      timeout: const Duration(milliseconds: 1),
    ).route(orderId: 'order-1', origin: origin, destination: destination);

    expect(route.isFallback, isTrue);
    expect(route.points, [origin, destination]);
    expect(route.errorMessage, isNotEmpty);
  });
}
