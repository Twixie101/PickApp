enum OrderType { catalog, externalMerchant, peerToPeer }

enum OrderStatus {
  pendingPayment,
  inEscrow,
  atPickup,
  receiptSubmitted,
  pickedUp,
  pickedUpVerified,
  inTransit,
  delivered,
  deliveredVerified,
  releasedToVendor,
  disputed,
  cancelled,
}

enum PaymentStatus { pending, paid, failed, refunded }

enum VerificationType { pickup, dropoff }

enum DeliveryStatus { pending, accepted, pickingUp, inTransit, delivered }

class LocationPoint {
  const LocationPoint({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

String orderTypeDbName(OrderType type) => switch (type) {
  OrderType.catalog => 'catalog',
  OrderType.externalMerchant => 'external_merchant',
  OrderType.peerToPeer => 'peer_to_peer',
};

OrderType _orderTypeFromJson(dynamic value) {
  switch (value?.toString().trim().toLowerCase()) {
    case 'external_merchant':
    case 'externalmerchant':
      return OrderType.externalMerchant;
    case 'peer_to_peer':
    case 'peertopeer':
      return OrderType.peerToPeer;
    default:
      return OrderType.catalog;
  }
}

String _orderStatusDbName(OrderStatus status) => switch (status) {
  OrderStatus.pendingPayment => 'PENDING_PAYMENT',
  OrderStatus.inEscrow => 'IN_ESCROW',
  OrderStatus.atPickup => 'AT_PICKUP',
  OrderStatus.receiptSubmitted => 'RECEIPT_SUBMITTED',
  OrderStatus.pickedUp => 'PICKED_UP',
  OrderStatus.pickedUpVerified => 'PICKED_UP_VERIFIED',
  OrderStatus.inTransit => 'IN_TRANSIT',
  OrderStatus.delivered => 'DELIVERED',
  OrderStatus.deliveredVerified => 'DELIVERED_VERIFIED',
  OrderStatus.releasedToVendor => 'RELEASED_TO_VENDOR',
  OrderStatus.disputed => 'DISPUTED',
  OrderStatus.cancelled => 'CANCELLED',
};

String deliveryStatusDbName(DeliveryStatus status) => switch (status) {
  DeliveryStatus.pending => 'pending',
  DeliveryStatus.accepted => 'accepted',
  DeliveryStatus.pickingUp => 'picking_up',
  DeliveryStatus.inTransit => 'in_transit',
  DeliveryStatus.delivered => 'delivered',
};

T _enumFromName<T extends Enum>(Iterable<T> values, dynamic value, T fallback) {
  final name = value?.toString();
  for (final item in values) {
    if (item.name == name ||
        item.name.toUpperCase() == name?.replaceAll('_', '').toUpperCase()) {
      return item;
    }
  }
  return fallback;
}

OrderStatus _orderStatusFromJson(dynamic value) {
  final raw = value?.toString().trim() ?? '';
  switch (raw) {
    case 'AT_PICKUP':
      return OrderStatus.atPickup;
    case 'RECEIPT_SUBMITTED':
      return OrderStatus.receiptSubmitted;
    case 'PICKED_UP':
      return OrderStatus.pickedUp;
    case 'IN_TRANSIT':
      return OrderStatus.inTransit;
    case 'DELIVERED':
      return OrderStatus.delivered;
  }
  switch (raw.toLowerCase()) {
    case 'pending':
    case 'awaiting_rider':
      return OrderStatus.pendingPayment;
    case 'delivered':
      return OrderStatus.deliveredVerified;
    default:
      return _enumFromName(
        OrderStatus.values,
        value,
        OrderStatus.pendingPayment,
      );
  }
}

DeliveryStatus _deliveryStatusFromJson(dynamic value) {
  switch (value?.toString().trim().toLowerCase()) {
    case 'pending':
    case 'awaiting_rider':
      return DeliveryStatus.pending;
    default:
      return _enumFromName(
        DeliveryStatus.values,
        value,
        DeliveryStatus.pending,
      );
  }
}

double _toDouble(dynamic value) {
  final parsed = _toOptionalDouble(value);
  if (parsed != null) return parsed;
  return 0;
}

double? _toOptionalDouble(dynamic value) {
  final parsed = value is num
      ? value.toDouble()
      : value is String
      ? double.tryParse(value)
      : null;
  return parsed != null && parsed.isFinite ? parsed : null;
}

int _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

String _toNullableString(dynamic value) {
  if (value == null) return '';
  if (value is String) return value;
  return value.toString();
}

String? _toOptionalString(dynamic value) {
  if (value == null) return null;
  return value is String ? value : value.toString();
}

String _pickupConfirmationStatusFromJson(dynamic value) {
  switch (value?.toString().trim().toLowerCase()) {
    case 'awaiting_client':
    case 'confirmed':
    case 'rejected':
      return value.toString().trim().toLowerCase();
    default:
      return 'pending';
  }
}

Map<String, dynamic>? _toStringKeyedMap(dynamic value) {
  if (value is! Map) return null;
  return {
    for (final entry in value.entries)
      if (entry.key is String) entry.key as String: entry.value,
  };
}

DateTime? _parseDateTime(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String && value.isNotEmpty) return DateTime.tryParse(value);
  return null;
}

class Order {
  final String id;
  final String customerId;
  final String vendorId;
  final String? batchId;
  final String? riderId;
  final OrderType orderType;
  final OrderStatus status;
  final DeliveryStatus deliveryStatus;
  final String? pickupInstructions;
  final String? dropoffInstructions;
  final double? declaredValueZmw;
  final String? recipientPhone;
  final String? handoffOtp;
  final String? receiptPhotoUrl;
  final double totalAmount;
  final double vendorAmountZmw;
  final double deliveryFeeZmw;
  final double baseAndDistanceDeliveryFeeZmw;
  final double outOfZonePickupFeeZmw;
  final double deliveryDistanceKm;
  final double pickupDistanceFromCmaKm;
  final double outOfZonePickupKm;
  final double estimatedRouteKm;
  final double platformDeliveryCutZmw;
  final double riderPayoutZmw;
  final String deliveryAddress;
  final double? deliveryLatitude;
  final double? deliveryLongitude;
  final String? pickupPhotoUrl;
  final DateTime? pickupPhotoUploadedAt;
  final String pickupConfirmationStatus;
  final DateTime? pickupConfirmedAt;
  final String? pickupRejectionReason;
  final String? dropoffPhotoUrl;
  final DateTime? dropoffPhotoUploadedAt;
  final double? dropoffLatitude;
  final double? dropoffLongitude;
  final DateTime? deliveryConfirmedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  double get customerTotalAmount => vendorAmountZmw + deliveryFeeZmw;
  double? get dropoffLat => dropoffLatitude;
  double? get dropoffLng => dropoffLongitude;
  double get riderCommissionZmw => platformDeliveryCutZmw;
  double get riderNetPayoutZmw => riderPayoutZmw;

  Order({
    required this.id,
    required this.customerId,
    required this.vendorId,
    this.batchId,
    this.riderId,
    this.orderType = OrderType.catalog,
    required this.status,
    this.deliveryStatus = DeliveryStatus.pending,
    this.pickupInstructions,
    this.dropoffInstructions,
    this.declaredValueZmw,
    this.recipientPhone,
    this.handoffOtp,
    this.receiptPhotoUrl,
    required this.totalAmount,
    double? vendorAmountZmw,
    this.deliveryFeeZmw = 0,
    this.baseAndDistanceDeliveryFeeZmw = 0,
    this.outOfZonePickupFeeZmw = 0,
    this.deliveryDistanceKm = 0,
    this.pickupDistanceFromCmaKm = 0,
    this.outOfZonePickupKm = 0,
    this.estimatedRouteKm = 0,
    double? platformDeliveryCutZmw,
    double? riderPayoutZmw,
    double? riderCommissionZmw,
    double? riderNetPayoutZmw,
    required this.deliveryAddress,
    this.deliveryLatitude,
    this.deliveryLongitude,
    this.pickupPhotoUrl,
    this.pickupPhotoUploadedAt,
    this.pickupConfirmationStatus = 'pending',
    this.pickupConfirmedAt,
    this.pickupRejectionReason,
    this.dropoffPhotoUrl,
    this.dropoffPhotoUploadedAt,
    this.dropoffLatitude,
    this.dropoffLongitude,
    this.deliveryConfirmedAt,
    this.createdAt,
    this.updatedAt,
  }) : vendorAmountZmw = vendorAmountZmw ?? totalAmount,
       platformDeliveryCutZmw =
           platformDeliveryCutZmw ?? riderCommissionZmw ?? 0,
       riderPayoutZmw = riderPayoutZmw ?? riderNetPayoutZmw ?? 0;

  factory Order.fromJson(Map<String, dynamic> json) => Order(
    id: _toNullableString(json['id']),
    customerId: _toNullableString(json['customer_id']),
    vendorId: _toNullableString(json['vendor_id']),
    batchId:
        _toOptionalString(json['batch_id']) ??
        _toOptionalString(json['order_batch_id']),
    riderId: _toOptionalString(json['rider_id']),
    orderType: _orderTypeFromJson(json['order_type']),
    status: _orderStatusFromJson(json['status']),
    deliveryStatus: _deliveryStatusFromJson(json['delivery_status']),
    pickupInstructions: _toOptionalString(json['pickup_instructions']),
    dropoffInstructions: _toOptionalString(json['dropoff_instructions']),
    declaredValueZmw: _toOptionalDouble(json['declared_value_zmw']),
    recipientPhone: _toOptionalString(json['recipient_phone']),
    handoffOtp: _toOptionalString(json['handoff_otp']),
    receiptPhotoUrl: _toOptionalString(json['receipt_photo_url']),
    totalAmount: _toDouble(json['total_amount'] ?? json['total_zmw']),
    vendorAmountZmw: _toDouble(
      json['vendor_amount_zmw'] ??
          json['total_amount'] ??
          json['subtotal_zmw'] ??
          json['total_zmw'],
    ),
    deliveryFeeZmw: _toDouble(json['delivery_fee_zmw'] ?? json['delivery_fee']),
    baseAndDistanceDeliveryFeeZmw: _toDouble(
      json['base_delivery_fee_zmw'] ??
          json['delivery_fee_zmw'] ??
          json['delivery_fee'],
    ),
    outOfZonePickupFeeZmw: _toDouble(json['out_of_zone_pickup_fee_zmw']),
    deliveryDistanceKm: _toDouble(
      json['delivery_distance_km'] ?? json['estimated_route_km'],
    ),
    pickupDistanceFromCmaKm: _toDouble(json['pickup_distance_from_cma_km']),
    outOfZonePickupKm: _toDouble(json['out_of_zone_pickup_km']),
    estimatedRouteKm: _toDouble(json['estimated_route_km']),
    platformDeliveryCutZmw: _toDouble(
      json['platform_delivery_cut_zmw'] ?? json['rider_commission_zmw'],
    ),
    riderPayoutZmw: _toDouble(
      json['rider_payout_zmw'] ?? json['rider_net_payout_zmw'],
    ),
    deliveryAddress:
        _toOptionalString(json['delivery_address']) ??
        _toOptionalString(json['dropoff_address']) ??
        '',
    deliveryLatitude: _toOptionalDouble(
      json['delivery_latitude'] ?? json['dropoff_lat'],
    ),
    deliveryLongitude: _toOptionalDouble(
      json['delivery_longitude'] ?? json['dropoff_lng'],
    ),
    pickupPhotoUrl: _toOptionalString(json['pickup_photo_url']),
    pickupPhotoUploadedAt: _parseDateTime(json['pickup_photo_uploaded_at']),
    pickupConfirmationStatus: _pickupConfirmationStatusFromJson(
      json['pickup_confirmation_status'],
    ),
    pickupConfirmedAt: _parseDateTime(json['pickup_confirmed_at']),
    pickupRejectionReason: _toOptionalString(json['pickup_rejection_reason']),
    dropoffPhotoUrl: _toOptionalString(json['dropoff_photo_url']),
    dropoffPhotoUploadedAt: _parseDateTime(json['dropoff_photo_uploaded_at']),
    dropoffLatitude: _toOptionalDouble(json['dropoff_lat']),
    dropoffLongitude: _toOptionalDouble(json['dropoff_lng']),
    deliveryConfirmedAt: _parseDateTime(json['delivery_confirmed_at']),
    createdAt: _parseDateTime(json['created_at']),
    updatedAt: _parseDateTime(json['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'customer_id': customerId,
    'vendor_id': vendorId,
    'batch_id': batchId,
    'rider_id': riderId,
    'order_type': orderTypeDbName(orderType),
    'status': _orderStatusDbName(status),
    'delivery_status': deliveryStatusDbName(deliveryStatus),
    'pickup_instructions': pickupInstructions,
    'dropoff_instructions': dropoffInstructions,
    'declared_value_zmw': declaredValueZmw,
    'recipient_phone': recipientPhone,
    'handoff_otp': handoffOtp,
    'receipt_photo_url': receiptPhotoUrl,
    'total_amount': totalAmount,
    'vendor_amount_zmw': vendorAmountZmw,
    'delivery_fee': deliveryFeeZmw,
    'base_delivery_fee_zmw': baseAndDistanceDeliveryFeeZmw,
    'out_of_zone_pickup_fee_zmw': outOfZonePickupFeeZmw,
    'delivery_distance_km': deliveryDistanceKm,
    'pickup_distance_from_cma_km': pickupDistanceFromCmaKm,
    'out_of_zone_pickup_km': outOfZonePickupKm,
    'estimated_route_km': estimatedRouteKm,
    'platform_delivery_cut_zmw': platformDeliveryCutZmw,
    'rider_payout_zmw': riderPayoutZmw,
    'rider_commission_zmw': platformDeliveryCutZmw,
    'rider_net_payout_zmw': riderPayoutZmw,
    'delivery_address': deliveryAddress,
    'delivery_latitude': deliveryLatitude,
    'delivery_longitude': deliveryLongitude,
    'pickup_photo_url': pickupPhotoUrl,
    'pickup_photo_uploaded_at': pickupPhotoUploadedAt?.toIso8601String(),
    'pickup_confirmation_status': pickupConfirmationStatus,
    'pickup_confirmed_at': pickupConfirmedAt?.toIso8601String(),
    'pickup_rejection_reason': pickupRejectionReason,
    'dropoff_photo_url': dropoffPhotoUrl,
    'dropoff_photo_uploaded_at': dropoffPhotoUploadedAt?.toIso8601String(),
    'dropoff_lat': dropoffLatitude,
    'dropoff_lng': dropoffLongitude,
    'delivery_confirmed_at': deliveryConfirmedAt?.toIso8601String(),
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };
}

class RiderPresence {
  const RiderPresence({
    required this.riderId,
    required this.displayName,
    required this.isAvailable,
    this.latitude,
    this.longitude,
    this.avatarUrl,
    this.updatedAt,
  });

  final String riderId;
  final String displayName;
  final bool isAvailable;
  final double? latitude;
  final double? longitude;
  final String? avatarUrl;
  final DateTime? updatedAt;

  factory RiderPresence.fromJson(Map<String, dynamic> json) => RiderPresence(
    riderId: _toNullableString(json['rider_id']),
    displayName: _toOptionalString(json['display_name']) ?? 'Rider',
    isAvailable: json['is_available'] is bool
        ? json['is_available'] as bool
        : false,
    latitude: _toOptionalDouble(json['latitude'] ?? json['lat']),
    longitude: _toOptionalDouble(json['longitude'] ?? json['lng']),
    avatarUrl: _toOptionalString(json['avatar_url']),
    updatedAt: _parseDateTime(json['updated_at']),
  );
}

class RiderPayout {
  const RiderPayout({
    required this.orderId,
    required this.grossAmountZmw,
    required this.platformCutZmw,
    required this.netAmountZmw,
    required this.status,
    required this.createdAt,
    this.settledAt,
  });

  final String orderId;
  final double grossAmountZmw;
  final double platformCutZmw;
  final double netAmountZmw;
  final String status;
  final DateTime? createdAt;
  final DateTime? settledAt;

  double get amountZmw => netAmountZmw;

  factory RiderPayout.fromJson(Map<String, dynamic> json) => RiderPayout(
    orderId: _toNullableString(json['order_id']),
    grossAmountZmw: _toDouble(json['gross_amount_zmw'] ?? json['amount_zmw']),
    platformCutZmw: _toDouble(json['platform_cut_zmw']),
    netAmountZmw: _toDouble(json['net_amount_zmw'] ?? json['amount_zmw']),
    status: _toOptionalString(json['status']) ?? 'queued',
    createdAt: _parseDateTime(json['created_at']),
    settledAt: _parseDateTime(json['settled_at']),
  );
}

class OrderMessage {
  const OrderMessage({
    required this.id,
    required this.orderId,
    required this.senderId,
    required this.messageType,
    this.body,
    this.photoPath,
    this.verificationType,
    this.latitude,
    this.longitude,
    this.capturedAt,
    required this.createdAt,
  });

  final String id;
  final String orderId;
  final String senderId;
  final String messageType;
  final String? body;
  final String? photoPath;
  final VerificationType? verificationType;
  final double? latitude;
  final double? longitude;
  final DateTime? capturedAt;
  final DateTime createdAt;

  bool get isPhoto => messageType == 'verification_photo';

  factory OrderMessage.fromJson(Map<String, dynamic> json) => OrderMessage(
    id: _toNullableString(json['id']),
    orderId: _toNullableString(json['order_id']),
    senderId: _toNullableString(json['sender_id']),
    messageType: _toOptionalString(json['message_type']) ?? 'text',
    body: _toOptionalString(json['body']),
    photoPath: _toOptionalString(json['photo_path']),
    verificationType: json['verification_type'] == null
        ? null
        : _enumFromName(
            VerificationType.values,
            json['verification_type'],
            VerificationType.pickup,
          ),
    latitude: (json['latitude'] ?? json['lat']) == null
        ? null
        : _toDouble(json['latitude'] ?? json['lat']),
    longitude: (json['longitude'] ?? json['lng']) == null
        ? null
        : _toDouble(json['longitude'] ?? json['lng']),
    capturedAt: _parseDateTime(json['captured_at']),
    createdAt:
        _parseDateTime(json['created_at']) ??
        DateTime.fromMillisecondsSinceEpoch(0),
  );
}

class OrderItem {
  final String id;
  final String orderId;
  final String productId;
  final int quantity;
  final double unitPrice;
  final String? productName;
  final String? productCategory;
  final Map<String, dynamic> selectedOptions;
  final DateTime? createdAt;

  OrderItem({
    required this.id,
    required this.orderId,
    required this.productId,
    required this.quantity,
    required this.unitPrice,
    this.productName,
    this.productCategory,
    this.selectedOptions = const {},
    this.createdAt,
  });

  factory OrderItem.fromJson(Map<String, dynamic> json) {
    final productValue = json['products'] ?? json['product'];
    final product = productValue is List
        ? (productValue.isEmpty ? null : _toStringKeyedMap(productValue.first))
        : _toStringKeyedMap(productValue);
    final joinedProductName = _toOptionalString(product?['name'])?.trim();
    final productNameSnapshot = _toOptionalString(
      json['product_name_snapshot'],
    )?.trim();
    return OrderItem(
      id: _toNullableString(json['id']),
      orderId: _toNullableString(json['order_id']),
      productId: _toNullableString(json['product_id']),
      quantity: _toInt(json['quantity']),
      unitPrice: _toDouble(json['unit_price'] ?? json['unit_price_zmw']),
      productName: joinedProductName?.isNotEmpty == true
          ? joinedProductName
          : productNameSnapshot?.isNotEmpty == true
          ? productNameSnapshot
          : null,
      productCategory: _toOptionalString(product?['category']),
      selectedOptions: _toStringKeyedMap(json['selected_options']) ?? const {},
      createdAt: _parseDateTime(json['created_at']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'order_id': orderId,
    'product_id': productId,
    'quantity': quantity,
    'unit_price': unitPrice,
    'selected_options': selectedOptions,
    'created_at': createdAt?.toIso8601String(),
  };
}

class PaymentTransaction {
  final String id;
  final String orderId;
  final double amountZmw;
  final String paymentProvider;
  final String? providerReference;
  final PaymentStatus status;
  final DateTime? createdAt;

  const PaymentTransaction({
    required this.id,
    required this.orderId,
    required this.amountZmw,
    required this.paymentProvider,
    this.providerReference,
    required this.status,
    this.createdAt,
  });

  factory PaymentTransaction.fromJson(Map<String, dynamic> json) =>
      PaymentTransaction(
        id: _toNullableString(json['id']),
        orderId: _toNullableString(json['order_id']),
        amountZmw: _toDouble(json['amount_zmw']),
        paymentProvider: _toNullableString(json['provider']),
        providerReference: _toOptionalString(json['provider_reference']),
        status: _enumFromName(
          PaymentStatus.values,
          json['status'],
          PaymentStatus.pending,
        ),
        createdAt: _parseDateTime(json['created_at']),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'order_id': orderId,
    'amount_zmw': amountZmw,
    'provider': paymentProvider,
    'provider_reference': providerReference,
    'status': status.name,
    'created_at': createdAt?.toIso8601String(),
  };
}

class DeliveryVerification {
  final String id;
  final String orderId;
  final VerificationType verificationType;
  final String photoUrl;
  final double gpsLat;
  final double gpsLon;
  final DateTime timestamp;
  final Map<String, dynamic>? exifMetadata;
  final DateTime? createdAt;

  DeliveryVerification({
    required this.id,
    required this.orderId,
    required this.verificationType,
    required this.photoUrl,
    required this.gpsLat,
    required this.gpsLon,
    required this.timestamp,
    this.exifMetadata,
    this.createdAt,
  });

  factory DeliveryVerification.fromJson(Map<String, dynamic> json) =>
      DeliveryVerification(
        id: _toNullableString(json['id']),
        orderId: _toNullableString(json['order_id']),
        verificationType: _enumFromName(
          VerificationType.values,
          json['verification_type'],
          VerificationType.pickup,
        ),
        photoUrl: _toNullableString(json['photo_url']),
        gpsLat: _toDouble(json['gps_lat']),
        gpsLon: _toDouble(json['gps_lon']),
        timestamp:
            _parseDateTime(json['timestamp']) ??
            DateTime.fromMillisecondsSinceEpoch(0),
        exifMetadata: _toStringKeyedMap(json['exif_metadata']),
        createdAt: _parseDateTime(json['created_at']),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'order_id': orderId,
    'verification_type': verificationType.name,
    'photo_url': photoUrl,
    'gps_lat': gpsLat,
    'gps_lon': gpsLon,
    'timestamp': timestamp.toIso8601String(),
    'exif_metadata': exifMetadata,
    'created_at': createdAt?.toIso8601String(),
  };
}
