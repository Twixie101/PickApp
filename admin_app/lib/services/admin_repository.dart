import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/admin_models.dart';
import '../models/earnings_models.dart';

class AdminRepository {
  const AdminRepository(this.client);

  final SupabaseClient client;

  Future<bool> isAdmin(String userId) async {
    final profile = await client
        .from('profiles')
        .select('role')
        .eq('id', userId)
        .maybeSingle();
    return profile?['role'] == 'admin';
  }

  Future<AdminSummary> loadSummary() async {
    final result = await client.rpc('admin_ops_summary');
    return AdminSummary.fromJson(Map<String, dynamic>.from(result as Map));
  }

  Future<EarningsReport> loadEarnings(String range) async {
    final result = await client.rpc(
      'admin_cooperative_earnings',
      params: {'p_range': range},
    );
    if (result is! Map) {
      throw const FormatException(
        'The earnings RPC returned an invalid response.',
      );
    }
    return EarningsReport.fromJson(Map<String, dynamic>.from(result));
  }

  Future<List<AdminOrder>> loadOrders() async {
    final orderRows = await client
        .from('orders')
        .select()
        .order('created_at', ascending: false)
        .limit(100);
    if (orderRows.isEmpty) return const [];

    final orderIds = orderRows
        .map((row) => row['id'] as String)
        .toList(growable: false);
    final profileIds = <String>{
      for (final row in orderRows)
        if (row['customer_id'] is String) row['customer_id'] as String,
      for (final row in orderRows)
        if (row['rider_id'] is String) row['rider_id'] as String,
    };
    final vendorIds = orderRows
        .map((row) => row['vendor_id'] as String)
        .toSet()
        .toList(growable: false);

    final results = await Future.wait<List<Map<String, dynamic>>>([
      profileIds.isEmpty
          ? Future.value(<Map<String, dynamic>>[])
          : client
                .from('profiles')
                .select('id,full_name')
                .inFilter('id', profileIds.toList()),
      vendorIds.isEmpty
          ? Future.value(<Map<String, dynamic>>[])
          : client.from('vendors').select('id,name').inFilter('id', vendorIds),
      client
          .from('order_items')
          .select(
            'order_id,product_name_snapshot,quantity,unit_price_zmw,selected_options',
          )
          .inFilter('order_id', orderIds),
      client
          .from('order_payouts')
          .select('order_id,payee_type,amount_zmw,status,account_key')
          .inFilter('order_id', orderIds),
    ]);

    final profileNames = {
      for (final row in results[0])
        row['id']
            as String: (row['full_name'] as String?)?.trim().isNotEmpty == true
            ? row['full_name'] as String
            : 'User',
    };
    final vendorNames = {
      for (final row in results[1])
        row['id'] as String: (row['name'] as String?) ?? 'Storefront',
    };
    final itemsByOrder = <String, List<AdminOrderItem>>{};
    for (final row in results[2]) {
      final orderId = row['order_id'] as String?;
      if (orderId == null) continue;
      itemsByOrder
          .putIfAbsent(orderId, () => [])
          .add(AdminOrderItem.fromJson(row));
    }
    final payoutsByOrder = <String, List<AdminPayout>>{};
    for (final row in results[3]) {
      final orderId = row['order_id'] as String?;
      if (orderId == null) continue;
      payoutsByOrder
          .putIfAbsent(orderId, () => [])
          .add(AdminPayout.fromJson(row));
    }

    return orderRows
        .map(
          (row) => AdminOrder.fromJson(
            row,
            profileNames: profileNames,
            vendorNames: vendorNames,
            items: itemsByOrder[row['id']] ?? const [],
            payouts: payoutsByOrder[row['id']] ?? const [],
          ),
        )
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> loadVendors() async {
    final rows = await client
        .from('vendors')
        .select('id,name,market_zone,owner_id,approval_status,is_active')
        .order('created_at', ascending: false)
        .limit(200);
    return rows;
  }

  Future<List<Map<String, dynamic>>> loadRiders() async {
    final rows = await client
        .from('profiles')
        .select('id,full_name,email,phone,admin_status,created_at')
        .eq('role', 'rider')
        .order('created_at', ascending: false)
        .limit(200);
    return rows;
  }

  Future<void> setVendorStatus({
    required String vendorId,
    required String status,
    required String reason,
  }) async {
    await client.rpc(
      'admin_set_vendor_status',
      params: {'p_vendor_id': vendorId, 'p_status': status, 'p_reason': reason},
    );
  }

  Future<void> setRiderStatus({
    required String riderId,
    required String status,
    required String reason,
  }) async {
    await client.rpc(
      'admin_set_rider_status',
      params: {'p_rider_id': riderId, 'p_status': status, 'p_reason': reason},
    );
  }

  Future<String> createProofUrl(String path) =>
      client.storage.from('delivery-proofs').createSignedUrl(path, 60 * 10);
}
