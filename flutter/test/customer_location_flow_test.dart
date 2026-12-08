import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:pickapp/features/auth/services/signup_draft_store.dart';
import 'package:pickapp/features/customer/models/cart_item.dart';
import 'package:pickapp/features/customer/models/delivery_location.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/customer/screens/payment_delivery_screen.dart';
import 'package:pickapp/features/customer/services/delivery_pricing.dart';
import 'package:pickapp/features/customer/services/delivery_draft_store.dart';
import 'package:pickapp/features/customer/services/place_search_service.dart';
import 'package:pickapp/features/rider/providers/rider_providers.dart';
import 'package:pickapp/features/rider/services/location_source.dart';
import 'package:pickapp/features/services/order_repository.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'shows cached coordinates immediately and retains them when geocoding fails',
    (tester) async {
      const cached = LocationPoint(latitude: -15.42, longitude: 28.29);
      const fresh = LocationPoint(latitude: -15.43, longitude: 28.30);
      final source = _FakeLocationSource(
        lastKnown: cached,
        currentPositionCompleter: Completer<LocationPoint>(),
      );
      final search = _FailingPlaceSearchService();

      await tester.pumpWidget(_paymentScreen(source, search));
      await tester.pump();

      expect(source.lastKnownCalls, 1);
      expect(source.currentPositionCalls, 1);
      expect(
        find.textContaining('-15.42000, 28.29000'),
        findsAtLeastNWidgets(1),
      );
      expect(find.textContaining('Using your coordinates.'), findsOneWidget);

      source.currentPositionCompleter.complete(fresh);
      await tester.pump();
      await tester.pump();

      expect(
        find.textContaining('-15.43000, 28.30000'),
        findsAtLeastNWidgets(1),
      );
      expect(find.textContaining('Using your coordinates.'), findsOneWidget);
    },
  );

  testWidgets(
    'does not select the Lusaka fallback when device location fails',
    (tester) async {
      final currentPosition = Completer<LocationPoint>();
      final source = _FakeLocationSource(
        currentPositionCompleter: currentPosition,
      );

      await tester.pumpWidget(
        _paymentScreen(source, _FailingPlaceSearchService()),
      );
      await tester.pump();
      currentPosition.completeError(
        const AppFailure(
          code: 'location_service_disabled',
          message: 'Turn on device location and retry.',
        ),
      );
      await tester.pump();

      expect(find.textContaining('Turn on device location'), findsOneWidget);
      expect(find.textContaining('-15.38750, 28.32280'), findsNothing);
    },
  );

  testWidgets(
    'restores the saved payment choice and keeps the breakdown usable at large text',
    (tester) async {
      tester.view.physicalSize = const Size(400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final storage = _MemoryDraftStorage();
      final draftStore = DeliveryDraftStore(storage: storage);
      await draftStore.save(
        address: 'Woodlands, Lusaka',
        paymentMethod: 'mtn_momo',
        latitude: -15.4271,
        longitude: 28.3153,
      );

      await tester.pumpWidget(
        _paymentScreen(
          _FakeLocationSource(
            currentPositionCompleter: Completer<LocationPoint>(),
          ),
          _FailingPlaceSearchService(),
          draftStore: draftStore,
          textScaler: const TextScaler.linear(2),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Step 2 of 3 · Delivery'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('MTN MoMo'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('MTN MoMo'), findsOneWidget);
      expect(find.text('Airtel Money'), findsOneWidget);
      expect(
        find.textContaining('Pay vendor and request rider · K 10.00'),
        findsOneWidget,
      );
      final paymentGroup = tester.widget<RadioGroup<CustomerPaymentMethod>>(
        find.byType(RadioGroup<CustomerPaymentMethod>),
      );
      expect(paymentGroup.groupValue, CustomerPaymentMethod.mtnMomo);

      paymentGroup.onChanged(CustomerPaymentMethod.airtelMoney);
      await tester.pump();
      expect(
        tester
            .widget<RadioGroup<CustomerPaymentMethod>>(
              find.byType(RadioGroup<CustomerPaymentMethod>),
            )
            .groupValue,
        CustomerPaymentMethod.airtelMoney,
      );

      await tester.scrollUntilVisible(
        find.text('Rider fee · pay separately outside app'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('Rider fee · pay separately outside app'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('In-app goods payment'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('In-app goods payment'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('explains when a saved delivery draft has expired', (
    tester,
  ) async {
    final draftStore = DeliveryDraftStore(storage: _MemoryDraftStorage());
    await draftStore.save(
      address: 'Woodlands, Lusaka',
      paymentMethod: 'airtel_money',
      now: DateTime.utc(2020, 1, 1),
    );

    await tester.pumpWidget(
      _paymentScreen(
        _FakeLocationSource(
          currentPositionCompleter: Completer<LocationPoint>(),
        ),
        _FailingPlaceSearchService(),
        draftStore: draftStore,
      ),
    );
    await tester.pump();

    expect(find.text('Saved delivery details expired'), findsOneWidget);
    expect(
      find.textContaining('Choose a location and payment method again'),
      findsOneWidget,
    );
  });
}

Widget _paymentScreen(
  _FakeLocationSource source,
  PlaceSearchService search, {
  DeliveryDraftStore? draftStore,
  TextScaler? textScaler,
}) {
  final cart = {
    'product-1': CartItem(
      product: Product(
        id: 'product-1',
        vendorId: 'vendor-1',
        name: 'Test product',
        price: 10,
        stock: 5,
      ),
      quantity: 1,
    ),
  };
  final repository = _FakeOrderRepository(
    SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    ),
  );

  return ProviderScope(
    overrides: [
      cartProvider.overrideWith((ref) => cart),
      locationSourceProvider.overrideWithValue(source),
      deliveryDraftStoreProvider.overrideWithValue(
        draftStore ?? DeliveryDraftStore(storage: _EmptyDraftStorage()),
      ),
      orderRepositoryProvider.overrideWithValue(repository),
      placeSearchServiceProvider.overrideWithValue(search),
    ],
    child: MaterialApp(
      home: const PaymentDeliveryScreen(),
      builder: textScaler == null
          ? null
          : (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: textScaler),
              child: child!,
            ),
    ),
  );
}

class _FakeLocationSource implements LocationSource {
  _FakeLocationSource({required this.currentPositionCompleter, this.lastKnown});

  final Completer<LocationPoint> currentPositionCompleter;
  final LocationPoint? lastKnown;
  int lastKnownCalls = 0;
  int currentPositionCalls = 0;

  @override
  Future<LocationPoint?> lastKnownPosition() async {
    lastKnownCalls++;
    return lastKnown;
  }

  @override
  Future<LocationPoint> currentPosition({
    Duration timeLimit = const Duration(seconds: 12),
  }) {
    currentPositionCalls++;
    return currentPositionCompleter.future;
  }

  @override
  Future<bool> openAppSettings() async => false;

  @override
  Future<bool> openLocationSettings() async => false;

  @override
  Stream<LocationPoint> watchPositions() => const Stream.empty();
}

class _FailingPlaceSearchService extends PlaceSearchService {
  _FailingPlaceSearchService()
    : super(MockClient((_) async => http.Response('{}', 200)));

  @override
  Future<DeliveryLocation> reverseGeocode(LatLng point) {
    throw TimeoutException('reverse lookup timeout');
  }
}

class _FakeOrderRepository extends OrderRepository {
  _FakeOrderRepository(super.client);

  @override
  Future<List<VendorPickupLocation>> loadVendorPickupLocations(
    Set<String> productIds,
  ) async {
    return const [
      VendorPickupLocation(
        vendorId: 'vendor-1',
        location: LocationPoint(latitude: -15.4, longitude: 28.3),
      ),
    ];
  }
}

class _EmptyDraftStorage implements SignupDraftStorage {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}
}

class _MemoryDraftStorage implements SignupDraftStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}
