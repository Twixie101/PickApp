import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/rider/providers/rider_providers.dart';
import 'package:pickapp/features/rider/screens/tracking_screen.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/customer/widgets/product_variant_options.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';

class CustomerOrdersScreen extends ConsumerWidget {
  const CustomerOrdersScreen({super.key, required this.customerId});

  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(customerOrdersProvider(customerId));
    return Scaffold(
      appBar: AppBar(title: const Text('My orders')),
      body: orders.when(
        loading: () => const Center(
          child: PickAppTruckLoader(message: 'Loading your orders'),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AppErrorNotice(
              error: error,
              onAction: () => recoverAppFailure(
                error,
                refreshSession: () =>
                    ref.read(authProvider.notifier).refreshSession(),
                retry: () => ref.invalidate(customerOrdersProvider(customerId)),
              ),
            ),
          ),
        ),
        data: (items) => items.isEmpty
            ? const Center(child: Text('Your orders will appear here.'))
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final order = items[index];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => TrackingScreen(orderId: order.id),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    order.id.isEmpty
                                        ? 'Order'
                                        : 'Order ${order.id.substring(0, order.id.length < 8 ? order.id.length : 8)}',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                ),
                                Text(
                                  'ZMW ${order.customerTotalAmount.toStringAsFixed(2)}',
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.primary,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_statusLabel(order.deliveryStatus)} · ${order.deliveryAddress}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            _OrderItemsPreview(orderId: order.id),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  String _statusLabel(DeliveryStatus status) => switch (status) {
    DeliveryStatus.pending => 'Waiting for rider',
    DeliveryStatus.accepted => 'Rider accepted',
    DeliveryStatus.pickingUp => 'Rider picking up',
    DeliveryStatus.inTransit => 'On the way',
    DeliveryStatus.delivered => 'Delivered',
  };
}

class _OrderItemsPreview extends ConsumerWidget {
  const _OrderItemsPreview({required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(orderItemsProvider(orderId));
    return items.when(
      loading: () => const Padding(
        padding: EdgeInsets.only(top: 8),
        child: LinearProgressIndicator(),
      ),
      error: (error, _) => TextButton(
        onPressed: () => ref.invalidate(orderItemsProvider(orderId)),
        child: const Text('Retry loading item details'),
      ),
      data: (rows) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        '${item.quantity} × ${item.productName ?? 'Item'}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (item.selectedOptions.isNotEmpty)
                      Expanded(
                        child: SelectedOptionsView(
                          options: item.selectedOptions,
                        ),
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
