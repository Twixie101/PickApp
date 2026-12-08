import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/rider/services/location_source.dart';
import 'package:pickapp/features/services/order_repository.dart';
import 'package:pickapp/shared/models/order_model.dart';

final locationSourceProvider = Provider<LocationSource>(
  (ref) => const GeolocatorLocationSource(),
);

final riderOrdersProvider = StreamProvider.autoDispose
    .family<List<Order>, String>((ref, riderId) {
      return ref.watch(orderRepositoryProvider).watchRiderOrders(riderId);
    });

final riderPayoutsProvider = FutureProvider.autoDispose
    .family<List<RiderPayout>, String>((ref, riderId) {
      return ref.watch(orderRepositoryProvider).loadRiderPayouts(riderId);
    });

final orderStreamProvider = StreamProvider.autoDispose.family<Order?, String>((
  ref,
  orderId,
) {
  return ref.watch(orderRepositoryProvider).watchOrder(orderId);
});

final riderPresenceStreamProvider = StreamProvider.autoDispose
    .family<RiderPresence?, String>((ref, riderId) {
      return ref.watch(orderRepositoryProvider).watchRiderPresence(riderId);
    });

final orderMessagesProvider = StreamProvider.autoDispose
    .family<List<OrderMessage>, String>(
      (ref, orderId) =>
          ref.watch(orderRepositoryProvider).watchMessages(orderId),
    );

final customerOrdersProvider = StreamProvider.autoDispose
    .family<List<Order>, String>(
      (ref, customerId) =>
          ref.watch(orderRepositoryProvider).watchCustomerOrders(customerId),
    );
