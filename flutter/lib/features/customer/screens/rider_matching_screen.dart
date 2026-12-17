import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:latlong2/latlong.dart';
import 'package:pickapp/features/customer/models/cart_item.dart';
import 'package:pickapp/features/customer/models/delivery_location.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/customer/services/delivery_pricing.dart';
import 'package:pickapp/features/customer/services/rider_matching_logic.dart';
import 'package:pickapp/features/customer/widgets/checkout_progress.dart';
import 'package:pickapp/features/notifications/order_push_service.dart';
import 'package:pickapp/features/rider/providers/rider_providers.dart';
import 'package:pickapp/features/rider/screens/tracking_screen.dart';
import 'package:pickapp/features/services/order_repository.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/providers/theme_mode_provider.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:uuid/uuid.dart';

Widget _currencyDetailLine(BuildContext context, String label, String amount) {
  final theme = Theme.of(context);
  return Text.rich(
    TextSpan(
      style: theme.textTheme.bodyMedium,
      children: [
        TextSpan(text: '$label '),
        TextSpan(
          text: amount,
          style: theme.textTheme.titleSmall?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

class RiderMatchingScreen extends ConsumerStatefulWidget {
  const RiderMatchingScreen({
    super.key,
    required this.quantities,
    required this.cartItems,
    required this.location,
    required this.locationPoint,
    required this.paymentMethod,
    required this.deliveryQuote,
    required this.subtotal,
    this.onOrderCreated,
  });

  final Map<String, int> quantities;
  final List<CartItem> cartItems;
  final DeliveryLocation location;
  final LocationPoint locationPoint;
  final String paymentMethod;
  final DeliveryQuote deliveryQuote;
  final double subtotal;
  final VoidCallback? onOrderCreated;

  @override
  ConsumerState<RiderMatchingScreen> createState() =>
      _RiderMatchingScreenState();
}

class _RiderMatchingScreenState extends ConsumerState<RiderMatchingScreen>
    with SingleTickerProviderStateMixin {
  static const _tiersKm = riderSearchRadiusTiersKm;
  static const _matchingDuration = Duration(minutes: 5);
  static const _pollInterval = Duration(seconds: 5);

  late final AnimationController _radarController;
  Timer? _timer;
  DateTime _tierStartedAt = DateTime.now();
  String? _orderId;
  String? _errorMessage;
  double? _closestRiderDistanceKm;
  int _tierIndex = 0;
  int _secondsRemaining = _matchingDuration.inSeconds;
  int _availabilityFailures = 0;
  bool _isRequesting = false;
  bool _isRequestingPayment = false;
  bool _paymentRequestAccepted = false;
  bool _paymentRequestFailed = false;
  bool _paymentCanCancel = false;
  bool _isCancelling = false;
  bool _noMatchingRidersFound = false;
  bool _hasExpandedSearch = false;
  bool _retryAvailabilitySearch = true;
  bool _didNavigateToTracking = false;
  String? _activeOrderScreenId;
  String? _paymentIdempotencyKey;
  DateTime? _nextAvailabilitySearchAt;

  @override
  void initState() {
    super.initState();
    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_secondsRemaining > 0) _secondsRemaining--;
      });
      final nextSearchTier = nextRiderSearchTier(
        currentTierIndex: _tierIndex,
        secondsOnCurrentTier: DateTime.now()
            .difference(_tierStartedAt)
            .inSeconds,
        noMatchingRiders: _noMatchingRidersFound,
      );
      if (_orderId == null && !_isRequesting && nextSearchTier != null) {
        _expandSearch();
        return;
      }
      final nextSearchAt = _nextAvailabilitySearchAt;
      if (_retryAvailabilitySearch &&
          _orderId == null &&
          (nextSearchAt == null || !DateTime.now().isBefore(nextSearchAt))) {
        unawaited(_findRider());
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_findRider());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    final activeOrderId = _activeOrderScreenId;
    if (activeOrderId != null) {
      OrderPushService.deactivateOrderScreen(activeOrderId);
    }
    _radarController.dispose();
    super.dispose();
  }

  Future<void> _findRider({bool force = false}) async {
    if (_isRequesting || _orderId != null || !mounted) return;
    final nextSearchAt = _nextAvailabilitySearchAt;
    if (!force &&
        nextSearchAt != null &&
        DateTime.now().isBefore(nextSearchAt)) {
      return;
    }
    var failureOperation = 'riders.matching.load_available';
    String? selectedRiderId;
    final searchRadiusKm = _tiersKm[_tierIndex];
    _isRequesting = true;
    _retryAvailabilitySearch = false;
    _nextAvailabilitySearchAt = null;
    setState(() {
      _errorMessage = null;
      _noMatchingRidersFound = false;
    });
    try {
      final available = await ref
          .read(orderRepositoryProvider)
          .loadAvailableRiders();
      if (!mounted) return;
      final candidates = rankRiderCandidates(
        availableRiders: available,
        origin: LatLng(
          widget.locationPoint.latitude,
          widget.locationPoint.longitude,
        ),
        radiusKm: searchRadiusKm,
      );

      if (candidates.isEmpty) {
        _availabilityFailures = 0;
        _retryAvailabilitySearch = true;
        _nextAvailabilitySearchAt = DateTime.now().add(_pollInterval);
        setState(() {
          _noMatchingRidersFound = true;
          _closestRiderDistanceKm = null;
        });
        return;
      }

      final selected = candidates.first.rider;
      _closestRiderDistanceKm = candidates.first.distanceKm;
      selectedRiderId = selected.riderId;
      failureOperation = 'orders.create_from_matching';
      final orderIds = await ref
          .read(orderRepositoryProvider)
          .createCustomerOrders(
            quantities: widget.quantities,
            cartItems: widget.cartItems,
            deliveryAddress: widget.location.address,
            requestedRiderId: selected.riderId,
            latitude: widget.location.latitude,
            longitude: widget.location.longitude,
            deliveryQuote: widget.deliveryQuote,
            paymentMethod: widget.paymentMethod,
          );
      if (orderIds.isEmpty) {
        throw const FormatException('Order creation returned no order IDs');
      }
      if (!mounted) return;
      widget.onOrderCreated?.call();
      _availabilityFailures = 0;
      invalidateCustomerProductProviders(
        ref,
        widget.cartItems.map((item) => item.product.vendorId),
      );
      setState(() {
        _orderId = orderIds.first;
        _errorMessage = null;
        _noMatchingRidersFound = false;
      });
      _setActiveOrderScreen(orderIds.first);
      _paymentIdempotencyKey = const Uuid().v4();
      await _requestGoodsPayment(orderIds.first);
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: failureOperation,
        context: {
          'searchRadiusKm': searchRadiusKm ?? 'any',
          if (selectedRiderId != null) 'riderId': selectedRiderId,
        },
        includeCauseDetails: true,
      );
      final canAutoRetry = failureOperation == 'riders.matching.load_available';
      if (canAutoRetry) {
        _availabilityFailures++;
        _retryAvailabilitySearch = true;
        _nextAvailabilitySearchAt = DateTime.now().add(
          riderSearchRetryDelay(_availabilityFailures),
        );
      }
      if (mounted) {
        setState(() {
          _errorMessage = AppFailure.from(error).message;
          _noMatchingRidersFound = false;
        });
      }
    } finally {
      _isRequesting = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _requestGoodsPayment(String orderId) async {
    if (_isRequestingPayment || !mounted) return;
    final idempotencyKey = _paymentIdempotencyKey;
    if (idempotencyKey == null) {
      setState(() {
        _paymentRequestFailed = true;
        _errorMessage = 'The payment request could not be prepared. Retry.';
      });
      return;
    }

    setState(() {
      _isRequestingPayment = true;
      _paymentRequestFailed = false;
      _paymentCanCancel = false;
      _errorMessage = null;
    });
    try {
      await ref
          .read(orderRepositoryProvider)
          .requestGoodsPayment(
            paymentService: ref.read(mobileMoneyPaymentServiceProvider),
            orderId: orderId,
            provider: widget.paymentMethod,
            goodsAmountZmw: widget.subtotal,
            idempotencyKey: idempotencyKey,
          );
      if (mounted) {
        setState(() => _paymentRequestAccepted = true);
      }
    } catch (error, stackTrace) {
      final failure = AppFailure.from(error);
      logAppError(
        error,
        stackTrace,
        operation: 'payments.request_goods_only',
        context: {
          'orderId': orderId,
          'provider': widget.paymentMethod,
          'goodsAmountZmw': widget.subtotal,
        },
        includeCauseDetails: true,
      );
      if (failure.code == 'payment_declined') {
        _paymentIdempotencyKey = const Uuid().v4();
      }
      if (mounted) {
        setState(() {
          _paymentRequestFailed = true;
          _paymentCanCancel =
              failure.code == 'payment_declined' ||
              failure.code == 'payment_phone_missing';
          _errorMessage = failure.message;
        });
      }
    } finally {
      if (mounted) setState(() => _isRequestingPayment = false);
    }
  }

  Future<void> _cancelDelivery() async {
    final shouldCancel = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel delivery?'),
        content: const Text(
          'We will stop searching for a rider and cancel this request.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Wait'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Cancel delivery'),
          ),
        ],
      ),
    );
    if (shouldCancel != true || !mounted) return;

    setState(() => _isCancelling = true);
    try {
      final orderId = _orderId;
      if (orderId != null) {
        await ref
            .read(orderRepositoryProvider)
            .cancelCustomerOrderBatch(orderId);
        invalidateCustomerProductProviders(
          ref,
          widget.cartItems.map((item) => item.product.vendorId),
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'orders.cancel_batch',
        context: {'orderId': _orderId ?? ''},
      );
      if (mounted) {
        setState(() => _errorMessage = AppFailure.from(error).message);
      }
    } finally {
      if (mounted) setState(() => _isCancelling = false);
    }
  }

  Future<void> _showDetails() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Delivery details',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            Text('To: ${widget.location.address}'),
            const SizedBox(height: 8),
            Text('Payment method: ${widget.paymentMethod}'),
            const SizedBox(height: 8),
            _currencyDetailLine(
              context,
              'Goods · in-app payment to vendor:',
              'K ${widget.subtotal.toStringAsFixed(2)}',
            ),
            const SizedBox(height: 6),
            _currencyDetailLine(
              context,
              'Standard delivery '
                  '(${widget.deliveryQuote.deliveryDistanceKm.toStringAsFixed(1)} km):',
              'K ${widget.deliveryQuote.baseAndDistanceDeliveryFeeZmw.toStringAsFixed(0)}',
            ),
            if (widget.deliveryQuote.hasOutOfZonePickup) ...[
              const SizedBox(height: 6),
              _currencyDetailLine(
                context,
                'Extra out-of-zone pickup:',
                'K ${widget.deliveryQuote.outOfZonePickupFeeZmw.toStringAsFixed(0)}',
              ),
            ],
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: _currencyDetailLine(
                context,
                'Rider fee · pay separately outside the app:',
                'K ${widget.deliveryQuote.totalDeliveryFeeZmw.toStringAsFixed(0)}',
              ),
            ),
            const Divider(height: 24),
            Text(
              'In-app goods payment: K ${widget.subtotal.toStringAsFixed(2)}',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  void _widenSearch(int index) {
    if (index == _tierIndex) return;
    setState(() {
      _tierIndex = index;
      _tierStartedAt = DateTime.now();
      _hasExpandedSearch = index > 0;
      _errorMessage = null;
      _noMatchingRidersFound = false;
      _availabilityFailures = 0;
      _retryAvailabilitySearch = true;
      _nextAvailabilitySearchAt = null;
    });
    unawaited(_findRider(force: true));
  }

  void _expandSearch() {
    if (_isRequesting ||
        _orderId != null ||
        _tierIndex >= _tiersKm.length - 1) {
      return;
    }
    setState(() {
      _tierIndex++;
      _tierStartedAt = DateTime.now();
      _hasExpandedSearch = true;
      _errorMessage = null;
      _noMatchingRidersFound = false;
      _availabilityFailures = 0;
      _retryAvailabilitySearch = true;
      _nextAvailabilitySearchAt = null;
    });
    unawaited(_findRider(force: true));
  }

  void _setActiveOrderScreen(String orderId) {
    if (_activeOrderScreenId == orderId) return;
    final previousOrderId = _activeOrderScreenId;
    if (previousOrderId != null) {
      OrderPushService.deactivateOrderScreen(previousOrderId);
    }
    _activeOrderScreenId = orderId;
    OrderPushService.activateOrderScreen(orderId);
  }

  @override
  Widget build(BuildContext context) {
    final orderId = _orderId;
    if (orderId != null) {
      ref.listen<AsyncValue<Order?>>(orderStreamProvider(orderId), (_, next) {
        final order = next.valueOrNull;
        if (order == null || _didNavigateToTracking) return;

        final isAcceptedOrBeyond =
            order.deliveryStatus != DeliveryStatus.pending &&
            order.status != OrderStatus.cancelled;

        if (isAcceptedOrBeyond) {
          _didNavigateToTracking = true;
          ref.read(cartProvider.notifier).state = const {};
          if (!mounted) return;
          Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => TrackingScreen(orderId: orderId),
            ),
          );
        }
      });
    }

    final progress = 1 - _secondsRemaining / _matchingDuration.inSeconds;
    final minutes = (_secondsRemaining ~/ 60).toString().padLeft(2, '0');
    final seconds = (_secondsRemaining % 60).toString().padLeft(2, '0');
    final radius = _tiersKm[_tierIndex];
    final isDarkMode = ref.watch(themeModeProvider) == ThemeMode.dark;
    final matchingOrder = orderId == null
        ? null
        : ref.watch(orderStreamProvider(orderId)).valueOrNull;
    final statusMessage = riderMatchingStatusMessage(
      hasOrder: orderId != null,
      isRequesting: _isRequesting,
      hasExpandedSearch: _hasExpandedSearch,
      noMatchingRiders: _noMatchingRidersFound,
      deliveryStatus: matchingOrder?.deliveryStatus,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Finding your rider'),
        actions: [
          IconButton(
            tooltip: isDarkMode
                ? 'Switch to light mode'
                : 'Switch to dark mode',
            onPressed: () => _toggleThemeMode(isDarkMode),
            icon: Icon(
              isDarkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
          ),
          IconButton(
            tooltip: 'Delivery details',
            onPressed: _showDetails,
            icon: const Icon(Icons.receipt_long_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          children: [
            const CheckoutProgress(currentStep: 3),
            const SizedBox(height: 16),
            Text(
              orderId == null ? 'Finding your rider' : 'Rider request sent',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              _paymentRequestAccepted
                  ? 'Goods payment submitted. The rider will be notified after payment is confirmed.'
                  : _paymentRequestFailed
                  ? 'Payment was not confirmed. Retry the goods payment; the rider has not been notified.'
                  : _isRequestingPayment
                  ? 'Submitting goods-only payment before notifying the rider...'
                  : statusMessage,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '$minutes:$seconds',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              _secondsRemaining == 0
                  ? 'Search is still active'
                  : 'Time left to find a rider',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 14),
            SizedBox(
              height: 245,
              child: Center(
                child: AnimatedBuilder(
                  animation: _radarController,
                  builder: (context, _) => _Radar(
                    progress: _radarController.value,
                    isRequestSent: _orderId != null,
                  ),
                ),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.location.address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.route_outlined),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _closestRiderDistanceKm == null
                            ? 'Estimated trip · '
                                  '${widget.deliveryQuote.estimatedRouteKm.toStringAsFixed(1)} km · '
                                  '${widget.deliveryQuote.estimatedEtaMinutes} min'
                            : 'Closest rider · about '
                                  '${_closestRiderDistanceKm!.toStringAsFixed(1)} km away · '
                                  'trip about ${widget.deliveryQuote.estimatedEtaMinutes} min',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Delivery details',
                      onPressed: _showDetails,
                      icon: const Icon(Icons.info_outline),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Search distance',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var index = 0; index < _tiersKm.length; index++)
                          ChoiceChip(
                            label: Text(
                              _tiersKm[index] == null
                                  ? 'Any distance'
                                  : 'Within ${_tiersKm[index]!.toInt()} km',
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                            ),
                            selected: _tierIndex == index,
                            onSelected: _orderId == null && !_isRequesting
                                ? (_) => _widenSearch(index)
                                : null,
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      radius == null
                          ? 'Search expanded to all active Lusaka riders'
                          : 'Matching riders within ${radius.toInt()} km'
                                '${_hasExpandedSearch ? ' · expands automatically if needed' : ''}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_isRequesting && _orderId == null) ...[
              const SizedBox(height: 12),
              const Center(child: CircularProgressIndicator()),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
              if (orderId != null && _paymentRequestFailed)
                FilledButton.icon(
                  onPressed: _isRequestingPayment
                      ? null
                      : () => _requestGoodsPayment(orderId),
                  icon: const Icon(Icons.refresh),
                  label: Text(
                    _isRequestingPayment
                        ? 'Submitting payment...'
                        : 'Retry goods payment',
                  ),
                ),
              if (orderId == null)
                OutlinedButton.icon(
                  onPressed: _isRequesting
                      ? null
                      : () => _findRider(force: true),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry rider request'),
                ),
            ],
            if (_noMatchingRidersFound &&
                _errorMessage == null &&
                orderId == null) ...[
              const SizedBox(height: 12),
              Text(
                radius == null
                    ? 'No available riders found yet. We will keep checking automatically.'
                    : 'No available riders within ${radius.toInt()} km yet. We will keep checking; try a wider distance to include more riders.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              OutlinedButton.icon(
                onPressed: _isRequesting ? null : () => _findRider(force: true),
                icon: const Icon(Icons.refresh),
                label: const Text('Search again'),
              ),
            ],
            if (orderId != null) _MatchingOrderState(orderId: orderId),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed:
                  _isCancelling ||
                      _isRequestingPayment ||
                      _paymentRequestAccepted ||
                      (_orderId != null &&
                          (!_paymentRequestFailed || !_paymentCanCancel))
                  ? null
                  : _cancelDelivery,
              icon: const Icon(Icons.close),
              label: _isCancelling
                  ? const Text('Cancelling...')
                  : const Text('Cancel delivery'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleThemeMode(bool isDarkMode) async {
    try {
      await ref.read(themeModeProvider.notifier).setDarkMode(!isDarkMode);
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'settings.save_theme');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppFailure.from(error).message)));
      }
    }
  }
}

class _MatchingOrderState extends ConsumerWidget {
  const _MatchingOrderState({required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(orderStreamProvider(orderId));
    return order.when(
      loading: () => const Padding(
        padding: EdgeInsets.only(top: 12),
        child: LinearProgressIndicator(),
      ),
      error: (error, _) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: AppErrorNotice(
          compact: true,
          error: error,
          onAction: () => recoverAppFailure(
            error,
            refreshSession: () =>
                ref.read(authProvider.notifier).refreshSession(),
            retry: () => ref.invalidate(orderStreamProvider(orderId)),
          ),
        ),
      ),
      data: (value) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          riderMatchingStatusMessage(
            hasOrder: true,
            isRequesting: false,
            hasExpandedSearch: false,
            noMatchingRiders: false,
            deliveryStatus: value?.deliveryStatus,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class _Radar extends StatelessWidget {
  const _Radar({required this.progress, required this.isRequestSent});

  final double progress;
  final bool isRequestSent;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: 230,
      height: 230,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (var ring = 0; ring < 3; ring++)
            _RippleRing(progress: (progress + ring / 3) % 1, color: color),
          Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 0.6)),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.18),
                  blurRadius: 28,
                  spreadRadius: 4,
                ),
              ],
            ),
            child: Icon(
              isRequestSent ? Icons.delivery_dining : Icons.location_on,
              size: 44,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _RippleRing extends StatelessWidget {
  const _RippleRing({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final size = 100 + 118 * progress;
    final opacity = math.max(0.02, 0.32 * (1 - progress));
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color.withValues(alpha: opacity), width: 1.5),
      ),
    );
  }
}
