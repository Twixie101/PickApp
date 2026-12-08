import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/customer/services/delivery_pricing.dart';
import 'package:pickapp/shared/models/order_model.dart';

void main() {
  const pricing = DeliveryPricingService();
  const pickup = VendorPickupLocation(
    vendorId: 'vendor-1',
    location: LocationPoint(latitude: -15.4167, longitude: 28.2833),
  );

  test('applies the minimum delivery fee', () {
    final quote = pricing.calculateQuote(
      pickupLocations: const [pickup],
      dropoff: pickup.location,
    );

    expect(quote.straightLineKm, 0);
    expect(quote.estimatedRouteKm, 0);
    expect(quote.deliveryFeeZmw, 12);
    expect(quote.hasOutOfZonePickup, isFalse);
  });

  test('allows out-of-zone drop-offs and charges for out-of-zone pickups', () {
    final outsideDropoffQuote = pricing.calculateQuote(
      pickupLocations: const [pickup],
      dropoff: const LocationPoint(
        latitude: -15.4167 + (4 / 111.195),
        longitude: 28.2833,
      ),
    );
    expect(outsideDropoffQuote.hasOutOfZonePickup, isFalse);
    expect(outsideDropoffQuote.totalDeliveryFeeZmw, greaterThan(12));

    const outsidePickup = VendorPickupLocation(
      vendorId: 'vendor-2',
      location: LocationPoint(
        latitude: -15.4167 + (4 / 111.195),
        longitude: 28.2833,
      ),
    );
    final outsidePickupQuote = pricing.calculateQuote(
      pickupLocations: const [outsidePickup],
      dropoff: outsidePickup.location,
    );

    expect(outsidePickupQuote.hasOutOfZonePickup, isTrue);
    expect(outsidePickupQuote.outOfZonePickupKm, closeTo(1, 0.01));
    expect(outsidePickupQuote.outOfZonePickupFeeZmw, 15);
    expect(outsidePickupQuote.baseAndDistanceDeliveryFeeZmw, 12);
    expect(outsidePickupQuote.totalDeliveryFeeZmw, 27);
  });

  test('uses the farthest vendor pickup for multi-vendor carts', () {
    const fartherPickup = VendorPickupLocation(
      vendorId: 'vendor-2',
      location: LocationPoint(latitude: -15.399, longitude: 28.2833),
    );
    final quote = pricing.calculateQuote(
      pickupLocations: const [pickup, fartherPickup],
      dropoff: pickup.location,
    );

    expect(quote.straightLineKm, greaterThan(1.8));
    expect(quote.hasOutOfZonePickup, isFalse);
  });
}
