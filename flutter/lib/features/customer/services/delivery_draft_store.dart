import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/auth/services/signup_draft_store.dart';

final deliveryDraftStoreProvider = Provider<DeliveryDraftStore>(
  (ref) => const DeliveryDraftStore(),
);

class DeliveryDraft {
  const DeliveryDraft({
    required this.address,
    required this.paymentMethod,
    this.latitude,
    this.longitude,
  });

  final String address;
  final String paymentMethod;
  final double? latitude;
  final double? longitude;
}

class DeliveryDraftLoadResult {
  const DeliveryDraftLoadResult({this.draft, this.expired = false});

  final DeliveryDraft? draft;
  final bool expired;
}

class DeliveryDraftStore {
  const DeliveryDraftStore({
    SignupDraftStorage storage = const SecureSignupDraftStorage(),
  }) : _storage = storage;

  static const storageKey = 'pickapp_delivery_draft';
  static const _retention = Duration(hours: 24);
  static const _paymentMethods = {'airtel_money', 'mtn_momo', 'card'};

  final SignupDraftStorage _storage;

  Future<DeliveryDraft?> load({DateTime? now}) async =>
      (await loadWithStatus(now: now)).draft;

  Future<DeliveryDraftLoadResult> loadWithStatus({DateTime? now}) async {
    final serialized = await _storage.read(storageKey);
    if (serialized == null) return const DeliveryDraftLoadResult();

    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(serialized);
      if (decoded is! Map<String, dynamic>) {
        await clear();
        return const DeliveryDraftLoadResult();
      }
      data = decoded;
    } on FormatException {
      await clear();
      return const DeliveryDraftLoadResult();
    }

    final currentTime = now ?? DateTime.now();
    final savedAt = data['savedAt'];
    final address = data['address'];
    final paymentMethod = data['paymentMethod'];
    final latitude = data['latitude'];
    final longitude = data['longitude'];
    if (savedAt is int &&
        savedAt <= currentTime.millisecondsSinceEpoch &&
        currentTime.millisecondsSinceEpoch - savedAt >
            _retention.inMilliseconds) {
      await clear();
      return const DeliveryDraftLoadResult(expired: true);
    }
    if (savedAt is! int ||
        savedAt > currentTime.millisecondsSinceEpoch ||
        address is! String ||
        address.length > 500 ||
        paymentMethod is! String ||
        !_paymentMethods.contains(paymentMethod)) {
      await clear();
      return const DeliveryDraftLoadResult();
    }

    final hasCoordinates = latitude != null || longitude != null;
    if (hasCoordinates &&
        (latitude is! num ||
            longitude is! num ||
            !latitude.toDouble().isFinite ||
            !longitude.toDouble().isFinite ||
            latitude < -90 ||
            latitude > 90 ||
            longitude < -180 ||
            longitude > 180)) {
      await clear();
      return const DeliveryDraftLoadResult();
    }

    return DeliveryDraftLoadResult(
      draft: DeliveryDraft(
        address: address,
        paymentMethod: paymentMethod,
        latitude: hasCoordinates ? (latitude as num).toDouble() : null,
        longitude: hasCoordinates ? (longitude as num).toDouble() : null,
      ),
    );
  }

  Future<void> save({
    required String address,
    required String paymentMethod,
    double? latitude,
    double? longitude,
    DateTime? now,
  }) async {
    await _storage.write(
      storageKey,
      jsonEncode({
        'address': address,
        'paymentMethod': paymentMethod,
        'latitude': latitude,
        'longitude': longitude,
        'savedAt': (now ?? DateTime.now()).millisecondsSinceEpoch,
      }),
    );
  }

  Future<void> clear() => _storage.delete(storageKey);
}
