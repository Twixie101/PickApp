import 'dart:convert';

import 'package:pickapp/shared/models/user_model.dart';

class CartItem {
  const CartItem({
    required this.product,
    required this.quantity,
    this.selectedOptions = const {},
  });

  final Product product;
  final int quantity;
  final Map<String, dynamic> selectedOptions;

  double get total => product.price * quantity;

  String get lineId {
    final sortedOptions = <String, dynamic>{
      for (final key in selectedOptions.keys.toList()..sort())
        key: selectedOptions[key],
    };
    return '${product.id}:${jsonEncode(sortedOptions)}';
  }

  CartItem copyWith({int? quantity, Map<String, dynamic>? selectedOptions}) =>
      CartItem(
        product: product,
        quantity: quantity ?? this.quantity,
        selectedOptions: selectedOptions ?? this.selectedOptions,
      );
}
