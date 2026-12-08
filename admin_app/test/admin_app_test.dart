import 'package:admin/admin_theme.dart';
import 'package:admin/models/admin_models.dart';
import 'package:admin/models/earnings_models.dart';
import 'package:admin/screens/cooperative_earnings_screen.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('admin theme uses the exact forest-to-mint palette', () {
    final theme = AdminTheme.dark;
    expect(theme.scaffoldBackgroundColor.toARGB32(), 0xFF051F20);
    expect(theme.cardTheme.color?.toARGB32(), 0xFF0B2B26);
    expect(theme.colorScheme.surfaceContainerHigh.toARGB32(), 0xFF163832);
    expect(theme.colorScheme.outline.toARGB32(), 0xFF235347);
    expect(theme.colorScheme.primary.toARGB32(), 0xFF8EB69B);
    expect(theme.colorScheme.onPrimary.toARGB32(), 0xFF051F20);
  });

  test(
    'order items retain unit prices and handle empty optional selections',
    () {
      final item = AdminOrderItem.fromJson({
        'product_name_snapshot': 'Fresh mangoes',
        'quantity': 2,
        'unit_price_zmw': 18.5,
        'selected_options': <String, Object>{},
      });

      expect(item.name, 'Fresh mangoes');
      expect(item.lineTotal, 37);
      expect(item.options, isNull);
    },
  );

  test('orders normalize signed proof URLs to bucket object paths', () {
    final order = AdminOrder.fromJson(
      {
        'id': 'order-id',
        'customer_id': 'customer-id',
        'vendor_id': 'vendor-id',
        'pickup_photo_url': 'https://project.supabase.co/storage/v1/object/sign/delivery-proofs/order-id/pickup.jpg?token=secret',
        'dropoff_photo_url': 'delivery-proofs/order-id/dropoff.jpg',
      },
      profileNames: const {},
      vendorNames: const {},
      items: const [],
    );

    expect(order.pickupProofPath, 'order-id/pickup.jpg');
    expect(order.dropoffProofPath, 'order-id/dropoff.jpg');
  });

  test('earnings RPC values parse into chart and breakdown data', () {
    final report = EarningsReport.fromJson({
      'range': '7d',
      'currency': 'ZMW',
      'summary': {
        'gross_order_subtotal': 100,
        'gross_delivery_fees': 20,
        'store_commission_earned': 10,
        'delivery_cut_earned': 3,
        'cooperative_gross_take': 13,
        'pending_payables': 17,
        'settled_payouts': 90,
        'pending_order_count': 1,
        'settled_order_count': 1,
      },
      'series': [
        {
          'label': '2026-12-03',
          'order_count': 1,
          'cooperative_take': 13,
          'store_commission': 10,
          'delivery_cut': 3,
          'rider_payout': 17,
          'store_payout': 90,
        },
      ],
      'vendors': [
        {
          'label': 'Store A',
          'order_count': 1,
          'gross_subtotal': 100,
          'store_commission': 10,
          'delivery_cut': 3,
          'cooperative_take': 13,
          'store_payout': 90,
          'rider_payout': 17,
        },
      ],
      'zones': [],
    });

    expect(report.summary.cooperativeGrossTake, 13);
    expect(report.series.single.label, '2026-12-03');
    expect(report.vendors.single.storePayout, 90);
    expect(report.zones, isEmpty);
  });

  test('legacy earnings payout fields parse and empty ranges are valid', () {
    final legacyReport = EarningsReport.fromJson({
      'range': 'today',
      'summary': {
        'held_pending_escrow': 18,
        'released_payouts': 42,
        'held_order_count': 2,
        'released_order_count': 3,
      },
      'series': [],
      'vendors': [],
      'zones': [],
    });
    final emptyReport = EarningsReport.fromJson({
      'range': 'all',
      'summary': {
        'pending_payables': 0,
        'settled_payouts': 0,
        'pending_order_count': 0,
        'settled_order_count': 0,
      },
      'series': [],
      'vendors': [],
      'zones': [],
    });

    expect(legacyReport.summary.pendingPayables, 18);
    expect(legacyReport.summary.settledPayouts, 42);
    expect(legacyReport.summary.pendingOrderCount, 2);
    expect(legacyReport.summary.settledOrderCount, 3);
    expect(emptyReport.series, isEmpty);
    expect(emptyReport.vendors, isEmpty);
    expect(emptyReport.zones, isEmpty);
    expect(emptyReport.summary.cooperativeGrossTake, 0);
  });

  testWidgets('earnings timeframe controls reload charts for the selection', (
    tester,
  ) async {
    final ranges = <String>[];
    final report = EarningsReport(
      range: '7d',
      currency: 'ZMW',
      summary: const EarningsSummary(
        grossOrderSubtotal: 100,
        grossDeliveryFees: 20,
        storeCommission: 10,
        deliveryCut: 3,
        cooperativeGrossTake: 13,
        pendingPayables: 0,
        settledPayouts: 107,
        pendingOrderCount: 0,
        settledOrderCount: 1,
      ),
      series: const [
        EarningsPoint(
          label: 'Dec 03',
          orderCount: 1,
          cooperativeTake: 13,
          storeCommission: 10,
          deliveryCut: 3,
          riderPayout: 17,
          storePayout: 90,
        ),
      ],
      vendors: const [],
      zones: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AdminTheme.dark,
        home: Scaffold(
          body: CooperativeEarningsScreen(
            loadReport: (range) async {
              ranges.add(range);
              return report;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(ranges, ['7d']);
    expect(
      find.text('Earnings could not be loaded. Check access and retry.'),
      findsNothing,
    );
    expect(find.text('Completed order performance'), findsOneWidget);

    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(ranges, ['7d', 'today']);

    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Cooperative earnings trend'),
      250,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('Cooperative earnings trend'), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Commission vs. delivery cut'),
      250,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('Commission vs. delivery cut'), findsOneWidget);
    expect(find.byType(BarChart), findsOneWidget);
  });

  testWidgets('empty earnings response renders zero values instead of error', (
    tester,
  ) async {
    final report = EarningsReport.fromJson({
      'range': 'today',
      'summary': {
        'gross_order_subtotal': 0,
        'gross_delivery_fees': 0,
        'store_commission_earned': 0,
        'delivery_cut_earned': 0,
        'cooperative_gross_take': 0,
        'pending_payables': 0,
        'settled_payouts': 0,
        'pending_order_count': 0,
        'settled_order_count': 0,
      },
      'series': [],
      'vendors': [],
      'zones': [],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AdminTheme.dark,
        home: Scaffold(
          body: CooperativeEarningsScreen(loadReport: (_) async => report),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('K 0.00'), findsWidgets);

    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Cooperative earnings trend'),
      250,
      scrollable: scrollable,
    );
    expect(find.text('No completed orders in this period.'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Commission vs. delivery cut'),
      250,
      scrollable: scrollable,
    );
    expect(find.text('No completed orders in this period.'), findsOneWidget);
    expect(find.textContaining('Earnings could not be loaded.'), findsNothing);
  });
}
