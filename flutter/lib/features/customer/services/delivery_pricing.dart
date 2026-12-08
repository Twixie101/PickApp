import 'dart:math' as math;

import 'package:pickapp/shared/models/order_model.dart';

class VendorPickupLocation {
  const VendorPickupLocation({
    required this.vendorId,
    required this.location,
    this.isFallback = false,
  });

  final String vendorId;
  final LocationPoint location;
  final bool isFallback;
}

class DeliveryQuote {
  const DeliveryQuote({
    required this.straightLineKm,
    required this.deliveryDistanceKm,
    required this.pickupDistanceFromCmaKm,
    required this.outOfZonePickupKm,
    required this.estimatedEtaMinutes,
    required this.baseAndDistanceDeliveryFeeZmw,
    required this.outOfZonePickupFeeZmw,
    required this.totalDeliveryFeeZmw,
    required this.hasOutOfZonePickup,
    required this.usesFallbackPickup,
  });

  /// Farthest straight-line vendor-to-drop-off distance for a multi-vendor cart.
  final double straightLineKm;
  final double deliveryDistanceKm;
  final double pickupDistanceFromCmaKm;
  final double outOfZonePickupKm;
  final int estimatedEtaMinutes;
  final double baseAndDistanceDeliveryFeeZmw;
  final double outOfZonePickupFeeZmw;
  final double totalDeliveryFeeZmw;
  final bool hasOutOfZonePickup;
  final bool usesFallbackPickup;

  double get estimatedRouteKm => deliveryDistanceKm;
  double get deliveryFeeZmw => totalDeliveryFeeZmw;
}

class DeliveryPricingService {
  const DeliveryPricingService();

  static const double roadWindingFactor = 1.25;
  static const double cmaRadiusKm = 3;
  static const double outOfZonePickupBaseFeeZmw = 10;
  static const double outOfZonePickupPerKmZmw = 5;
  static const double baseFeeZmw = 10;
  static const double includedDistanceKm = 0.5;
  static const double perKmRateZmw = 4.5;
  static const double minimumFeeZmw = 12;
  static const double averageSpeedKmh = 18;
  static const int pickupPreparationMinutes = 10;

  static const LocationPoint cmaCenter = LocationPoint(
    latitude: -15.4167,
    longitude: 28.2833,
  );

  static const LocationPoint cmaFallbackPickup = LocationPoint(
    latitude: -15.3875,
    longitude: 28.3228,
  );

  DeliveryQuote calculateQuote({
    required Iterable<VendorPickupLocation> pickupLocations,
    required LocationPoint dropoff,
  }) {
    _validatePoint(dropoff);
    final points = pickupLocations.toList(growable: false);
    final effectivePoints = points.isEmpty
        ? const [
            VendorPickupLocation(
              vendorId: '',
              location: cmaFallbackPickup,
              isFallback: true,
            ),
          ]
        : points;

    final straightLineKm = effectivePoints
        .map((pickup) {
          _validatePoint(pickup.location);
          return _distanceInKm(pickup.location, dropoff);
        })
        .reduce((first, next) => math.max(first, next).toDouble());
    final deliveryDistanceKm = _roundToTwoDecimals(
      straightLineKm * roadWindingFactor,
    );
    final pickupDistanceFromCmaRawKm = effectivePoints
        .map((pickup) => _distanceInKm(cmaCenter, pickup.location))
        .reduce((first, next) => math.max(first, next).toDouble());
    final pickupDistanceFromCmaKm = pickupDistanceFromCmaRawKm;
    final hasOutOfZonePickup = pickupDistanceFromCmaRawKm > cmaRadiusKm;
    final outOfZonePickupKm = math
        .max(0, pickupDistanceFromCmaRawKm - cmaRadiusKm)
        .toDouble();
    final baseAndDistanceDeliveryFeeZmw = _roundToWholeKwacha(
      math
          .max(
            minimumFeeZmw,
            baseFeeZmw +
                math.max(0, deliveryDistanceKm - includedDistanceKm) *
                    perKmRateZmw,
          )
          .toDouble(),
    );
    final outOfZonePickupFeeZmw = hasOutOfZonePickup
        ? _roundToWholeKwacha(
            outOfZonePickupBaseFeeZmw +
                outOfZonePickupKm * outOfZonePickupPerKmZmw,
          )
        : 0.0;
    final totalDeliveryFeeZmw =
        baseAndDistanceDeliveryFeeZmw + outOfZonePickupFeeZmw;
    final estimatedEtaMinutes =
        pickupPreparationMinutes +
        (deliveryDistanceKm / averageSpeedKmh * 60).ceil();

    return DeliveryQuote(
      straightLineKm: straightLineKm,
      deliveryDistanceKm: deliveryDistanceKm,
      pickupDistanceFromCmaKm: pickupDistanceFromCmaKm,
      outOfZonePickupKm: outOfZonePickupKm,
      estimatedEtaMinutes: estimatedEtaMinutes,
      baseAndDistanceDeliveryFeeZmw: baseAndDistanceDeliveryFeeZmw,
      outOfZonePickupFeeZmw: outOfZonePickupFeeZmw,
      totalDeliveryFeeZmw: totalDeliveryFeeZmw,
      hasOutOfZonePickup: hasOutOfZonePickup,
      usesFallbackPickup: effectivePoints.any((point) => point.isFallback),
    );
  }

  static double _distanceInKm(LocationPoint from, LocationPoint to) {
    const earthRadiusKm = 6371.0088;
    final latitudeDelta = _degreesToRadians(to.latitude - from.latitude);
    final longitudeDelta = _degreesToRadians(to.longitude - from.longitude);
    final fromLatitude = _degreesToRadians(from.latitude);
    final toLatitude = _degreesToRadians(to.latitude);

    final haversine =
        math.pow(math.sin(latitudeDelta / 2), 2) +
        math.cos(fromLatitude) *
            math.cos(toLatitude) *
            math.pow(math.sin(longitudeDelta / 2), 2);
    final boundedHaversine = haversine.clamp(0.0, 1.0);
    return earthRadiusKm *
        2 *
        math.atan2(
          math.sqrt(boundedHaversine),
          math.sqrt(1 - boundedHaversine),
        );
  }

  static double _degreesToRadians(double degrees) => degrees * math.pi / 180;

  static double _roundToTwoDecimals(double value) =>
      (value * 100).roundToDouble() / 100;

  static double _roundToWholeKwacha(double value) => value.roundToDouble();

  static void _validatePoint(LocationPoint point) {
    if (!point.latitude.isFinite ||
        !point.longitude.isFinite ||
        point.latitude < -90 ||
        point.latitude > 90 ||
        point.longitude < -180 ||
        point.longitude > 180) {
      throw ArgumentError('Location coordinates are invalid');
    }
  }
}
