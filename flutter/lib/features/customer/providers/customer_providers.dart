import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/features/customer/models/cart_item.dart';
import 'package:pickapp/features/customer/services/mobile_money_payment_service.dart';
import 'package:pickapp/features/services/order_repository.dart';
import 'package:pickapp/shared/constants/app_constants.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/services/supabase_storage_service.dart';

final catalogProvider = FutureProvider.autoDispose<List<Product>>(
  (ref) => runLogged(
    () => ref.watch(orderRepositoryProvider).loadCatalog(),
    operation: 'catalog.load',
  ),
);

final storeDirectoryProvider = FutureProvider.autoDispose<List<Vendor>>(
  (ref) => runLogged(
    () => ref.watch(orderRepositoryProvider).loadStoreDirectory(),
    operation: 'stores.load_directory',
  ),
);

final storeProductsProvider = FutureProvider.autoDispose
    .family<List<Product>, String>((ref, vendorId) {
      return runLogged(
        () => ref.watch(orderRepositoryProvider).loadStoreProducts(vendorId),
        operation: 'stores.load_products',
        context: {'vendorId': vendorId},
      );
    });

final orderItemsProvider = FutureProvider.autoDispose
    .family<List<OrderItem>, String>((ref, orderId) {
      return runLogged(
        () => ref.watch(orderRepositoryProvider).loadOrderItems(orderId),
        operation: 'orders.load_items',
        context: {'orderId': orderId},
        includeCauseDetails: true,
      );
    });

final availableRidersProvider = FutureProvider.autoDispose(
  (ref) => runLogged(
    () => ref.watch(orderRepositoryProvider).loadAvailableRiders(),
    operation: 'riders.load_available',
  ),
);

final mobileMoneyPaymentServiceProvider = Provider<MobileMoneyPaymentService>((
  ref,
) {
  final client = http.Client();
  ref.onDispose(client.close);
  return MobileMoneyPaymentService(
    client: client,
    baseUrl: AppConstants.apiBaseUrl,
  );
});

final cartProvider = StateProvider<Map<String, CartItem>>((ref) => const {});

void invalidateCustomerProductProviders(
  WidgetRef ref,
  Iterable<String> vendorIds,
) {
  ref.invalidate(catalogProvider);
  for (final vendorId in vendorIds.toSet()) {
    if (vendorId.isNotEmpty) {
      ref.invalidate(storeProductsProvider(vendorId));
    }
  }
}

final cartTotalProvider = Provider<double>((ref) {
  final cart = ref.watch(cartProvider);
  return cart.values.fold(0, (total, item) => total + item.total);
});

final verificationPhotoUrlProvider = FutureProvider.autoDispose
    .family<String, String>((ref, photoPath) {
      return runLogged(
        () => SupabaseStorageService.createDeliveryProofSignedUrl(photoPath),
        operation: 'verification_photo.signed_url',
      );
    });
