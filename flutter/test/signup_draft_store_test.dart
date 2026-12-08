import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/auth/services/signup_draft_store.dart';

void main() {
  test('saves and restores only the non-password sign-up draft', () async {
    final storage = _MemoryDraftStorage();
    final store = SignupDraftStore(storage: storage);

    await store.save(
      email: 'rider@example.com',
      fullName: 'Rider Name',
      phone: '+260970000000',
      role: 'rider',
      now: DateTime.utc(2026, 12, 8),
    );

    final draft = await store.load(now: DateTime.utc(2026, 12, 9));
    expect(draft?.email, 'rider@example.com');
    expect(draft?.fullName, 'Rider Name');
    expect(draft?.phone, '+260970000000');
    expect(draft?.role, 'rider');
    expect(
      storage.values[SignupDraftStore.storageKey],
      isNot(contains('password')),
    );
  });

  test('expires and removes stale drafts', () async {
    final storage = _MemoryDraftStorage();
    final store = SignupDraftStore(storage: storage);
    await store.save(
      email: 'rider@example.com',
      fullName: 'Rider Name',
      phone: '+260970000000',
      role: 'rider',
      now: DateTime.utc(2026, 12, 1),
    );

    final result = await store.loadWithStatus(now: DateTime.utc(2026, 12, 9));
    expect(result.draft, isNull);
    expect(result.expired, isTrue);
    expect(storage.values[SignupDraftStore.storageKey], isNull);
  });

  test('clears a draft after successful account flow', () async {
    final store = SignupDraftStore(storage: _MemoryDraftStorage());
    await store.save(
      email: 'rider@example.com',
      fullName: 'Rider Name',
      phone: '+260970000000',
      role: 'rider',
    );

    await store.clear();

    expect(await store.load(), isNull);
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
