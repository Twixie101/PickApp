import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pickapp/features/rider/widgets/rider_payout_amount.dart';
import 'package:pickapp/shared/models/order_model.dart';

void main() {
  test('Order.fromJson maps subtotal_zmw to the vendor amount', () {
    final order = Order.fromJson({
      'id': 'order-id',
      'customer_id': 'customer-id',
      'vendor_id': 'vendor-id',
      'subtotal_zmw': 250.00,
      'total_zmw': 288.00,
    });

    expect(order.vendorAmountZmw, 250);
    expect(order.totalAmount, 288);
  });

  test('Order.fromJson uses persisted split fields for rider earnings', () {
    final order = Order.fromJson({
      'id': 'order-id',
      'platform_delivery_cut_zmw': '2.25',
      'rider_payout_zmw': '12.75',
      'rider_commission_zmw': '1.80',
      'rider_net_payout_zmw': '10.20',
    });

    expect(order.platformDeliveryCutZmw, 2.25);
    expect(order.riderPayoutZmw, 12.75);
    expect(order.riderCommissionZmw, 2.25);
    expect(order.riderNetPayoutZmw, 12.75);
  });

  test('Order.fromJson maps legacy awaiting_rider and pending statuses', () {
    final order = Order.fromJson({
      'id': 'order-id',
      'customer_id': 'customer-id',
      'vendor_id': 'vendor-id',
      'status': 'awaiting_rider',
      'delivery_status': 'pending',
      'total_zmw': 288,
    });

    expect(order.status, OrderStatus.pendingPayment);
    expect(order.deliveryStatus, DeliveryStatus.pending);
  });

  test('Order.fromJson maps delivered status strings', () {
    final order = Order.fromJson({
      'id': 'order-id',
      'customer_id': 'customer-id',
      'vendor_id': 'vendor-id',
      'status': 'delivered',
      'delivery_status': 'delivered',
      'total_zmw': 288,
    });

    expect(order.status, OrderStatus.deliveredVerified);
    expect(order.deliveryStatus, DeliveryStatus.delivered);
  });

  test('Order.fromJson tolerates malformed optional fields', () {
    final order = Order.fromJson({
      'id': 42,
      'customer_id': null,
      'vendor_id': ['unexpected'],
      'status': {'unknown': true},
      'delivery_status': 'future_status',
      'total_zmw': 'NaN',
      'delivery_fee_zmw': '12.50',
      'delivery_latitude': double.infinity,
      'created_at': 'not-a-date',
    });

    expect(order.id, '42');
    expect(order.status, OrderStatus.pendingPayment);
    expect(order.deliveryStatus, DeliveryStatus.pending);
    expect(order.totalAmount, 0);
    expect(order.deliveryFeeZmw, 12.5);
    expect(order.deliveryLatitude, isNull);
    expect(order.createdAt, isNull);
  });

  test(
    'Order.fromJson parses delivery proof fields and tolerates bad values',
    () {
      final order = Order.fromJson({
        'id': 'order-id',
        'pickup_photo_url': 'orders/pickup.jpg',
        'pickup_photo_uploaded_at': '2026-12-02T09:00:00Z',
        'pickup_confirmation_status': 'awaiting_client',
        'pickup_confirmed_at': 'invalid',
        'pickup_rejection_reason': null,
        'dropoff_photo_url': 'orders/dropoff.jpg',
        'dropoff_photo_uploaded_at': '2026-12-02T10:00:00Z',
        'dropoff_lat': '-15.4',
        'dropoff_lng': '28.3',
        'delivery_confirmed_at': '2026-12-02T10:05:00Z',
      });

      expect(order.pickupPhotoUrl, 'orders/pickup.jpg');
      expect(order.pickupConfirmationStatus, 'awaiting_client');
      expect(order.pickupConfirmedAt, isNull);
      expect(order.dropoffLatitude, -15.4);
      expect(order.dropoffLongitude, 28.3);
      expect(order.deliveryConfirmedAt, isNotNull);
    },
  );

  test('OrderItem.fromJson preserves selected options with missing values', () {
    final item = OrderItem.fromJson({
      'id': 'item-id',
      'selected_options': {'size': 'L', 'color': 'Green'},
      'products': {'name': 'Shirt', 'category': 'Clothing'},
    });

    expect(item.selectedOptions, {'size': 'L', 'color': 'Green'});
    expect(item.productName, 'Shirt');
    expect(item.productCategory, 'Clothing');
  });

  test('OrderItem.fromJson falls back to snapshot when product is missing', () {
    final item = OrderItem.fromJson({
      'id': 'item-id',
      'order_id': 'order-id',
      'product_id': null,
      'quantity': 2,
      'unit_price_zmw': 45.5,
      'product_name_snapshot': 'Archived shirt',
      'products': null,
      'selected_options': null,
    });

    expect(item.productName, 'Archived shirt');
    expect(item.quantity, 2);
    expect(item.unitPrice, 45.5);
    expect(item.selectedOptions, isEmpty);
  });

  test(
    'RiderPresence.fromJson leaves missing or malformed coordinates null',
    () {
      final presence = RiderPresence.fromJson({
        'rider_id': 'rider-id',
        'display_name': 'Rider',
        'latitude': 'not-a-coordinate',
        'longitude': null,
      });

      expect(presence.latitude, isNull);
      expect(presence.longitude, isNull);
    },
  );

  test('PaymentTransaction.fromJson recognizes failed payment status', () {
    final transaction = PaymentTransaction.fromJson({
      'id': 'transaction-id',
      'order_id': 'order-id',
      'amount_zmw': '50.00',
      'provider': 'mtn_momo',
      'provider_reference': 'mtn-ref',
      'status': 'failed',
    });

    expect(transaction.status, PaymentStatus.failed);
    expect(transaction.amountZmw, 50);
    expect(transaction.providerReference, 'mtn-ref');
  });

  test('RiderPayout.fromJson parses split amounts and settlement time', () {
    final payout = RiderPayout.fromJson({
      'order_id': 'order-id',
      'gross_amount_zmw': '38.00',
      'platform_cut_zmw': '5.70',
      'net_amount_zmw': '32.30',
      'amount_zmw': '32.30',
      'status': 'settled',
      'settled_at': '2026-12-03T19:18:28Z',
    });

    expect(payout.orderId, 'order-id');
    expect(payout.grossAmountZmw, 38);
    expect(payout.platformCutZmw, 5.7);
    expect(payout.netAmountZmw, 32.3);
    expect(payout.amountZmw, 32.3);
    expect(payout.status, 'settled');
    expect(payout.settledAt, DateTime.parse('2026-12-03T19:18:28Z'));
  });

  test(
    'Order parses order_type, new mode fields, and extended OrderStatus values',
    () {
      final externalOrder = Order.fromJson({
        'id': 'ext-1',
        'order_type': 'external_merchant',
        'status': 'RECEIPT_SUBMITTED',
        'pickup_instructions': 'Blue gate near Levy Mall',
        'dropoff_instructions': 'Call at security desk',
        'declared_value_zmw': '180.50',
        'receipt_photo_url': 'orders/ext-1/receipt.jpg',
      });
      expect(externalOrder.orderType, OrderType.externalMerchant);
      expect(externalOrder.status, OrderStatus.receiptSubmitted);
      expect(externalOrder.pickupInstructions, 'Blue gate near Levy Mall');
      expect(externalOrder.dropoffInstructions, 'Call at security desk');
      expect(externalOrder.declaredValueZmw, 180.5);
      expect(externalOrder.receiptPhotoUrl, 'orders/ext-1/receipt.jpg');
      expect(externalOrder.toJson()['order_type'], 'external_merchant');
      expect(externalOrder.toJson()['status'], 'RECEIPT_SUBMITTED');

      final p2pOrder = Order.fromJson({
        'id': 'p2p-1',
        'order_type': 'peer_to_peer',
        'status': 'AT_PICKUP',
        'recipient_phone': '+260970000000',
        'handoff_otp': '4821',
      });
      expect(p2pOrder.orderType, OrderType.peerToPeer);
      expect(p2pOrder.status, OrderStatus.atPickup);
      expect(p2pOrder.recipientPhone, '+260970000000');
      expect(p2pOrder.handoffOtp, '4821');
      expect(
        Order.fromJson({'id': 's1', 'status': 'PICKED_UP'}).status,
        OrderStatus.pickedUp,
      );
      expect(
        Order.fromJson({'id': 's2', 'status': 'IN_TRANSIT'}).status,
        OrderStatus.inTransit,
      );
      expect(
        Order.fromJson({'id': 's3', 'status': 'DELIVERED'}).status,
        OrderStatus.delivered,
      );
    },
  );

  testWidgets('rider payout label shows gross, cut, and net clearly', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: RiderPayoutAmount(
          grossAmountZmw: 38,
          platformCutZmw: 5.7,
          netAmountZmw: 32.3,
        ),
      ),
    );

    expect(
      find.text(
        'Estimated split: K 38.00 gross − K 5.70 PickApp cut = K 32.30 net',
      ),
      findsOneWidget,
    );
  });
}
