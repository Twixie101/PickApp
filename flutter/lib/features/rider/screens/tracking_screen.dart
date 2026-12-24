import 'dart:async';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as google_maps;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/rider/providers/rider_providers.dart';
import 'package:pickapp/features/rider/services/road_routing_service.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/services/order_repository.dart';
import 'package:pickapp/features/customer/screens/order_chat_screen.dart';
import 'package:pickapp/features/notifications/order_push_service.dart';
import 'package:pickapp/features/widgets/geo_tagged_camera_widget.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/features/customer/services/delivery_pricing.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';
import 'package:pickapp/shared/widgets/map_markers/map_motion.dart';
import 'package:pickapp/core/theme/app_colors.dart';
import 'package:pickapp/shared/widgets/pickapp_google_map.dart';
import 'package:url_launcher/url_launcher.dart';

LatLng? _riderLocation(RiderPresence? rider) {
  final latitude = rider?.latitude;
  final longitude = rider?.longitude;
  if (latitude == null ||
      longitude == null ||
      !latitude.isFinite ||
      !longitude.isFinite ||
      latitude < -90 ||
      latitude > 90 ||
      longitude < -180 ||
      longitude > 180) {
    return null;
  }
  return LatLng(latitude, longitude);
}

class TrackingScreen extends ConsumerStatefulWidget {
  const TrackingScreen({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends ConsumerState<TrackingScreen> {
  @override
  void initState() {
    super.initState();
    OrderPushService.activateOrderScreen(widget.orderId);
  }

  @override
  void didUpdateWidget(covariant TrackingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderId != widget.orderId) {
      OrderPushService.deactivateOrderScreen(oldWidget.orderId);
      OrderPushService.activateOrderScreen(widget.orderId);
    }
  }

  @override
  void dispose() {
    OrderPushService.deactivateOrderScreen(widget.orderId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orderId = widget.orderId;
    final orderState = ref.watch(orderStreamProvider(orderId));
    return Scaffold(
      appBar: AppBar(title: const Text('Live delivery')),
      body: orderState.when(
        loading: () => const Center(
          child: PickAppTruckLoader(message: 'Loading live delivery'),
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
                retry: () => ref.invalidate(orderStreamProvider(orderId)),
              ),
            ),
          ),
        ),
        data: (order) {
          if (order == null) {
            return const Center(
              child: Text('This order is no longer available.'),
            );
          }
          final riderState = order.riderId == null
              ? null
              : ref.watch(riderPresenceStreamProvider(order.riderId!));
          final rider = riderState?.valueOrNull;
          final hasRiderLocation = _riderLocation(rider) != null;
          final currentUserId = ref.watch(authProvider).valueOrNull?.id;
          final isAssignedRider =
              currentUserId != null && currentUserId == order.riderId;
          final isCustomer =
              currentUserId != null && currentUserId == order.customerId;
          final orderItems =
              ref.watch(orderItemsProvider(order.id)).valueOrNull ??
              const <OrderItem>[];

          return Column(
            children: [
              SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.38,
                child: _TrackingMap(
                  order: order,
                  rider: rider,
                  orderItems: orderItems,
                  routingService: ref.read(roadRoutingServiceProvider),
                ),
              ),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    border: Border(
                      top: BorderSide(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                      children: [
                        _DeliveryProgress(status: order.deliveryStatus),
                        const SizedBox(height: 16),
                        Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            leading: rider?.avatarUrl?.isNotEmpty == true
                                ? CircleAvatar(
                                    backgroundImage: NetworkImage(
                                      rider!.avatarUrl!,
                                    ),
                                  )
                                : CircleAvatar(
                                    backgroundColor: Theme.of(
                                      context,
                                    ).colorScheme.surfaceContainerHigh,
                                    child: Icon(
                                      Icons.delivery_dining,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurface,
                                    ),
                                  ),
                            title: Text(_statusLabel(order.deliveryStatus)),
                            subtitle: riderState?.hasError == true
                                ? AppErrorNotice(
                                    compact: true,
                                    error: riderState!.error!,
                                    onAction: () => recoverAppFailure(
                                      riderState.error!,
                                      refreshSession: () => ref
                                          .read(authProvider.notifier)
                                          .refreshSession(),
                                      retry: () => ref.invalidate(
                                        riderPresenceStreamProvider(
                                          order.riderId!,
                                        ),
                                      ),
                                    ),
                                  )
                                : Text(
                                    !hasRiderLocation
                                        ? 'Waiting for rider live location...'
                                        : 'Rider: ${rider!.displayName}',
                                  ),
                            trailing: order.riderId == null
                                ? null
                                : IconButton(
                                    tooltip: 'Open order chat',
                                    onPressed: () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            OrderChatScreen(order: order),
                                      ),
                                    ),
                                    icon: const Icon(Icons.chat_bubble_outline),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _OrderItemsCard(orderId: order.id),
                        if (isCustomer) ...[
                          const SizedBox(height: 16),
                          _CustomerProofActions(order: order),
                        ],
                        if (isAssignedRider) ...[
                          const SizedBox(height: 16),
                          _RiderAction(order: order),
                        ],
                      ],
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

  String _statusLabel(DeliveryStatus status) => switch (status) {
    DeliveryStatus.pending => 'Waiting for rider acceptance',
    DeliveryStatus.accepted => 'Rider accepted your order',
    DeliveryStatus.pickingUp => 'Rider is picking up your order',
    DeliveryStatus.inTransit => 'Your order is on the way',
    DeliveryStatus.delivered => 'Order delivered',
  };
}

class _OrderItemsCard extends ConsumerWidget {
  const _OrderItemsCard({required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(orderItemsProvider(orderId));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: items.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, _) => AppErrorNotice(
            compact: true,
            error: error,
            onAction: () => ref.invalidate(orderItemsProvider(orderId)),
          ),
          data: (rows) {
            final itemsTotal = rows.fold<double>(
              0,
              (total, item) => total + item.unitPrice * item.quantity,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Order items',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 12),
                if (rows.isEmpty)
                  Text(
                    'Item details are unavailable.',
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else
                  for (var index = 0; index < rows.length; index++) ...[
                    if (index > 0) const SizedBox(height: 10),
                    _OrderItemLine(item: rows[index]),
                  ],
                if (rows.isNotEmpty) ...[
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Items total',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        'K ${itemsTotal.toStringAsFixed(2)}',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _OrderItemLine extends StatelessWidget {
  const _OrderItemLine({required this.item});

  final OrderItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                '${item.quantity} × ${item.productName ?? 'Item'}',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text(
              'K ${(item.unitPrice * item.quantity).toStringAsFixed(2)}',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (item.selectedOptions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 8, top: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final option in item.selectedOptions.entries)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('${option.key}: ${option.value}'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CustomerProofActions extends ConsumerStatefulWidget {
  const _CustomerProofActions({required this.order});

  final Order order;

  @override
  ConsumerState<_CustomerProofActions> createState() =>
      _CustomerProofActionsState();
}

class _CustomerProofActionsState extends ConsumerState<_CustomerProofActions> {
  bool _isSubmitting = false;

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final awaitingPickup =
        order.pickupConfirmationStatus == 'awaiting_client' &&
        (order.pickupPhotoUrl?.isNotEmpty ?? false);
    final awaitingDelivery =
        order.dropoffPhotoUrl?.isNotEmpty == true &&
        order.deliveryConfirmedAt == null &&
        order.deliveryStatus == DeliveryStatus.inTransit;
    if (!awaitingPickup && !awaitingDelivery) return const SizedBox.shrink();

    final photoPath = awaitingPickup
        ? order.pickupPhotoUrl!
        : order.dropoffPhotoUrl!;
    final photo = ref.watch(verificationPhotoUrlProvider(photoPath));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              awaitingPickup ? 'Confirm your pickup' : 'Confirm your delivery',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              awaitingPickup
                  ? 'Check the rider’s photo and the selected sizes or options.'
                  : 'Review the drop-off photo to complete this delivery.',
            ),
            const SizedBox(height: 10),
            photo.when(
              loading: () => const SizedBox(
                height: 140,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, _) => AppErrorNotice(
                compact: true,
                error: error,
                onAction: () =>
                    ref.invalidate(verificationPhotoUrlProvider(photoPath)),
              ),
              data: (url) => ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  url,
                  height: 180,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    height: 140,
                    child: Center(child: Icon(Icons.broken_image_outlined)),
                  ),
                ),
              ),
            ),
            if (awaitingPickup) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _isSubmitting ? null : () => _respondPickup(true),
                child: _isSubmitting
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      )
                    : const Text('Confirm item is correct'),
              ),
              OutlinedButton(
                onPressed: _isSubmitting ? null : _reportMismatch,
                child: const Text('Report Wrong Item'),
              ),
            ] else ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _isSubmitting ? null : _confirmDelivery,
                child: _isSubmitting
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      )
                    : const Text('Confirm delivery'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _reportMismatch() async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Report a wrong item'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'What does not match?',
            hintText: 'For example, the size or color is different',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Send report'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null) return;
    await _respondPickup(false, reason: reason);
  }

  Future<void> _respondPickup(bool approved, {String? reason}) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await ref
          .read(orderRepositoryProvider)
          .respondPickupProof(
            orderId: widget.order.id,
            approved: approved,
            reason: reason,
          );
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'orders.respond_pickup_proof',
        context: {'orderId': widget.order.id},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppFailure.from(error).message),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _respondPickup(approved, reason: reason),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _confirmDelivery() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await ref
          .read(orderRepositoryProvider)
          .confirmOrderDelivery(widget.order.id);
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'orders.confirm_delivery',
        context: {'orderId': widget.order.id},
        includeCauseDetails: true,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppFailure.from(error).message),
            action: SnackBarAction(label: 'Retry', onPressed: _confirmDelivery),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }
}

class _TrackingMap extends ConsumerStatefulWidget {
  const _TrackingMap({
    required this.order,
    required this.rider,
    required this.orderItems,
    required this.routingService,
  });

  final Order order;
  final RiderPresence? rider;
  final List<OrderItem> orderItems;
  final RoadRoutingService routingService;

  @override
  ConsumerState<_TrackingMap> createState() => _TrackingMapState();
}

class _TrackingMapState extends ConsumerState<_TrackingMap>
    with SingleTickerProviderStateMixin {
  static const _rerouteDistanceMeters = 300.0;
  static const _minimumRouteInterval = Duration(seconds: 20);

  google_maps.GoogleMapController? _mapController;
  late final AnimationController _movementController;
  final List<LatLng> _traveledPoints = [];
  List<VendorPickupLocation> _pickupLocations = const [];
  LatLng? _movementFrom;
  LatLng? _movementTo;
  LatLng? _displayedRiderPoint;
  double _headingRadians = 0;
  bool _mapReady = false;
  bool _followRider = true;
  bool _programmaticCameraUpdate = false;
  bool _hasFramedRoute = false;
  bool _isRouting = false;
  bool _routeRefreshQueued = false;
  RoadRoute? _route;
  LatLng? _routeDestination;
  LatLng? _lastRoutedFrom;
  DateTime? _lastRouteRequestedAt;
  int _routeRequestId = 0;
  int _pickupRequestId = 0;

  @override
  void initState() {
    super.initState();
    _displayedRiderPoint = _riderPoint(widget.rider);
    _movementController =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 900),
          )
          ..addListener(_onMovementFrame)
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed && _followRider) {
              _fitRouteInView();
            }
          });
    unawaited(_loadPickupLocations());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _requestRoute(force: true);
    });
  }

  @override
  void didUpdateWidget(covariant _TrackingMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldRiderPoint = _riderPoint(oldWidget.rider);
    final riderPoint = _riderPoint(widget.rider);
    final destination = _destinationPoint(widget.order);
    final oldDestination = _destinationPoint(oldWidget.order);
    final riderMoved = riderPoint != oldRiderPoint;
    final destinationChanged = destination != oldDestination;
    final stageChanged =
        widget.order.deliveryStatus != oldWidget.order.deliveryStatus;
    final oldProductIds = oldWidget.orderItems
        .map((item) => item.productId)
        .toSet();
    final newProductIds = widget.orderItems
        .map((item) => item.productId)
        .toSet();
    if (widget.order.id != oldWidget.order.id ||
        !oldProductIds.containsAll(newProductIds) ||
        !newProductIds.containsAll(oldProductIds)) {
      unawaited(_loadPickupLocations());
    }

    if (riderMoved && riderPoint != null) _animateRiderTo(riderPoint);
    if (riderPoint == null) _displayedRiderPoint = null;
    if (riderMoved || destinationChanged || stageChanged) {
      if (destinationChanged) {
        _route = null;
        _routeDestination = null;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _requestRoute(
            force:
                destinationChanged ||
                stageChanged ||
                (_route == null && _lastRouteRequestedAt == null),
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _mapReady = false;
    _mapController = null;
    _movementController.dispose();
    super.dispose();
  }

  void _animateRiderTo(LatLng nextPoint) {
    final currentPoint = _displayedRiderPoint ?? _riderPoint(widget.rider);
    if (currentPoint == null || currentPoint == nextPoint) {
      _displayedRiderPoint = nextPoint;
      return;
    }

    if (_traveledPoints.isEmpty ||
        const Distance().as(
              LengthUnit.Meter,
              _traveledPoints.last,
              currentPoint,
            ) >
            1) {
      _traveledPoints.add(currentPoint);
      if (_traveledPoints.length > 200) _traveledPoints.removeAt(0);
    }
    _movementFrom = currentPoint;
    _movementTo = nextPoint;
    _headingRadians = bearingRadiansBetween(currentPoint, nextPoint);
    _movementController.forward(from: 0);
  }

  void _onMovementFrame() {
    final from = _movementFrom;
    final to = _movementTo;
    if (from == null || to == null) return;
    _displayedRiderPoint = interpolateLatLng(
      from,
      to,
      Curves.easeInOut.transform(_movementController.value),
    );
    if (mounted) setState(() {});
  }

  void _handleMapReady(google_maps.GoogleMapController controller) {
    _mapController = controller;
    _mapReady = true;
    _fitRouteInView();
  }

  void _handleMapMoveStarted() {
    if (!_programmaticCameraUpdate) _followRider = false;
  }

  void _handleMapIdle() {
    _programmaticCameraUpdate = false;
  }

  Future<void> _loadPickupLocations() async {
    final requestId = ++_pickupRequestId;
    final orderId = widget.order.id;
    final vendorId = widget.order.vendorId;
    final productIds = widget.orderItems
        .map((item) => item.productId)
        .where((id) => id.isNotEmpty)
        .toSet();
    if (productIds.isEmpty) return;
    try {
      final locations = await ref
          .read(orderRepositoryProvider)
          .loadVendorPickupLocations(productIds);
      if (!mounted || requestId != _pickupRequestId) return;
      setState(() {
        _pickupLocations = locations
            .where((location) => location.vendorId == vendorId)
            .take(1)
            .toList(growable: false);
      });
      if (_mapReady && !_hasFramedRoute) _fitRouteInView();
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'tracking_map.load_pickup',
        context: {'orderId': orderId},
      );
    }
  }

  void _fitRouteInView() {
    final controller = _mapController;
    if (!_mapReady || controller == null) return;
    final points = <LatLng>[
      ..._traveledPoints,
      ...?_route?.points,
      for (final pickup in _pickupLocations)
        LatLng(pickup.location.latitude, pickup.location.longitude),
      if (_displayedRiderPoint case final point?) point,
      if (_destinationPoint(widget.order) case final point?) point,
    ];
    if (points.length < 2) {
      final point = _displayedRiderPoint ?? _destinationPoint(widget.order);
      if (point != null) {
        _programmaticCameraUpdate = true;
        controller.animateCamera(
          google_maps.CameraUpdate.newCameraPosition(
            google_maps.CameraPosition(
              target: toGoogleMapsPoint(point),
              zoom: 15,
            ),
          ),
        );
      }
      return;
    }
    final south = points
        .map((point) => point.latitude)
        .reduce((first, second) => first < second ? first : second);
    final north = points
        .map((point) => point.latitude)
        .reduce((first, second) => first > second ? first : second);
    final west = points
        .map((point) => point.longitude)
        .reduce((first, second) => first < second ? first : second);
    final east = points
        .map((point) => point.longitude)
        .reduce((first, second) => first > second ? first : second);
    if (south == north && west == east) {
      _programmaticCameraUpdate = true;
      controller.animateCamera(
        google_maps.CameraUpdate.newCameraPosition(
          google_maps.CameraPosition(
            target: toGoogleMapsPoint(points.first),
            zoom: 15,
          ),
        ),
      );
      return;
    }
    _programmaticCameraUpdate = true;
    controller.animateCamera(
      google_maps.CameraUpdate.newLatLngBounds(
        google_maps.LatLngBounds(
          southwest: google_maps.LatLng(south, west),
          northeast: google_maps.LatLng(north, east),
        ),
        32,
      ),
    );
    _hasFramedRoute = _route != null;
  }

  LatLng? _riderPoint(RiderPresence? rider) {
    return _riderLocation(rider);
  }

  LatLng? _destinationPoint(Order order) {
    if (order.deliveryLatitude == null || order.deliveryLongitude == null) {
      return null;
    }
    return LatLng(order.deliveryLatitude!, order.deliveryLongitude!);
  }

  void _requestRoute({bool force = false}) {
    final origin = _riderPoint(widget.rider);
    final destination = _destinationPoint(widget.order);
    if (origin == null ||
        destination == null ||
        !hasUsableRouteCoordinates(origin, destination)) {
      ++_routeRequestId;
      _routeRefreshQueued = false;
      if (_isRouting || _route != null || _routeDestination != null) {
        setState(() {
          _isRouting = false;
          _route = null;
          _routeDestination = null;
        });
      }
      return;
    }

    final requestedAt = DateTime.now();
    if (!force && _lastRoutedFrom != null && _lastRouteRequestedAt != null) {
      final movedMeters = const Distance().as(
        LengthUnit.Meter,
        _lastRoutedFrom!,
        origin,
      );
      final enoughTimePassed =
          requestedAt.difference(_lastRouteRequestedAt!) >=
          _minimumRouteInterval;
      if (!enoughTimePassed || movedMeters < _rerouteDistanceMeters) return;
    }
    if (_isRouting) {
      _routeRefreshQueued = true;
      return;
    }

    final requestId = ++_routeRequestId;
    final routeStage = widget.order.deliveryStatus;
    _lastRoutedFrom = origin;
    _lastRouteRequestedAt = requestedAt;
    _isRouting = true;
    setState(() {});

    unawaited(() async {
      try {
        final route = await widget.routingService.route(
          orderId: widget.order.id,
          origin: origin,
          destination: destination,
        );
        if (!mounted || requestId != _routeRequestId) return;
        final stillRelevant =
            widget.order.deliveryStatus == routeStage &&
            _destinationPoint(widget.order) == destination;
        if (stillRelevant) {
          setState(() {
            _route = route;
            _routeDestination = destination;
          });
          if (!_hasFramedRoute) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _fitRouteInView();
            });
          }
        } else {
          _routeRefreshQueued = true;
        }
      } finally {
        if (mounted && requestId == _routeRequestId) {
          setState(() => _isRouting = false);
          if (_routeRefreshQueued) {
            _routeRefreshQueued = false;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _requestRoute(force: true);
            });
          }
        }
      }
    }());
  }

  void _retryRoute() {
    _routeRefreshQueued = false;
    _requestRoute(force: true);
  }

  String? _routeSummary(RoadRoute? route) {
    if (route == null || !route.hasUsableMetrics) return null;
    final distanceMeters = route.distanceMeters;
    final durationSeconds = route.durationSeconds;
    final parts = <String>[];
    if (distanceMeters != null) {
      parts.add('${(distanceMeters / 1000).toStringAsFixed(1)} km');
    }
    if (durationSeconds != null) {
      parts.add('${(durationSeconds / 60).round()} min');
    }
    return parts.join(' · ');
  }

  String? _waitingLocationMessage({
    required LatLng? riderPoint,
    required LatLng? destination,
    required RoadRoute? route,
  }) {
    if (riderPoint == null) return 'Waiting for rider live location...';
    if (destination == null) return 'Waiting for delivery location...';
    if (!hasUsableRouteCoordinates(riderPoint, destination)) {
      return 'Waiting for rider live location...';
    }
    if (route != null && !route.isFallback && !route.hasUsableMetrics) {
      return 'Waiting for rider live location...';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final order = widget.order;
    final rider = widget.rider;
    final riderPoint = _riderPoint(rider);
    final destination = _destinationPoint(order);
    final center = riderPoint ?? destination ?? lusakaMapCenter;
    final displayedRoute = _routeDestination == destination ? _route : null;
    final waitingLocationMessage = _waitingLocationMessage(
      riderPoint: riderPoint,
      destination: destination,
      route: displayedRoute,
    );
    final routePoints =
        displayedRoute?.points ??
        (riderPoint != null && destination != null
            ? [riderPoint, destination]
            : const <LatLng>[]);
    final mapMarkers = <google_maps.Marker>{
      if (_displayedRiderPoint case final point?)
        google_maps.Marker(
          markerId: const google_maps.MarkerId('rider'),
          position: toGoogleMapsPoint(point),
          icon: google_maps.BitmapDescriptor.defaultMarkerWithHue(165),
          anchor: const Offset(0.5, 0.5),
          flat: true,
          rotation: _headingRadians * 180 / math.pi,
          infoWindow: google_maps.InfoWindow(
            title: rider?.displayName ?? 'Your rider',
          ),
          zIndexInt: 3,
        ),
      if (destination != null)
        google_maps.Marker(
          markerId: const google_maps.MarkerId('dropoff'),
          position: toGoogleMapsPoint(destination),
          icon: google_maps.BitmapDescriptor.defaultMarkerWithHue(145),
          infoWindow: const google_maps.InfoWindow(title: 'Delivery address'),
          zIndexInt: 2,
        ),
      for (final pickup in _pickupLocations)
        google_maps.Marker(
          markerId: google_maps.MarkerId('pickup-${pickup.vendorId}'),
          position: google_maps.LatLng(
            pickup.location.latitude,
            pickup.location.longitude,
          ),
          icon: google_maps.BitmapDescriptor.defaultMarkerWithHue(
            google_maps.BitmapDescriptor.hueGreen,
          ),
          infoWindow: const google_maps.InfoWindow(title: 'Store pickup'),
        ),
    };
    final mapPolylines = <google_maps.Polyline>{
      if (routePoints.length >= 2)
        google_maps.Polyline(
          polylineId: const google_maps.PolylineId('remaining-route-outline'),
          points: routePoints.map(toGoogleMapsPoint).toList(growable: false),
          color: AppColors.sageMint.withValues(alpha: 0.55),
          width: 10,
          startCap: google_maps.Cap.roundCap,
          endCap: google_maps.Cap.roundCap,
          jointType: google_maps.JointType.round,
          zIndex: 1,
        ),
      if (routePoints.length >= 2)
        google_maps.Polyline(
          polylineId: const google_maps.PolylineId('remaining-route'),
          points: routePoints.map(toGoogleMapsPoint).toList(growable: false),
          color: AppColors.forestEmerald,
          width: 6,
          startCap: google_maps.Cap.roundCap,
          endCap: google_maps.Cap.roundCap,
          jointType: google_maps.JointType.round,
          zIndex: 2,
        ),
      if (_traveledPoints.length >= 2)
        google_maps.Polyline(
          polylineId: const google_maps.PolylineId('traveled-route'),
          points: _traveledPoints
              .map(toGoogleMapsPoint)
              .toList(growable: false),
          color: AppColors.sageMint.withValues(alpha: 0.45),
          width: 5,
          startCap: google_maps.Cap.roundCap,
          endCap: google_maps.Cap.roundCap,
          jointType: google_maps.JointType.round,
          zIndex: 3,
        ),
    };
    final routeSummary = _routeSummary(displayedRoute);
    final topBanner = destination == null
        ? 'Add a map pin at checkout to show your destination.'
        : _isRouting
        ? 'Finding road route...'
        : waitingLocationMessage != null && displayedRoute?.isFallback != true
        ? waitingLocationMessage
        : null;
    final overlayShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: colorScheme.outline),
    );
    final overlaySurface = colorScheme.surface.withValues(alpha: 0.96);

    return Stack(
      children: [
        PickAppGoogleMap(
          initialCenter: center,
          initialZoom: 14,
          markers: mapMarkers,
          polylines: mapPolylines,
          onMapCreated: _handleMapReady,
          onCameraMoveStarted: _handleMapMoveStarted,
          onCameraIdle: _handleMapIdle,
        ),
        if (topBanner != null ||
            (routeSummary != null && displayedRoute?.isFallback != true))
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (topBanner != null)
                  Flexible(
                    child: Card(
                      elevation: 3,
                      color: overlaySurface,
                      shape: overlayShape,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_isRouting && destination != null) ...[
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(
                                topBanner,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: colorScheme.onSurface,
                                      fontWeight: FontWeight.w500,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (routeSummary != null && displayedRoute?.isFallback != true)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Card(
                      elevation: 3,
                      color: overlaySurface,
                      shape: overlayShape,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(
                          routeSummary,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: colorScheme.onSurface,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (displayedRoute?.isFallback == true)
                Expanded(
                  child: Card(
                    elevation: 3,
                    color: overlaySurface,
                    shape: overlayShape,
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.alt_route,
                        color: colorScheme.primary,
                      ),
                      title: Text(
                        'Showing a direct route',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        displayedRoute!.errorMessage ??
                            'Road routing is unavailable.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Retry road routing',
                        onPressed: _isRouting ? null : _retryRoute,
                        icon: Icon(Icons.refresh, color: colorScheme.primary),
                      ),
                    ),
                  ),
                )
              else
                const Spacer(),
              const SizedBox(width: 10),
              FloatingActionButton.small(
                heroTag: 'tracking-recenter-${widget.order.id}',
                tooltip: 'Recenter on Rider',
                elevation: 3,
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                onPressed: () {
                  _followRider = true;
                  _fitRouteInView();
                },
                child: const Icon(Icons.my_location),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DeliveryProgress extends StatelessWidget {
  const _DeliveryProgress({required this.status});

  final DeliveryStatus status;

  @override
  Widget build(BuildContext context) {
    final index = DeliveryStatus.values.indexOf(status);
    final theme = Theme.of(context);
    final labels = DeliveryStatus.values.map((item) {
      return switch (item) {
        DeliveryStatus.pending => 'Pending',
        DeliveryStatus.accepted => 'Accepted',
        DeliveryStatus.pickingUp => 'Pickup',
        DeliveryStatus.inTransit => 'Transit',
        DeliveryStatus.delivered => 'Delivered',
      };
    }).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Delivery progress', style: theme.textTheme.titleSmall),
            const SizedBox(height: 12),
            Row(
              children: [
                for (var step = 0; step < labels.length; step++) ...[
                  if (step > 0)
                    Expanded(
                      child: Container(
                        height: step <= index ? 2 : 1,
                        color: step <= index
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outline,
                      ),
                    ),
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: step <= index
                          ? theme.colorScheme.primary
                          : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: step <= index
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outline,
                      ),
                    ),
                    child: step < index
                        ? Icon(
                            Icons.check,
                            size: 14,
                            color: theme.colorScheme.onPrimary,
                          )
                        : step == index
                        ? Text(
                            '${step + 1}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        : null,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (var step = 0; step < labels.length; step++)
                  Expanded(
                    child: Text(
                      labels[step],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: step == index
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight: step == index
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RiderAction extends ConsumerStatefulWidget {
  const _RiderAction({required this.order});

  final Order order;

  @override
  ConsumerState<_RiderAction> createState() => _RiderActionState();
}

class _WaitingForConfirmation extends StatelessWidget {
  const _WaitingForConfirmation({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        border: Border.all(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.hourglass_top,
            color: theme.colorScheme.onSurfaceVariant,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(message, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RiderActionState extends ConsumerState<_RiderAction> {
  bool _isUpdating = false;

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    if (order.deliveryStatus == DeliveryStatus.pending ||
        order.deliveryStatus == DeliveryStatus.delivered) {
      return const SizedBox.shrink();
    }
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(0, 8, 0, 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Next step', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 10),
              if (order.deliveryStatus == DeliveryStatus.accepted)
                FilledButton(
                  onPressed: _isUpdating
                      ? null
                      : () => _advance(DeliveryStatus.pickingUp),
                  child: const Text('Start pickup'),
                ),
              if (order.deliveryStatus == DeliveryStatus.pickingUp &&
                  order.pickupConfirmationStatus == 'confirmed')
                FilledButton(
                  onPressed: _isUpdating
                      ? null
                      : () => _advance(DeliveryStatus.inTransit),
                  child: const Text('Start transit'),
                ),
              if (order.deliveryStatus == DeliveryStatus.pickingUp &&
                  order.pickupConfirmationStatus != 'confirmed' &&
                  order.pickupConfirmationStatus != 'awaiting_client') ...[
                if (order.pickupRejectionReason?.isNotEmpty == true) ...[
                  Text(
                    'Customer reported: ${order.pickupRejectionReason}',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                FilledButton.icon(
                  onPressed: _isUpdating
                      ? null
                      : () => _captureProof(VerificationType.pickup),
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: Text(
                    order.pickupConfirmationStatus == 'rejected'
                        ? 'Retake pickup photo'
                        : 'Take pickup photo',
                  ),
                ),
              ],
              if (order.deliveryStatus == DeliveryStatus.pickingUp &&
                  order.pickupConfirmationStatus == 'awaiting_client')
                const _WaitingForConfirmation(
                  title: 'Waiting for customer confirmation',
                  message:
                      'Transit can start after the customer approves the pickup.',
                ),
              if (order.deliveryStatus == DeliveryStatus.inTransit &&
                  order.dropoffPhotoUrl == null)
                FilledButton.icon(
                  onPressed: _isUpdating
                      ? null
                      : () => _captureProof(VerificationType.dropoff),
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('Take drop-off photo'),
                ),
              if (order.deliveryStatus == DeliveryStatus.inTransit &&
                  order.dropoffPhotoUrl != null)
                const _WaitingForConfirmation(
                  title: 'Waiting for delivery confirmation',
                  message: 'The customer will confirm the drop-off photo.',
                ),
              if (order.orderType != OrderType.catalog) ...[
                const SizedBox(height: 14),
                const Divider(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      order.orderType == OrderType.externalMerchant
                          ? Icons.receipt_long_outlined
                          : Icons.verified_user_outlined,
                      size: 18,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        order.orderType == OrderType.externalMerchant
                            ? 'Store receipt verification'
                            : 'Parcel handoff checks',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (order.orderType == OrderType.externalMerchant) ...[
                  Text(
                    order.receiptPhotoUrl?.isNotEmpty == true
                        ? 'Receipt attached for escrow reconciliation.'
                        : 'Upload a geo-tagged receipt photo before final escrow reconciliation.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _isUpdating
                        ? null
                        : () => ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Receipt upload will be available shortly.',
                              ),
                            ),
                          ),
                    icon: Icon(
                      order.receiptPhotoUrl?.isNotEmpty == true
                          ? Icons.check_circle_outline
                          : Icons.receipt_long_outlined,
                    ),
                    label: Text(
                      order.receiptPhotoUrl?.isNotEmpty == true
                          ? 'Receipt uploaded'
                          : 'Upload receipt photo',
                    ),
                  ),
                ],
                if (order.orderType == OrderType.peerToPeer) ...[
                  Text(
                    'Confirm handoff with a drop-off photo or the recipient’s 4-digit code.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _isUpdating
                        ? null
                        : () => ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                '4-digit handoff code verification will be available shortly.',
                              ),
                            ),
                          ),
                    icon: const Icon(Icons.pin_outlined),
                    label: const Text('Verify 4-digit handoff code'),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _isUpdating
                        ? null
                        : () => ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'No-show wait and return flow will be available shortly.',
                              ),
                            ),
                          ),
                    icon: const Icon(Icons.assignment_return_outlined),
                    label: const Text('Recipient no-show / return'),
                  ),
                ],
              ],
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _isUpdating ? null : _callCustomer,
                icon: const Icon(Icons.call_outlined),
                label: const Text('Call customer'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _advance(DeliveryStatus status) async {
    if (_isUpdating) return;
    setState(() => _isUpdating = true);
    try {
      await ref
          .read(orderRepositoryProvider)
          .advanceDeliveryStatus(widget.order.id, status);
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'orders.advance_delivery',
        context: {'orderId': widget.order.id},
        includeCauseDetails: true,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppFailure.from(error).message),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _advance(status),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<void> _captureProof(VerificationType type) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GeoTaggedCameraWidget(
          orderId: widget.order.id,
          verificationType: type,
          onVerificationComplete: (photoPath, latitude, longitude, _) async {
            final repository = ref.read(orderRepositoryProvider);
            if (type == VerificationType.pickup) {
              await repository.submitPickupProof(
                orderId: widget.order.id,
                photoPath: photoPath,
              );
            } else {
              await repository.submitDropoffProof(
                orderId: widget.order.id,
                photoPath: photoPath,
                latitude: latitude,
                longitude: longitude,
              );
            }
          },
        ),
      ),
    );
  }

  Future<void> _callCustomer() async {
    try {
      final contact = await ref
          .read(orderRepositoryProvider)
          .getOrderCustomerContact(widget.order.id);
      final phone = contact.phone;
      if (phone != null) {
        try {
          final launched = await launchUrl(Uri(scheme: 'tel', path: phone));
          if (launched) return;
        } catch (error, stackTrace) {
          logAppError(
            error,
            stackTrace,
            operation: 'orders.launch_customer_phone',
            context: {'orderId': widget.order.id},
          );
        }
      }
      if (mounted) await _showPhoneFallback(contact.displayName, phone);
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'orders.get_customer_contact',
        context: {'orderId': widget.order.id},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppFailure.from(error).message),
            action: SnackBarAction(label: 'Retry', onPressed: _callCustomer),
          ),
        );
      }
    }
  }

  Future<void> _showPhoneFallback(String name, String? phone) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(name),
        content: SelectableText(phone ?? 'No phone number is available.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
          if (phone != null)
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: phone));
                if (context.mounted) Navigator.of(context).pop();
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(content: Text('Phone number copied')),
                  );
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy number'),
            ),
        ],
      ),
    );
  }
}
