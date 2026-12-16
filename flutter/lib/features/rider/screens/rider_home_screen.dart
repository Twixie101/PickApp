import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/rider/providers/rider_providers.dart';
import 'package:pickapp/features/rider/screens/tracking_screen.dart';
import 'package:pickapp/features/rider/widgets/rider_payout_amount.dart';
import 'package:pickapp/features/services/order_repository.dart';
import 'package:pickapp/features/widgets/account_menu_drawer.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';
import 'package:pickapp/shared/services/supabase_storage_service.dart';
import 'package:pickapp/shared/utils/image_compressor.dart';

class RiderHomeScreen extends ConsumerStatefulWidget {
  const RiderHomeScreen({
    super.key,
    required this.riderId,
    required this.displayName,
  });

  final String riderId;
  final String displayName;

  @override
  ConsumerState<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends ConsumerState<RiderHomeScreen> {
  StreamSubscription<LocationPoint>? _locationSubscription;
  Timer? _heartbeat;
  LocationPoint? _latestPoint;
  String? _locationError;
  String? _acceptingOrderId;
  bool _publishingLocation = false;
  bool _uploadingAvatar = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_startLocationSharing());
    });
  }

  Future<void> _startLocationSharing() async {
    try {
      final source = ref.read(locationSourceProvider);
      final point = await source.currentPosition();
      _latestPoint = point;
      final currentOrders = await ref
          .read(orderRepositoryProvider)
          .loadRiderOrders(widget.riderId);
      if (currentOrders.isNotEmpty) {
        await ref.read(orderRepositoryProvider).updateRiderLocation(point);
      } else {
        await ref
            .read(orderRepositoryProvider)
            .setRiderAvailable(
              displayName: widget.displayName,
              latitude: point.latitude,
              longitude: point.longitude,
              avatarUrl: ref.read(authProvider).valueOrNull?.avatarUrl,
            );
      }
      if (mounted) setState(() => _locationError = null);
      await _locationSubscription?.cancel();
      _locationSubscription = source.watchPositions().listen(
        (nextPoint) {
          _latestPoint = nextPoint;
          unawaited(_publishLocation(nextPoint));
        },
        onError: (Object error, StackTrace stackTrace) {
          logAppError(
            error,
            stackTrace,
            operation: 'rider.location_stream',
            context: {'riderId': widget.riderId},
          );
          if (mounted) {
            setState(() => _locationError = AppFailure.from(error).message);
          }
        },
      );
      _heartbeat?.cancel();
      _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
        final latestPoint = _latestPoint;
        if (latestPoint != null) unawaited(_publishLocation(latestPoint));
      });
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'rider.location_share',
        context: {'riderId': widget.riderId},
      );
      if (mounted) {
        setState(() => _locationError = AppFailure.from(error).message);
      }
    }
  }

  Future<void> _publishLocation(LocationPoint point) async {
    if (_publishingLocation) return;
    _publishingLocation = true;
    try {
      await ref.read(orderRepositoryProvider).updateRiderLocation(point);
      if (mounted) setState(() => _locationError = null);
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'rider.location_publish',
        context: {'riderId': widget.riderId},
      );
      if (mounted) {
        setState(() => _locationError = AppFailure.from(error).message);
      }
    } finally {
      _publishingLocation = false;
    }
  }

  Future<void> _editAvatar() async {
    if (_uploadingAvatar) return;
    setState(() => _uploadingAvatar = true);
    try {
      File? image;
      if (Platform.isLinux) {
        final result = await FilePicker.pickFile(type: FileType.image);
        final path = result?.path;
        if (path == null || path.isEmpty) return;
        image = File(path);
      } else {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1400,
          maxHeight: 1400,
          imageQuality: 90,
        );
        if (picked == null) return;
        image = File(picked.path);
      }

      final compressedPath = await ImageCompressor.compress(
        image,
        maxWidth: 1024,
        maxHeight: 1024,
        quality: 85,
      );
      final avatarUrl = await SupabaseStorageService.uploadAvatar(
        userId: widget.riderId,
        file: File(compressedPath),
      );
      await ref.read(orderRepositoryProvider).updateRiderAvatar(avatarUrl);
      await ref.read(authProvider.notifier).reloadProfile();
      ref.invalidate(riderPresenceStreamProvider(widget.riderId));
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile photo updated')));
      }
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'rider.update_avatar',
        context: {'riderId': widget.riderId},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppFailure.from(error).message),
            action: SnackBarAction(label: 'Retry', onPressed: _editAvatar),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  @override
  void dispose() {
    _heartbeat?.cancel();
    _locationSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(riderOrdersProvider(widget.riderId));
    return Scaffold(
      drawer: AccountMenuDrawer(
        role: UserRole.rider,
        onHome: () {
          ref.invalidate(riderOrdersProvider(widget.riderId));
        },
        onOrders: null,
      ),
      appBar: AppBar(
        title: Row(
          children: [
            Image.asset(
              'assets/branding/pickapp_wordmark.jpg',
              height: 40,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) =>
                  const Text('PickApp'),
            ),
            const SizedBox(width: 8),
            const Expanded(child: Text('Rider deliveries')),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Edit profile photo',
            onPressed: _uploadingAvatar ? null : _editAvatar,
            icon: _uploadingAvatar
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : CircleAvatar(
                    radius: 16,
                    backgroundImage:
                        ref
                                .watch(authProvider)
                                .valueOrNull
                                ?.avatarUrl
                                ?.isNotEmpty ==
                            true
                        ? NetworkImage(
                            ref.watch(authProvider).valueOrNull!.avatarUrl!,
                          )
                        : null,
                    child:
                        ref
                                .watch(authProvider)
                                .valueOrNull
                                ?.avatarUrl
                                ?.isNotEmpty ==
                            true
                        ? null
                        : const Icon(Icons.person_outline, size: 20),
                  ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_locationError != null)
            MaterialBanner(
              backgroundColor: Theme.of(context).colorScheme.errorContainer,
              content: Text(
                'Location sharing issue: $_locationError',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => unawaited(_startLocationSharing()),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(
                      context,
                    ).colorScheme.onErrorContainer,
                  ),
                  child: const Text('Retry'),
                ),
              ],
            ),
          Expanded(
            child: orders.when(
              loading: () => const Center(
                child: PickAppTruckLoader(message: 'Loading deliveries'),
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
                      retry: () =>
                          ref.invalidate(riderOrdersProvider(widget.riderId)),
                    ),
                  ),
                ),
              ),
              data: (items) {
                final hasActiveDelivery = items.any(
                  (order) =>
                      order.deliveryStatus == DeliveryStatus.accepted ||
                      order.deliveryStatus == DeliveryStatus.pickingUp ||
                      order.deliveryStatus == DeliveryStatus.inTransit,
                );
                return SafeArea(
                  top: false,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _RiderEarningsCard(riderId: widget.riderId),
                      const SizedBox(height: 16),
                      if (items.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(
                            child: Text(
                              'No rider requests or active deliveries.',
                            ),
                          ),
                        )
                      else
                        for (final order in items)
                          _orderCard(
                            context,
                            order,
                            canAccept:
                                !hasActiveDelivery && _acceptingOrderId == null,
                            isAccepting: _acceptingOrderId == order.id,
                          ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _orderCard(
    BuildContext context,
    Order order, {
    required bool canAccept,
    required bool isAccepting,
  }) {
    final pending = order.deliveryStatus == DeliveryStatus.pending;
    final shortId = order.id.length >= 8 ? order.id.substring(0, 8) : order.id;
    final address = order.deliveryAddress.trim().isEmpty
        ? 'No delivery address provided'
        : order.deliveryAddress;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Order $shortId',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(address),
            const SizedBox(height: 6),
            Text(
              _statusLabel(order.deliveryStatus),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            if (order.riderPayoutZmw > 0) ...[
              const SizedBox(height: 8),
              RiderPayoutAmount(
                grossAmountZmw: order.deliveryFeeZmw,
                platformCutZmw: order.platformDeliveryCutZmw,
                netAmountZmw: order.riderPayoutZmw,
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: pending
                  ? FilledButton(
                      onPressed: canAccept
                          ? () => _acceptOrder(order.id)
                          : null,
                      child: isAccepting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              canAccept
                                  ? 'Accept delivery'
                                  : 'Complete active delivery first',
                            ),
                    )
                  : OutlinedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => TrackingScreen(orderId: order.id),
                        ),
                      ),
                      child: const Text('Open delivery'),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _acceptOrder(String orderId) async {
    if (_acceptingOrderId != null) return;
    setState(() => _acceptingOrderId = orderId);
    try {
      await ref.read(orderRepositoryProvider).acceptOrder(orderId);
      ref.invalidate(riderOrdersProvider(widget.riderId));
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TrackingScreen(orderId: orderId),
          ),
        );
      }
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'orders.accept_delivery',
        context: {'orderId': orderId},
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppFailure.from(error).message)));
      }
    } finally {
      if (mounted) setState(() => _acceptingOrderId = null);
    }
  }

  String _statusLabel(DeliveryStatus status) => switch (status) {
    DeliveryStatus.pending => 'Rider acceptance required',
    DeliveryStatus.accepted => 'Accepted',
    DeliveryStatus.pickingUp => 'Picking up',
    DeliveryStatus.inTransit => 'In transit',
    DeliveryStatus.delivered => 'Delivered',
  };
}

class _RiderEarningsCard extends ConsumerWidget {
  const _RiderEarningsCard({required this.riderId});

  final String riderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payouts = ref.watch(riderPayoutsProvider(riderId));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Delivery earnings',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh earnings',
                  onPressed: () =>
                      ref.invalidate(riderPayoutsProvider(riderId)),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            payouts.when(
              loading: () => const LinearProgressIndicator(),
              error: (error, stackTrace) => AppErrorNotice(
                compact: true,
                error: error,
                onAction: () => ref.invalidate(riderPayoutsProvider(riderId)),
              ),
              data: (entries) {
                final settled = entries
                    .where(
                      (entry) =>
                          const {'settled', 'paid'}.contains(entry.status),
                    )
                    .toList(growable: false);
                final inProgress = entries
                    .where(
                      (entry) => const {
                        'accrued',
                        'queued',
                        'processing',
                      }.contains(entry.status),
                    )
                    .toList(growable: false);
                final failed = entries
                    .where((entry) => entry.status == 'failed')
                    .toList(growable: false);
                double sum(double Function(RiderPayout entry) value) => settled
                    .fold<double>(0, (total, entry) => total + value(entry));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _EarningsAmount(
                      label: 'Settled delivery amount',
                      amount: sum((entry) => entry.grossAmountZmw),
                    ),
                    _EarningsAmount(
                      label: 'PickApp cut',
                      amount: sum((entry) => entry.platformCutZmw),
                    ),
                    _EarningsAmount(
                      label: 'Received by you',
                      amount: sum((entry) => entry.netAmountZmw),
                    ),
                    if (inProgress.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'In progress',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      for (final entry in inProgress.take(3))
                        _RiderEarningsEntry(
                          entry: entry,
                          statusLabel: 'In progress',
                        ),
                    ],
                    if (failed.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Needs attention',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      for (final entry in failed.take(3))
                        _RiderEarningsEntry(
                          entry: entry,
                          statusLabel: 'Needs attention',
                        ),
                    ],
                    if (settled.isNotEmpty) ...[
                      const Divider(height: 24),
                      Text(
                        'Recent settled deliveries',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      for (final entry in settled.take(3))
                        _RiderEarningsEntry(
                          entry: entry,
                          statusLabel: 'Received',
                        ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _RiderEarningsEntry extends StatelessWidget {
  const _RiderEarningsEntry({required this.entry, required this.statusLabel});

  final RiderPayout entry;
  final String statusLabel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Order ${entry.orderId.length > 8 ? entry.orderId.substring(0, 8) : entry.orderId}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            Text(statusLabel, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        Text(
          'K ${entry.grossAmountZmw.toStringAsFixed(2)} gross − '
          'K ${entry.platformCutZmw.toStringAsFixed(2)} cut = '
          'K ${entry.netAmountZmw.toStringAsFixed(2)} net',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

class _EarningsAmount extends StatelessWidget {
  const _EarningsAmount({required this.label, required this.amount});

  final String label;
  final double amount;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(
          'K ${amount.toStringAsFixed(2)}',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}
