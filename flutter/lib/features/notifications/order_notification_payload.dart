class OrderNotificationPayload {
  const OrderNotificationPayload({
    required this.notificationId,
    required this.orderId,
    this.targetScreen = 'tracking',
  });

  final String notificationId;
  final String orderId;
  final String targetScreen;

  static OrderNotificationPayload? tryParse(Map<Object?, Object?> data) {
    final notificationId = data['notificationId']?.toString().trim();
    final orderId = data['orderId']?.toString().trim();
    final targetScreen = data['targetScreen']?.toString().trim();
    if (notificationId == null ||
        notificationId.isEmpty ||
        orderId == null ||
        orderId.isEmpty ||
        (targetScreen != null &&
            targetScreen.isNotEmpty &&
            targetScreen != 'tracking')) {
      return null;
    }

    return OrderNotificationPayload(
      notificationId: notificationId,
      orderId: orderId,
    );
  }
}

bool shouldShowOrderNotification({
  required OrderNotificationPayload payload,
  required String? activeOrderId,
}) => activeOrderId != payload.orderId;
