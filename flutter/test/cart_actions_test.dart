import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/customer/models/cart_actions.dart';
import 'package:pickapp/features/customer/models/cart_item.dart';
import 'package:pickapp/shared/models/user_model.dart';

void main() {
  test('variant cart lines aggregate to base product quantity', () {
    final product = Product(
      id: 'product-id',
      vendorId: 'vendor-id',
      name: 'T-shirt',
      price: 20,
      stock: 5,
    );
    final small = CartItem(
      product: product,
      quantity: 2,
      selectedOptions: const {'Size': 'S'},
    );
    final medium = CartItem(
      product: product,
      quantity: 1,
      selectedOptions: const {'Size': 'M'},
    );

    expect(
      aggregateCartQuantities({small.lineId: small, medium.lineId: medium}),
      {'product-id': 3},
    );
  });
}
