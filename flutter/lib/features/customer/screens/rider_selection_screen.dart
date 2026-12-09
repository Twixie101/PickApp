import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/customer/services/delivery_pricing.dart';
import 'package:pickapp/features/services/order_repository.dart';
import 'package:pickapp/features/rider/screens/tracking_screen.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';

class RiderSelectionScreen extends ConsumerStatefulWidget {
  const RiderSelectionScreen({
    super.key,
    required this.quantities,
    required this.deliveryAddress,
    this.latitude,
    this.longitude,
  });

  final Map<String, int> quantities;
  final String deliveryAddress;
  final double? latitude;
  final double? longitude;

  @override
  ConsumerState<RiderSelectionScreen> createState() =>
      _RiderSelectionScreenState();
}

class _RiderSelectionScreenState extends ConsumerState<RiderSelectionScreen> {
  String? _selectedRiderId;
  bool _submitting = false;

  Future<void> _requestRider() async {
    final riderId = _selectedRiderId;
    if (riderId == null || _submitting) return;
    setState(() => _submitting = true);
    try {
      final cartItems = ref.read(cartProvider).values.toList(growable: false);
      final repository = ref.read(orderRepositoryProvider);
      final pickupLocations = await repository
          .loadVendorPickupLocations(widget.quantities.keys.toSet())
          .timeout(const Duration(seconds: 12));
      final dropoff = LocationPoint(
        latitude:
            widget.latitude ??
            DeliveryPricingService.cmaFallbackPickup.latitude,
        longitude:
            widget.longitude ??
            DeliveryPricingService.cmaFallbackPickup.longitude,
      );
      final quote = const DeliveryPricingService().calculateQuote(
        pickupLocations: pickupLocations,
        dropoff: dropoff,
      );
      final goodsTotal = cartItems.fold<double>(
        0,
        (total, item) => total + item.total,
      );
      final orderIds = await repository.createCustomerOrders(
        quantities: widget.quantities,
        cartItems: cartItems,
        deliveryAddress: widget.deliveryAddress,
        requestedRiderId: riderId,
        latitude: dropoff.latitude,
        longitude: dropoff.longitude,
        deliveryQuote: quote,
        paymentMethod: 'airtel_money',
      );
      await repository.requestGoodsPayment(
        paymentService: ref.read(mobileMoneyPaymentServiceProvider),
        orderId: orderIds.first,
        provider: 'airtel_money',
        goodsAmountZmw: goodsTotal,
        idempotencyKey: const Uuid().v4(),
      );
      invalidateCustomerProductProviders(
        ref,
        cartItems
            .map((item) => item.product.vendorId)
            .followedBy(pickupLocations.map((location) => location.vendorId)),
      );
      ref.read(cartProvider.notifier).state = const {};
      if (!mounted) return;
      if (orderIds.length > 1) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${orderIds.length} vendor orders created for the selected rider.',
            ),
          ),
        );
      }
      await Navigator.of(context).pushAndRemoveUntil<void>(
        MaterialPageRoute<void>(
          builder: (_) => TrackingScreen(orderId: orderIds.first),
        ),
        (route) => route.isFirst,
      );
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'orders.create_from_rider_selection',
        context: {'riderId': riderId},
        includeCauseDetails: true,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppFailure.from(error).message),
            action: SnackBarAction(label: 'Retry', onPressed: _requestRider),
          ),
        );
        ref.invalidate(availableRidersProvider);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final riders = ref.watch(availableRidersProvider);
    final goodsTotal = ref
        .watch(cartProvider)
        .values
        .fold<double>(0, (total, item) => total + item.total);
    return Scaffold(
      appBar: AppBar(title: const Text('Choose an available rider')),
      body: riders.when(
        loading: () => const Center(
          child: PickAppTruckLoader(message: 'Finding available riders'),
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
                retry: () => ref.invalidate(availableRidersProvider),
              ),
            ),
          ),
        ),
        data: (availableRiders) {
          if (availableRiders.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No riders are currently online. Please try again shortly.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return Column(
            children: [
              Expanded(
                child: RadioGroup<String>(
                  groupValue: _selectedRiderId,
                  onChanged: (value) {
                    if (!_submitting && value != null) {
                      setState(() => _selectedRiderId = value);
                    }
                  },
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: availableRiders.length,
                    itemBuilder: (context, index) {
                      final rider = availableRiders[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: RadioListTile<String>(
                          value: rider.riderId,
                          title: Text(rider.displayName),
                          subtitle: const Text('Available for a delivery'),
                          secondary: Icon(
                            Icons.delivery_dining,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              SafeArea(
                minimum: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _selectedRiderId == null || _submitting
                        ? null
                        : _requestRider,
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            'Pay vendor and request rider · '
                            'K ${goodsTotal.toStringAsFixed(2)}',
                          ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
