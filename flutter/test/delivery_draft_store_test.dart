import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/auth/services/signup_draft_store.dart';
import 'package:pickapp/features/customer/services/delivery_draft_store.dart';

void main() {
  test('restores encrypted checkout draft fields and coordinates', () async {
    final storage = _MemoryDraftStorage();
    final store = DeliveryDraftStore(storage: storage);

    await store.save(
      address: 'Woodlands, Lusaka',
      paymentMethod: 'mtn_momo',
      latitude: -15.4271,
      longitude: 28.3153,
      now: DateTime.utc(2026, 12, 8),
    );

    final draft = await store.load(now: DateTime.utc(2026, 12, 8, 12));
    expect(draft?.address, 'Woodlands, Lusaka');
    expect(draft?.paymentMethod, 'mtn_momo');
    expect(draft?.latitude, -15.4271);
    expect(draft?.longitude, 28.3153);
  });

  test('expires stale checkout data and rejects invalid coordinates', () async {
    final storage = _MemoryDraftStorage();
    final store = DeliveryDraftStore(storage: storage);
    await store.save(
      address: 'Woodlands, Lusaka',
      paymentMethod: 'airtel_money',
      latitude: 300,
      longitude: 28.3153,
      now: DateTime.utc(2026, 12, 8),
    );

    expect(await store.load(now: DateTime.utc(2026, 12, 8, 1)), isNull);
    expect(storage.values[DeliveryDraftStore.storageKey], isNull);

    await store.save(
      address: 'Woodlands, Lusaka',
      paymentMethod: 'airtel_money',
      latitude: -15.4271,
      longitude: 28.3153,
      now: DateTime.utc(2026, 12, 8),
    );
    final result = await store.loadWithStatus(
      now: DateTime.utc(2026, 12, 9, 1),
    );
    expect(result.draft, isNull);
    expect(result.expired, isTrue);
    expect(storage.values[DeliveryDraftStore.storageKey], isNull);
  });
}

class _MemoryDraftStorage implements SignupDraftStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}
