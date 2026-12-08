import 'dart:convert';

class AdminSummary {
  const AdminSummary({
    required this.activeOrders,
    required this.deliveredToday,
    required this.pendingApprovals,
    required this.openDisputes,
  });

  factory AdminSummary.fromJson(Map<String, dynamic> json) => AdminSummary(
    activeOrders: _intValue(json['active_orders']),
    deliveredToday: _intValue(json['delivered_today']),
    pendingApprovals: _intValue(json['pending_approvals']),
    openDisputes: _intValue(json['open_disputes']),
  );

  final int activeOrders;
  final int deliveredToday;
  final int pendingApprovals;
  final int openDisputes;
}

class AdminOrderItem {
  const AdminOrderItem({
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.options,
  });

  factory AdminOrderItem.fromJson(Map<String, dynamic> json) => AdminOrderItem(
    name: (json['product_name_snapshot'] as String?) ?? 'Order item',
    quantity: _intValue(json['quantity']),
    unitPrice: _doubleValue(json['unit_price_zmw']),
    options: _formatOptions(json['selected_options']),
  );

  final String name;
  final int quantity;
  final double unitPrice;
  final String? options;

  double get lineTotal => quantity * unitPrice;
}

class AdminOrder {
  const AdminOrder({
    required this.id,
    required this.customerId,
    required this.status,
    required this.deliveryStatus,
    required this.paymentStatus,
    required this.payoutStatus,
    required this.disputeStatus,
    required this.pickupStatus,
    required this.customerName,
    required this.riderName,
    required this.vendorName,
    required this.zone,
    required this.address,
    required this.total,
    required this.subtotal,
    required this.deliveryFee,
    required this.platformStoreCommission,
    required this.platformDeliveryCut,
    required this.vendorPayout,
    required this.riderPayout,
    required this.createdAt,
    required this.deliveryConfirmedAt,
    required this.pickupProofPath,
    required this.dropoffProofPath,
    required this.items,
    required this.payouts,
  });

  factory AdminOrder.fromJson(
    Map<String, dynamic> json, {
    required Map<String, String> profileNames,
    required Map<String, String> vendorNames,
    required List<AdminOrderItem> items,
    List<AdminPayout> payouts = const [],
  }) {
    final id = (json['id'] as String?) ?? '';
    final customerId = (json['customer_id'] as String?) ?? '';
    final riderId = json['rider_id'] as String?;
    final vendorId = (json['vendor_id'] as String?) ?? '';
    return AdminOrder(
      id: id,
      customerId: customerId,
      status: _stringValue(json['status'], 'pending'),
      deliveryStatus: _stringValue(json['delivery_status'], 'pending'),
      paymentStatus: _stringValue(json['payment_status'], 'pending'),
      payoutStatus: _stringValue(json['payout_status'], 'not_ready'),
      disputeStatus: _stringValue(json['admin_dispute_status'], 'none'),
      pickupStatus: _stringValue(json['pickup_confirmation_status'], 'pending'),
      customerName: profileNames[customerId] ?? 'Customer',
      riderName: profileNames[riderId] ?? 'Not assigned',
      vendorName: vendorNames[vendorId] ?? 'Storefront',
      zone: _stringValue(json['pickup_zone'], 'Lusaka'),
      address: _stringValue(json['dropoff_address'], 'Address unavailable'),
      total: _doubleValue(json['total_amount'] ?? json['total_zmw']),
      subtotal: _doubleValue(json['subtotal_zmw']),
      deliveryFee: _doubleValue(json['delivery_fee_zmw']),
      platformStoreCommission: _doubleValue(
        json['platform_store_commission_zmw'],
      ),
      platformDeliveryCut: _doubleValue(json['platform_delivery_cut_zmw']),
      vendorPayout: _doubleValue(json['vendor_payout_zmw']),
      riderPayout: _doubleValue(json['rider_payout_zmw']),
      createdAt: DateTime.tryParse(_stringValue(json['created_at'], '')),
      deliveryConfirmedAt: DateTime.tryParse(
        _stringValue(json['delivery_confirmed_at'], ''),
      ),
      pickupProofPath: _storagePath(json['pickup_photo_url'] as String?),
      dropoffProofPath: _storagePath(json['dropoff_photo_url'] as String?),
      items: items,
      payouts: payouts,
    );
  }

  final String id;
  final String customerId;
  final String status;
  final String deliveryStatus;
  final String paymentStatus;
  final String payoutStatus;
  final String disputeStatus;
  final String pickupStatus;
  final String customerName;
  final String riderName;
  final String vendorName;
  final String zone;
  final String address;
  final double total;
  final double subtotal;
  final double deliveryFee;
  final double platformStoreCommission;
  final double platformDeliveryCut;
  final double vendorPayout;
  final double riderPayout;
  final DateTime? createdAt;
  final DateTime? deliveryConfirmedAt;
  final String? pickupProofPath;
  final String? dropoffProofPath;
  final List<AdminOrderItem> items;
  final List<AdminPayout> payouts;

  bool get requiresReview =>
      disputeStatus == 'open' ||
      pickupStatus == 'rejected' ||
      paymentStatus == 'failed' ||
      payoutStatus == 'failed';
}

class AdminPayout {
  const AdminPayout({
    required this.payeeType,
    required this.amount,
    required this.status,
    this.accountKey,
  });

  factory AdminPayout.fromJson(Map<String, dynamic> json) => AdminPayout(
    payeeType: _stringValue(json['payee_type'], 'unknown'),
    amount: _doubleValue(json['amount_zmw']),
    status: _stringValue(json['status'], 'queued'),
    accountKey: json['account_key']?.toString(),
  );

  final String payeeType;
  final double amount;
  final String status;
  final String? accountKey;
}

String? _storagePath(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  var path = value.trim();
  final bucketMarker = '/delivery-proofs/';
  if (path.contains(bucketMarker)) {
    path = path.substring(path.indexOf(bucketMarker) + bucketMarker.length);
  } else if (path.startsWith('delivery-proofs/')) {
    path = path.substring('delivery-proofs/'.length);
  }
  return Uri.decodeComponent(path.split('?').first)
      .replaceFirst(RegExp(r'^/+'), '');
}

String? _formatOptions(dynamic value) {
  if (value == null) return null;
  if (value is String) return value.isEmpty ? null : value;
  if (value is List && value.isEmpty) return null;
  if (value is Map && value.isEmpty) return null;
  if (value is Map) {
    return value.entries
        .map((entry) => '${entry.key}: ${entry.value}')
        .join(' · ');
  }
  if (value is List) return value.map((item) => item.toString()).join(' · ');
  try {
    return jsonEncode(value);
  } on JsonUnsupportedObjectError {
    return value.toString();
  }
}

int _intValue(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;

double _doubleValue(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

String _stringValue(dynamic value, String fallback) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}
