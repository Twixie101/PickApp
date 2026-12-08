import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/customer/models/cart_item.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/shared/models/user_model.dart';

bool addProductToCart(
  WidgetRef ref,
  Product product, {
  Map<String, dynamic> selectedOptions = const {},
}) {
  final cart = ref.read(cartProvider);
  final quantityForProduct = cart.values
      .where((item) => item.product.id == product.id)
      .fold<int>(0, (total, item) => total + item.quantity);
  if (quantityForProduct >= product.stock) return false;

  final item = CartItem(
    product: product,
    quantity: 1,
    selectedOptions: selectedOptions,
  );
  final existing = cart[item.lineId];
  ref.read(cartProvider.notifier).state = {
    ...cart,
    item.lineId: item.copyWith(quantity: (existing?.quantity ?? 0) + 1),
  };
  return true;
}

Map<String, int> aggregateCartQuantities(Map<String, CartItem> cart) {
  final quantities = <String, int>{};
  for (final item in cart.values) {
    quantities.update(
      item.product.id,
      (quantity) => quantity + item.quantity,
      ifAbsent: () => item.quantity,
    );
  }
  return quantities;
}
