import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:pickapp/features/customer/models/delivery_location.dart';

final placeSearchClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final placeSearchServiceProvider = Provider<PlaceSearchService>(
  (ref) => PlaceSearchService(ref.watch(placeSearchClientProvider)),
);

class PlaceSearchService {
  PlaceSearchService(this._client);

  final http.Client _client;
  static const _userAgent = 'PickApp/1.0 (Lusaka delivery application)';

  static const _localSuggestions = [
    LocationSuggestion(
      address: 'Lusaka Central Business District',
      latitude: -15.4167,
      longitude: 28.2833,
      isLocal: true,
    ),
    LocationSuggestion(
      address: 'Soweto Market, Lusaka',
      latitude: -15.4135,
      longitude: 28.2777,
      isLocal: true,
    ),
    LocationSuggestion(
      address: 'Northmead, Lusaka',
      latitude: -15.3985,
      longitude: 28.3114,
      isLocal: true,
    ),
    LocationSuggestion(
      address: 'Kabulonga, Lusaka',
      latitude: -15.4301,
      longitude: 28.3464,
      isLocal: true,
    ),
    LocationSuggestion(
      address: 'Woodlands, Lusaka',
      latitude: -15.4271,
      longitude: 28.3153,
      isLocal: true,
    ),
    LocationSuggestion(
      address: 'Chelstone, Lusaka',
      latitude: -15.3658,
      longitude: 28.3904,
      isLocal: true,
    ),
    LocationSuggestion(
      address: 'Roma, Lusaka',
      latitude: -15.3836,
      longitude: 28.3159,
      isLocal: true,
    ),
  ];

  Future<List<LocationSuggestion>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 3) return const [];

    final localMatches = _localSuggestions
        .where(
          (suggestion) =>
              suggestion.address.toLowerCase().contains(trimmed.toLowerCase()),
        )
        .toList();

    final response = await _client
        .get(
          Uri.https('nominatim.openstreetmap.org', '/search', {
            'format': 'jsonv2',
            'q': '$trimmed, Lusaka, Zambia',
            'countrycodes': 'zm',
            'limit': '6',
            'addressdetails': '1',
          }),
          headers: const {'User-Agent': _userAgent},
        )
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) {
      throw StateError('Place search returned ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const FormatException('Place search returned invalid results');
    }
    final remoteMatches = decoded
        .whereType<Map<String, dynamic>>()
        .map(_suggestionFromJson)
        .whereType<LocationSuggestion>()
        .toList();

    final results = <LocationSuggestion>[];
    final seen = <String>{};
    for (final suggestion in [...localMatches, ...remoteMatches]) {
      final key =
          '${suggestion.latitude.toStringAsFixed(5)}:${suggestion.longitude.toStringAsFixed(5)}';
      if (seen.add(key)) results.add(suggestion);
    }
    return results;
  }

  Future<DeliveryLocation> reverseGeocode(LatLng point) async {
    final response = await _client
        .get(
          Uri.https('nominatim.openstreetmap.org', '/reverse', {
            'format': 'jsonv2',
            'lat': point.latitude.toStringAsFixed(6),
            'lon': point.longitude.toStringAsFixed(6),
            'zoom': '18',
            'addressdetails': '1',
          }),
          headers: const {'User-Agent': _userAgent},
        )
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) {
      throw StateError('Address lookup returned ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Address lookup returned invalid data');
    }
    final address = decoded['display_name'];
    if (address is! String || address.trim().isEmpty) {
      throw const FormatException('No address found at this location');
    }
    return DeliveryLocation(
      latitude: point.latitude,
      longitude: point.longitude,
      address: address.trim(),
    );
  }

  LocationSuggestion? _suggestionFromJson(Map<String, dynamic> json) {
    final latitude = double.tryParse(json['lat']?.toString() ?? '');
    final longitude = double.tryParse(json['lon']?.toString() ?? '');
    final address = json['display_name'];
    if (latitude == null ||
        longitude == null ||
        address is! String ||
        address.trim().isEmpty) {
      return null;
    }
    return LocationSuggestion(
      latitude: latitude,
      longitude: longitude,
      address: address.trim(),
    );
  }
}
