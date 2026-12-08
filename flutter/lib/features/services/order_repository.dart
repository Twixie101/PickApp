import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pickapp/features/customer/models/cart_item.dart';
import 'package:pickapp/features/customer/services/mobile_money_payment_service.dart';
import 'package:pickapp/features/customer/services/delivery_pricing.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/models/user_model.dart';

final orderRepositoryProvider = Provider<OrderRepository>(
  (ref) => OrderRepository(Supabase.instance.client),
);

class OrderRepository {
  const OrderRepository(this._client);

  final SupabaseClient _client;

  Future<List<Product>> loadCatalog() async {
    final rows = await _client
        .from('products')
        .select('*, vendors!inner(name, zone)')
        .eq('vendors.is_active', true)
        .eq('vendors.is_open', true)
        .order('name');
    return rows.map((row) => Product.fromJson(row)).toList();
  }

  Future<List<Vendor>> loadStoreDirectory() async {
    final rows = await _client
        .from('vendors')
        .select()
        .eq('is_active', true)
        .order('name');
    return rows.map(Vendor.fromJson).toList();
  }

  Future<List<Product>> loadStoreProducts(String vendorId) async {
    final rows = await _client
        .from('products')
        .select()
        .eq('vendor_id', vendorId)
        .order('name');
    return rows.map(Product.fromJson).toList();
  }

  Future<List<OrderItem>> loadOrderItems(String orderId) async {
    final order = await _client
        .from('orders')
        .select('batch_id')
        .eq('id', orderId)
        .maybeSingle();
    if (order == null) return const [];

    final batchId = order['batch_id']?.toString();
    final orderIds = batchId == null || batchId.isEmpty
        ? [orderId]
        : (await _client.from('orders').select('id').eq('batch_id', batchId))
              .map((row) => row['id'].toString())
              .toList();
    if (orderIds.isEmpty) orderIds.add(orderId);
    final rows = await _client
        .from('order_items')
        .select('*, products(name, category)')
        .inFilter('order_id', orderIds)
        .order('created_at');
    return rows.map(OrderItem.fromJson).toList();
  }

  Future<List<RiderPresence>> loadAvailableRiders() async {
    final freshSince = DateTime.now().toUtc().subtract(
      const Duration(minutes: 2),
    );
    final rows = await _client
        .from('rider_presence')
        .select(
          'rider_id, display_name, is_available, latitude, longitude, updated_at',
        )
        .eq('is_available', true)
        .gte('updated_at', freshSince.toIso8601String())
        .order('display_name');
    return rows.map((row) => RiderPresence.fromJson(row)).toList();
  }

  Future<List<VendorPickupLocation>> loadVendorPickupLocations(
    Set<String> productIds,
  ) async {
    if (productIds.isEmpty) return const [];

    final result = await _client.rpc(
      'get_vendor_pickup_locations',
      params: {'p_product_ids': productIds.toList()},
    );
    if (result is! List) {
      throw const FormatException('Vendor pickup lookup returned invalid data');
    }

    return result.map((row) {
      if (row is! Map) {
        throw const FormatException('Vendor pickup row is invalid');
      }
      final rawVendorId = row['vendor_id'];
      final vendorId = rawVendorId?.toString().trim();
      final latitude = _readDouble(row['latitude']);
      final longitude = _readDouble(row['longitude']);
      if (vendorId == null ||
          vendorId.isEmpty ||
          latitude == null ||
          longitude == null) {
        throw const FormatException('Vendor pickup coordinates are invalid');
      }
      return VendorPickupLocation(
        vendorId: vendorId,
        location: LocationPoint(latitude: latitude, longitude: longitude),
        isFallback: row['is_fallback'] == true,
      );
    }).toList();
  }

  Future<List<String>> createCustomerOrders({
    required Map<String, int> quantities,
    List<CartItem> cartItems = const [],
    required String deliveryAddress,
    required String requestedRiderId,
    double? latitude,
    double? longitude,
    required DeliveryQuote deliveryQuote,
    required String paymentMethod,
  }) async {
    try {
      final result = await _client.rpc(
        'create_customer_orders_with_payment',
        params: {
          'p_items': cartItems.isEmpty
              ? quantities.entries
                    .map(
                      (entry) => {
                        'product_id': entry.key,
                        'quantity': entry.value,
                        'selected_options': <String, dynamic>{},
                      },
                    )
                    .toList()
              : cartItems
                    .map(
                      (item) => {
                        'product_id': item.product.id,
                        'quantity': item.quantity,
                        'selected_options': item.selectedOptions,
                      },
                    )
                    .toList(),
          'p_delivery_address': deliveryAddress,
          'p_requested_rider': requestedRiderId,
          'p_delivery_latitude': latitude,
          'p_delivery_longitude': longitude,
          'p_delivery_fee': deliveryQuote.deliveryFeeZmw,
          'p_payment_method': paymentMethod,
          'p_estimated_route_km': deliveryQuote.estimatedRouteKm,
          'p_base_delivery_fee_zmw':
              deliveryQuote.baseAndDistanceDeliveryFeeZmw,
          'p_out_of_zone_pickup_fee_zmw': deliveryQuote.outOfZonePickupFeeZmw,
          'p_pickup_distance_from_cma_km':
              deliveryQuote.pickupDistanceFromCmaKm,
          'p_out_of_zone_pickup_km': deliveryQuote.outOfZonePickupKm,
          'p_rider_commission_zmw': null,
          'p_rider_net_payout_zmw': null,
        },
      );
      if (result is! List) {
        throw const FormatException(
          'Order creation returned an invalid result',
        );
      }

      final orderIds = <String>[];
      for (final row in result) {
        if (row is Map) {
          final rawId = row['order_id'] ?? row['id'];
          final id = rawId?.toString().trim();
          if (id != null && id.isNotEmpty) {
            orderIds.add(id);
          }
        } else if (row is String && row.trim().isNotEmpty) {
          orderIds.add(row.trim());
        }
      }

      if (orderIds.isEmpty) {
        throw const FormatException('Order creation returned no order IDs');
      }

      return orderIds;
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'orders.create_rpc',
        context: {'riderId': requestedRiderId},
      );
      rethrow;
    }
  }

  Future<Map<String, dynamic>> requestGoodsPayment({
    required MobileMoneyPaymentService paymentService,
    required String orderId,
    required String provider,
    required double goodsAmountZmw,
    required String idempotencyKey,
  }) async {
    final user = _client.auth.currentUser;
    final accessToken = _client.auth.currentSession?.accessToken;
    if (user == null || accessToken == null || accessToken.isEmpty) {
      throw StateError('Sign in before starting a payment.');
    }
    final profile = await _client
        .from('profiles')
        .select('phone')
        .eq('id', user.id)
        .maybeSingle();
    final phone = profile?['phone'];
    if (phone is! String || phone.trim().isEmpty) {
      throw const AppFailure(
        code: 'payment_phone_missing',
        message:
            'Add a mobile money phone number to your profile before paying.',
      );
    }

    return paymentService.requestGoodsPayment(
      accessToken: accessToken,
      orderId: orderId,
      provider: provider,
      phone: phone.trim(),
      goodsAmountZmw: goodsAmountZmw,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<void> cancelCustomerOrderBatch(String orderId) async {
    await _client.rpc(
      'cancel_customer_order_batch',
      params: {'p_order_id': orderId},
    );
  }

  Future<List<Order>> loadRiderOrders(String riderId) async {
    final rows = await _client
        .from('orders')
        .select()
        .eq('rider_id', riderId)
        .neq('status', 'CANCELLED')
        .inFilter('delivery_status', [
          'pending',
          'accepted',
          'picking_up',
          'in_transit',
        ])
        .order('created_at', ascending: false);
    return rows.map((row) => Order.fromJson(row)).toList();
  }

  Future<List<RiderPayout>> loadRiderPayouts(String riderId) async {
    final rows = await _client
        .from('order_payouts')
        .select(
          'order_id,amount_zmw,gross_amount_zmw,platform_cut_zmw,net_amount_zmw,status,created_at,settled_at',
        )
        .eq('payee_type', 'rider')
        .eq('payee_id', riderId)
        .order('created_at', ascending: false);
    return rows.map((row) => RiderPayout.fromJson(row)).toList();
  }

  Stream<List<Order>> watchRiderOrders(String riderId) {
    final stream = _client
        .from('orders')
        .stream(primaryKey: ['id'])
        .eq('rider_id', riderId)
        .map((rows) {
          final seenBatches = <String>{};
          final orders =
              rows
                  .map(Order.fromJson)
                  .where(
                    (order) =>
                        order.status != OrderStatus.cancelled &&
                        order.deliveryStatus != DeliveryStatus.delivered &&
                        seenBatches.add(order.batchId ?? order.id),
                  )
                  .toList()
                ..sort(
                  (a, b) =>
                      (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
                          .compareTo(
                            a.createdAt ??
                                DateTime.fromMillisecondsSinceEpoch(0),
                          ),
                );
          return orders;
        });
    return logStreamErrors(
      stream,
      operation: 'orders.watch_rider',
      context: {'riderId': riderId},
    );
  }

  Stream<List<Order>> watchCustomerOrders(String customerId) {
    final stream = _client
        .from('orders')
        .stream(primaryKey: ['id'])
        .eq('customer_id', customerId)
        .map((rows) {
          final orders = rows.map(Order.fromJson).toList()
            ..sort(
              (a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
                  .compareTo(
                    a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
                  ),
            );
          return orders;
        });
    return logStreamErrors(
      stream,
      operation: 'orders.watch_customer',
      context: {'customerId': customerId},
    );
  }

  Stream<Order?> watchOrder(String orderId) {
    final stream = _client
        .from('orders')
        .stream(primaryKey: ['id'])
        .eq('id', orderId)
        .map((rows) => rows.isEmpty ? null : Order.fromJson(rows.first));
    return logStreamErrors(
      stream,
      operation: 'orders.watch_one',
      context: {'orderId': orderId},
      includeCauseDetails: true,
    );
  }

  Stream<RiderPresence?> watchRiderPresence(String riderId) {
    final stream = _client
        .from('rider_presence')
        .stream(primaryKey: ['rider_id'])
        .eq('rider_id', riderId)
        .map(
          (rows) => rows.isEmpty ? null : RiderPresence.fromJson(rows.first),
        );
    return logStreamErrors(
      stream,
      operation: 'rider_presence.watch',
      context: {'riderId': riderId},
      includeCauseDetails: true,
    );
  }

  Stream<List<OrderMessage>> watchMessages(String orderId) {
    final stream = _client
        .from('order_messages')
        .stream(primaryKey: ['id'])
        .eq('order_id', orderId)
        .map((rows) {
          final messages = rows.map(OrderMessage.fromJson).toList()
            ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
          return messages;
        });
    return logStreamErrors(
      stream,
      operation: 'order_messages.watch',
      context: {'orderId': orderId},
    );
  }

  Future<void> acceptOrder(String orderId) async {
    await _client.rpc('accept_delivery_order', params: {'p_order_id': orderId});
  }

  Future<void> advanceDeliveryStatus(
    String orderId,
    DeliveryStatus nextStatus,
  ) async {
    await _client.rpc(
      'advance_delivery_status',
      params: {
        'p_order_id': orderId,
        'p_next_status': deliveryStatusDbName(nextStatus),
      },
    );
  }

  Future<void> submitPickupProof({
    required String orderId,
    required String photoPath,
  }) async {
    await _client.rpc(
      'submit_pickup_proof',
      params: {'p_order_id': orderId, 'p_photo_url': photoPath},
    );
  }

  Future<void> respondPickupProof({
    required String orderId,
    required bool approved,
    String? reason,
  }) async {
    await _client.rpc(
      'respond_pickup_proof',
      params: {
        'p_order_id': orderId,
        'p_approved': approved,
        'p_reason': reason,
      },
    );
  }

  Future<void> submitDropoffProof({
    required String orderId,
    required String photoPath,
    required double latitude,
    required double longitude,
  }) async {
    await _client.rpc(
      'submit_dropoff_proof',
      params: {
        'p_order_id': orderId,
        'p_photo_url': photoPath,
        'p_lat': latitude,
        'p_lng': longitude,
      },
    );
  }

  Future<void> confirmOrderDelivery(String orderId) async {
    await _client.rpc(
      'confirm_order_delivery',
      params: {'p_order_id': orderId},
    );
  }

  Future<({String displayName, String? phone})> getOrderCustomerContact(
    String orderId,
  ) async {
    final result = await _client.rpc(
      'get_order_customer_contact',
      params: {'p_order_id': orderId},
    );
    final row = result is List
        ? (result.isEmpty ? null : result.first)
        : result;
    if (row is! Map) {
      throw const FormatException('Customer contact response is invalid');
    }
    final displayName = row['display_name']?.toString().trim();
    final phone = row['phone']?.toString().trim();
    return (
      displayName: displayName == null || displayName.isEmpty
          ? 'Customer'
          : displayName,
      phone: phone == null || phone.isEmpty ? null : phone,
    );
  }

  Future<void> sendTextMessage(String orderId, String text) async {
    final body = text.trim();
    if (body.isEmpty) return;
    await _client.from('order_messages').insert({
      'order_id': orderId,
      'sender_id': _requireUserId(),
      'message_type': 'text',
      'body': body,
    });
  }

  Future<void> sendVerificationPhoto({
    required String orderId,
    required VerificationType verificationType,
    required String photoPath,
    required double latitude,
    required double longitude,
    required DateTime capturedAt,
  }) async {
    await _client.from('order_messages').insert({
      'order_id': orderId,
      'sender_id': _requireUserId(),
      'message_type': 'verification_photo',
      'body': verificationType == VerificationType.pickup
          ? 'Pickup verified'
          : 'Drop-off verified',
      'photo_path': photoPath,
      'verification_type': verificationType.name,
      'lat': latitude,
      'lng': longitude,
      'captured_at': capturedAt.toUtc().toIso8601String(),
    });
  }

  Future<void> setRiderAvailable({
    required String displayName,
    required double latitude,
    required double longitude,
    String? avatarUrl,
  }) async {
    final riderId = _requireUserId();
    await _client.from('rider_presence').upsert({
      'rider_id': riderId,
      'display_name': displayName,
      'avatar_url': avatarUrl,
      'is_available': true,
      'latitude': latitude,
      'longitude': longitude,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'rider_id');
  }

  Future<void> updateRiderAvatar(String avatarUrl) async {
    final riderId = _requireUserId();
    await _client
        .from('profiles')
        .update({'avatar_url': avatarUrl})
        .eq('id', riderId);
    await _client
        .from('rider_presence')
        .update({'avatar_url': avatarUrl})
        .eq('rider_id', riderId);
  }

  Future<void> updateRiderLocation(LocationPoint point) async {
    final riderId = _requireUserId();
    await _client.from('rider_presence').upsert({
      'rider_id': riderId,
      'latitude': point.latitude,
      'longitude': point.longitude,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'rider_id');
  }

  String _requireUserId() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw StateError('Sign in is required');
    return userId;
  }

  static double? _readDouble(dynamic value) {
    final parsed = value is num
        ? value.toDouble()
        : value is String
        ? double.tryParse(value)
        : null;
    return parsed != null && parsed.isFinite ? parsed : null;
  }
}
