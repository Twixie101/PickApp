import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/notifications/order_notification_payload.dart';

void main() {
  test('parses a tracking payload with the notification and order IDs', () {
    final payload = OrderNotificationPayload.tryParse({
      'notificationId': 'notification-1',
      'orderId': 'order-1',
      'targetScreen': 'tracking',
    });

    expect(payload?.notificationId, 'notification-1');
    expect(payload?.orderId, 'order-1');
    expect(payload?.targetScreen, 'tracking');
  });

  test('rejects malformed or unsupported navigation payloads', () {
    expect(OrderNotificationPayload.tryParse({'orderId': 'order-1'}), isNull);
    expect(
      OrderNotificationPayload.tryParse({
        'notificationId': 'notification-1',
        'orderId': 'order-1',
        'targetScreen': 'unsupported',
      }),
      isNull,
    );
  });

  test('suppresses an in-app banner for the order already being tracked', () {
    const payload = OrderNotificationPayload(
      notificationId: 'notification-1',
      orderId: 'order-1',
    );

    expect(
      shouldShowOrderNotification(payload: payload, activeOrderId: 'order-1'),
      isFalse,
    );
    expect(
      shouldShowOrderNotification(payload: payload, activeOrderId: null),
      isTrue,
    );
  });
}
