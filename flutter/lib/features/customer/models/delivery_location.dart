class DeliveryLocation {
  const DeliveryLocation({
    required this.latitude,
    required this.longitude,
    required this.address,
  });

  final double latitude;
  final double longitude;
  final String address;
}

class LocationSuggestion extends DeliveryLocation {
  const LocationSuggestion({
    required super.latitude,
    required super.longitude,
    required super.address,
    this.isLocal = false,
  });

  final bool isLocal;
}
