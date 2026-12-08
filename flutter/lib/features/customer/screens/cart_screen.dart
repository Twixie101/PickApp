import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/customer/models/cart_item.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/customer/screens/payment_delivery_screen.dart';
import 'package:pickapp/features/customer/widgets/checkout_progress.dart';
import 'package:pickapp/features/customer/widgets/product_variant_options.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  bool _openingCheckout = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cart = ref.watch(cartProvider);
    final total = ref.watch(cartTotalProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Your cart')),
      body: cart.isEmpty
          ? const Center(child: Text('Your cart is empty.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const CheckoutProgress(currentStep: 1),
                const SizedBox(height: 16),
                for (final entry in cart.entries)
                  _CartLine(
                    item: entry.value,
                    canAdd:
                        cart.values
                            .where(
                              (item) =>
                                  item.product.id == entry.value.product.id,
                            )
                            .fold<int>(
                              0,
                              (total, item) => total + item.quantity,
                            ) <
                        entry.value.product.stock,
                    onQuantityChanged: (quantity) {
                      final updated = Map<String, CartItem>.from(cart);
                      if (quantity == 0) {
                        updated.remove(entry.key);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '${entry.value.product.name} removed',
                            ),
                            action: SnackBarAction(
                              label: 'Undo',
                              onPressed: () {
                                if (!mounted) return;
                                final currentCart = ref.read(cartProvider);
                                if (currentCart.containsKey(entry.key)) return;
                                ref.read(cartProvider.notifier).state = {
                                  ...currentCart,
                                  entry.key: entry.value,
                                };
                              },
                            ),
                          ),
                        );
                      } else {
                        updated[entry.key] = entry.value.copyWith(
                          quantity: quantity,
                        );
                      }
                      ref.read(cartProvider.notifier).state = updated;
                    },
                  ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Items subtotal',
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'K ${total.toStringAsFixed(2)}',
                            textAlign: TextAlign.end,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _openingCheckout
                      ? null
                      : () async {
                          if (_openingCheckout) return;
                          setState(() => _openingCheckout = true);
                          try {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const PaymentDeliveryScreen(),
                              ),
                            );
                          } finally {
                            if (mounted) {
                              setState(() => _openingCheckout = false);
                            }
                          }
                        },
                  child: Text(
                    'Checkout · K ${total.toStringAsFixed(2)}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.onPrimary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _CartLine extends StatelessWidget {
  const _CartLine({
    required this.item,
    required this.canAdd,
    required this.onQuantityChanged,
  });

  final CartItem item;
  final bool canAdd;
  final ValueChanged<int> onQuantityChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.product.name, style: theme.textTheme.titleSmall),
                SelectedOptionsView(options: item.selectedOptions),
                Text.rich(
                  TextSpan(
                    style: theme.textTheme.bodySmall,
                    children: [
                      TextSpan(
                        text: 'K ${item.product.price.toStringAsFixed(2)}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const TextSpan(text: ' each'),
                    ],
                  ),
                ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Remove one',
                    onPressed: () => onQuantityChanged(item.quantity - 1),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text('${item.quantity}'),
                  IconButton(
                    tooltip: 'Add one',
                    onPressed: canAdd
                        ? () => onQuantityChanged(item.quantity + 1)
                        : null,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
