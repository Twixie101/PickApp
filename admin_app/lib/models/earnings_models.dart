enum EarningsRange {
  today('today', 'Today'),
  sevenDays('7d', '7 days'),
  thirtyDays('30d', '30 days'),
  all('all', 'All time');

  const EarningsRange(this.value, this.label);

  final String value;
  final String label;
}

class EarningsSummary {
  const EarningsSummary({
    required this.grossOrderSubtotal,
    required this.grossDeliveryFees,
    required this.storeCommission,
    required this.deliveryCut,
    required this.cooperativeGrossTake,
    required this.pendingPayables,
    required this.settledPayouts,
    required this.pendingOrderCount,
    required this.settledOrderCount,
  });

  factory EarningsSummary.fromJson(Map<String, dynamic> json) =>
      EarningsSummary(
        grossOrderSubtotal: _amount(json['gross_order_subtotal']),
        grossDeliveryFees: _amount(json['gross_delivery_fees']),
        storeCommission: _amount(json['store_commission_earned']),
        deliveryCut: _amount(json['delivery_cut_earned']),
        cooperativeGrossTake: _amount(json['cooperative_gross_take']),
        pendingPayables: _amount(
          json['pending_payables'] ?? json['held_pending_escrow'],
        ),
        settledPayouts: _amount(
          json['settled_payouts'] ?? json['released_payouts'],
        ),
        pendingOrderCount: _count(
          json['pending_order_count'] ?? json['held_order_count'],
        ),
        settledOrderCount: _count(
          json['settled_order_count'] ?? json['released_order_count'],
        ),
      );

  final double grossOrderSubtotal;
  final double grossDeliveryFees;
  final double storeCommission;
  final double deliveryCut;
  final double cooperativeGrossTake;
  final double pendingPayables;
  final double settledPayouts;
  final int pendingOrderCount;
  final int settledOrderCount;
}

class EarningsPoint {
  const EarningsPoint({
    required this.label,
    required this.orderCount,
    required this.cooperativeTake,
    required this.storeCommission,
    required this.deliveryCut,
    required this.riderPayout,
    required this.storePayout,
  });

  factory EarningsPoint.fromJson(Map<String, dynamic> json) => EarningsPoint(
    label: json['label']?.toString() ?? '',
    orderCount: _count(json['order_count']),
    cooperativeTake: _amount(json['cooperative_take']),
    storeCommission: _amount(json['store_commission']),
    deliveryCut: _amount(json['delivery_cut']),
    riderPayout: _amount(json['rider_payout']),
    storePayout: _amount(json['store_payout']),
  );

  final String label;
  final int orderCount;
  final double cooperativeTake;
  final double storeCommission;
  final double deliveryCut;
  final double riderPayout;
  final double storePayout;
}

class EarningsBreakdown {
  const EarningsBreakdown({
    required this.label,
    required this.orderCount,
    required this.grossSubtotal,
    required this.storeCommission,
    required this.deliveryCut,
    required this.cooperativeTake,
    required this.storePayout,
    required this.riderPayout,
  });

  factory EarningsBreakdown.fromJson(Map<String, dynamic> json) =>
      EarningsBreakdown(
        label: json['label']?.toString() ?? 'Unspecified',
        orderCount: _count(json['order_count']),
        grossSubtotal: _amount(json['gross_subtotal']),
        storeCommission: _amount(json['store_commission']),
        deliveryCut: _amount(json['delivery_cut']),
        cooperativeTake: _amount(json['cooperative_take']),
        storePayout: _amount(json['store_payout']),
        riderPayout: _amount(json['rider_payout']),
      );

  final String label;
  final int orderCount;
  final double grossSubtotal;
  final double storeCommission;
  final double deliveryCut;
  final double cooperativeTake;
  final double storePayout;
  final double riderPayout;
}

class EarningsReport {
  const EarningsReport({
    required this.range,
    required this.currency,
    required this.summary,
    required this.series,
    required this.vendors,
    required this.zones,
  });

  factory EarningsReport.fromJson(Map<String, dynamic> json) {
    final summary = _map(json['summary']);
    return EarningsReport(
      range: json['range']?.toString() ?? '7d',
      currency: json['currency']?.toString() ?? 'ZMW',
      summary: EarningsSummary.fromJson(summary),
      series: _list(json['series'])
          .map((row) => EarningsPoint.fromJson(_map(row)))
          .toList(growable: false),
      vendors: _list(json['vendors'])
          .map((row) => EarningsBreakdown.fromJson(_map(row)))
          .toList(growable: false),
      zones: _list(json['zones'])
          .map((row) => EarningsBreakdown.fromJson(_map(row)))
          .toList(growable: false),
    );
  }

  final String range;
  final String currency;
  final EarningsSummary summary;
  final List<EarningsPoint> series;
  final List<EarningsBreakdown> vendors;
  final List<EarningsBreakdown> zones;
}

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

List<dynamic> _list(dynamic value) => value is List ? value : const [];

double _amount(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

int _count(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
