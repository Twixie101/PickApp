import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:pickapp/shared/models/order_model.dart';

typedef RiderMatchCandidate = ({RiderPresence rider, double? distanceKm});

const riderSearchRadiusTiersKm = <double?>[2, 5, 10, null];

Duration riderSearchRetryDelay(int consecutiveFailures) {
  if (consecutiveFailures <= 0) return const Duration(seconds: 5);
  final exponent = math.min(consecutiveFailures - 1, 4);
  return Duration(seconds: math.min(60, 5 * (1 << exponent)));
}

Duration riderSearchTierDuration(int tierIndex) {
  if (tierIndex < 0 || tierIndex >= riderSearchRadiusTiersKm.length) {
    throw RangeError.index(tierIndex, riderSearchRadiusTiersKm);
  }
  return const Duration(seconds: 20);
}

int? nextRiderSearchTier({
  required int currentTierIndex,
  required int secondsOnCurrentTier,
  required bool noMatchingRiders,
}) {
  if (!noMatchingRiders ||
      currentTierIndex >= riderSearchRadiusTiersKm.length - 1 ||
      secondsOnCurrentTier <
          riderSearchTierDuration(currentTierIndex).inSeconds) {
    return null;
  }
  return currentTierIndex + 1;
}

String riderMatchingStatusMessage({
  required bool hasOrder,
  required bool isRequesting,
  required bool hasExpandedSearch,
  required bool noMatchingRiders,
  DeliveryStatus? deliveryStatus,
}) {
  if (hasOrder && deliveryStatus != null) {
    return switch (deliveryStatus) {
      DeliveryStatus.pending => 'Request sent. Waiting for rider acceptance.',
      DeliveryStatus.accepted => 'Rider accepted. Opening live tracking.',
      DeliveryStatus.pickingUp => 'Your rider is picking up the order.',
      DeliveryStatus.inTransit => 'Your order is on the way.',
      DeliveryStatus.delivered => 'Delivery completed.',
    };
  }
  if (hasOrder) return 'Request sent. Waiting for rider acceptance.';
  if (isRequesting) {
    return hasExpandedSearch
        ? 'Adjusting the search to find a nearby rider.'
        : 'Checking for nearby riders.';
  }
  if (noMatchingRiders) {
    return hasExpandedSearch
        ? 'No rider yet. We are continuing with a wider search.'
        : 'Searching for a rider near your pickup.';
  }
  return hasExpandedSearch
      ? 'Expanding the search for an available rider.'
      : 'Searching for an available rider.';
}

List<RiderMatchCandidate> rankRiderCandidates({
  required List<RiderPresence> availableRiders,
  required LatLng origin,
  required double? radiusKm,
}) {
  final candidates =
      availableRiders
          .map((rider) {
            final distanceKm = rider.latitude == null || rider.longitude == null
                ? null
                : const Distance().as(
                    LengthUnit.Kilometer,
                    origin,
                    LatLng(rider.latitude!, rider.longitude!),
                  );
            return (rider: rider, distanceKm: distanceKm);
          })
          .where(
            (candidate) =>
                radiusKm == null ||
                (candidate.distanceKm != null &&
                    candidate.distanceKm! <= radiusKm),
          )
          .toList()
        ..sort((a, b) {
          if (a.distanceKm == null) return b.distanceKm == null ? 0 : 1;
          if (b.distanceKm == null) return -1;
          return a.distanceKm!.compareTo(b.distanceKm!);
        });

  return candidates;
}
