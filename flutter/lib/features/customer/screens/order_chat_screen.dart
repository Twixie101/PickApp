import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/rider/providers/rider_providers.dart';
import 'package:pickapp/features/services/order_repository.dart';
import 'package:pickapp/features/widgets/geo_tagged_camera_widget.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';

class OrderChatScreen extends ConsumerStatefulWidget {
  const OrderChatScreen({super.key, required this.order});

  final Order order;

  @override
  ConsumerState<OrderChatScreen> createState() => _OrderChatScreenState();
}

class _OrderChatScreenState extends ConsumerState<OrderChatScreen> {
  final _messageController = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref
          .read(orderRepositoryProvider)
          .sendTextMessage(widget.order.id, text);
      _messageController.clear();
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'order_messages.send',
        context: {'orderId': widget.order.id},
        includeCauseDetails: true,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppFailure.from(error).message),
            action: SnackBarAction(label: 'Retry', onPressed: _sendMessage),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _captureVerification(VerificationType type) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GeoTaggedCameraWidget(
          orderId: widget.order.id,
          verificationType: type,
          onVerificationComplete:
              (photoPath, latitude, longitude, metadata) async {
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

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(orderMessagesProvider(widget.order.id));
    final order =
        ref.watch(orderStreamProvider(widget.order.id)).valueOrNull ??
        widget.order;
    final currentUserId = ref.watch(authProvider).valueOrNull?.id;
    final isAssignedRider =
        currentUserId != null && currentUserId == order.riderId;
    final verificationType = switch (order.deliveryStatus) {
      DeliveryStatus.pickingUp
          when order.pickupConfirmationStatus != 'awaiting_client' &&
              order.pickupConfirmationStatus != 'confirmed' =>
        VerificationType.pickup,
      DeliveryStatus.inTransit when order.dropoffPhotoUrl == null =>
        VerificationType.dropoff,
      _ => null,
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Order chat')),
      body: Column(
        children: [
          if (isAssignedRider && verificationType != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _captureVerification(verificationType),
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: Text(
                    verificationType == VerificationType.pickup
                        ? 'Take pickup verification photo'
                        : 'Take drop-off verification photo',
                  ),
                ),
              ),
            ),
          Expanded(
            child: messages.when(
              loading: () => const Center(
                child: PickAppTruckLoader(message: 'Loading order chat'),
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
                      retry: () => ref.invalidate(
                        orderMessagesProvider(widget.order.id),
                      ),
                    ),
                  ),
                ),
              ),
              data: (items) => items.isEmpty
                  ? const Center(
                      child: Text('Messages and delivery photos appear here.'),
                    )
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.all(16),
                      itemCount: items.length,
                      itemBuilder: (context, index) => _MessageBubble(
                        message: items[index],
                        isMine: items[index].senderId == currentUserId,
                      ),
                    ),
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    enabled: !_sending,
                    textCapitalization: TextCapitalization.sentences,
                    minLines: 1,
                    maxLines: 4,
                    onSubmitted: (_) => _sendMessage(),
                    decoration: const InputDecoration(
                      hintText: 'Write a message',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Send message',
                  onPressed: _sending ? null : _sendMessage,
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends ConsumerWidget {
  const _MessageBubble({required this.message, required this.isMine});

  final OrderMessage message;
  final bool isMine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final photoUrl = message.photoPath == null
        ? null
        : ref.watch(verificationPhotoUrlProvider(message.photoPath!));
    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Card(
          color: isMine
              ? colorScheme.primaryContainer
              : colorScheme.surfaceContainerHigh,
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (message.isPhoto && photoUrl != null) ...[
                  photoUrl.when(
                    loading: () => const SizedBox(
                      height: 100,
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (error, _) => SizedBox(
                      height: 100,
                      child: Center(
                        child: AppErrorNotice(
                          compact: true,
                          error: error,
                          onAction: () => recoverAppFailure(
                            error,
                            refreshSession: () => ref
                                .read(authProvider.notifier)
                                .refreshSession(),
                            retry: () => ref.invalidate(
                              verificationPhotoUrlProvider(message.photoPath!),
                            ),
                          ),
                        ),
                      ),
                    ),
                    data: (url) => ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.network(
                        url,
                        width: 280,
                        height: 180,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox(
                          height: 100,
                          child: Center(
                            child: Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (message.body != null) Text(message.body!),
                if (message.isPhoto && message.latitude != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${message.verificationType?.name == 'pickup' ? 'Pickup' : 'Drop-off'} · '
                    '${message.latitude!.toStringAsFixed(5)}, '
                    '${message.longitude!.toStringAsFixed(5)}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Text(
                    'Captured ${message.capturedAt?.toLocal().toString() ?? 'time unavailable'}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    TimeOfDay.fromDateTime(
                      message.createdAt.toLocal(),
                    ).format(context),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
