import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:pickapp/features/customer/services/rider_matching_logic.dart';
import 'package:pickapp/shared/models/order_model.dart';

void main() {
  const origin = LatLng(-15.4, 28.3);
  const nearbyRider = RiderPresence(
    riderId: 'nearby',
    displayName: 'Nearby',
    isAvailable: true,
    latitude: -15.401,
    longitude: 28.301,
  );
  const distantRider = RiderPresence(
    riderId: 'distant',
    displayName: 'Distant',
    isAvailable: true,
    latitude: -15.45,
    longitude: 28.35,
  );
  const riderWithoutLocation = RiderPresence(
    riderId: 'unknown',
    displayName: 'Unknown location',
    isAvailable: true,
  );

  test('distance filters exclude riders without coordinates', () {
    final candidates = rankRiderCandidates(
      availableRiders: [distantRider, riderWithoutLocation, nearbyRider],
      origin: origin,
      radiusKm: 2,
    );

    expect(candidates.map((candidate) => candidate.rider.riderId), ['nearby']);
  });

  test('an in-range rider is selected ahead of farther candidates', () {
    final candidates = rankRiderCandidates(
      availableRiders: [distantRider, nearbyRider],
      origin: origin,
      radiusKm: 5,
    );

    expect(candidates, isNotEmpty);
    expect(candidates.first.rider.riderId, 'nearby');
    expect(candidates.first.distanceKm, isNotNull);
    expect(candidates.first.distanceKm!, lessThanOrEqualTo(5));
  });

  test('a range with no matching rider returns no candidates', () {
    final candidates = rankRiderCandidates(
      availableRiders: [distantRider, riderWithoutLocation],
      origin: origin,
      radiusKm: 2,
    );

    expect(candidates, isEmpty);
  });

  test('Any distance includes unknown locations after measured distances', () {
    final candidates = rankRiderCandidates(
      availableRiders: [riderWithoutLocation, distantRider, nearbyRider],
      origin: origin,
      radiusKm: null,
    );

    expect(candidates.map((candidate) => candidate.rider.riderId), [
      'nearby',
      'distant',
      'unknown',
    ]);
    expect(candidates.last.distanceKm, isNull);
  });

  test('availability retry delay backs off and caps at one minute', () {
    expect(riderSearchRetryDelay(0), const Duration(seconds: 5));
    expect(riderSearchRetryDelay(1), const Duration(seconds: 5));
    expect(riderSearchRetryDelay(2), const Duration(seconds: 10));
    expect(riderSearchRetryDelay(3), const Duration(seconds: 20));
    expect(riderSearchRetryDelay(4), const Duration(seconds: 40));
    expect(riderSearchRetryDelay(5), const Duration(seconds: 60));
    expect(riderSearchRetryDelay(10), const Duration(seconds: 60));
  });

  test('search status reflects automatic expansion and active requests', () {
    expect(
      riderMatchingStatusMessage(
        hasOrder: false,
        isRequesting: true,
        hasExpandedSearch: false,
        noMatchingRiders: false,
      ),
      'Checking for nearby riders.',
    );
    expect(
      riderMatchingStatusMessage(
        hasOrder: false,
        isRequesting: false,
        hasExpandedSearch: true,
        noMatchingRiders: true,
      ),
      'No rider yet. We are continuing with a wider search.',
    );
  });

  test('request status follows acceptance and pickup transitions', () {
    expect(
      riderMatchingStatusMessage(
        hasOrder: true,
        isRequesting: false,
        hasExpandedSearch: false,
        noMatchingRiders: false,
        deliveryStatus: DeliveryStatus.accepted,
      ),
      'Rider accepted. Opening live tracking.',
    );
    expect(
      riderMatchingStatusMessage(
        hasOrder: true,
        isRequesting: false,
        hasExpandedSearch: false,
        noMatchingRiders: false,
        deliveryStatus: DeliveryStatus.pickingUp,
      ),
      'Your rider is picking up the order.',
    );
  });

  test('search expands on a predictable interval per range', () {
    expect(riderSearchTierDuration(0), const Duration(seconds: 20));
    expect(riderSearchTierDuration(2), const Duration(seconds: 20));
    expect(() => riderSearchTierDuration(4), throwsRangeError);
    expect(
      nextRiderSearchTier(
        currentTierIndex: 0,
        secondsOnCurrentTier: 19,
        noMatchingRiders: true,
      ),
      isNull,
    );
    expect(
      nextRiderSearchTier(
        currentTierIndex: 0,
        secondsOnCurrentTier: 20,
        noMatchingRiders: true,
      ),
      1,
    );
    expect(
      nextRiderSearchTier(
        currentTierIndex: 0,
        secondsOnCurrentTier: 40,
        noMatchingRiders: false,
      ),
      isNull,
    );
    expect(
      nextRiderSearchTier(
        currentTierIndex: 3,
        secondsOnCurrentTier: 120,
        noMatchingRiders: true,
      ),
      isNull,
    );
  });
}
