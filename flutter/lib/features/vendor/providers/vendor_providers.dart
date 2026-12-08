import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/models/user_model.dart';

final vendorRepositoryProvider = Provider<VendorRepository>(
  (ref) => VendorRepository(Supabase.instance.client),
);

final currentVendorProvider = FutureProvider.autoDispose<Vendor?>((ref) async {
  final ownerId = Supabase.instance.client.auth.currentUser?.id;
  if (ownerId == null) {
    final error = StateError(
      'Sign in is required to load your vendor profile.',
    );
    logAppError(error, StackTrace.current, operation: 'vendor.load_profile');
    throw error;
  }
  return runLogged(
    () => ref.watch(vendorRepositoryProvider).loadVendorByOwner(ownerId),
    operation: 'vendor.load_profile',
  );
});

final vendorOrdersProvider = StreamProvider.autoDispose
    .family<List<Order>, String>((ref, vendorId) {
      return ref.watch(vendorRepositoryProvider).watchVendorOrders(vendorId);
    });

final vendorProductsProvider = StreamProvider.autoDispose
    .family<List<Product>, String>((ref, vendorId) {
      return ref.watch(vendorRepositoryProvider).watchVendorProducts(vendorId);
    });

class VendorRepository {
  const VendorRepository(this._client);

  final SupabaseClient _client;

  Future<Vendor?> loadVendorByOwner(String ownerId) async {
    final row = await _client
        .from('vendors')
        .select()
        .eq('owner_id', ownerId)
        .maybeSingle();
    if (row == null) return null;
    return Vendor.fromJson(row);
  }

  Future<Vendor> createVendorProfile({
    required String ownerId,
    required String name,
    required String zone,
    required String address,
    String? imageUrl,
    bool isActive = true,
  }) async {
    final cleanZone = zone.trim();
    final row = await _client
        .from('vendors')
        .insert({
          'owner_id': ownerId,
          'name': name.trim(),
          'zone': cleanZone,
          'market_zone': cleanZone,
          'address': address.trim(),
          if (imageUrl != null && imageUrl.trim().isNotEmpty)
            'image_url': imageUrl.trim(),
          'is_active': isActive,
        })
        .select()
        .single();
    return Vendor.fromJson(row);
  }

  Future<void> setVendorOpen({
    required String vendorId,
    required bool isOpen,
  }) async {
    await _client
        .from('vendors')
        .update({'is_open': isOpen})
        .eq('id', vendorId);
  }

  Future<void> updateVendorPresentation({
    required String vendorId,
    required String ownerId,
    String? logoUrl,
    String? bannerUrl,
    String? tagline,
    String? primaryCategory,
  }) async {
    final updates = <String, dynamic>{
      if (logoUrl != null) 'logo_url': logoUrl,
      if (bannerUrl != null) 'banner_url': bannerUrl,
      if (tagline != null)
        'tagline': tagline.trim().isEmpty ? null : tagline.trim(),
      if (primaryCategory != null)
        'primary_category': primaryCategory.trim().isEmpty
            ? null
            : primaryCategory.trim(),
    };
    if (updates.isEmpty) return;
    await _client.from('vendors').update(updates).eq('id', vendorId);
    if (logoUrl != null) {
      await _client
          .from('profiles')
          .update({'avatar_url': logoUrl})
          .eq('id', ownerId);
    }
  }

  Stream<List<Order>> watchVendorOrders(String vendorId) async* {
    try {
      await _ensureFreshRealtimeAuth();
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'orders.vendor_auth',
        context: {'vendorId': vendorId},
      );
      rethrow;
    }
    final stream = _client
        .from('orders')
        .stream(primaryKey: ['id'])
        .eq('vendor_id', vendorId)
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
    yield* logStreamErrors(
      stream,
      operation: 'orders.watch_vendor',
      context: {'vendorId': vendorId},
    );
  }

  Future<void> _ensureFreshRealtimeAuth() async {
    var session = _client.auth.currentSession;
    if (session == null) {
      throw StateError('Sign in is required to watch vendor orders.');
    }

    if (session.isExpired) {
      session = (await _client.auth.refreshSession()).session;
    }

    if (session == null || session.accessToken.isEmpty) {
      throw StateError('Could not refresh the vendor order session.');
    }
    await _client.realtime.setAuth(session.accessToken);
  }

  Stream<List<Product>> watchVendorProducts(String vendorId) async* {
    try {
      await _ensureFreshRealtimeAuth();
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'vendor.products_auth',
        context: {'vendorId': vendorId},
      );
      rethrow;
    }

    final stream = _client
        .from('products')
        .stream(primaryKey: ['id'])
        .eq('vendor_id', vendorId)
        .map((rows) {
          final products = rows.map(Product.fromJson).toList()
            ..sort((a, b) => a.name.compareTo(b.name));
          return products;
        });
    yield* logStreamErrors(
      stream,
      operation: 'vendor.watch_products',
      context: {'vendorId': vendorId},
    );
  }

  Future<void> updateProductStock({
    required String productId,
    required int stock,
  }) async {
    await _client
        .from('products')
        .update({'stock': stock < 0 ? 0 : stock})
        .eq('id', productId);
  }

  Future<void> updateProduct({
    required String productId,
    required String name,
    required String category,
    required double price,
    required int stock,
    required String imageUrl,
    required Map<String, dynamic> variantSchema,
    String? description,
  }) async {
    final cleanUrl = imageUrl.trim();
    if (cleanUrl.isEmpty) {
      throw ArgumentError('A product photo is required');
    }

    await _client
        .from('products')
        .update({
          'name': name.trim(),
          'category': category.trim().isEmpty ? 'General' : category.trim(),
          'description': description?.trim().isEmpty == true
              ? null
              : description?.trim(),
          'price': price,
          'price_zmw': price,
          'stock': stock < 0 ? 0 : stock,
          'image_url': cleanUrl,
          'variant_schema': variantSchema,
        })
        .eq('id', productId);
  }

  Future<void> createProduct({
    required String vendorId,
    required String name,
    required String category,
    required double price,
    required int stock,
    required String imageUrl,
    required Map<String, dynamic> variantSchema,
    String? description,
  }) async {
    final cleanUrl = imageUrl.trim();
    if (cleanUrl.isEmpty) {
      throw ArgumentError('A product photo is required');
    }

    await _client.from('products').insert({
      'vendor_id': vendorId,
      'name': name.trim(),
      'category': category.trim().isEmpty ? 'General' : category.trim(),
      'price': price,
      'price_zmw': price,
      'stock': stock < 0 ? 0 : stock,
      'description': description?.trim().isEmpty == true
          ? null
          : description?.trim(),
      'image_url': cleanUrl,
      'variant_schema': variantSchema,
    });
  }
}
